#import "ListeningTools.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/DJQueue.h"

@protocol SGListeningSnapshot <NSObject, NSCopying>
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@protocol SGListeningPlayer <SPTPlayer>
- (void)fetchQueue:(void (^)(id<SGListeningSnapshot>))callback on:(dispatch_queue_t)queue;
- (id)setQueue:(id)queue options:(id)options;
@end

static NSString *uriOf(id item) {
    return [item respondsToSelector:@selector(URI)] ? SGURIString([item URI]) ?: @"" : @"";
}

static NSString *sourceOf(id item) {
    return [item respondsToSelector:@selector(provider)] ? [(SPTPlayerTrack *)item provider] ?: @"" : @"";
}

static BOOL sameOccurrence(id left, id right) {
    if (left == right) return YES;
    if (![uriOf(left) isEqual:uriOf(right)] || ![sourceOf(left) isEqual:sourceOf(right)]) return NO;
    NSString *a = [left respondsToSelector:@selector(UID)] ? [left UID] : nil;
    NSString *b = [right respondsToSelector:@selector(UID)] ? [right UID] : nil;
    return a == b || [a isEqual:b];
}

static BOOL matches(NSArray *expected, NSArray *current) {
    if (![current isKindOfClass:NSArray.class] || current.count < expected.count) return NO;
    for (NSUInteger i = 0; i < expected.count; i++)
        if (!sameOccurrence(expected[i], current[i])) return NO;
    return YES;
}

static BOOL samePlayback(SPTPlayerState *state, SPTPlayerState *live) {
    if (!state.track || !live.track || !sameOccurrence(state.track, live.track)) return NO;
    return [(SGURIString(state.contextURI) ?: @"") isEqual:(SGURIString(live.contextURI) ?: @"")];
}

BOOL SGListeningQueueStillCurrent(SPTPlayerState *state) {
    SPTPlayerState *live = SGPlayerState();
    NSArray *original = SGPlayerFuture(state), *future = SGPlayerFuture(live);
    return samePlayback(state, live) && original.count == future.count && matches(original, future);
}

// A player report can be a prefix of the editable queue. Keep the rest of the
// snapshot untouched, including Spotify's revision, delimiters and track UIDs.
static NSArray *ordered(NSArray *tracks, NSArray<NSString *> *before, NSArray<NSString *> *after) {
    NSMutableArray *result = [tracks mutableCopy];
    for (NSUInteger start = 0, end; start < before.count; start = end) {
        end = start + 1;
        NSString *uri = before[start], *provider = sourceOf(tracks[start]);
        if (![uri hasPrefix:@"spotify:track:"] && ![uri hasPrefix:@"spotify:local:"]) {
            if (![uri isEqual:after[start]]) return nil;
            continue;
        }
        while (end < before.count && [sourceOf(tracks[end]) isEqual:provider] &&
               ([before[end] hasPrefix:@"spotify:track:"] || [before[end] hasPrefix:@"spotify:local:"])) end++;
        // Fill backwards so repeated URIs keep their original occurrence order.
        NSMutableDictionary<NSString *, NSMutableArray *> *buckets = [NSMutableDictionary dictionary];
        for (NSUInteger i = start; i < end; i++) {
            if ([before[i] isEqual:after[i]]) continue; // pin unselected duplicate occurrences
            if (!buckets[before[i]]) buckets[before[i]] = [NSMutableArray array];
            [buckets[before[i]] addObject:tracks[i]];
        }
        for (NSUInteger i = end; i-- > start;) {
            if ([before[i] isEqual:after[i]]) continue;
            NSMutableArray *bucket = buckets[after[i]];
            if (!bucket.count) return nil;
            result[i] = bucket.lastObject;
            [bucket removeLastObject];
        }
    }
    return result;
}

static BOOL editing;

void SGListeningApplyOrder(NSArray<NSString *> *before, NSArray<NSString *> *after, void (^completion)(BOOL)) {
    id<SGListeningPlayer> player = (id)SGPublishedPlayer();
    SGAccountScope *account = SGAccountScope.current;
    SPTPlayerState *state = SGPlayerState();
    NSArray *future = [SGPlayerFuture(state) copy];
    if (editing || !account || SGPlayerPlaybackIsRemote() || SGIsDJSession(state) ||
        ![player respondsToSelector:@selector(fetchQueue:on:)] || ![player respondsToSelector:@selector(setQueue:options:)] ||
        !before.count || before.count != after.count || future.count != before.count) {
        if (completion) completion(NO);
        return;
    }
    for (NSUInteger i = 0; i < before.count; i++) {
        if (![uriOf(future[i]) isEqual:before[i]]) {
            if (completion) completion(NO);
            return;
        }
    }
    if ([before isEqual:after]) {
        if (completion) completion(YES);
        return;
    }
    editing = YES;
    __block BOOL done = NO;
    void (^finish)(BOOL) = ^(BOOL success) {
        if (done) return;
        done = YES;
        editing = NO;
        if (completion) completion(success);
    };
    BOOL (^current)(void) = ^BOOL {
        return !done && account == SGAccountScope.current && player == SGPublishedPlayer() &&
            !SGPlayerPlaybackIsRemote() && samePlayback(state, SGPlayerState());
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ finish(NO); });
    NSArray *wanted = [after copy], *original = [before copy];
    [player fetchQueue:^(id<SGListeningSnapshot> snapshot) {
        if (!current() || ![snapshot respondsToSelector:@selector(nextTracks)] ||
            ![snapshot respondsToSelector:@selector(track)] || !sameOccurrence(state.track, snapshot.track) ||
            !SGListeningQueueStillCurrent(state) || !matches(future, snapshot.nextTracks) ||
            ![snapshot respondsToSelector:@selector(copyWithZone:)]) { finish(NO); return; }
        NSArray *next = ordered(snapshot.nextTracks, original, wanted);
        id<SGListeningSnapshot> copy = [snapshot copyWithZone:NULL];
        id options = [NSClassFromString(@"SPTCommandOptions") new];
        if (!next || !options || copy == snapshot || ![copy respondsToSelector:@selector(setNextTracks:)]) {
            finish(NO);
            return;
        }
        copy.nextTracks = next;
        [player setQueue:copy options:options];
        NSArray *prefix = [next subarrayWithRange:NSMakeRange(0, original.count)];
        for (NSNumber *delay in @[@150, @550, @1400, @2600]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay.longLongValue * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (!current()) { finish(NO); return; }
                if (matches(prefix, SGPlayerFuture(SGPlayerState()))) finish(YES);
            });
        }
    } on:dispatch_get_main_queue()];
}
