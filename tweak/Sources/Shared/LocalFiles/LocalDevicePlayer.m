#import "LocalDevicePlayer.h"
#import "LocalAudioImport.h"
#import "LocalMusicStore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import <AVFoundation/AVFoundation.h>
#if !TARGET_OS_MACCATALYST
#import <MediaPlayer/MediaPlayer.h>
#endif

NSNotificationName const SGLocalDevicePlayerDidChange = @"spotifyglass.localFiles.devicePlayer";
static char itemStatus;

static NSError *deviceError(void) {
    return [NSError errorWithDomain:@"Spotifix.LocalDevice" code:1 userInfo:nil];
}

static BOOL spotifyPlayingHere(SPTPlayerState *state) {
    return state.isPlaying && !state.isPaused && !SGPlayerPlaybackIsRemote();
}

@interface SGLocalDevicePlayer () <SGPlayerStateObserver>
@end

@implementation SGLocalDevicePlayer {
    dispatch_queue_t _checks;
    AVPlayer *_output;
    NSUInteger _generation;
    void (^_completion)(NSError *);
    BOOL _waitingForPause, _advancePastErrors;
#if !TARGET_OS_MACCATALYST
    MPNowPlayingSession *_session;
    NSOperation *_artwork;
#endif
}
+ (instancetype)sharedPlayer {
    static SGLocalDevicePlayer *player;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ player = [self new]; });
    return player;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _checks = dispatch_queue_create("spotifyglass.localFiles.device", DISPATCH_QUEUE_SERIAL);
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(stop) name:SGAccountDidChange object:nil];
    [center addObserver:self selector:@selector(checkLocation) name:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(checkImport) name:SGLocalMusicFilesDidChangeNotification object:nil];
#if !TARGET_OS_MACCATALYST
    [center addObserver:self selector:@selector(audioChanged:) name:AVAudioSessionInterruptionNotification object:nil];
    [center addObserver:self selector:@selector(audioChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
#endif
    return self;
}
- (SGLocalMusicSong *)currentSong { return _currentIndex < _songs.count ? _songs[_currentIndex] : nil; }
- (NSTimeInterval)duration {
    double seconds = CMTimeGetSeconds(_output.currentItem.duration);
    return isfinite(seconds) && seconds > 0 ? seconds : 0;
}
- (NSTimeInterval)position {
    double seconds = CMTimeGetSeconds(_output.currentTime);
    return isfinite(seconds) && seconds > 0 ? seconds : 0;
}
- (void)changed {
    [NSNotificationCenter.defaultCenter postNotificationName:SGLocalDevicePlayerDidChange object:self];
}
- (void)clearItem {
    _generation++;
    _playing = _loading = _waitingForPause = NO;
    [_output pause];
    AVPlayerItem *item = _output.currentItem;
    if (item) {
        [item removeObserver:self forKeyPath:@"status" context:&itemStatus];
        [NSNotificationCenter.defaultCenter removeObserver:self name:nil object:item];
        [_output replaceCurrentItemWithPlayerItem:nil];
    }
#if !TARGET_OS_MACCATALYST
    [_artwork cancel];
    _artwork = nil;
#endif
}
- (void)stop {
    if (!_songs.count) return;
    [self clearItem];
#if !TARGET_OS_MACCATALYST
    _session = nil;
#endif
    _output = nil;
    _songs = nil;
    _currentIndex = 0;
    void (^cancelled)(NSError *) = _completion;
    _completion = nil;
    [self changed];
    // A newer selection, Stop or an account switch superseded the tap. No error alert.
    if (cancelled) cancelled(nil);
}
- (void)failed {
    if (_advancePastErrors && _currentIndex + 1 < _songs.count) {
        [self advance];
        return;
    }
    void (^done)(NSError *) = _completion;
    _completion = nil;
    [self stop];
    if (done) done(deviceError());
}

// The import list protects against a replacement with the same name. The index
// identity also rejects edits since the visible snapshot. Recheck after AVFoundation
// opens the file, since it loads asynchronously.
- (void)validateCurrent:(void (^)(NSURL *))then {
    SGLocalMusicSong *song = self.currentSong;
    NSUInteger generation = _generation;
    dispatch_async(_checks, ^{
        NSURL *folder = SGLocalAudioFolder();
        NSURL *url = [folder URLByAppendingPathComponent:song.name];
        BOOL valid = folder && SGLocalAudioIsImported(song.name, folder, NSUserDefaults.standardUserDefaults) &&
            [song.fileIdentity isEqual:SGLocalMusicFileIdentity(url)];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation == self->_generation) then(valid ? url : nil);
        });
    });
}
- (void)checkImport {
    if (self.currentSong) [self validateCurrent:^(NSURL *url) { if (!url) [self stop]; }];
}
- (void)playSongs:(NSArray<SGLocalMusicSong *> *)songs shuffle:(BOOL)shuffle start:(NSUInteger)index done:(void (^)(NSError *))done {
    if (!songs.count || (!shuffle && index >= songs.count)) { done(deviceError()); return; }
    if (shuffle) {
        NSMutableArray *order = [songs mutableCopy];
        for (NSUInteger i = order.count; i > 1; --i)
            [order exchangeObjectAtIndex:i - 1 withObjectAtIndex:arc4random_uniform((uint32_t)i)];
        songs = order;
        index = 0;
    }
    _songs = [songs copy];
    [self selectIndex:index automatic:NO done:done];
}
- (void)enqueue:(SGLocalMusicSong *)song next:(BOOL)next {
    if (!song || !self.currentSong) return;
    NSMutableArray *order = [_songs mutableCopy];
    [order insertObject:song atIndex:next ? _currentIndex + 1 : order.count];
    _songs = [order copy];
    [self changed];
}
- (void)playIndex:(NSUInteger)index {
    if (index < _songs.count) [self selectIndex:index automatic:NO done:nil];
}
- (void)selectIndex:(NSUInteger)index automatic:(BOOL)automatic done:(void (^)(NSError *))done {
    [self clearItem];
    void (^cancelled)(NSError *) = _completion;
    _completion = [done copy];
    _currentIndex = index;
    _loading = YES;
    _advancePastErrors = automatic;
    NSUInteger generation = _generation;
    [self validateCurrent:^(NSURL *url) {
        if (url) [self loadURL:url];
        else [self failed];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == self->_generation && self->_loading) [self failed];
    });
    [self changed];
    if (cancelled) cancelled(nil);
}
- (void)loadURL:(NSURL *)url {
    [self openItem:[AVPlayerItem playerItemWithURL:url] onPlayer:_output ?: [AVPlayer new]];
}
- (void)openItem:(AVPlayerItem *)item onPlayer:(AVPlayer *)player {
    if (!player || !item) { [self failed]; return; }
    _output = player;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(ended:) name:AVPlayerItemDidPlayToEndTimeNotification object:item];
    [center addObserver:self selector:@selector(ended:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:&itemStatus];
    [_output replaceCurrentItemWithPlayerItem:item];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &itemStatus) { [super observeValueForKeyPath:path ofObject:object change:change context:context]; return; }
    AVPlayerItemStatus status = [change[NSKeyValueChangeNewKey] integerValue];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object != self->_output.currentItem) return;
        if (status == AVPlayerItemStatusFailed) [self failed];
        else if (status == AVPlayerItemStatusReadyToPlay && self->_loading) {
            [self validateCurrent:^(NSURL *url) {
                if (url) [self requestPlayback];
                else [self failed];
            }];
        }
    });
}
- (void)ended:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (note.object == self->_output.currentItem) [self advance];
    });
}
- (void)advance {
    if (_currentIndex + 1 < _songs.count) [self selectIndex:_currentIndex + 1 automatic:YES done:nil];
    else [self stop];
}
- (void)skipForward { [self advance]; }
- (void)skipBack {
    if (self.position > 3 || !_currentIndex) [self seekTo:0];
    else [self playIndex:_currentIndex - 1];
}
- (void)seekTo:(NSTimeInterval)position {
    if (_loading || !isfinite(position) || !self.duration) return;
    [_output seekToTime:CMTimeMakeWithSeconds(MAX(0, MIN(position, self.duration)), 600)];
}
- (void)toggle {
    if (_loading || !self.currentSong) return;
    if (_playing) [self pause];
    else [self requestPlayback];
}
- (void)pause {
    if (_loading) { [self stop]; return; }
    if (!_playing) return;
    [_output pause];
    _playing = NO;
    [self changed];
}

// Spotify and this queue share the app audio session. Wait for its local pause
// report before starting, and relinquish playback when Spotify starts again.
- (void)requestPlayback {
    if (!spotifyPlayingHere(SGPlayerState())) { [self startOutput]; return; }
    id<SPTPlayer> player = SGPlayerInstance();
    if (![player respondsToSelector:@selector(pause:)]) { [self failed]; return; }
    _loading = _waitingForPause = YES;
    NSUInteger generation = _generation;
    [player pause:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == self->_generation && self->_waitingForPause) [self failed];
    });
}
- (void)checkLocation { [self playerStateDidChange:SGPlayerState()]; }
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!self.currentSong) return;
    if (_waitingForPause) {
        if (!spotifyPlayingHere(state)) [self startOutput];
    } else if (!_loading && spotifyPlayingHere(state)) [self stop];
}
- (void)startOutput {
#if !TARGET_OS_MACCATALYST
    if (![AVAudioSession.sharedInstance setActive:YES error:nil]) { [self failed]; return; }
    [self publishSession];
#endif
    _loading = _waitingForPause = NO;
    _playing = _advancePastErrors = YES;
    [_output play];
    void (^done)(NSError *) = _completion;
    _completion = nil;
    [self changed];
    if (done) done(nil);
}

#if !TARGET_OS_MACCATALYST
- (void)audioChanged:(NSNotification *)note {
    BOOL pause = [note.name isEqual:AVAudioSessionInterruptionNotification] ?
        [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan :
        [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable;
    if (pause) dispatch_async(dispatch_get_main_queue(), ^{ [self pause]; });
}

// Keep the system commands scoped to this player. Spotify owns the shared
// command center and its own now playing information.
- (void)bind:(MPRemoteCommand *)command action:(void (^)(SGLocalDevicePlayer *, MPRemoteCommandEvent *))action {
    __weak typeof(self) weakSelf = self;
    __weak MPNowPlayingSession *session = _session;
    command.enabled = YES;
    [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLocalDevicePlayer *player = weakSelf;
            if (player && session && player->_session == session) action(player, event);
        });
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}
- (void)publishSession {
    if (!_session) {
        _session = [[MPNowPlayingSession alloc] initWithPlayers:@[_output]];
        _session.automaticallyPublishesNowPlayingInfo = YES;
        MPRemoteCommandCenter *commands = _session.remoteCommandCenter;
        [self bind:commands.playCommand action:^(SGLocalDevicePlayer *p, MPRemoteCommandEvent *e) { if (!p.playing) [p toggle]; }];
        [self bind:commands.pauseCommand action:^(SGLocalDevicePlayer *p, MPRemoteCommandEvent *e) { [p pause]; }];
        [self bind:commands.togglePlayPauseCommand action:^(SGLocalDevicePlayer *p, MPRemoteCommandEvent *e) { [p toggle]; }];
        [self bind:commands.nextTrackCommand action:^(SGLocalDevicePlayer *p, MPRemoteCommandEvent *e) { [p skipForward]; }];
        [self bind:commands.previousTrackCommand action:^(SGLocalDevicePlayer *p, MPRemoteCommandEvent *e) { [p skipBack]; }];
        [self bind:commands.changePlaybackPositionCommand action:^(SGLocalDevicePlayer *p, MPRemoteCommandEvent *e) {
            [p seekTo:((MPChangePlaybackPositionCommandEvent *)e).positionTime];
        }];
    }
    AVPlayerItem *item = _output.currentItem;
    SGLocalMusicSong *song = self.currentSong;
    if (!item.nowPlayingInfo) {
        item.nowPlayingInfo = @{MPMediaItemPropertyTitle: song.title ?: song.name, MPMediaItemPropertyArtist: song.artist ?: @"",
            MPMediaItemPropertyAlbumTitle: song.album ?: @"", MPMediaItemPropertyAlbumArtist: song.albumArtist ?: song.artist ?: @""};
        if (song.artwork) _artwork = [SGLocalMusicArtworkCache.sharedCache load:song.artwork pixelSize:640 completion:^(UIImage *image) {
            if (!image || item != self->_output.currentItem) return;
            NSMutableDictionary *info = [item.nowPlayingInfo mutableCopy];
            info[MPMediaItemPropertyArtwork] = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^UIImage *(CGSize size) { return image; }];
            item.nowPlayingInfo = info;
        }];
    }
    [_session becomeActiveIfPossibleWithCompletion:nil];
}
#endif
@end
