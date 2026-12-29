#import "PlaybackPage.h"

@protocol SGUndoSnapshot <NSObject, NSCopying>
@property (nonatomic, readonly) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@protocol SGUndoPlayer <SPTPlayer>
- (void)fetchQueue:(void (^)(id<SGUndoSnapshot>))callback on:(dispatch_queue_t)queue;
- (id)setQueue:(id)queue options:(id)options;
@end

// Keep a single occurrence-sensitive edit in memory. Never save the user's
// queue to disk or write Spotify's old revision back after another edit.
static NSArray *identity(SPTPlayerTrack *track) {
    NSString *uri = SGPresetTrackURI(track);
    if (!uri.length) return nil;
    NSString *provider = [track respondsToSelector:@selector(provider)] ? track.provider : nil;
    NSString *uid = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    return @[uri, provider ?: @"", uid ?: @""];
}

static NSArray *keys(NSArray *future) {
    if (!future || future.count > 512) return nil;
    NSMutableArray *ids = [NSMutableArray arrayWithCapacity:future.count];
    for (SPTPlayerTrack *track in future) {
        NSArray *key = identity(track);
        if (!key) return nil;
        [ids addObject:key];
    }
    return ids.copy;
}

static BOOL eligible(NSArray *before, NSArray *after) {
    if (!before.count || !after || [before isEqual:after] || before.count < after.count) return NO;
    NSCountedSet *left = [[NSCountedSet alloc] initWithArray:before];
    for (NSArray *item in after) {
        if (![left countForObject:item]) return NO;
        [left removeObject:item];
    }
    // Don't mistake an unloading page of context songs for a manual removal.
    for (NSArray *item in left) if (![item[1] isEqual:@"queue"]) return NO;
    return YES;
}

@interface SGPlaybackUndo : NSObject <SGPlayerStateObserver>
@property (nonatomic, strong) SGAccountScope *owner;
@property (nonatomic) uint64_t epoch;
@property (nonatomic, copy) NSArray *current, *future, *before;
@property (nonatomic, copy) NSArray *futureKeys;
@property (nonatomic, copy) NSDictionary *replacement;
@property (nonatomic, copy) NSString *context;
@property (nonatomic, strong) id edit;
@property (nonatomic) BOOL applying;
@end

static SGPlaybackUndo *history;

@implementation SGPlaybackUndo
- (void)clear {
    self.current = nil;
    self.before = nil;
    self.future = nil;
    self.futureKeys = nil;
    self.replacement = nil;
    self.owner = nil;
    self.edit = nil;
    self.applying = NO;
}
- (void)reset:(NSNotification *)note { [self clear]; }
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!SGPlaybackReady(state)) {
        if (SGPlayerPlaybackIsRemote() || !state.track || self.owner != SGAccountScope.current) [self clear];
        return;
    }
    NSArray *now = identity(state.track);
    NSArray *next = SGPlayerFuture(state);
    NSString *context = SGURIString(state.contextURI) ?: @"";
    if (self.owner != SGAccountScope.current || self.epoch != SGPlayerPublishedSourceEpoch() ||
        ![now isEqual:self.current] || ![context isEqual:self.context]) {
        [self clear];
        self.owner = SGAccountScope.current;
        self.epoch = SGPlayerPublishedSourceEpoch();
        self.current = now;
        self.context = context;
    }
    if (next == self.future) return;
    if (next.count == self.future.count && self.future) {
        NSUInteger i = 0;
        while (i < next.count && next[i] == self.future[i]) i++;
        if (i == next.count) return;
    }
    NSArray *new = keys(next), *old = self.futureKeys;
    if ([new isEqual:old]) { self.future = next; return; }
    self.before = self.applying || !eligible(old, new) ? nil : self.future;
    self.future = new ? next : nil;
    self.futureKeys = new;
    self.edit = self.before ? [NSObject new] : nil;
    self.replacement = nil;
}
- (BOOL)matches:(id)edit {
    SPTPlayerState *state = SGPlayerState();
    return edit && edit == self.edit && self.owner == SGAccountScope.current && self.epoch == SGPlayerPublishedSourceEpoch() &&
        SGPlaybackReady(state) && [identity(state.track) isEqual:self.current] && [(SGURIString(state.contextURI) ?: @"") isEqual:self.context] &&
        [keys(SGPlayerFuture(state)) isEqual:keys(self.future)];
}
- (void)restore:(id)edit done:(void (^)(BOOL))done {
    if (self.applying || ![self matches:edit]) { done(NO); return; }
    self.applying = YES;
    if (self.replacement) {
        SGPresetRestore(self.replacement, self.owner, ^(SGPresetOutcome outcome) {
            self.applying = NO;
            if (outcome == SGPresetRestored && self.edit == edit) self.edit = nil;
            done(outcome == SGPresetRestored);
        });
        return;
    }
    NSArray *target = self.before;
    NSArray *wanted = keys(target);
    id<SGUndoPlayer> player = (id)SGPublishedPlayer();
    __block BOOL finished = NO;
    void (^finish)(BOOL) = ^(BOOL ok) {
        if (finished) return;
        finished = YES;
        self.applying = NO;
        done(ok);
    };
    if (!wanted || ![player respondsToSelector:@selector(fetchQueue:on:)] ||
        ![player respondsToSelector:@selector(setQueue:options:)]) { finish(NO); return; }
    uint64_t epoch = self.epoch;
    NSArray *current = self.current;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ finish(NO); });
    [player fetchQueue:^(id<SGUndoSnapshot> snapshot) {
        if (finished || ![self matches:edit] || player != SGPublishedPlayer() ||
            ![snapshot respondsToSelector:@selector(track)] || ![snapshot respondsToSelector:@selector(nextTracks)] ||
            ![snapshot respondsToSelector:@selector(copyWithZone:)] || ![identity(snapshot.track) isEqual:current] ||
            ![keys(snapshot.nextTracks) isEqual:keys(self.future)]) { finish(NO); return; }
        id<SGUndoSnapshot> copy = [snapshot copyWithZone:NULL];
        id options = [NSClassFromString(@"SPTCommandOptions") new];
        if (!options || copy == snapshot || ![copy respondsToSelector:@selector(setNextTracks:)]) { finish(NO); return; }
        copy.nextTracks = target;
        [player setQueue:copy options:options];
        for (NSNumber *ms in @[@180, @600, @1600, @3200]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms.longLongValue * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (finished) return;
                if (self.epoch != epoch || player != SGPublishedPlayer() || ![self.current isEqual:current]) { finish(NO); return; }
                if ([keys(SGPlayerFuture(SGPlayerState())) isEqual:wanted]) finish(YES);
            });
        }
    } on:dispatch_get_main_queue()];
}
@end

void SGRememberQueueReplacement(NSDictionary *original) {
    if (!original || !SGPlaybackReady(SGPlayerState())) return;
    [history playerStateDidReport:SGPlayerState()];
    history.before = nil;
    history.replacement = original;
    history.edit = [NSObject new];
}

@interface SGUndoPage : SGPlaybackTool
@end
@implementation SGUndoPage
- (void)render:(SPTPlayerState *)state {
    NSString *intro = SGL(@"playtools.undo_help", @"Restore the last reorder, manual removal or queue replacement while this song is still playing. Another queue change clears the undo.");
    id edit = history.edit;
    if (![history matches:edit]) {
        [self updateIntro:intro sections:@[SGSection(nil, @[SGStatRow(SGL(@"playtools.empty", @"No recent queue edit"), ^{ return @""; })])]];
        return;
    }
    NSString *name = history.replacement ? history.replacement[@"name"] : SGPlaybackLabel(history.before.firstObject);
    NSString *action = SGL(@"playtools.restore", @"Restore previous queue");
    __weak typeof(self) page = self;
    SGModRow *undo = SGActionRow(action, name, ^{
        NSString *message = history.replacement ? SGL(@"presets.warning", @"Playback will start at the saved position. This replaces your queue, including manually added songs, and turns off shuffle and repeat. Spotify may skip unavailable songs.") : name;
        [page confirm:action message:message perform:^{
            [history restore:edit done:^(BOOL ok) {
                if (ok) [page refresh]; else [page failed];
            }];
        }];
    });
    [self updateIntro:intro sections:@[SGSection(nil, @[SGWithSymbol(undo, @"arrow.uturn.backward")])]];
}
@end

UIViewController *SGQueueUndoPage(void) {
    return [[SGUndoPage alloc] initWithTitle:SGL(@"playtools.undo", @"Queue Undo") intro:nil sections:@[] footer:nil];
}

%ctor {
    history = [SGPlaybackUndo new];
    SGAddPlayerStateObserver(history);
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:history selector:@selector(reset:) name:name object:nil];
}
