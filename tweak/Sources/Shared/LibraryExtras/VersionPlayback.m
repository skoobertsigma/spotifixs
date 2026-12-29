#import "PreferredVersions.h"
#import "VersionRules.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import <objc/message.h>
#import <objc/runtime.h>

@interface SPTPlayerQueueWrapperImpl : NSObject
- (instancetype)initWithPlayer:(id<SPTPlayer>)player;
@end

static NSString *trackURI(SPTPlayerTrack *track) {
    return SGSongMenuCanonicalURI(SGURIString(track.URI));
}

static NSString *uid(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(UID)] && [track.UID isKindOfClass:NSString.class] ? track.UID : @"";
}

static BOOL playing(SPTPlayerState *state) {
    return state.isPlaying && !state.isPaused && !state.isLoading && !state.options.repeatingTrack &&
        !([state respondsToSelector:@selector(isBuffering)] && state.isBuffering) && !SGIsDJSession(state);
}

static BOOL available(NSString *uri) { return !SGSongBlocked(uri) && !SGSongSnoozed(uri); }

// Queue the preferred song ahead of the untouched context. Never issue a
// generic Next command, including when the queue request fails or times out.
@interface SGVersionPlayback : NSObject <SGPlayerStateObserver>
@end

@implementation SGVersionPlayback {
    SGAccountScope *_account;
    __weak id<SPTPlayer> _player;
    NSString *_source, *_uid, *_context, *_target;
    uint64_t _epoch;
    BOOL _attempted, _waitingForBuffer;
    SGVersionBudget _budget;
    SPTPlayerQueueWrapperImpl *_wrapper;
    NSUInteger _generation;
    double _sent;
}

- (void)cancel {
    ++_generation;
    _waitingForBuffer = NO;
    _target = nil;
    _wrapper = nil;
}

- (void)reset:(NSNotification *)note {
    [self cancel];
    _account = nil;
    _source = nil;
    _budget = (SGVersionBudget){0};
}

- (BOOL)matches:(SPTPlayerState *)state {
    return state && [_source isEqual:trackURI(state.track)] && [_uid isEqual:uid(state.track)] &&
        [_context isEqual:(SGURIString(state.contextURI) ?: @"")];
}

- (void)confirm {
    if (!_target) return;
    id<SPTPlayer> player = _player;
    SPTPlayerState *live = [player respondsToSelector:@selector(state)] ? player.state : SGPlayerState();
    BOOL same = player && _account == SGAccountScope.current && player == SGPublishedPlayer() &&
        _epoch == SGPlayerPublishedSourceEpoch() && [self matches:SGPlayerState()] && [self matches:live];
    if (!same || !SGPlayerPlaybackIsLocal() || !playing(live) || !isfinite(live.position) ||
        live.position < 0 || live.position > 7.0) { [self cancel]; return; }
    SPTPlayerTrack *next = SGPlayerUpNextIn(live);
    if (![_target isEqual:trackURI(next)]) return;
    BOOL allowed = [_target isEqual:SGVersionTarget(_account, _source)] && available(_source) && available(_target);
    BOOL skip = SGVersionCanSkip(same, [_target isEqual:trackURI(next)], playing(live), allowed,
                                 NSProcessInfo.processInfo.systemUptime - _sent);
    [self cancel]; // the command may publish synchronously
    if (skip) [player skipToNextTrackWithOptions:nil track:next];
}

- (void)playerUpNextDidChange:(SPTPlayerState *)state { if (_target) [self confirm]; }

- (void)locationChanged:(NSNotification *)note {
    if (!SGPlayerPlaybackIsLocal()) [self cancel];
    else [self playerStateDidChange:SGPlayerState()];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    // Buffering can end on a position-only report.
    if (_waitingForBuffer && !([state respondsToSelector:@selector(isBuffering)] && state.isBuffering))
        [self playerStateDidChange:state];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    id<SPTPlayer> player = nil;
    if (!SGCurrentPlayerPublication(state, &player)) return;
    SGAccountScope *account = SGAccountScope.current;
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    if (!account || !player || !epoch || !SGPlayerPlaybackIsLocal()) { [self cancel]; return; }
    if (_account != account || _player != player || epoch != _epoch || ![self matches:state]) {
        [self cancel];
        _source = [trackURI(state.track) copy];
        _uid = [uid(state.track) copy];
        _context = [SGURIString(state.contextURI) copy] ?: @"";
        _epoch = epoch;
        _account = account;
        _player = player;
        _attempted = NO;
    }
    if (_target) { [self confirm]; return; }
    _waitingForBuffer = !_attempted && state.isPlaying && !state.isPaused &&
        [state respondsToSelector:@selector(isBuffering)] && state.isBuffering;
    if (_attempted || !playing(state) || ![player respondsToSelector:@selector(skipToNextTrackWithOptions:track:)]) return;
    NSString *target = SGVersionTarget(account, _source);
    if (!target || !available(_source) || !available(target)) return;
    SPTPlayerState *live = [player respondsToSelector:@selector(state)] ? player.state : state;
    if (![self matches:live] || !playing(live)) return;
    double now = NSProcessInfo.processInfo.systemUptime;
    if (!SGVersionAllow(&_budget, now, live.position, playing(live), SGPlayerPlaybackIsLocal(), _attempted)) return;
    _attempted = YES;
    _target = target;
    _sent = now;
    if ([target isEqual:trackURI(SGPlayerUpNextIn(live))]) { [self confirm]; return; }
    Class wrapper = NSClassFromString(@"SPTPlayerQueueWrapperImpl"), track = NSClassFromString(@"SPTPlayerTrack");
    SEL playNext = NSSelectorFromString(@"queueTrackPlayNext:");
    Method method = class_getInstanceMethod(wrapper, playNext);
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    if (![wrapper instancesRespondToSelector:@selector(initWithPlayer:)] || !types || (*types != '@' && *types != 'v') ||
        ![track instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) { [self cancel]; return; }
    SPTPlayerTrack *item = [[track alloc] initWithURI:[NSURL URLWithString:target] albumURI:nil artistURI:nil andUID:nil];
    _wrapper = [[wrapper alloc] initWithPlayer:player];
    if (!_wrapper || !item || account != SGAccountScope.current) { [self cancel]; return; }
    NSUInteger generation = _generation;
    if (*types == '@') ((id (*)(id, SEL, id))objc_msgSend)(_wrapper, playNext, item);
    else ((void (*)(id, SEL, id))objc_msgSend)(_wrapper, playNext, item);
    // Some player versions update the queue before publishing a new state.
    for (NSNumber *delay in @[@100, @400, @1100, @2800, @4000]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay.longLongValue * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (generation != self->_generation) return;
            if (delay.intValue == 4000) [self cancel];
            else [self confirm];
        });
    }
}
@end

__attribute__((constructor)) static void installPreferredVersions(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGVersionPlayback *observer;
        observer = [SGVersionPlayback new];
        SGAddPlayerStateObserver(observer);
        [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(reset:) name:SGAccountDidChange object:nil];
        [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(locationChanged:)
            name:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    });
}
