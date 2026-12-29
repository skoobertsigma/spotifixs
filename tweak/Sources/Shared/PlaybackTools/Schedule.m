#import "Schedule.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

// Use the reported length first. Resolve missing catalog durations in a
// single batch per 100 songs, only while the page is open.
@implementation SGQueueSchedule {
    NSMutableDictionary<NSString *, NSNumber *> *_duration;
    dispatch_block_t _cancel;
    NSUInteger _generation;
}

- (void)dealloc { if (_cancel) _cancel(); }

- (void)render:(SPTPlayerState *)state {
    ++_generation;
    if (_cancel) _cancel();
    _cancel = nil;
    _duration = [NSMutableDictionary dictionary];
    NSMutableOrderedSet *missing = [NSMutableOrderedSet orderedSet];
    for (SPTPlayerTrack *track in SGPlayerFuture(state)) {
        NSString *uri = SGPresetTrackURI(track);
        if (!uri.length || _duration[uri]) continue;
        NSDictionary *meta = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
        id ms = [meta isKindOfClass:NSDictionary.class] ? meta[@"duration_ms"] ?: meta[@"duration"] : nil;
        double seconds = [ms respondsToSelector:@selector(doubleValue)] ? [ms doubleValue] / 1000 : 0;
        if ([uri hasPrefix:@"spotify:local:"] && !seconds) seconds = [uri componentsSeparatedByString:@":"].lastObject.doubleValue;
        if (seconds > 0 && isfinite(seconds) && seconds <= 86400) _duration[uri] = @(seconds);
        else if (SGSpotifyValidURI(uri, @"track")) [missing addObject:uri];
    }
    if (missing.count && [self valid]) {
        [self updateIntro:SGL(@"settings.stats.status.loading", @"Loading…") sections:@[]];
        [self load:missing.array offset:0];
    } else [self showSchedule];
}

- (void)load:(NSArray *)uris offset:(NSUInteger)offset {
    if (offset == uris.count) { [self showSchedule]; return; }
    NSArray *batch = [uris subarrayWithRange:NSMakeRange(offset, MIN(uris.count - offset, 100))];
    NSData *body = SGSpotifyExtensionRequest(batch, @[@(SGSpotifyTrackV4)]);
    __weak typeof(self) weak = self;
    NSUInteger generation = _generation;
    _cancel = SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, body, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        if (!error && status == 200) SGSpotifyVisitTracks(data, [NSSet setWithArray:batch], ^BOOL(NSString *uri, NSArray *track) {
            uint64_t ms = SGTrackFields(track, 7, 0).firstObject.varint;
            if (ms && ms <= 86400000) found[uri] = @(ms / 1000.0);
            return NO;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            SGQueueSchedule *page = weak;
            if (!page || page->_generation != generation) return;
            page->_cancel = nil;
            if (![page valid]) { [page showSchedule]; return; }
            [page->_duration addEntriesFromDictionary:found];
            [page load:uris offset:offset + batch.count];
        });
    });
}

- (double)remaining:(SPTPlayerTrack *)track current:(BOOL)current {
    NSString *uri = SGPresetTrackURI(track);
    if (!uri.length) return NAN;
    SPTPlayerState *state = SGPlayerState();
    double rate = state.playbackSpeed;
    if (!isfinite(rate) || rate <= 0) rate = 1;
    double duration = current ? state.duration : _duration[uri].doubleValue;
    double seconds = current ? SGPlayerClockPositionMs(state) / 1000.0 : 0;
    NSArray *cut = SGTrimForURI(uri);
    return SGRemaining(duration, seconds, [cut.firstObject doubleValue], [cut.lastObject doubleValue], rate);
}

- (void)showSchedule {}
@end
