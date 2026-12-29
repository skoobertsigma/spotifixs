#import "PlaylistSnapshot.h"
#import "Shared/PlaylistHistory/SGPlaylistCoverage.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

@implementation SGRPlaylistSnapshot {
    SGRBulkTracks *_list;
    SGPlaylistCoverage _coverage;
    NSString *_revision;
}

- (instancetype)initWithURI:(NSString *)uri {
    if (!(self = [super init]) || !SGSpotifyValidURI(uri, @"playlist")) return nil;
    _list = [[SGRBulkTracks alloc] initWithURI:uri];
    return self;
}

- (NSURL *)nextURL { return _coverage.failed ? nil : _list.nextURL; }

// Bulk translation can skip an unrecognised row. Doing so in history could
// report a removed song. Only skip known non-songs and explicit local files.
static BOOL flagged(id value) {
    return value && ![value isEqual:@NO] && ![value isEqual:@"false"] && ![value isEqual:@"0"];
}

static BOOL knownEntry(id entry) {
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    id metadata = entry[@"metadata"];
    if (metadata && ![metadata isKindOfClass:NSDictionary.class]) return NO;
    if (flagged(metadata[@"is_recommendation"]) || flagged(entry[@"is_recommendation"])) return NO;
    if ([entry[@"is_local"] isEqual:@YES] || [metadata[@"is_local"] isEqual:@"true"] ||
        [metadata[@"is_local"] isEqual:@YES]) return YES;
    NSString *uri = entry[@"uri"] ?: SGSpotifyTrackURIFromGID(entry[@"gid"]);
    return [uri isKindOfClass:NSString.class] && ([uri hasPrefix:@"spotify:local:"] ||
        SGSpotifyValidURI(uri, @"track") || SGSpotifyValidURI(uri, @"episode"));
}

- (BOOL)checkFields:(NSDictionary *)source {
    if (!source) return YES;
    if (![source isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *field in @[@"truncated", @"is_partial", @"partial", @"loading", @"is_loading"])
        if (flagged(source[field])) return NO;
    id revision = source[@"revision"] ?: source[@"snapshot_id"];
    if (revision) {
        if ([revision isKindOfClass:NSNumber.class]) revision = [revision stringValue];
        if (![revision isKindOfClass:NSString.class] || (_revision && ![_revision isEqual:revision])) return NO;
        _revision = revision;
    }
    for (NSString *field in @[@"total", @"total_tracks", @"track_count", @"total_count", @"playlist_length"]) {
        id raw = source[field];
        if (!raw) continue;
        NSString *text = [raw isKindOfClass:NSNumber.class] ? [raw stringValue] : raw;
        if (![text isKindOfClass:NSString.class] || !text.length || text.length > 6 ||
            [text rangeOfString:@"[^0-9]" options:NSRegularExpressionSearch].location != NSNotFound ||
            !SGPlaylistExpect(&_coverage, text.integerValue)) return NO;
    }
    return YES;
}

- (BOOL)checkResponse:(id)response count:(NSUInteger *)count {
    if (!response || ![self checkFields:response] || ![self checkFields:response[@"metadata"]]) return NO;
    NSArray *pages = response[@"pages"] ?: @[response];
    BOOL empty = _coverage.hasTotal && !_coverage.total;
    if (![pages isKindOfClass:NSArray.class] || (!pages.count && !empty)) return NO;
    BOOL hasMore = flagged(response[@"has_more"]) || flagged(response[@"metadata"][@"has_more"]);
    for (id page in pages) {
        if (page != response && (![self checkFields:page] || ![self checkFields:page[@"metadata"]])) return NO;
        if (page == pages.lastObject && flagged(page[@"has_more"])) hasMore = YES;
        NSArray *rows = page[@"tracks"];
        if (rows && ![rows isKindOfClass:NSArray.class]) return NO;
        if (!rows.count && !empty) {
            NSURL *url = SGRBulkSpotifyURL(page[@"page_url"]);
            if (!url || [url isEqual:_list.nextURL]) return NO;
        }
        if (rows.count > SGHistoryMaxEntries - *count) return NO;
        *count += rows.count;
        for (id row in rows) if (!knownEntry(row)) return NO;
    }
    return [_list consume:response] && (!hasMore || _list.nextURL);
}

- (BOOL)consume:(id)response {
    NSUInteger count = 0;
    BOOL valid = [self checkResponse:response count:&count];
    if (!SGPlaylistConsume(&_coverage, count, valid, _list.nextURL != nil)) {
        _songs = nil;
        _labels = nil;
        return NO;
    }
    if (!SGPlaylistComplete(_coverage)) return YES;
    NSMutableArray *songs = [NSMutableArray array];
    NSMutableDictionary *labels = [NSMutableDictionary dictionary];
    for (SGRBulkTrack *track in _list.tracks) {
        NSString *uri = [@"spotify:track:" stringByAppendingString:track.trackID];
        [songs addObject:uri];
        if (track.title.length) labels[uri] = @[track.title, track.artist ?: @""];
    }
    _songs = songs.copy;
    _labels = labels.copy;
    return YES;
}
@end
