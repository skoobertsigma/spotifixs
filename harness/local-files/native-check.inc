#import "Shared/AdBlock/Protobuf.h"

// A local index with an intentionally different URI from the editable tags.
// Run through the production transport, protobuf and request lifecycle.
@interface LocalIndexFixture : NSObject
@property (nonatomic, copy) NSDictionary *uris, *paths;
@property (nonatomic, copy) NSString *lateName;
@property (nonatomic) NSUInteger misses, reads;
@property (nonatomic, copy) dispatch_block_t beforeReply;
@end
@implementation LocalIndexFixture
- (id)callSingle:(NSString *)service method:(NSString *)method payload:(NSData *)payload onResponse:(void (^)(NSData *))reply {
    HARNESS_CHECK(!NSThread.isMainThread && [service isEqual:@"spotify.local_files_esperanto.proto.LocalFiles"]);
    NSArray *fields = SGPBParse(payload);
    NSString *request = SGPBText(SGPBFirst(fields, 1));
    HARNESS_CHECK(fields.count == 1 && request.length);
    NSString *result;
    if ([method isEqual:@"GetLocalFileUri"]) {
        self.reads++;
        HARNESS_CHECK(request.isAbsolutePath);
        NSString *filename = request.lastPathComponent.precomposedStringWithCanonicalMapping;
        HARNESS_CHECK([imported containsObject:filename]);
        if ([filename isEqual:self.lateName] && self.misses) self.misses--;
        else result = self.uris[filename];
    } else {
        HARNESS_CHECK([method isEqual:@"GetLocalFilePath"] && [request hasPrefix:@"spotify:local:"]);
        result = self.paths[request];
        if (self.beforeReply) { self.beforeReply(); self.beforeReply = nil; }
    }
    reply(result ? SGPBSerialize(@[SGPBString(1, result)]) : NSData.data);
    return self;
}
- (void)acquire {}
- (void)cancel {}
@end

static void reportNative(ObservationState *state) {
    nativeState = state;
    for (id<SGPlayerStateObserver> observer in localObservers.allObjects)
        if ([observer respondsToSelector:@selector(playerStateDidReport:)]) [observer playerStateDidReport:(id)state];
}

static void pressNativeButton(UIView *root, NSString *identifier) {
    UIControl *button = findControl(root, identifier);
    HARNESS_CHECK(button.enabled && !button.hidden);
    __block UIAction *registered;
    [button enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        if (action && (events & UIControlEventTouchUpInside)) registered = action;
    }];
    HARNESS_CHECK(registered);
    [registered performWithSender:button target:nil];
}

static void checkNativePlayback(void) {
    NSFileManager *files = NSFileManager.defaultManager;
    musicFolder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    HARNESS_CHECK([files createDirectoryAtURL:musicFolder withIntermediateDirectories:YES attributes:nil error:nil]);
    imported = @[@"first.wav", @"été + 2.wav", @"third.wav"];
    HARNESS_CHECK([SGLocalMusicPathKey(@"/private/var/test/e\u0301te\u0301 + 2.wav") isEqual:@"/var/test/été + 2.wav"]);
    HARNESS_CHECK(![SGLocalMusicPathKey(@"Été.wav") isEqual:SGLocalMusicPathKey(@"été.wav")]);
    NSArray *uris = @[@"spotify:local:Artist:Record:One:120", @"spotify:local:Guest:Record:Two:90", @"spotify:local:Artist:Record:Three:115"];
    NSMutableArray<SGLocalMusicSong *> *tracks = [NSMutableArray array];
    NSMutableDictionary *paths = [NSMutableDictionary dictionary];
    for (NSString *name in imported) {
        NSURL *url = [musicFolder URLByAppendingPathComponent:name];
        HARNESS_CHECK([@"fixture" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        SGLocalMusicSong *item = song(name, @{@"album": @"Record", @"artist": @"Band", @"track": @(tracks.count + 1)}, nil);
        item.fileIdentity = SGLocalMusicFileIdentity(url);
        paths[uris[tracks.count]] = url.path.decomposedStringWithCanonicalMapping;
        [tracks addObject:item];
    }
    localObservers = [NSHashTable weakObjectsHashTable];
    nativeSubmissions = 0;
    submittedTracks = nil;
    sg_observationAvailable = YES;
    fixtureVersion = @"9.2.10";
    playbackDefaults = [PlaybackDefaults new];
    LocalIndexFixture *index = [LocalIndexFixture new];
    index.uris = [NSDictionary dictionaryWithObjects:uris forKeys:imported];
    index.paths = paths;
    index.lateName = imported[1];
    index.misses = 1;
    useLocalTransportFixture(index);

    SGLocalMusicIndex *snapshot = [[SGLocalMusicIndex alloc] initWithSongs:tracks];
    SGLocalMusicPage *page = [[SGLocalMusicPage alloc] initWithIndex:snapshot kind:@"album" key:snapshot.albums.firstObject.key];
    UITableView *table = page.tableView;
    table.frame = CGRectMake(0, 0, 390, 844);
    HARNESS_AWAIT([page tableView:table numberOfRowsInSection:0] == 3);
    NSIndexPath *second = [NSIndexPath indexPathForRow:1 inSection:0];
    ObservationState *previous = playbackState(imported[1], uris[1]);
    reportNative(previous);
    [page tableView:table didSelectRowAtIndexPath:second];
    HARNESS_CHECK([[page tableView:table cellForRowAtIndexPath:second].accessoryView.accessibilityIdentifier isEqual:@"local.pending"]);
    [page tableView:table didSelectRowAtIndexPath:second];
    HARNESS_AWAIT(!sg_command || sg_command.acknowledged);
    HARNESS_CHECK(sg_command.acknowledged);
    HARNESS_CHECK(nativeSubmissions == 1 && [submittedTracks isEqual:uris] && [submittedStart.absoluteString isEqual:uris[1]]);
    HARNESS_CHECK(index.reads == 4 && !submittedShuffle.boolValue && !page.navigationItem.titleView);
    reportNative(previous);
    HARNESS_CHECK(sg_command && !sg_command.confirmed);
    ObservationState *loaded = playbackState(imported[1], uris[1]);
    loaded.isLoading = YES;
    reportNative(loaded);
    HARNESS_CHECK(sg_command);
    loaded.isLoading = NO;
    reportNative(loaded);
    HARNESS_CHECK(!sg_command && !playbackDefaults.mappings.count);
    HARNESS_CHECK([[page tableView:table cellForRowAtIndexPath:second].accessoryView.accessibilityIdentifier isEqual:@"local.playing"]);
    loaded.isPaused = YES;
    reportNative(loaded);
    HARNESS_CHECK([[page tableView:table cellForRowAtIndexPath:second].accessoryView.accessibilityIdentifier isEqual:@"local.paused"]);
    reportNative(playbackState(imported[0], uris[0]));
    HARNESS_CHECK(![page tableView:table cellForRowAtIndexPath:second].accessoryView);

    // Already verified third track, with a native state arriving before the
    // task callback. The index may return results in any order.
    tracks.lastObject.playbackURI = uris[2];
    playbackDefaults.mappings = @{imported[2]: @{@"identity": tracks.lastObject.fileIdentity,
        @"uri": uris[2], @"version": fixtureVersion}};
    onSubmit = ^{
        NSUInteger start = [uris indexOfObject:submittedStart.absoluteString];
        HARNESS_CHECK(start != NSNotFound);
        reportNative(playbackState(imported[start], uris[start]));
    };
    pressNativeButton(table.tableHeaderView, @"local.play");
    HARNESS_CHECK(!findControl(table.tableHeaderView, @"local.shuffle").enabled);
    HARNESS_AWAIT(!sg_command);
    HARNESS_CHECK(nativeSubmissions == 2 && [submittedTracks isEqual:uris] && [submittedStart.absoluteString isEqual:uris[0]]);
    pressNativeButton(table.tableHeaderView, @"local.shuffle");
    HARNESS_AWAIT(!sg_command);
    HARNESS_CHECK(nativeSubmissions == 3 && [submittedTracks isEqual:uris] && submittedShuffle.boolValue);
    HARNESS_CHECK(!page.navigationItem.titleView && findControl(table.tableHeaderView, @"local.play").enabled);

    __block NSUInteger completions = 0;
    for (NSNumber *next in @[@YES, @NO]) {
        queuedURI = nil;
        SGLocalMusicQueue(tracks[1], next.boolValue, ^(NSError *error) { HARNESS_CHECK(!error); completions++; });
        HARNESS_AWAIT(!sg_command);
        HARNESS_CHECK(queuedNext == next.boolValue && [queuedURI isEqual:uris[1]]);
    }
    HARNESS_CHECK(completions == 2 && nativeSubmissions == 3);

    // A collision cannot bind a file that Spotify maps to a different path.
    // Remaining tracks keep their order and the selected index is adjusted.
    index.paths = @{uris[0]: paths[uris[1]], uris[1]: paths[uris[1]]};
    __block NSError *failure = nil;
    SGLocalMusicPlay(tracks, NO, 0, ^(NSError *error) { failure = error; });
    HARNESS_AWAIT(failure);
    HARNESS_CHECK(failure.code == SGLocalMusicAmbiguous && nativeSubmissions == 3);
    __block NSArray *skipped;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:SGLocalMusicSkippedSongsNotification
        object:nil queue:nil usingBlock:^(NSNotification *note) { skipped = note.object; }];
    SGLocalMusicPlay(tracks, NO, 1, ^(NSError *error) { HARNESS_CHECK(!error); completions++; });
    HARNESS_AWAIT(!sg_command);
    HARNESS_CHECK((skipped == tracks && [submittedTracks isEqual:@[uris[1], uris[2]]] && [submittedStart.absoluteString isEqual:uris[1]]));
    skipped = nil;
    SGLocalMusicPlay(tracks, YES, 0, ^(NSError *error) { HARNESS_CHECK(!error); completions++; });
    HARNESS_AWAIT(!sg_command);
    HARNESS_CHECK(skipped == tracks && submittedShuffle.boolValue && [submittedTracks containsObject:submittedStart.absoluteString]);
    HARNESS_CHECK(([submittedTracks isEqual:@[uris[1], uris[2]]] && completions == 4));
    [NSNotificationCenter.defaultCenter removeObserver:token];
    index.paths = paths;
    onSubmit = nil;

    remotePlayback = YES;
    SGLocalMusicPlay(tracks, NO, 1, ^(NSError *error) { failure = error; });
    HARNESS_CHECK(failure.code == SGLocalMusicRemote && nativeSubmissions == 5);
    remotePlayback = NO;
    fixtureRefusal = [NSError errorWithDomain:@"com.spotify.SPTPlayer" code:2 userInfo:nil];
    failure = nil;
    SGLocalMusicPlay(@[tracks[1]], NO, 0, ^(NSError *error) { failure = error; });
    HARNESS_AWAIT(failure);
    HARNESS_CHECK(failure == fixtureRefusal && nativeSubmissions == 6);
    fixtureRefusal = nil;

    // No URI fabrication if scanning has not finished. Never alter the file.
    index.uris = @{};
    failure = nil;
    SGLocalMusicPlay(@[tracks[0]], NO, 0, ^(NSError *error) { failure = error; });
    HARNESS_AWAIT(failure);
    HARNESS_CHECK(SGLocalMusicNeedsSettings(failure) && nativeSubmissions == 6);
    index.uris = [NSDictionary dictionaryWithObjects:uris forKeys:imported];
    NSURL *firstURL = [musicFolder URLByAppendingPathComponent:imported.firstObject];
    index.beforeReply = ^{ HARNESS_CHECK([@"replacement" writeToURL:firstURL atomically:YES encoding:NSUTF8StringEncoding error:nil]); };
    failure = nil;
    SGLocalMusicPlay(@[tracks[0]], NO, 0, ^(NSError *error) { failure = error; });
    HARNESS_AWAIT(failure);
    HARNESS_CHECK(nativeSubmissions == 6 && [[NSString stringWithContentsOfURL:firstURL encoding:NSUTF8StringEncoding error:nil] isEqual:@"replacement"]);
    useLocalTransportFixture(nil);
    nativeState = nil;
    localObservers = nil;
    HARNESS_CHECK([files removeItemAtURL:musicFolder error:nil]);
    NSLog(@"[harness] PASS first import, native player confirmation, mixed queue, indicators, shuffle, queue actions and conflict rejection");
}
