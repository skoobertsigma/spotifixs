#import "LocalMusicPlayback.h"
#import "LocalDevicePlayer.h"
#import "LocalMusicStore.h"
#import "LocalAudioImport.h"
#import "Core/SGCore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import <stdatomic.h>

NSNotificationName const SGLocalMusicPlaybackDidChangeNotification = @"spotifyglass.localFiles.playbackDidChange";
static NSString *const kIdentitiesKey = @"spotifyglass.localFiles.playbackIdentities";
static NSTimeInterval const kCommandTimeoutSeconds = 15;
static BOOL sg_observationAvailable;
// The serial observation queue is the only writer. Odd revisions mark a write in progress.
static _Atomic uint64_t sg_mappingRevision;
static NSString *spotifyVersion(void) { return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]; }
static BOOL supported(void) { return SGLocalMusicSupportsVersion(spotifyVersion()); }
@interface SPTPlayerContext : NSObject
+ (instancetype)contextWithTracks:(NSArray *)tracks;
@property (nonatomic, strong) NSURL *URI;
@end
@interface SPTSkipToTrack : NSObject
- (instancetype)initWithTrackURI:(NSURL *)uri;
@end
@interface SPTPlayOptions : NSObject
@property (nonatomic, copy) SPTPlayerOptionOverrides *playerOptionsOverride;
@property (nonatomic, copy) SPTSkipToTrack *skipTo;
@end
@interface SPTPlayerTrack (SGLocalMusicPlayback)
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid;
@end
@interface SPTPlayerState (SGLocalMusicPlayback)
@property (nonatomic, readonly) id playbackId;
@end
@interface SPTPlayerQueueWrapperImpl : NSObject
- (instancetype)initWithPlayer:(id)player;
- (id)queueMultipleTracks:(NSArray *)tracks loggingParams:(id)params;
- (id)queueTrackPlayNext:(SPTPlayerTrack *)track;
@end
@protocol SGLocalMusicPlayer <NSObject>
- (id)playContext:(SPTPlayerContext *)context options:(SPTPlayOptions *)options;
@end
@protocol SGLocalMusicTask <NSObject>
- (id)addCallback:(void (^)(id))callback on:(dispatch_queue_t)queue;
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue;
@end

BOOL SGLocalMusicPlaybackAvailable(void) {
    return supported() && sg_observationAvailable && [SGPlayer() respondsToSelector:@selector(playContext:options:)] &&
        [NSClassFromString(@"SPTPlayerContext") respondsToSelector:@selector(contextWithTracks:)] &&
        [NSClassFromString(@"SPTPlayerContext") instancesRespondToSelector:@selector(setURI:)] &&
        [NSClassFromString(@"SPTSkipToTrack") instancesRespondToSelector:@selector(initWithTrackURI:)] &&
        [NSClassFromString(@"SPTPlayOptions") instancesRespondToSelector:@selector(setSkipTo:)] &&
        [NSClassFromString(@"SPTPlayOptions") instancesRespondToSelector:@selector(setPlayerOptionsOverride:)] &&
        [NSClassFromString(@"SPTPlayerOptionOverrides") instancesRespondToSelector:@selector(setShufflingContext:)] &&
        [NSClassFromString(@"SPTPlayerTrack") instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)];
}
BOOL SGLocalMusicQueueAvailable(void) {
    return SGLocalMusicPlaybackAvailable() &&
        [NSClassFromString(@"SPTPlayerQueueWrapperImpl") instancesRespondToSelector:@selector(initWithPlayer:)] &&
        [NSClassFromString(@"SPTPlayerQueueWrapperImpl") instancesRespondToSelector:@selector(queueMultipleTracks:loggingParams:)] &&
        [NSClassFromString(@"SPTPlayerQueueWrapperImpl") instancesRespondToSelector:@selector(queueTrackPlayNext:)];
}
NSDictionary *SGLocalMusicPlaybackMappings(void) {
    return supported() ? [NSUserDefaults.standardUserDefaults dictionaryForKey:kIdentitiesKey] : nil;
}
NSString *SGLocalMusicVerifiedURI(NSDictionary *mappings, NSString *name, NSArray *identity) {
    NSDictionary *entry = mappings[name];
    if (![entry isKindOfClass:NSDictionary.class] || !SGLocalMusicSupportsVersion(entry[@"version"]) ||
        ![identity isEqual:entry[@"identity"]]) return nil;
    NSString *uri = entry[@"uri"];
    return [uri isKindOfClass:NSString.class] && [uri hasPrefix:@"spotify:local:"] ? uri : nil;
}

// The player must supply both parts of an assignment. A tag match or a file of the same
// name outside Documents is never enough. Queue delimiters need not even be tracks.
static NSString *playerPath(SPTPlayerTrack *track, NSString *uri) {
    if (![uri hasPrefix:@"spotify:local:"] || ![track respondsToSelector:@selector(metadata)]) return nil;
    NSDictionary *metadata = track.metadata;
    id raw = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"local_file_path"] : nil;
    return [raw isKindOfClass:NSString.class] && [raw isAbsolutePath] ? raw : nil;
}

static NSString *localPath(NSString *raw, NSURL *folder) {
    if (!raw) return nil;
    NSString *path = [raw stringByStandardizingPath];
    return [[folder URLByAppendingPathComponent:path.lastPathComponent].path.stringByStandardizingPath isEqual:path] ? path : nil;
}

@interface SGLocalMusicIdentityObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGLocalMusicIdentityObserver {
    SGLocalMusicObservations *_observations;
    NSDictionary<NSString *, SGLocalMusicObservations *> *_upcoming;
    id _lastLoad;
    SGAccountScope *_lastAccount;
    NSString *_currentURI, *_currentPath, *_nextURI;
    NSUInteger _futureCount;
    dispatch_queue_t _queue;
}
- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("spotifyglass.localFiles.playbackIdentity", DISPATCH_QUEUE_SERIAL);
        _observations = [SGLocalMusicObservations new];
        SGAddPlayerStateObserver(self);
    }
    return self;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)captureFuture:(NSArray *)future folder:(NSURL *)folder current:(NSString *)current
             account:(SGAccountScope *)account into:(NSMutableDictionary *)batch {
    NSMutableDictionary<NSString *, NSString *> *uris = [NSMutableDictionary dictionary];
    for (SPTPlayerTrack *track in future) {
        if (![track respondsToSelector:@selector(URI)]) continue;
        NSString *uri = SGURIString(track.URI);
        NSString *path = localPath(playerPath(track, uri), folder);
        if (!path || [path.lastPathComponent isEqual:current]) continue;
        // Refuse conflicting assignments for a single path. Spotify's loaded song wins.
        uris[path] = uris[path] && ![uris[path] isEqual:uri] ? @"" : uri;
    }
    NSMutableDictionary *pending = [NSMutableDictionary dictionary];
    for (NSString *path in uris) {
        NSString *uri = uris[path];
        if (!uri.length) continue;
        // Retain the original identity while this item remains upcoming, including across
        // track advances and account changes. Capture only newly seen paths, before dispatch.
        SGLocalMusicObservations *seen = _upcoming[path] ?: [SGLocalMusicObservations new];
        pending[path] = seen;
        NSDictionary *assignment = [seen captureURI:uri path:path playbackID:uri session:account
            readIdentity:^{ return SGLocalMusicFileIdentity([NSURL fileURLWithPath:path]); }];
        if (assignment) batch[path.lastPathComponent] = assignment;
    }
    _upcoming = pending;
}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!state.isPlaying || state.isLoading || state.position <= 0 || !state.playbackId || !SGPlayerPlaybackIsLocal()) return;
    SGAccountScope *account = SGAccountScope.current;
    NSArray *future = SGPlayerFuture(state);
    id first = future.firstObject;
    NSString *next = [first respondsToSelector:@selector(URI)] ? SGURIString([first URI]) : nil;
    BOOL changed = ![_lastLoad isEqual:state.playbackId] || account != _lastAccount ||
        _futureCount != future.count || !(_nextURI == next || [_nextURI isEqual:next]);
    NSString *uri = SGURIString(state.track.URI);
    NSString *raw = playerPath(state.track, uri);
    // Position reports for the same track need neither a directory lookup nor a queue walk.
    // Accept late metadata or a new path even when Spotify kept the playback ID.
    if (!changed && (_currentURI == uri || [_currentURI isEqual:uri]) &&
        (_currentPath == raw || [_currentPath isEqual:raw])) return;
    _currentURI = [uri copy]; _currentPath = [raw copy];
    NSURL *folder = SGLocalAudioFolder();
    NSString *path = localPath(raw, folder);
    NSString *name = path.lastPathComponent;
    NSDictionary *observation = path ? [_observations captureURI:uri path:path playbackID:state.playbackId session:account
        readIdentity:^{ return SGLocalMusicFileIdentity([NSURL fileURLWithPath:path]); }] : nil;
    if (!observation && !changed) return;
    NSMutableDictionary *batch = [NSMutableDictionary dictionary];
    if (observation) batch[name] = observation;
    if (changed) {
        _lastLoad = state.playbackId; _lastAccount = account;
        _futureCount = future.count; _nextURI = [next copy];
        [self captureFuture:future folder:folder current:name account:account into:batch];
    }
    if (!batch.count) return;
    // The import registry is device-local. Discard pending work if the player session changes.
    dispatch_async(_queue, ^{
        // A new load can repeat an already verified assignment. Compare on the writer queue
        // so a preceding load's write is visible, before scanning or pruning the import list.
        NSString *version = spotifyVersion();
        if (!SGLocalMusicSupportsVersion(version) || account != SGAccountScope.current) return;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSDictionary *mappings = [defaults dictionaryForKey:kIdentitiesKey];
        NSSet *names;
        NSMutableDictionary *updates = [NSMutableDictionary dictionary];
        for (NSString *key in batch) {
            // A queued snapshot may be behind a previously loaded song or a file replacement.
            // Only a fresh load is authoritative enough to change a known mapping.
            if (mappings[key] && ![key isEqual:name]) continue;
            NSDictionary *item = batch[key];
            NSDictionary *mapping = @{@"uri": item[@"uri"], @"identity": item[@"identity"], @"version": version};
            if ([mapping isEqual:mappings[key]]) continue;
            if (!names) names = [NSSet setWithArray:SGLocalAudioImportedNames(folder, defaults)];
            if (![names containsObject:key]) continue;
            NSArray *identity = SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:key]);
            if ([self->_observations verifiedObservation:item currentIdentity:identity]) updates[key] = mapping;
        }
        if (!updates.count || account != SGAccountScope.current) return;
        NSMutableDictionary *entries = [mappings mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *old in mappings) if (![names containsObject:old]) [entries removeObjectForKey:old];
        [entries addEntriesFromDictionary:updates];
        if (account != SGAccountScope.current) return;
        atomic_fetch_add(&sg_mappingRevision, 1);
        [defaults setObject:entries forKey:kIdentitiesKey];
        atomic_fetch_add(&sg_mappingRevision, 1);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"local music: verified %lu player assignments", (unsigned long)updates.count);
            [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicPlaybackDidChangeNotification object:nil];
        });
    });
}
@end

BOOL SGLocalMusicCanPlaySongs(NSArray<SGLocalMusicSong *> *songs) {
    if (!songs.count || !SGLocalMusicPlaybackAvailable()) return NO;
    for (SGLocalMusicSong *song in songs) if (!song.playbackURI.length) return NO;
    return YES;
}
static NSError *unavailable(void) { return [NSError errorWithDomain:@"Retrine.LocalMusic" code:1 userInfo:nil]; }
@interface SGLocalMusicCommand : NSObject
@property (nonatomic, strong) id<SGLocalMusicTask> task;
@property (nonatomic, strong) SPTPlayerQueueWrapperImpl *wrapper;
@property (nonatomic, copy) void (^done)(NSError *);
@property (nonatomic) BOOL finished;
- (void)finish:(NSError *)error;
- (void)observe:(id)task;
@end
static SGLocalMusicCommand *sg_command;
@implementation SGLocalMusicCommand
- (void)finish:(NSError *)error {
    if (self.finished) return;
    self.finished = YES;
    void (^done)(NSError *) = self.done;
    self.done = nil; self.task = nil; self.wrapper = nil;
    sg_command = nil;
    if (error) SGLog(@"local music: command refused %@", error);
    else SGLog(@"local music: command confirmed");
    done(error);
}
- (void)observe:(id)task {
    if (![task respondsToSelector:@selector(addCallback:on:)] || ![task respondsToSelector:@selector(addErrorCallback:on:)]) {
        [self finish:unavailable()]; return;
    }
    self.task = task;
    __weak typeof(self) weakSelf = self;
    [task addCallback:^(id value) { [weakSelf finish:nil]; } on:dispatch_get_main_queue()];
    [task addErrorCallback:^(NSError *error) { [weakSelf finish:error]; } on:dispatch_get_main_queue()];
}
@end

// Always recheck membership and physical identity for a command, even for a known assignment.
static BOOL validateSongs(NSArray<SGLocalMusicSong *> *songs, uint64_t *revision) {
    NSURL *folder = SGLocalAudioFolder();
    NSSet *names = [NSSet setWithArray:SGLocalAudioImportedNames(folder, NSUserDefaults.standardUserDefaults)];
    if (!names.count) return NO;
    *revision = atomic_load(&sg_mappingRevision);
    if (*revision & 1) return NO;
    NSDictionary *mappings = SGLocalMusicPlaybackMappings();
    if (!mappings.count) return NO;
    for (SGLocalMusicSong *song in songs) {
        @autoreleasepool {
            if (![names containsObject:song.name]) return NO;
            NSArray *identity = SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:song.name]);
            if (![identity isEqual:song.fileIdentity] ||
                ![SGLocalMusicVerifiedURI(mappings, song.name, identity) isEqual:song.playbackURI]) return NO;
        }
    }
    return *revision == atomic_load(&sg_mappingRevision);
}

static void prepare(NSArray<SGLocalMusicSong *> *songs, void (^done)(NSError *),
                    void (^submit)(SGLocalMusicCommand *, NSArray<SPTPlayerTrack *> *)) {
    if (!songs.count) { done(nil); return; }
    if (sg_command || !SGLocalMusicCanPlaySongs(songs)) { done(unavailable()); return; }
    SGLocalMusicCommand *request = [SGLocalMusicCommand new];
    request.done = done; sg_command = request;
    SGAccountScope *account = SGAccountScope.current;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        uint64_t revision = 0;
        BOOL valid = validateSongs(songs, &revision);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!valid || account != SGAccountScope.current || !SGLocalMusicPlaybackAvailable()) { [request finish:unavailable()]; return; }
            NSMutableArray *tracks = [NSMutableArray array];
            for (SGLocalMusicSong *song in songs) {
                SPTPlayerTrack *track = [[NSClassFromString(@"SPTPlayerTrack") alloc]
                    initWithURI:[NSURL URLWithString:song.playbackURI] albumURI:nil artistURI:nil andUID:nil];
                if (!track) { [request finish:unavailable()]; return; }
                [tracks addObject:track];
            }
            // A reassignment can also land while the main queue is waiting or building tracks.
            if (account != SGAccountScope.current || revision != atomic_load(&sg_mappingRevision)) {
                [request finish:unavailable()]; return;
            }
            submit(request, tracks);
            if (request.finished) return;
            __weak SGLocalMusicCommand *weakRequest = request;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kCommandTimeoutSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakRequest finish:unavailable()];
            });
        });
    });
}
void SGLocalMusicPlay(NSArray<SGLocalMusicSong *> *songs, BOOL shuffle, NSUInteger startIndex, void (^done)(NSError *)) {
    if (!songs.count || (!shuffle && startIndex >= songs.count) || sg_command) { done(unavailable()); return; }
    // Play mixed selections as a single queue. Spotify's skipTo cannot disambiguate duplicate URIs.
    if (!SGLocalMusicCanPlaySongs(songs) || [NSSet setWithArray:[songs valueForKey:@"playbackURI"]].count != songs.count) {
        [SGLocalDevicePlayer.sharedPlayer playSongs:songs shuffle:shuffle start:startIndex done:done];
        return;
    }
    prepare(songs, done, ^(SGLocalMusicCommand *request, NSArray<SPTPlayerTrack *> *tracks) {
        SPTPlayerContext *context = [NSClassFromString(@"SPTPlayerContext") contextWithTracks:tracks];
        context.URI = [NSURL URLWithString:@"spotify:local-files"];
        SPTPlayerOptionOverrides *overrides = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
        overrides.shufflingContext = @(shuffle);
        SPTPlayOptions *options = [NSClassFromString(@"SPTPlayOptions") new];
        options.playerOptionsOverride = overrides;
        NSUInteger start = shuffle ? arc4random_uniform((uint32_t)tracks.count) : startIndex;
        SPTSkipToTrack *skip = [[NSClassFromString(@"SPTSkipToTrack") alloc] initWithTrackURI:tracks[start].URI];
        if (!context || !options || !overrides || !skip) { [request finish:unavailable()]; return; }
        options.skipTo = skip;
        [SGLocalDevicePlayer.sharedPlayer stop];
        SGLog(@"local music: %@ %lu songs", shuffle ? @"shuffle" : @"play", (unsigned long)tracks.count);
        [request observe:[(id<SGLocalMusicPlayer>)SGPlayer() playContext:context options:options]];
    });
}
void SGLocalMusicQueue(SGLocalMusicSong *song, BOOL next, void (^done)(NSError *)) {
    if (song && SGLocalDevicePlayer.sharedPlayer.currentSong) {
        [SGLocalDevicePlayer.sharedPlayer enqueue:song next:next];
        done(nil);
        return;
    }
    if (!SGLocalMusicQueueAvailable()) { done(unavailable()); return; }
    prepare(song ? @[song] : @[], done, ^(SGLocalMusicCommand *request, NSArray<SPTPlayerTrack *> *tracks) {
        request.wrapper = [[NSClassFromString(@"SPTPlayerQueueWrapperImpl") alloc] initWithPlayer:SGPlayer()];
        SGLog(@"local music: %@ %@", next ? @"play next" : @"add to queue", song.playbackURI);
        [request observe:next ? [request.wrapper queueTrackPlayNext:tracks.firstObject]
            : [request.wrapper queueMultipleTracks:tracks loggingParams:nil]];
    });
}
__attribute__((constructor)) static void localMusicPlayback(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static __unused SGLocalMusicIdentityObserver *observer;
        if (!supported()) return;
        sg_observationAvailable = SGLocalMusicObservationContract(NSClassFromString(@"SPTPlayerState"), NSClassFromString(@"SPTPlayerTrack"));
        if (sg_observationAvailable) observer = [SGLocalMusicIdentityObserver new];
        else SGLog(@"local music: missing player observation selectors; using device playback");
    });
}
