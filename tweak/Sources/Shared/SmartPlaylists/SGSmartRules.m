#import "SGSmartRules.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

@implementation SGSmartSong
@end

static BOOL likedDate(NSString *value, SGSmartDate *date) {
    return SGSmartParseDate(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding], date);
}

BOOL SGSmartValidField(NSString *field, NSString *value) {
    if (![value isKindOfClass:NSString.class] || value.length > 120 ||
        ![value isEqual:[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]]) return NO;
    if ([field isEqual:@"name"]) return value.length > 0;
    if ([field isEqual:@"artist"]) return YES;
    if ([field isEqual:@"source"]) return [value isEqual:@"likes"] || [value isEqual:@"history"];
    if ([field isEqual:@"id"]) return [[NSUUID alloc] initWithUUIDString:value] != nil;
    if ([field isEqual:@"liked"]) {
        SGSmartDate date;
        return likedDate(value, &date);
    }
    if ([field isEqual:@"days"] || [field isEqual:@"minimum"])
        return SGSmartNumber(value.UTF8String, [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) >= 0;
    return NO;
}

BOOL SGSmartUsesHistory(SGSmartRule *rule) {
    return [rule[@"source"] isEqual:@"history"] || rule[@"days"].length || rule[@"minimum"].length;
}

static BOOL validRule(SGSmartRule *rule) {
    if (![rule isKindOfClass:NSDictionary.class] || rule.count != 7) return NO;
    for (NSString *field in @[@"id", @"name", @"source", @"artist", @"liked", @"days", @"minimum"])
        if (!SGSmartValidField(field, rule[field])) return NO;
    return ![rule[@"source"] isEqual:@"history"] || !rule[@"liked"].length;
}

NSArray<SGSmartRule *> *SGSmartRead(NSURL *file) {
    if (!file) return nil;
    NSError *error = nil;
    NSArray *rules = [NSArray arrayWithContentsOfURL:file error:&error];
    if (!rules) return [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError ? @[] : nil;
    NSMutableSet *ids = [NSMutableSet set];
    for (SGSmartRule *rule in rules) {
        if (!validRule(rule) || [ids containsObject:rule[@"id"]]) return nil;
        [ids addObject:rule[@"id"]];
    }
    return rules;
}

BOOL SGSmartWrite(NSURL *file, SGSmartRule *previous, SGSmartRule *replacement) {
    if ((!replacement && !previous) || (replacement && !validRule(replacement))) return NO;
    NSMutableArray *rules = [SGSmartRead(file) mutableCopy];
    if (!rules) return NO;
    if (previous) {
        if (![rules containsObject:previous] || (replacement && ![replacement[@"id"] isEqual:previous[@"id"]])) return NO;
        [rules removeObject:previous];
    }
    if (replacement) {
        for (SGSmartRule *rule in rules)
            if ([rule[@"id"] isEqual:replacement[@"id"]]) return NO;
        [rules insertObject:replacement atIndex:0];
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:rules
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return [data writeToURL:file options:NSDataWritingAtomic error:nil];
}

static NSString *string(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

NSArray<SGSmartSong *> *SGSmartParseLikes(id json, NSUInteger offset, NSUInteger *next, NSUInteger *total) {
    if (![json isKindOfClass:NSDictionary.class] || ![json[@"items"] isKindOfClass:NSArray.class] ||
        ![json[@"offset"] isEqual:@(offset)] || ![json[@"total"] isKindOfClass:NSNumber.class]) return nil;
    NSArray *items = json[@"items"];
    NSUInteger count = [json[@"total"] unsignedIntegerValue];
    if (count > 1000000 || (offset && count != *total) || items.count > 50 || offset + items.count > count ||
        (offset < count && !items.count)) return nil;

    NSISO8601DateFormatter *normal = [NSISO8601DateFormatter new];
    NSISO8601DateFormatter *fractional = [NSISO8601DateFormatter new];
    fractional.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
    NSMutableArray *songs = [NSMutableArray array];
    for (id entry in items) {
        if (![entry isKindOfClass:NSDictionary.class]) return nil;
        id track = entry[@"track"];
        if (track == NSNull.null) continue;
        if (![track isKindOfClass:NSDictionary.class]) return nil;
        NSString *uri = string(track[@"uri"]), *title = string(track[@"name"]);
        if (!SGSpotifyValidURI(uri, @"track") || !title.length || [track[@"is_playable"] isEqual:@NO]) continue;
        NSMutableArray *artists = [NSMutableArray array];
        if ([track[@"artists"] isKindOfClass:NSArray.class]) {
            for (id artist in track[@"artists"]) {
                NSString *name = [artist isKindOfClass:NSDictionary.class] ? string(artist[@"name"]) : nil;
                if (name.length) [artists addObject:name];
            }
        }
        SGSmartSong *song = [SGSmartSong new];
        song.uri = uri;
        song.title = title;
        song.artist = [artists componentsJoinedByString:@", "];
        song.primary = artists.firstObject;
        NSString *date = string(entry[@"added_at"]);
        if (date.length) song.liked = [normal dateFromString:date] ?: [fractional dateFromString:date];
        [songs addObject:song];
    }
    *total = count;
    *next = offset + items.count;
    return songs;
}

static NSString *trackName(NSString *title, NSString *artist) {
    return [NSString stringWithFormat:@"%@\x1f%@", title.lowercaseString, artist.lowercaseString];
}

// Keep editions separate by URI. Basic Spotify imports have no URI, so their
// plays may augment a known track via title + artist but cannot start playback.
NSArray<SGSmartSong *> *SGSmartMatches(SGSmartRule *rule, NSArray<SGSmartSong *> *likes,
                                       NSArray<SGPlay *> *history, int64_t now, NSCalendar *calendar) {
    BOOL saved = [rule[@"source"] isEqual:@"likes"];
    NSString *artist = rule[@"artist"];
    SGSmartDate date;
    if (!likedDate(rule[@"liked"], &date)) return @[];
    NSMutableDictionary<NSString *, SGSmartSong *> *songs = [NSMutableDictionary dictionary];
    if (saved) for (SGSmartSong *like in likes) @autoreleasepool {
        if (songs[like.uri]) continue;
        if (date.year) {
            if (!like.liked) continue;
            NSDateComponents *parts = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay
                                                  fromDate:like.liked];
            if (!SGSmartDateMatches(date, (int)parts.year, (int)parts.month, (int)parts.day)) continue;
        }
        SGSmartSong *song = [SGSmartSong new];
        song.uri = like.uri;
        song.title = like.title;
        song.artist = like.artist;
        song.primary = like.primary;
        song.liked = like.liked;
        songs[song.uri] = song;
    }
    NSMutableDictionary<NSString *, SGSmartSong *> *unlinked = [NSMutableDictionary dictionary];
    for (SGPlay *play in history) @autoreleasepool {
        if (play.end <= 0 || play.end > now) continue;
        NSString *uri = SGSongMenuCanonicalURI(play.uri);
        SGSmartSong *song;
        if (!uri.length) {
            if (!play.title.length || !play.artist.length) continue;
            NSString *key = trackName(play.title, play.artist);
            song = unlinked[key];
            if (!song) unlinked[key] = song = [SGSmartSong new];
        } else {
            song = songs[uri];
            if (!song) {
                if (saved || !SGSpotifyValidURI(uri, @"track") || !play.title.length) continue;
                songs[uri] = song = [SGSmartSong new];
                song.uri = uri;
            }
            if (!saved && play.end >= song.plays.last && play.title.length) {
                song.title = play.title;
                song.artist = play.artist;
            }
        }
        SGSmartPlays plays = song.plays;
        SGSmartCount(&plays, play.end);
        song.plays = plays;
    }
    NSMutableArray *result = [NSMutableArray array];
    int days = rule[@"days"].intValue, minimum = rule[@"minimum"].intValue;
    for (SGSmartSong *song in songs.objectEnumerator) @autoreleasepool {
        if (artist.length && (!song.artist.length || [song.artist rangeOfString:artist
            options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location == NSNotFound)) continue;
        SGSmartPlays plays = song.plays;
        if (unlinked.count) {
            SGSmartSong *other = unlinked[trackName(song.title, song.artist)];
            if (!other && song.primary.length) other = unlinked[trackName(song.title, song.primary)];
            if (other) {
                plays.count += other.plays.count;
                plays.last = MAX(plays.last, other.plays.last);
                song.plays = plays;
            }
        }
        if (SGSmartHeardMatches(plays, now, days, minimum)) [result addObject:song];
    }
    [result sortUsingComparator:^NSComparisonResult(SGSmartSong *a, SGSmartSong *b) {
        int64_t left = saved ? (int64_t)a.liked.timeIntervalSince1970 : a.plays.last;
        int64_t right = saved ? (int64_t)b.liked.timeIntervalSince1970 : b.plays.last;
        return left == right ? [a.uri compare:b.uri] : left > right ? NSOrderedAscending : NSOrderedDescending;
    }];
    return result.copy;
}
