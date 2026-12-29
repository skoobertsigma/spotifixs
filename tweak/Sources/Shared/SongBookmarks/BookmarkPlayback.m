#import "BookmarkPlayback.h"
#import "BookmarkDecision.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/Player/TrackPlayback.h"

@interface SGBookmarkJump : NSObject <SGPlayerStateObserver>
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, weak) id<SGContextPlayer> player;
@property (nonatomic, copy) NSString *uri, *previous;
@property (nonatomic, copy) dispatch_block_t failed;
@property (nonatomic) double seconds;
@property (nonatomic) BOOL arrived, sent;
@end

static SGBookmarkJump *activeJump;

static NSString *song(SPTPlayerState *state) {
    return SGSongMenuCanonicalURI(SGURIString(state.track.URI));
}

@implementation SGBookmarkJump
- (void)finish:(BOOL)success {
    if (self != activeJump) return;
    dispatch_block_t failed = _account == SGAccountScope.current && !success ? _failed : nil;
    activeJump = nil;
    if (failed) failed();
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    // Position-only reports and state changes are both handled below.
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (self != activeJump) return;
    id<SPTPlayer> source = nil;
    if (!SGCurrentPlayerPublication(state, &source)) return;
    id<SGContextPlayer> player = _player;
    if (!player || _account != SGAccountScope.current || SGPlayerPlaybackIsRemote() ||
        (source && source != player) || (!source && SGPlayer() != player)) {
        [self finish:NO];
        return;
    }
    NSString *uri = song(state);
    BOOL target = [uri isEqual:_uri];
    if (target) _arrived = YES;
    BOOL starting = !uri.length || (!_arrived && [uri isEqual:_previous]);
    BOOL busy = ([state respondsToSelector:@selector(isLoading)] && state.isLoading) ||
                ([state respondsToSelector:@selector(isBuffering)] && state.isBuffering);
    SGBookmarkDecision step = SGDecideBookmark(target, starting, busy, _sent, _seconds, state.duration, state.position);
    if (step == SGBookmarkStop || step == SGBookmarkReached) {
        [self finish:step == SGBookmarkReached];
    } else if (step == SGBookmarkSeek) {
        // The player can already have changed on its reporting thread.
        if ([player respondsToSelector:@selector(state)] && ![song(player.state) isEqual:_uri]) return;
        _sent = YES; // seekTo: may publish synchronously
        [player seekTo:_seconds];
    }
}

- (void)start {
    id<SGContextPlayer> player = self.player;
    if (![player respondsToSelector:@selector(seekTo:)] || SGPlayerPlaybackIsRemote()) {
        [self finish:NO];
        return;
    }
    __weak typeof(self) weakSelf = self;
    SGAddPlayerStateObserver(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [weakSelf finish:NO];
    });
    SPTPlayerState *state = SGPlayerState();
    self.previous = song(state);
    if ([_previous isEqual:_uri]) { [self playerStateDidReport:state]; return; }

    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    NSURL *url = [NSURL URLWithString:_uri];
    if (!url || ![player respondsToSelector:@selector(playContext:options:)] ||
        ![trackClass instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) {
        [self finish:NO];
        return;
    }
    SPTPlayerTrack *track = [[trackClass alloc] initWithURI:url albumURI:nil artistURI:nil andUID:nil];
    NSString *contextURI = [_uri hasPrefix:@"spotify:local:"] ? @"spotify:local-files" : @"spotify:internal:spotifyglass";
    SPTPlayerContext *context = track ? SGTrackContext(@[track], [NSURL URLWithString:contextURI]) : nil;
    SPTPlayOptions *options = SGTrackPlayOptions(url, NO);
    id<SGPlaybackCommand> task = context && options ? [player playContext:context options:options] : nil;
    if (!task) [self finish:NO];
    else if ([task respondsToSelector:@selector(addErrorCallback:on:)]) {
        [task addErrorCallback:^(NSError *error) { [weakSelf finish:NO]; } on:dispatch_get_main_queue()];
    }
}
@end

void SGPlayBookmark(NSDictionary *record, SGAccountScope *account, dispatch_block_t failed) {
    activeJump = nil;
    if (!account || account != SGAccountScope.current) { failed(); return; }
    SGBookmarkJump *jump = [SGBookmarkJump new];
    jump.account = account;
    jump.player = (id)(SGPublishedPlayer() ?: SGPlayer());
    jump.uri = record[@"uri"];
    jump.seconds = [record[@"seconds"] doubleValue];
    jump.failed = failed;
    activeJump = jump;
    [jump start];
}
