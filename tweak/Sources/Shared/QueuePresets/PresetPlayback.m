#import "PresetPlayback.h"
#import "PresetStore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/Player/SGPlayerClock.h"

@protocol SGPresetSnapshot <NSObject, NSCopying>
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@protocol SGPresetPlayer <SGContextPlayer>
- (void)fetchQueue:(void (^)(id<SGPresetSnapshot>))callback on:(dispatch_queue_t)queue;
- (id<SGPlaybackCommand>)setQueue:(id)queue options:(id)options;
@end

static NSString *uid(SPTPlayerTrack *track) {
    id value = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSString *playbackID(SPTPlayerState *state) {
    id value = [state respondsToSelector:@selector(playbackId)] ? [state valueForKey:@"playbackId"] : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static BOOL manual(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(provider)] && [track.provider isEqual:@"queue"];
}

static NSArray *manualEntries(NSArray *tracks) {
    NSMutableArray *entries = [NSMutableArray array];
    for (SPTPlayerTrack *track in tracks) {
        if (!manual(track)) continue;
        NSString *uri = SGPresetTrackURI(track), *identifier = uid(track);
        if (!uri.length || !identifier) return nil;
        [entries addObject:@[uri, identifier]];
    }
    return entries;
}

// Require the complete saved sequence, including duplicates. A partial player
// report can still be followed by the rest of the window.
static BOOL ordered(NSArray *songs, NSArray *future) {
    if (!future) return NO;
    NSUInteger index = 1;
    for (SPTPlayerTrack *track in future) {
        if (manual(track)) return NO;
        NSString *uri = SGPresetTrackURI(track);
        if (!uri.length || [uri isEqual:@"spotify:delimiter"]) continue;
        if (index >= songs.count) {
            if ([track respondsToSelector:@selector(provider)] && [track.provider isEqual:@"autoplay"]) continue;
            return NO;
        }
        if (![uri isEqual:songs[index][@"uri"]]) return NO;
        index++;
    }
    return index == songs.count;
}

@interface SGQueueRestore : NSObject <SGPlayerStateObserver>
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, weak) id<SGPresetPlayer> player;
@property (nonatomic, copy) void (^done)(SGPresetOutcome);
@property (nonatomic, copy) NSArray *songs;
@property (nonatomic) double seconds;
@end

static SGQueueRestore *activeRestore;
static NSString *const presetContext = @"spotify:internal:spotifyglass";

@implementation SGQueueRestore {
    NSString *_firstUID, *_previousURI, *_previousPlayback, *_arrivedPlayback, *_arrivedUID;
    NSArray *_manual;
    BOOL _submitted, _arrived, _sought, _repairing;
    bool _atPosition;
}

- (void)finish:(SGPresetOutcome)outcome {
    if (self != activeRestore) return;
    void (^done)(SGPresetOutcome) = self.done;
    BOOL sameAccount = self.account == SGAccountScope.current;
    activeRestore = nil;
    if (sameAccount && done) done(outcome);
}

- (BOOL)current {
    return self == activeRestore && self.account == SGAccountScope.current && !SGPlayerPlaybackIsRemote() &&
           self.player && self.player == (SGPublishedPlayer() ?: SGPlayer());
}

- (void)sessionChanged {
    if (![self current]) [self finish:SGPresetUnconfirmed];
}

- (void)observe:(id<SGPlaybackCommand>)command {
    __weak typeof(self) weakSelf = self;
    if ([command respondsToSelector:@selector(addErrorCallback:on:)])
        [command addErrorCallback:^(NSError *error) { [weakSelf finish:SGPresetUnconfirmed]; }
                               on:dispatch_get_main_queue()];
}

- (BOOL)target:(SPTPlayerState *)state {
    if (![SGPresetTrackURI(state.track) isEqual:_songs.firstObject[@"uri"]]) return NO;
    NSString *playback = playbackID(state), *identifier = uid(state.track);
    if (_arrivedPlayback && ![_arrivedPlayback isEqual:playback]) return NO;
    if (_arrivedUID && ![_arrivedUID isEqual:identifier]) return NO;
    if ([_firstUID isEqual:identifier]) return YES;
    // Some versions regenerate UIDs. A repeated current song needs independent
    // proof of a new play, even when its URI and the page URI are unchanged.
    if (![SGURIString(state.contextURI) isEqual:presetContext]) return NO;
    return ![_previousURI isEqual:_songs.firstObject[@"uri"]] ||
           (playback && _previousPlayback && ![_previousPlayback isEqual:playback]);
}

// Spotify sometimes carries a hand queue across a context change. Only remove
// the exact, UID-identified entries present at confirmation, on a fresh copy of
// Spotify's revision. Leave later additions and the entire context untouched.
- (void)removeCarriedQueue:(NSArray *)future {
    id<SGPresetPlayer> player = self.player;
    if (_repairing || !_manual.count || ![_manual isEqual:manualEntries(future)] ||
        ![player respondsToSelector:@selector(fetchQueue:on:)] || ![player respondsToSelector:@selector(setQueue:options:)]) return;
    _repairing = YES;
    __weak typeof(self) weakSelf = self;
    [player fetchQueue:^(id<SGPresetSnapshot> snapshot) {
        SGQueueRestore *owner = weakSelf;
        SPTPlayerState *live = SGPlayerState();
        if (![owner current] || ![owner target:live] || ![owner target:owner.player.state] ||
            ![snapshot respondsToSelector:@selector(track)] || ![snapshot respondsToSelector:@selector(nextTracks)] ||
            ![snapshot respondsToSelector:@selector(copyWithZone:)] || ![uid(live.track) isEqual:uid(snapshot.track)] ||
            ![SGPresetTrackURI(live.track) isEqual:SGPresetTrackURI(snapshot.track)] ||
            ![owner->_manual isEqual:manualEntries(SGPlayerFuture(live))] ||
            ![owner->_manual isEqual:manualEntries(snapshot.nextTracks)]) return;
        NSMutableArray *kept = [NSMutableArray array];
        for (SPTPlayerTrack *track in snapshot.nextTracks) if (!manual(track)) [kept addObject:track];
        if (!ordered(owner.songs, kept)) return;
        id<SGPresetSnapshot> copy = [snapshot copyWithZone:NULL];
        id options = [NSClassFromString(@"SPTCommandOptions") new];
        if (copy == snapshot || ![copy respondsToSelector:@selector(setNextTracks:)] || !options) return;
        copy.nextTracks = kept;
        [owner observe:[owner.player setQueue:copy options:options]];
    } on:dispatch_get_main_queue()];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    id<SPTPlayer> source = nil;
    if (self != activeRestore || !_submitted || !SGCurrentPlayerPublication(state, &source)) return;
    if (![self current] || (source && source != self.player)) { [self finish:SGPresetUnconfirmed]; return; }
    BOOL target = [self target:state];
    NSString *uri = SGPresetTrackURI(state.track);
    BOOL previous = !_arrived && (!uri.length || [uri isEqual:_previousURI]);
    if (target) {
        _arrived = YES;
        if (!_arrivedPlayback) _arrivedPlayback = [playbackID(state) copy];
        if (!_arrivedUID) _arrivedUID = [uid(state.track) copy];
    }
    BOOL busy = !state.isPlaying || state.isPaused ||
        ([state respondsToSelector:@selector(isLoading)] && state.isLoading) ||
        ([state respondsToSelector:@selector(isBuffering)] && state.isBuffering);
    NSArray *future = SGPlayerFuture(state);
    BOOL inOrder = target && !busy && !state.options.shufflingContext && !state.options.repeatingTrack && !state.options.repeatingContext &&
                   ordered(_songs, future);
    SGPresetStep step = SGPresetDecide(target, previous, busy, _sought, inOrder,
                                      _seconds, state.duration, SGPlayerClockPositionMs(state) / 1000.0, &_atPosition);
    if (step == SGPresetStop) { [self finish:SGPresetUnconfirmed]; return; }
    if (!target || busy || ![self target:self.player.state]) return;
    if (step == SGPresetSeek) {
        _sought = YES; // a seek may publish synchronously
        [self.player seekTo:_seconds];
    } else if (step == SGPresetConfirmed) {
        [self finish:SGPresetRestored];
    }
    if ([self current] && !inOrder) [self removeCarriedQueue:future];
}

- (void)start {
    id<SGPresetPlayer> player = self.player;
    Class cls = NSClassFromString(@"SPTPlayerTrack");
    if (![self current] || ![player respondsToSelector:@selector(playContext:options:)] ||
        ![player respondsToSelector:@selector(state)] || ![player respondsToSelector:@selector(seekTo:)] ||
        ![cls instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) {
        [self finish:SGPresetUnavailable];
        return;
    }
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:_songs.count];
    for (NSDictionary *song in _songs) {
        NSString *identifier = NSUUID.UUID.UUIDString;
        if (!tracks.count) _firstUID = identifier;
        SPTPlayerTrack *track = [[cls alloc] initWithURI:[NSURL URLWithString:song[@"uri"]]
            albumURI:nil artistURI:nil andUID:identifier];
        if (!track) { [self finish:SGPresetUnavailable]; return; }
        [tracks addObject:track];
    }
    SPTPlayerContext *context = SGTrackContext(tracks, [NSURL URLWithString:presetContext]);
    SPTPlayOptions *options = SGTrackPlayOptions([NSURL URLWithString:_songs.firstObject[@"uri"]], NO);
    SPTPlayerOptionOverrides *overrides = [options respondsToSelector:@selector(playerOptionsOverride)] ? options.playerOptionsOverride : nil;
    if (!context || ![overrides respondsToSelector:@selector(setRepeatingTrack:)] ||
        ![overrides respondsToSelector:@selector(setRepeatingContext:)]) { [self finish:SGPresetUnavailable]; return; }
    overrides.repeatingTrack = @NO;
    overrides.repeatingContext = @NO;
    options.playerOptionsOverride = overrides;
    SPTPlayerState *before = SGPlayerState();
    _previousURI = [SGPresetTrackURI(before.track) copy];
    _previousPlayback = [playbackID(before) copy];
    _manual = manualEntries(SGPlayerFuture(before));
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionChanged) name:name object:nil];
    SGAddPlayerStateObserver(self);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [weakSelf finish:SGPresetUnconfirmed];
    });
    uint64_t serial = SGPlayerPublicationSerial();
    id<SGPlaybackCommand> task = [player playContext:context options:options];
    if (!task) { [self finish:SGPresetUnconfirmed]; return; }
    _submitted = YES;
    [self observe:task];
    if (SGPlayerPublicationSerial() != serial) [self playerStateDidReport:SGPlayerState()];
}
@end

void SGPresetRestore(NSDictionary *record, SGAccountScope *account, void (^done)(SGPresetOutcome)) {
    if (activeRestore || !account || account != SGAccountScope.current || !SGPresetValid(record)) {
        if (done) done(SGPresetUnavailable);
        return;
    }
    SGQueueRestore *restore = [SGQueueRestore new];
    restore.account = account;
    restore.player = (id)(SGPublishedPlayer() ?: SGPlayer());
    restore.songs = record[@"songs"];
    restore.seconds = [record[@"seconds"] doubleValue];
    restore.done = done;
    activeRestore = restore;
    [restore start];
}
