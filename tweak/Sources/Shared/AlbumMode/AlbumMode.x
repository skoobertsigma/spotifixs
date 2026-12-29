#import "AlbumMode.h"
#import "AlbumShuffle.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/Player/PlayerState.h"

BOOL SGAlbumModeActive(void) {
    return SGHidden(SGKeyAlbumMode) && SGAlbumContext(SGURIString(SGPlayerState().contextURI).UTF8String);
}

@interface SGAlbumModeObserver : NSObject <SGPlayerStateObserver>
- (void)update;
@end

@implementation SGAlbumModeObserver {
    __weak id<SPTPlayer> _player;
    SGAccountScope *_account;
    uint64_t _epoch;
    SGAlbumShuffle _lease;
}

- (void)update {
    id<SPTPlayer> player = SGPublishedPlayer();
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    SGAccountScope *account = SGAccountScope.current;
    if (!account || !player || !epoch || _player != player || _account != account || epoch != _epoch ||
        SGPlayerPlaybackIsRemote()) {
        _lease = (SGAlbumShuffle){0};
        _account = account;
        _epoch = epoch;
        _player = player;
    }
    if (!player || !epoch || !account || SGPlayerPlaybackIsRemote() ||
        ![player respondsToSelector:@selector(setShufflingContext:)]) return;
    SPTPlayerState *state = SGPlayerState();
    NSString *context = SGURIString(state.contextURI);
    if (!context.length || state.isLoading || !state.track ||
        ![state.options respondsToSelector:@selector(shufflingContext)]) return;
    SGAlbumShuffleCommand command = SGAlbumShuffleStep(&_lease, SGAlbumModeActive(), state.options.shufflingContext);
    if (command != SGAlbumKeepShuffle) [player setShufflingContext:command == SGAlbumShuffleOn];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_lease.entered || SGHidden(SGKeyAlbumMode)) [self update];
}

- (void)environmentChanged:(NSNotification *)note {
    _lease = (SGAlbumShuffle){0};
    // An account change can precede its first player report. Never send a
    // command using the old account's state in response to that notification.
    if ([note.name isEqual:SGPlayerPlaybackLocationDidChangeNotification] && SGHidden(SGKeyAlbumMode))
        [self update];
}
@end

static SGAlbumModeObserver *observer;

SGModRow *SGAlbumModeRow(void) {
    SGModRow *row = SGOptionRow(SGL(@"settings.albummode.title", @"Album Mode"),
        SGL(@"settings.albummode.detail", @"Play albums in order on this iPhone. Shuffle, Echo and AutoMix resume when you leave the album."),
        SGKeyAlbumMode);
    row.changed = ^(BOOL on) {
        [observer update];
        SGMixDJAlbumModeChanged();
        SGAutoMixEngineSettingsChanged();
    };
    return SGWithTile(row, @"opticaldisc", UIColor.systemPurpleColor);
}

%ctor {
    observer = [SGAlbumModeObserver new];
    SGAddPlayerStateObserver(observer);
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(environmentChanged:) name:name object:nil];
}
