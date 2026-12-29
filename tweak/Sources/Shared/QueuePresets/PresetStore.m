#import "PresetStore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

NSString *SGPresetTrackURI(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(URI)] ? SGSongMenuCanonicalURI(SGURIString(track.URI)) : nil;
}

static BOOL label(id text) {
    return [text isKindOfClass:NSString.class] && [text length] <= 512;
}

static NSDictionary *song(SPTPlayerTrack *track, NSString *uri) {
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if ([metadata isKindOfClass:NSDictionary.class]) {
        id playable = metadata[@"is_playable"];
        if ([playable isEqual:@"false"] || [playable isEqual:@NO]) return nil;
    }
    NSString *title = [track respondsToSelector:@selector(trackTitle)] ? track.trackTitle : nil;
    NSString *artist = [track respondsToSelector:@selector(artistName)] ? track.artistName : nil;
    return @{@"uri":uri, @"title":label(title) && title.length ? title : uri, @"artist":label(artist) ? artist : @""};
}

NSDictionary *SGPresetCapture(SPTPlayerState *state) {
    NSDictionary *now = song(state.track, SGPresetTrackURI(state.track));
    NSArray *future = SGPlayerFuture(state);
    if (!now || !future || ([state respondsToSelector:@selector(isLoading)] && state.isLoading)) return nil;
    double seconds = SGPlayerClockPositionMs(state) / 1000.0;
    if (!SGPresetPositionValid(seconds, state.duration)) return nil;
    NSMutableArray *songs = [NSMutableArray arrayWithObject:now];
    NSUInteger skipped = 0;
    for (SPTPlayerTrack *item in future) {
        NSString *uri = SGPresetTrackURI(item);
        if (!uri.length || [uri isEqual:@"spotify:delimiter"]) continue;
        NSDictionary *entry = songs.count <= SGPresetUpcomingLimit ? song(item, uri) : nil;
        if (entry) [songs addObject:entry];
        else skipped++;
    }
    return @{@"id": NSUUID.UUID.UUIDString, @"name": @"", @"seconds": @(seconds),
             @"songs": songs.copy, @"skipped": @(skipped)};
}

BOOL SGPresetValid(NSDictionary *record) {
    if (![record isKindOfClass:NSDictionary.class] || record.count != 5 ||
        !label(record[@"id"]) || ![[NSUUID alloc] initWithUUIDString:record[@"id"]]) return NO;
    NSString *name = record[@"name"];
    if (!label(name) || !name.length || name.length > SGPresetNameLimit ||
        ![name isEqual:[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]]) return NO;
    NSNumber *time = record[@"seconds"], *skipped = record[@"skipped"];
    if (![time isKindOfClass:NSNumber.class] || !SGPresetPositionValid(time.doubleValue, INT32_MAX) ||
        ![skipped isKindOfClass:NSNumber.class] || skipped.doubleValue < 0 ||
        skipped.doubleValue != skipped.unsignedIntegerValue) return NO;
    NSArray *songs = record[@"songs"];
    if (![songs isKindOfClass:NSArray.class] || !songs.count || songs.count > SGPresetUpcomingLimit + 1) return NO;
    for (NSDictionary *song in songs) {
        if (![song isKindOfClass:NSDictionary.class] || song.count != 3 || !SGSpotifyValidURI(song[@"uri"], @"track") ||
            !label(song[@"title"]) || ![song[@"title"] length] || !label(song[@"artist"])) return NO;
    }
    return YES;
}

NSArray<NSDictionary *> *SGPresetRead(NSURL *file) {
    if (!file) return nil;
    NSError *error = nil;
    NSArray *rows = [NSArray arrayWithContentsOfURL:file error:&error];
    if (!rows) return [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError ? @[] : nil;
    if (rows.count > SGPresetLimit) return nil;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *row in rows) {
        if (!SGPresetValid(row) || [seen containsObject:row[@"id"]]) return nil;
        [seen addObject:row[@"id"]];
    }
    return rows;
}

BOOL SGPresetWrite(NSURL *file, NSDictionary *original, NSDictionary *replacement) {
    if ((!original && !replacement) || (replacement && !SGPresetValid(replacement))) return NO;
    NSMutableArray *rows = [SGPresetRead(file) mutableCopy];
    if (!rows) return NO;
    if (original) {
        NSUInteger index = [rows indexOfObject:original];
        if (index == NSNotFound) return NO;
        if (!replacement) [rows removeObjectAtIndex:index];
        else {
            if (![original[@"id"] isEqual:replacement[@"id"]]) return NO;
            rows[index] = replacement;
        }
    } else {
        if (rows.count >= SGPresetLimit) return NO;
        for (NSDictionary *row in rows) if ([row[@"id"] isEqual:replacement[@"id"]]) return NO;
        [rows insertObject:replacement atIndex:0];
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:rows format:NSPropertyListBinaryFormat_v1_0
        options:0 error:nil];
    return [data writeToURL:file options:NSDataWritingAtomic error:nil];
}
