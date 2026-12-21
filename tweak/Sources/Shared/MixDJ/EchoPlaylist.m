#import "EchoPlaylist.h"
#include <float.h>
#include <math.h>

static NSString *stringValue(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

BOOL SGEchoSpotifyID(id value) {
    if (stringValue(value).length != 22) return NO;
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"].invertedSet;
    return [value rangeOfCharacterFromSet:invalid].location == NSNotFound;
}

static NSString *trimmedString(id value) {
    return [stringValue(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// A draft is text only. A model never supplies playable URIs or authorizes a save.
NSDictionary *SGEchoDraft(NSDictionary *answer) {
    if (![answer isKindOfClass:NSDictionary.class]) return nil;
    NSString *name = trimmedString(answer[@"name"]);
    NSArray *raw = answer[@"songs"];
    if (!name.length || name.length > 80 || ![raw isKindOfClass:NSArray.class] || raw.count > 40) return nil;
    NSMutableArray *songs = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id item in raw) {
        NSString *text = trimmedString(item);
        if (!text.length || text.length > 180 || [text containsString:@"://"] ||
            [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) continue;
        NSArray *parts = [text componentsSeparatedByString:@"|"];
        if (parts.count != 2) continue;
        NSString *artist = trimmedString(parts.firstObject), *title = trimmedString(parts.lastObject);
        if (!artist.length || !title.length) continue;
        NSString *key = [NSString stringWithFormat:@"%@|%@", artist.lowercaseString, title.lowercaseString];
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        [songs addObject:@[artist, title]];
        if (songs.count == 20) break;
    }
    if (songs.count < 3) return nil;
    NSString *reply = trimmedString(answer[@"reply"]);
    return @{@"name": name, @"songs": songs, @"reply": reply.length && reply.length <= 240 ? reply : @""};
}

@implementation SGEchoRevision {
    NSSet<NSString *> *_omitted;
}

- (instancetype)initWithDraft:(NSDictionary *)draft requests:(NSArray<NSString *> *)messages previous:(SGEchoRevision *)previous {
    if (!(self = [super init])) return nil;
    _draft = [draft copy];
    _messages = [messages copy];
    NSArray *replies = [(previous.replies ?: @[]) arrayByAddingObject:draft[@"reply"] ?: @""];
    // Echo sends the most recent four requests. Trim the answers in step with them.
    NSUInteger first = replies.count > messages.count ? replies.count - messages.count : 0;
    _replies = [replies subarrayWithRange:NSMakeRange(first, replies.count - first)];
    _customName = [previous.customName copy];
    // A song may move to a different row. Carry manual exclusions by confirmed
    // Spotify URI, including songs absent from an intermediate match. Keep
    // the preceding version immutable so Undo restores its own checklist.
    if (previous.uris) {
        NSMutableSet *omitted = [previous->_omitted mutableCopy] ?: [NSMutableSet set];
        for (NSUInteger i = 0; i < previous.uris.count; i++) {
            NSString *uri = previous.uris[i];
            if (!uri.length) continue;
            if ([previous.selected containsIndex:i]) [omitted removeObject:uri];
            else [omitted addObject:uri];
        }
        _omitted = [omitted copy];
    } else if (previous) _omitted = previous->_omitted;
    return self;
}

- (NSString *)name {
    return _customName ?: _draft[@"name"];
}

- (NSString *)shareText {
    NSArray *songs = _draft[@"songs"];
    if (_uris) songs = [songs objectsAtIndexes:_selected];
    if (!songs.count) return nil;
    NSMutableArray *lines = [NSMutableArray arrayWithObject:self.name];
    for (NSArray *song in songs) [lines addObject:[song componentsJoinedByString:@" — "]];
    return [lines componentsJoinedByString:@"\n"];
}

- (void)reviewMatches:(NSArray<NSString *> *)uris {
    _uris = uris.count == [_draft[@"songs"] count] ? [uris copy] : nil;
    _selected = [NSMutableIndexSet indexSet];
    BOOL found = NO;
    for (NSUInteger i = 0; i < _uris.count; i++) {
        if (!_uris[i].length) continue;
        found = YES;
        if (![_omitted containsObject:_uris[i]]) [_selected addIndex:i];
    }
    // Keep the checklist if the listener deliberately unchecked every match.
    // Only a lookup with no matches should offer another search.
    if (!found) _uris = nil;
}

@end

static NSString *canonical(NSString *text) {
    NSString *folded = [text.lowercaseString stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                               locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    NSString *key = [[folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]
                     componentsJoinedByString:@""];
    return key.length ? key : text.lowercaseString;
}

NSString *SGEchoMatchedURI(NSDictionary *response, NSArray<NSString *> *song) {
    if (![response isKindOfClass:NSDictionary.class] || song.count != 2 || !stringValue(song.firstObject).length || !stringValue(song.lastObject).length) return nil;
    NSDictionary *tracks = response[@"tracks"];
    NSArray *items = [tracks isKindOfClass:NSDictionary.class] ? tracks[@"items"] : nil;
    if (![items isKindOfClass:NSArray.class]) return nil;
    NSString *artist = canonical(song.firstObject), *title = canonical(song.lastObject);
    for (NSDictionary *item in items) {
        if (![item isKindOfClass:NSDictionary.class] || !SGEchoSpotifyID(item[@"id"]) || [item[@"is_playable"] isEqual:@NO] ||
            ![item[@"artists"] isKindOfClass:NSArray.class] || ![title isEqual:canonical(stringValue(item[@"name"]))]) continue;
        for (NSDictionary *credit in item[@"artists"]) {
            if ([credit isKindOfClass:NSDictionary.class] && [artist isEqual:canonical(stringValue(credit[@"name"]))])
                return [@"spotify:track:" stringByAppendingString:item[@"id"]];
        }
    }
    return nil;
}

static BOOL trackURI(NSString *uri) {
    return [stringValue(uri) hasPrefix:@"spotify:track:"] && SGEchoSpotifyID([uri substringFromIndex:14]);
}

NSURL *SGEchoPlaylistPicker(SGEchoRevision *revision) {
    if (!revision.selected.count || revision.selected.lastIndex >= revision.uris.count) return nil;
    NSArray *uris = [revision.uris objectsAtIndexes:revision.selected];
    for (NSString *uri in uris) if (!trackURI(uri)) return nil;
    NSURLComponents *link = [NSURLComponents componentsWithString:@"spotify:add-to-playlist"];
    link.queryItems = @[[NSURLQueryItem queryItemWithName:@"entities" value:[uris componentsJoinedByString:@","]]];
    return link.URL;
}

// Whole words avoid matching "Air" in "stairway". Names are folded the
// same way in the request and in the catalog, including accented letters.
static NSArray<NSString *> *tokens(NSString *text) {
    NSString *folded = [stringValue(text).lowercaseString stringByFoldingWithOptions:
                        NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch locale:NSLocale.currentLocale];
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [folded componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet])
        if (word.length) [words addObject:word];
    return words;
}

static NSString *phrase(NSString *text) {
    NSArray *words = tokens(text);
    return words.count ? [NSString stringWithFormat:@" %@ ", [words componentsJoinedByString:@" "]] : nil;
}

SGEchoRevision *SGEchoHistoryRevision(NSArray<NSDictionary *> *tracks, NSArray<NSString *> *requests,
                                      SGEchoRevision *previous, NSString *name, NSString *fallback) {
    if (!requests.count) return nil;
    NSUInteger limit = 15;
    NSInteger pace = 0;
    NSMutableArray *queries = [NSMutableArray array];
    for (NSString *request in requests) {
        NSArray<NSString *> *words = tokens(request);
        for (NSUInteger i = 0; i < words.count; ++i) {
            NSString *word = words[i];
            NSInteger count = word.integerValue;
            if (count >= 3 && count <= 20 && [word isEqual:@(count).stringValue] &&
                (!i || (i+1 < words.count && [@[@"songs", @"tracks"] containsObject:words[i+1]]))) limit = count;
            if ([@[@"slow", @"slower", @"calm", @"chill", @"focus", @"quiet", @"sleep", @"relax"] containsObject:word]) pace = -1;
            if ([@[@"fast", @"faster", @"dance", @"upbeat", @"gym", @"running", @"workout", @"energy"] containsObject:word]) pace = 1;
        }
        [queries addObject:phrase(request) ?: @""];
    }
    NSMutableSet *seen = [NSMutableSet set], *recordings = [NSMutableSet set];
    NSMutableArray<NSDictionary *> *pool = [NSMutableArray array];
    BOOL relevant = NO;
    for (NSDictionary *row in tracks) {
        NSString *uri = row[@"uri"], *artist = trimmedString(row[@"artist"]), *title = trimmedString(row[@"title"]);
        if (!trackURI(uri) || !artist.length || !title.length || [seen containsObject:uri]) continue;
        [seen addObject:uri];
        NSString *who = phrase(artist), *what = phrase(title), *album = phrase(row[@"album"]);
        NSArray *key = @[who ?: artist, what ?: title];
        if ([recordings containsObject:key]) continue;
        [recordings addObject:key];
        double affinity = 0;
        BOOL excluded = NO;
        for (NSString *query in queries) {
            affinity *= .55;
            for (NSString *term in @[who ?: @"", what ?: @"", album ?: @""]) {
                if (!term.length || ![query containsString:term]) continue;
                if ([query containsString:[@" without" stringByAppendingString:term]] ||
                    [query containsString:[@" no" stringByAppendingString:term]] ||
                    [query containsString:[@" remove" stringByAppendingString:term]]) excluded = YES;
                else affinity += [term isEqual:who] ? 65 : 42;
            }
        }
        if (excluded) continue;
        double bpm = [row[@"tempo"] doubleValue];
        if (pace && bpm > 30 && bpm < 250) affinity += MAX(0., 20. - fabs(bpm - (pace > 0 ? 135 : 78))*.4);
        relevant |= affinity > 0;
        double score = affinity + MIN(6., [row[@"plays"] doubleValue]);
        [pool addObject:@{@"uri":uri, @"song":@[artist,title], @"artist":key[0], @"score":@(score)}];
    }
    // Choose in order, spreading repeat artists out unless requested by name.
    NSMutableArray *songs = [NSMutableArray array], *uris = [NSMutableArray array];
    NSCountedSet *used = [NSCountedSet set];
    while (pool.count && songs.count < limit) {
        NSUInteger best = 0;
        double high = -DBL_MAX;
        for (NSUInteger i = 0; i < pool.count; ++i) {
            NSDictionary *row = pool[i];
            double score = [row[@"score"] doubleValue] - 7.*[used countForObject:row[@"artist"]];
            if (score > high) { best = i; high = score; }
        }
        NSDictionary *pick = pool[best];
        [used addObject:pick[@"artist"]];
        [uris addObject:pick[@"uri"]];
        [songs addObject:pick[@"song"]];
        [pool removeObjectAtIndex:best];
    }
    if (!songs.count) return nil;
    NSDictionary *draft = @{@"name":name, @"songs":songs, @"reply":relevant ? @"" : fallback};
    SGEchoRevision *result = [[SGEchoRevision alloc] initWithDraft:draft requests:requests previous:previous];
    [result reviewMatches:uris];
    return result;
}
