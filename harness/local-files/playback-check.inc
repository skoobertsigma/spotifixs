// Exercise the real reporting queue and store with a fixture player, account, import list,
// version and playback defaults. Reusing a state simulates position reports for one load.
#import "../harness-wait.h"
#import "Core/SGCore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalMusicStore.h"

static NSURL *musicFolder;
static NSArray *imported;
static NSUInteger scans, reads, writes, changes;
static dispatch_block_t duringScan, duringWrite;
static SGAccountScope *activeAccount;
@implementation SGAccountScope
+ (instancetype)current { return activeAccount; }
@end
NSURL *SGLocalAudioFolder(void) { return musicFolder; }
NSArray *SGLocalAudioImportedNames(NSURL *folder, NSUserDefaults *defaults) {
    HARNESS_CHECK(!NSThread.isMainThread && [folder isEqual:musicFolder]);
    scans++;
    if (duringScan) { duringScan(); duringScan = nil; }
    return imported;
}
NSNotificationName const SGAccountDidChange = @"fixture.account";
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"fixture.location";
static NSHashTable *localObservers;
static ObservationState *nativeState;
static BOOL remotePlayback;
SPTPlayerState *SGPlayerState(void) { return (id)nativeState; }
BOOL SGPlayerPlaybackIsRemote(void) { return remotePlayback; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (localObservers) [localObservers addObject:observer];
}
static BOOL localPlayback = YES;
BOOL SGPlayerPlaybackIsLocal(void) { return localPlayback; }
NSString *SGURIString(id uri) {
    return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : [uri isKindOfClass:NSString.class] ? uri : nil;
}

// Exercise the real context, selected track, shuffle option and completion callback.
static dispatch_block_t duringTrackCreation;
static BOOL missingQueue;
static NSArray *submittedTracks;
static NSURL *submittedStart;
static NSNumber *submittedShuffle;
static NSString *queuedURI;
static BOOL queuedNext;
static NSError *fixtureRefusal;
static dispatch_block_t onSubmit;
static NSUInteger nativeSubmissions;
@interface CommandFixture : NSObject
@property (nonatomic, strong) NSURL *URI;
@property (nonatomic, copy) NSArray *tracks;
@property (nonatomic, strong) NSNumber *shufflingContext;
@property (nonatomic, strong) CommandFixture *playerOptionsOverride, *skipTo;
@end
@implementation CommandFixture
+ (BOOL)instancesRespondToSelector:(SEL)selector { return YES; }
+ (id)contextWithTracks:(NSArray *)tracks {
    CommandFixture *context = [self new];
    context.tracks = tracks;
    return context;
}
+ (id)playContext:(CommandFixture *)context options:(CommandFixture *)options {
    HARNESS_CHECK(NSThread.isMainThread && [context.URI.absoluteString isEqual:@"spotify:local-files"]);
    submittedTracks = [context.tracks valueForKeyPath:@"URI.absoluteString"];
    submittedStart = options.skipTo.URI;
    submittedShuffle = options.playerOptionsOverride.shufflingContext;
    nativeSubmissions++;
    if (onSubmit) onSubmit();
    return [self new];
}
- (instancetype)initWithPlayer:(id)player { return [super init]; }
- (id)queueTrackPlayNext:(CommandFixture *)track {
    queuedNext = YES;
    queuedURI = track.URI.absoluteString;
    return [CommandFixture new];
}
- (id)queueMultipleTracks:(NSArray<CommandFixture *> *)tracks loggingParams:(id)params {
    HARNESS_CHECK(tracks.count == 1);
    queuedNext = NO;
    queuedURI = tracks.firstObject.URI.absoluteString;
    return [CommandFixture new];
}
- (id)addCallback:(void (^)(id))callback on:(dispatch_queue_t)queue {
    if (!fixtureRefusal) dispatch_async(queue, ^{ callback(nil); });
    return self;
}
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue {
    if (fixtureRefusal) dispatch_async(queue, ^{ callback(fixtureRefusal); });
    return self;
}
- (instancetype)initWithTrackURI:(NSURL *)uri {
    if ((self = [super init])) _URI = uri;
    return self;
}
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid {
    if (!(self = [super init])) return nil;
    HARNESS_CHECK(NSThread.isMainThread && uri);
    _URI = uri;
    if (duringTrackCreation) { duringTrackCreation(); duringTrackCreation = nil; }
    return self;
}
@end
id SGPlayer(void) { return CommandFixture.class; }
static Class fixtureClass(NSString *name) {
    // Keep the automatic observer disabled. The test owns and drains a single writer.
    if (missingQueue && [name isEqual:@"SPTPlayerQueueWrapperImpl"]) return Nil;
    return [name isEqual:@"SPTPlayerState"] ? Nil : CommandFixture.class;
}

static NSString *fixtureVersion = @"9.2.0";
@interface NSBundle (PlaybackCheck)
- (id)fixtureValueForKey:(NSString *)key;
@end
@implementation NSBundle (PlaybackCheck)
- (id)fixtureValueForKey:(NSString *)key { return fixtureVersion; }
@end

@interface PlaybackDefaults : NSUserDefaults
@property (class, readonly) PlaybackDefaults *standardUserDefaults;
@property (nonatomic, copy) NSDictionary *mappings;
@end
static PlaybackDefaults *playbackDefaults;
@implementation PlaybackDefaults
+ (instancetype)standardUserDefaults { return playbackDefaults; }
- (NSDictionary *)dictionaryForKey:(NSString *)key { ++reads; return self.mappings; }
- (void)setObject:(id)value forKey:(NSString *)key {
    HARNESS_CHECK(!NSThread.isMainThread && [key isEqual:@"spotifyglass.localFiles.playbackIdentities"]);
    if (duringWrite) { duringWrite(); duringWrite = nil; }
    ++writes;
    self.mappings = value;
}
@end

static dispatch_queue_t observationQueue;
static void (^duringIdentityRead)(NSURL *);
static NSArray *fixtureIdentity(NSURL *url) {
    if (duringIdentityRead) {
        void (^action)(NSURL *) = duringIdentityRead;
        duringIdentityRead = nil;
        action(url);
    }
    return SGLocalMusicFileIdentity(url);
}
static dispatch_queue_t captureQueue(const char *label, dispatch_queue_attr_t attr) {
    observationQueue = dispatch_queue_create(label, attr);
    return observationQueue;
}
#define dispatch_queue_create captureQueue
#define SGLocalMusicFileIdentity fixtureIdentity
#define NSClassFromString fixtureClass
#define objectForInfoDictionaryKey fixtureValueForKey
#define NSUserDefaults PlaybackDefaults
#import "Shared/LocalFiles/LocalMusicPlayback.m"
#undef NSUserDefaults
#undef objectForInfoDictionaryKey
#undef NSClassFromString
#undef SGLocalMusicFileIdentity
#undef dispatch_queue_create

static ObservationState *playbackState(NSString *name, NSString *uri) {
    ObservationTrack *track = [ObservationTrack new];
    track.URI = uri;
    track.metadata = @{@"local_file_path": [musicFolder URLByAppendingPathComponent:name].path};
    ObservationState *state = [ObservationState new];
    state.track = track;
    state.playbackId = NSUUID.UUID;
    state.isPlaying = YES;
    state.position = 1;
    return state;
}
static void report(SGLocalMusicIdentityObserver *observer, ObservationState *state) {
    [observer playerStateDidReport:(id)state];
    // A marker behind both the worker and its main-queue publication also checks silence on repeats.
    __block BOOL drained = NO;
    dispatch_async(observationQueue, ^{ dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; }); });
    HARNESS_AWAIT(drained);
}
static void reportLoad(SGLocalMusicIdentityObserver *observer, NSString *name, NSString *uri) {
    report(observer, playbackState(name, uri));
}

static BOOL commandAccepts(NSArray *songs) {
    __block BOOL done = NO, accepted = NO;
    sg_observationAvailable = YES;
    prepare(songs, 0, ^(NSError *error) {
        HARNESS_CHECK(NSThread.isMainThread && !done && accepted == !error);
        done = YES;
    }, ^(SGLocalMusicCommand *request, NSArray<SPTPlayerTrack *> *tracks) {
        HARNESS_CHECK(NSThread.isMainThread && tracks.count == songs.count);
        for (NSUInteger i = 0; i < tracks.count; ++i)
            HARNESS_CHECK([[tracks[i].URI absoluteString] isEqual:[songs[i] playbackURI]]);
        accepted = YES;
        [request finish:nil];
    });
    HARNESS_AWAIT(done);
    return accepted;
}

@interface AlbumPlaybackState : ObservationState
@property (nonatomic, copy) NSArray *future;
@end
@implementation AlbumPlaybackState
@end

static void checkAlbumCommand(NSArray *songs, BOOL shuffle, NSUInteger start) {
    submittedTracks = nil;
    submittedStart = nil;
    submittedShuffle = nil;
    __block BOOL finished = NO;
    SGLocalMusicPlay(songs, shuffle, start, ^(NSError *error) {
        HARNESS_CHECK(NSThread.isMainThread && !finished && !error);
        finished = YES;
    });
    HARNESS_AWAIT(finished);
    HARNESS_CHECK([submittedTracks isEqual:[songs valueForKey:@"playbackURI"]]);
    HARNESS_CHECK([submittedShuffle isEqual:@(shuffle)] && [submittedTracks containsObject:submittedStart.absoluteString]);
    if (!shuffle) HARNESS_CHECK([submittedTracks[start] isEqual:submittedStart.absoluteString]);
}

static void checkUpcomingPlayback(NSData *sample) {
    fixtureVersion = @"9.2.10";
    playbackDefaults = [PlaybackDefaults new];
    SGLocalMusicIdentityObserver *observer = [SGLocalMusicIdentityObserver new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id listener = [center addObserverForName:SGLocalMusicPlaybackDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread);
        ++changes;
    }];
    imported = @[@"first.wav", @"second.wav", @"third.wav", @"conflict.wav", @"replaced.wav", @"outside.wav"];
    for (NSString *name in imported) HARNESS_CHECK([sample writeToURL:[musicFolder URLByAppendingPathComponent:name] atomically:YES]);
    NSString *a = @"spotify:local:::first:1", *b = @"spotify:local:::second:1", *c = @"spotify:local:::third:1";
    AlbumPlaybackState *state = [AlbumPlaybackState new];
    state.track = playbackState(imported[0], a).track;
    state.isPlaying = YES;
    state.playbackId = NSUUID.UUID;
    state.position = 1;
    ObservationTrack *outside = playbackState(imported[5], b).track;
    outside.metadata = @{@"local_file_path": @"/another/directory/outside.wav"};
    ObservationTrack *second = playbackState(imported[1], b).track;
    ObservationTrack *third = playbackState(imported[2], c).track;
    state.future = @[NSNull.null, second, third, second, outside,
        playbackState(imported[3], b).track, playbackState(imported[3], c).track,
        playbackState(imported[0], c).track, playbackState(imported[4], @"spotify:track:online").track];
    localPlayback = NO;
    report(observer, state);
    localPlayback = YES;
    HARNESS_CHECK(!scans && !reads && !writes && !changes);
    report(observer, state);
    HARNESS_CHECK(scans == 1 && reads == 1 && writes == 1 && changes == 1);
    NSDictionary *snapshot = playbackDefaults.mappings;
    HARNESS_CHECK(snapshot.count == 3);
    NSMutableArray *album = [NSMutableArray array];
    for (NSUInteger i = 0; i < 3; ++i) {
        NSString *name = imported[i];
        SGLocalMusicSong *item = song(name, @{}, @{});
        item.fileIdentity = SGLocalMusicFileIdentity([musicFolder URLByAppendingPathComponent:name]);
        item.playbackURI = SGLocalMusicVerifiedURI(snapshot, name, item.fileIdentity);
        [album addObject:item];
    }
    HARNESS_CHECK(([[album valueForKey:@"playbackURI"] isEqual:@[a, b, c]]));
    state.position = 2;
    report(observer, state);
    HARNESS_CHECK(scans == 1 && reads == 1 && writes == 1 && changes == 1);

    // A queue update can arrive later in the same load. Neither that update nor a session
    // retry may rebind a replaced file. A queued URI also cannot rewrite an existing assignment.
    NSURL *replaced = [musicFolder URLByAppendingPathComponent:imported[4]];
    state.future = @[playbackState(imported[1], c).track, third, playbackState(imported[4], b).track];
    duringScan = ^{ HARNESS_CHECK([sample writeToURL:replaced atomically:YES]); };
    report(observer, state);
    HARNESS_CHECK(!duringScan && !playbackDefaults.mappings[imported[4]]);
    activeAccount = [SGAccountScope new];
    report(observer, state);
    HARNESS_CHECK(writes == 1 && changes == 1 && [playbackDefaults.mappings isEqual:snapshot]);
    sg_observationAvailable = YES;
    HARNESS_CHECK(SGLocalMusicQueueAvailable());
    missingQueue = YES;
    HARNESS_CHECK(!SGLocalMusicQueueAvailable() && SGLocalMusicPlaybackAvailable());
    checkAlbumCommand(album, NO, 0);
    checkAlbumCommand(album, NO, 1);
    checkAlbumCommand(album, YES, 0);
    submittedTracks = nil;
    __block BOOL refused = NO;
    SGLocalMusicPlay(album, NO, album.count, ^(NSError *error) { refused = error != nil; });
    HARNESS_CHECK(refused && !submittedTracks);
    refused = NO;
    SGLocalMusicQueue(album.firstObject, NO, ^(NSError *error) { refused = error != nil; });
    HARNESS_CHECK(refused);
    [center removeObserver:listener];
    missingQueue = NO;
    activeAccount = nil;
    fixtureVersion = @"9.2.0";
    scans = reads = writes = changes = 0;
    NSLog(@"[harness] PASS upcoming local files, stale assignments, ordered album, selected start and shuffle");
}

static void checkPlaybackMappings(void) {
    NSFileManager *files = NSFileManager.defaultManager;
    musicFolder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    HARNESS_CHECK([files createDirectoryAtURL:musicFolder withIntermediateDirectories:YES attributes:nil error:nil]);
    NSString *a = @"first.wav", *b = @"second.wav", *c = @"renamed.wav";
    NSString *uri = @"spotify:local:::same:1", *other = @"spotify:local:::different:1";
    NSURL *first = [musicFolder URLByAppendingPathComponent:a];
    NSURL *second = [musicFolder URLByAppendingPathComponent:b];
    // One sample of signed 16-bit mono PCM at 8 kHz.
    const uint8_t wave[] = {'R','I','F','F',38,0,0,0,'W','A','V','E','f','m','t',' ',16,0,0,0,
        1,0,1,0,64,31,0,0,128,62,0,0,2,0,16,0,'d','a','t','a',2,0,0,0,0,0};
    NSData *sample = [NSData dataWithBytes:wave length:sizeof(wave)];
    checkUpcomingPlayback(sample);
    imported = @[a, b];
    activeAccount = nil;
    playbackDefaults = [PlaybackDefaults new];
    SGLocalMusicIdentityObserver *observer = [SGLocalMusicIdentityObserver new];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id listener = [center addObserverForName:SGLocalMusicPlaybackDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread && !note.object);
        ++changes;
    }];
    ObservationState *pending = playbackState(a, uri);
    duringScan = ^{ activeAccount = [SGAccountScope new]; };
    report(observer, pending);
    HARNESS_CHECK(scans == 1 && !writes && !changes);
    report(observer, pending);
    HARNESS_CHECK(scans == 2 && writes == 1 && changes == 1);
    NSUInteger resolvedReads = reads;
    report(observer, pending);
    HARNESS_CHECK(reads == resolvedReads);
    reportLoad(observer, a, uri);
    HARNESS_CHECK(scans == 2 && writes == 1 && changes == 1);
    reportLoad(observer, b, uri);
    reportLoad(observer, a, uri);
    HARNESS_CHECK(scans == 3 && writes == 2 && changes == 2);
    NSDictionary *snapshot = SGLocalMusicPlaybackMappings();
    HARNESS_CHECK([SGLocalMusicVerifiedURI(snapshot, a, SGLocalMusicFileIdentity(first)) isEqual:uri]);
    HARNESS_CHECK([SGLocalMusicVerifiedURI(snapshot, b, SGLocalMusicFileIdentity(second)) isEqual:uri]);
    HARNESS_CHECK(!SGLocalMusicVerifiedURI(snapshot, a, SGLocalMusicFileIdentity(second)));
    reportLoad(observer, a, other);
    HARNESS_CHECK(writes == 3 && changes == 3 && [playbackDefaults.mappings[a][@"uri"] isEqual:other]);
    HARNESS_CHECK([files moveItemAtURL:second toURL:[musicFolder URLByAppendingPathComponent:c] error:nil]);
    reportLoad(observer, c, uri); // Spotify saw it before the import list did.
    HARNESS_CHECK(writes == 3 && changes == 3);
    imported = @[a, c];
    reportLoad(observer, c, uri);
    HARNESS_CHECK(writes == 4 && changes == 4 && !playbackDefaults.mappings[b] && playbackDefaults.mappings[a]);
    pending = playbackState(a, uri);
    duringScan = ^{ activeAccount = [SGAccountScope new]; };
    report(observer, pending);
    HARNESS_CHECK(writes == 4 && changes == 4);
    duringScan = ^{ HARNESS_CHECK([sample writeToURL:first atomically:YES]); };
    report(observer, pending);
    HARNESS_CHECK(!duringScan);
    activeAccount = [SGAccountScope new];
    report(observer, pending); // The same load must never claim the replacement in a later session.
    HARNESS_CHECK(writes == 4 && changes == 4 && !SGLocalMusicVerifiedURI(playbackDefaults.mappings, a, SGLocalMusicFileIdentity(first)));
    reportLoad(observer, a, other); // Same name and URI as the saved entry, new physical identity.
    HARNESS_CHECK(writes == 5 && changes == 5);
    fixtureVersion = @"9.2.1";
    HARNESS_CHECK(!SGLocalMusicPlaybackMappings());
    fixtureVersion = @"9.2.0";

    SGLocalMusicStore *store = [SGLocalMusicStore new];
    __block NSUInteger publications = 0;
    id indexed = [center addObserverForName:SGLocalMusicIndexDidChangeNotification object:store queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread);
        ++publications;
    }];
    reads = 0;
    [store reload];
    HARNESS_AWAIT(publications == 1);
    HARNESS_CHECK(reads == 1 && store.index.songs.count == 2);
    NSArray *previous = store.index.songs;
    HARNESS_CHECK(commandAccepts(previous) && reads == 2);
    NSUInteger before = scans;
    reportLoad(observer, a, other);
    HARNESS_CHECK(scans == before && publications == 1 && writes == 5 && changes == 5);
    // Validate c first. Make the real writer reassign a after the batch snapshot, before a is checked.
    ObservationState *reassignment = playbackState(a, uri);
    duringWrite = ^{
        // Another validation starting inside the write must not consume the still-visible old value.
        uint64_t revision;
        HARNESS_CHECK(!validateSongs(previous, &revision, nil, nil));
    };
    duringIdentityRead = ^(NSURL *url) {
        HARNESS_CHECK(!NSThread.isMainThread && [url.lastPathComponent isEqual:c]);
        dispatch_sync(dispatch_get_main_queue(), ^{ [observer playerStateDidReport:(id)reassignment]; });
        dispatch_sync(observationQueue, ^{});
    };
    HARNESS_CHECK(!commandAccepts(previous.reverseObjectEnumerator.allObjects));
    HARNESS_CHECK(!duringIdentityRead && !duringWrite);
    HARNESS_AWAIT(publications == 2);
    HARNESS_CHECK(changes == 6 && [store.index.songs.firstObject.playbackURI isEqual:uri] &&
        [store.index.songs.lastObject.playbackURI isEqual:uri]);
    HARNESS_CHECK(!commandAccepts(previous));
    HARNESS_CHECK(SGLocalFileSaveEdit(uri, @{@"title": @"My title"}, nil, NO));
    HARNESS_AWAIT(publications == 3);
    HARNESS_CHECK([store.index.songs.firstObject.title isEqual:@"My title"]);
    HARNESS_CHECK(SGLocalFileSaveEdit(uri, @{}, nil, NO));
    HARNESS_AWAIT(publications == 4);
    previous = store.index.songs;
    imported = @[a];
    HARNESS_CHECK(!commandAccepts(previous));
    [center postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
    HARNESS_AWAIT(publications == 5);
    HARNESS_CHECK(store.index.songs.count == 1 && [store.index.songs.firstObject.name isEqual:a]);
    // Keep device, inode and size unchanged. The full identity still has to invalidate playback.
    HARNESS_CHECK([files setAttributes:@{NSFileModificationDate: [NSDate dateWithTimeIntervalSince1970:1000000000]}
        ofItemAtPath:first.path error:nil]);
    HARNESS_CHECK(!commandAccepts(store.index.songs));
    reportLoad(observer, a, uri);
    HARNESS_AWAIT(publications == 6);
    HARNESS_CHECK(changes == 7 && commandAccepts(store.index.songs));
    fixtureVersion = @"9.1.90";
    reportLoad(observer, a, uri);
    HARNESS_AWAIT(publications == 7);
    HARNESS_CHECK([playbackDefaults.mappings[a][@"version"] isEqual:fixtureVersion]);
    // A second race occurs after worker validation while the main queue is constructing tracks.
    duringTrackCreation = ^{
        [observer playerStateDidReport:(id)playbackState(a, other)];
        dispatch_sync(observationQueue, ^{});
    };
    HARNESS_CHECK(!commandAccepts(store.index.songs) && !duringTrackCreation);
    HARNESS_AWAIT(publications == 8);
    HARNESS_CHECK([store.index.songs.firstObject.playbackURI isEqual:other] && commandAccepts(store.index.songs));
    duringTrackCreation = ^{ activeAccount = [SGAccountScope new]; };
    HARNESS_CHECK(!commandAccepts(store.index.songs) && !duringTrackCreation);
    HARNESS_CHECK([sample writeToURL:first atomically:YES] && !commandAccepts(store.index.songs));
    [store reload];
    HARNESS_AWAIT(publications == 9);
    NSString *address = store.index.songs.firstObject.metadataURI;
    HARNESS_CHECK(address.length && !store.index.songs.firstObject.playbackURI);
    HARNESS_CHECK(SGLocalFileSaveEdit(address, @{@"album": @"Home demos", @"artist": @"Band"}, nil, NO));
    HARNESS_AWAIT(publications == 10);
    reportLoad(observer, a, other);
    HARNESS_AWAIT(publications == 11);
    HARNESS_CHECK([store.index.albums.firstObject.name isEqual:@"Home demos"] &&
        [store.index.songs.firstObject.metadataURI isEqual:address] && [store.index.songs.firstObject.playbackURI isEqual:other]);
    HARNESS_CHECK(SGLocalFileSaveEdit(address, @{}, nil, NO));
    HARNESS_AWAIT(publications == 12);
    [center removeObserver:indexed];
    [center removeObserver:listener];
    HARNESS_CHECK([files removeItemAtURL:musicFolder error:nil]);
    NSLog(@"[harness] PASS repeat, reassignment during validation and submission, ambiguous URIs, rename, replacement, session retry and index refresh");
}
