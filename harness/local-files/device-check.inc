#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "Shared/LocalFiles/LocalMusicControls.h"

NSNotificationName const SGAccountDidChange = @"device.account";
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"device.location";

@interface DeviceSpotify : NSObject
@property(nonatomic) BOOL isPlaying, isPaused;
@property(nonatomic) NSUInteger pauses;
@end
@implementation DeviceSpotify
- (id)pause:(id)options { self.pauses++; return nil; }
@end
static DeviceSpotify *spotify;
static BOOL remote;
SPTPlayerState *SGPlayerState(void) { return (id)spotify; }
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }
id SGPlayerInstance(void) { return spotify; }
BOOL SGLocalAudioIsImported(NSString *name, NSURL *folder, NSUserDefaults *defaults) {
    HARNESS_CHECK(!NSThread.isMainThread && [folder isEqual:musicFolder]);
    return [imported containsObject:name];
}

// Drive KVO and end notifications without a sound device on the Mac runner.
@interface DeviceItem : NSObject
@property(nonatomic) AVPlayerItemStatus status;
@property(nonatomic) CMTime duration;
@end
@implementation DeviceItem
@end
@interface DeviceOutput : NSObject
@property(nonatomic, strong) DeviceItem *currentItem;
@property(nonatomic) CMTime currentTime;
@property(nonatomic) BOOL audible;
@end
@implementation DeviceOutput
- (void)replaceCurrentItemWithPlayerItem:(DeviceItem *)item { self.currentItem = item; self.currentTime = kCMTimeZero; }
- (void)play { self.audible = YES; }
- (void)pause { self.audible = NO; }
- (void)seekToTime:(CMTime)time { self.currentTime = time; }
@end

static DeviceOutput *output;
static NSMutableArray *openedFiles;
static BOOL holdReady;
@interface SGLocalDevicePlayer (DeviceLoad)
- (void)loadURL:(NSURL *)url;
- (void)openItem:(AVPlayerItem *)item onPlayer:(AVPlayer *)player;
@end
@interface SGLocalDevicePlayer (Fixture)
- (void)loadFixture:(NSURL *)url;
@end
@implementation SGLocalDevicePlayer (Fixture)
- (void)loadFixture:(NSURL *)url {
    HARNESS_CHECK(NSThread.isMainThread && [url.lastPathComponent isEqual:self.currentSong.name]);
    [openedFiles addObject:url.lastPathComponent];
    DeviceItem *item = [DeviceItem new];
    item.duration = CMTimeMake(120, 1);
    [self openItem:(id)item onPlayer:(id)output];
    if (!holdReady) item.status = AVPlayerItemStatusReadyToPlay;
}
@end

static void deviceButton(UIView *root, NSString *identifier) {
    UIControl *button = findControl(root, identifier);
    HARNESS_CHECK(button.enabled && !button.hidden);
    __block UIAction *registered;
    [button enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        if (action && (events & UIControlEventTouchUpInside)) registered = action;
    }];
    HARNESS_CHECK(registered);
    [registered performWithSender:button target:nil];
}

static void checkDevicePlayback(void) {
    Method load = class_getInstanceMethod(SGLocalDevicePlayer.class, @selector(loadURL:));
    Method fixture = class_getInstanceMethod(SGLocalDevicePlayer.class, @selector(loadFixture:));
    method_exchangeImplementations(load, fixture);
    NSFileManager *files = NSFileManager.defaultManager;
    musicFolder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    HARNESS_CHECK([files createDirectoryAtURL:musicFolder withIntermediateDirectories:YES attributes:nil error:nil]);
    imported = @[@"fresh.wav", @"second.wav", @"third.wav"];
    NSMutableArray<SGLocalMusicSong *> *tracks = [NSMutableArray array];
    for (NSString *name in imported) {
        NSURL *url = [musicFolder URLByAppendingPathComponent:name];
        HARNESS_CHECK([@"fixture" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        SGLocalMusicSong *item = song(name, @{@"album": @"First", @"artist": @"Band", @"track": @(tracks.count + 1)}, nil);
        item.fileIdentity = SGLocalMusicFileIdentity(url);
        [tracks addObject:item];
    }
    tracks.lastObject.playbackURI = @"spotify:local:::third:120";
    submittedTracks = nil;
    sg_observationAvailable = YES;
    spotify = [DeviceSpotify new];
    output = [DeviceOutput new];
    openedFiles = [NSMutableArray array];
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:tracks];
    SGLocalMusicPage *page = [[SGLocalMusicPage alloc] initWithIndex:index kind:@"album" key:index.albums.firstObject.key];
    [page loadViewIfNeeded];
    UITableView *table = page.tableView;
    table.frame = CGRectMake(0, 0, 390, 844);
    HARNESS_AWAIT([page tableView:table numberOfRowsInSection:0] == 3);
    NSIndexPath *second = [NSIndexPath indexPathForRow:1 inSection:0];
    HARNESS_CHECK([page tableView:table cellForRowAtIndexPath:second].accessoryType == UITableViewCellAccessoryNone);
    [page tableView:table didSelectRowAtIndexPath:second];
    HARNESS_AWAIT(player.playing);
    HARNESS_CHECK([player.songs isEqual:tracks] && player.currentIndex == 1 && [openedFiles isEqual:@[imported[1]]]);
    HARNESS_CHECK(!submittedTracks && output.audible && findControl(page.navigationItem.titleView, @"local.now-playing"));
    [player toggle];
    HARNESS_CHECK(!output.audible && !player.playing);
    [player seekTo:60];
    HARNESS_CHECK(player.position == 60 && player.duration == 120);
    [player toggle];
    [player skipBack];
    HARNESS_CHECK(output.audible && player.position == 0 && player.currentIndex == 1);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:AVPlayerItemDidPlayToEndTimeNotification object:output.currentItem];
    HARNESS_AWAIT(player.playing && player.currentIndex == 2);
    HARNESS_CHECK(player.currentSong == tracks.lastObject && !submittedTracks);
    [center postNotificationName:AVPlayerItemDidPlayToEndTimeNotification object:output.currentItem];
    HARNESS_AWAIT(!player.currentSong);
    HARNESS_CHECK(!output.audible && !page.navigationItem.titleView);

    deviceButton(table.tableHeaderView, @"local.shuffle");
    HARNESS_AWAIT(player.playing);
    HARNESS_CHECK(player.currentIndex == 0 && [[NSSet setWithArray:player.songs] isEqual:[NSSet setWithArray:tracks]]);
    deviceButton(table.tableHeaderView, @"local.play");
    HARNESS_AWAIT(player.playing);
    HARNESS_CHECK(player.currentSong == tracks.firstObject && [player.songs isEqual:tracks]);
    SGLocalMusicQueue(tracks[2], YES, ^(NSError *error) { HARNESS_CHECK(!error); });
    SGLocalMusicQueue(tracks[0], NO, ^(NSError *error) { HARNESS_CHECK(!error); });
    HARNESS_CHECK(([player.songs isEqual:@[tracks[0], tracks[2], tracks[1], tracks[2], tracks[0]]]));
    [player skipForward];
    HARNESS_AWAIT(player.playing && player.currentSong == tracks[2]);
    [player stop];

    // Wait for local pause confirmation, yield to Spotify when it resumes and
    // never issue a pause to another Connect device.
    spotify.isPlaying = YES;
    __block NSUInteger completed = 0;
    SGLocalMusicPlay(@[tracks[0]], NO, 0, ^(NSError *error) { HARNESS_CHECK(!error); completed++; });
    HARNESS_AWAIT(spotify.pauses == 1);
    HARNESS_CHECK(!output.audible && !completed);
    spotify.isPaused = YES;
    [(id<SGPlayerStateObserver>)player playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(output.audible && completed == 1);
    spotify.isPaused = NO;
    [(id<SGPlayerStateObserver>)player playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(!player.currentSong && !output.audible);
    remote = YES;
    SGLocalMusicPlay(tracks, NO, 0, ^(NSError *error) { HARNESS_CHECK(!error); completed++; });
    HARNESS_AWAIT(completed == 2);
    HARNESS_CHECK(output.audible && spotify.pauses == 1);
    [center postNotificationName:SGAccountDidChange object:nil];
    HARNESS_CHECK(!player.currentSong && !output.audible);
    remote = spotify.isPlaying = NO;

    // The first pending open cannot win after a newer tap. A missing queue
    // member is skipped, but an explicit tap on that file reports a failure.
    SGLocalMusicPlay(tracks, NO, 1, ^(NSError *error) { HARNESS_CHECK(!error); completed++; });
    SGLocalMusicPlay(tracks, NO, 0, ^(NSError *error) { HARNESS_CHECK(!error); completed++; });
    HARNESS_AWAIT(completed == 4);
    HARNESS_CHECK(player.currentIndex == 0 && output.audible);
    imported = @[tracks[0].name, tracks[2].name];
    [center postNotificationName:AVPlayerItemDidPlayToEndTimeNotification object:output.currentItem];
    HARNESS_AWAIT(player.playing && player.currentIndex == 2);
    NSUInteger count = openedFiles.count;
    __block NSError *failure = nil;
    SGLocalMusicPlay(tracks, NO, 1, ^(NSError *error) { failure = error; });
    HARNESS_AWAIT(failure);
    HARNESS_CHECK([failure.domain isEqual:@"Spotifix.LocalDevice"] && count == openedFiles.count && !output.audible);

    // Change the file while AVFoundation is opening it, after the first identity check.
    holdReady = YES;
    failure = nil;
    SGLocalMusicPlay(tracks, NO, 0, ^(NSError *error) { failure = error; });
    HARNESS_AWAIT(output.currentItem);
    NSURL *url = [musicFolder URLByAppendingPathComponent:tracks[0].name];
    HARNESS_CHECK([@"replacement" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    output.currentItem.status = AVPlayerItemStatusReadyToPlay;
    HARNESS_AWAIT(failure);
    HARNESS_CHECK(!output.audible && !player.currentSong && !submittedTracks);
    HARNESS_CHECK([[NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] isEqual:@"replacement"]);
    method_exchangeImplementations(load, fixture);
    HARNESS_CHECK([files removeItemAtURL:musicFolder error:nil]);
    NSLog(@"[harness] PASS direct first play, mixed queue, shuffle, controls, Spotify handoff and stale import rejection");
}
