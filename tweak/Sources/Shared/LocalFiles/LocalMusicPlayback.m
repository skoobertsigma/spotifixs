#import "LocalMusicPlayback.h"
#import "LocalMusicResolver.h"
#import "LocalMusicStore.h"
#import "LocalAudioImport.h"
#import "Core/SGCore.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import <stdatomic.h>

NSNotificationName const SGLocalMusicPlaybackDidChangeNotification = @"spotifyglass.localFiles.playbackDidChange";
NSNotificationName const SGLocalMusicSkippedSongsNotification = @"spotifyglass.localFiles.skippedSongs";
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
    NSString *expected = [folder URLByAppendingPathComponent:path.lastPathComponent].path.stringByStandardizingPath;
    return [SGLocalMusicPathKey(expected) isEqual:SGLocalMusicPathKey(path)] ? path : nil;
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
            NSString *registered = [names member:key];
            if (!registered) {
                NSString *normalized = SGLocalMusicPathKey(key);
                for (NSString *candidate in names) {
                    if (![SGLocalMusicPathKey(candidate) isEqual:normalized]) continue;
                    if (registered) { registered = nil; break; }
                    registered = candidate;
                }
                if (!registered || (mappings[registered] && ![key isEqual:name]) || [mapping isEqual:mappings[registered]]) continue;
            }
            NSArray *identity = SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:registered]);
            if ([self->_observations verifiedObservation:item currentIdentity:identity]) updates[registered] = mapping;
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
    for (SGLocalMusicSong *song in songs) if (!song.fileIdentity.count || !song.name.length) return NO;
    return YES;
}

static NSError *musicError(SGLocalMusicError code) {
    return [NSError errorWithDomain:@"Retrine.LocalMusic" code:code userInfo:nil];
}
static NSError *unavailable(void) { return musicError(SGLocalMusicUnavailable); }

@interface SGLocalMusicCommand : NSObject <SGPlayerStateObserver>
@property (nonatomic, strong) id<SGLocalMusicTask> task;
@property (nonatomic, strong) SPTPlayerQueueWrapperImpl *wrapper;
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) void (^done)(NSError *);
@property (nonatomic, copy) dispatch_block_t cancelResolution;
@property (nonatomic, strong) NSArray *partialSelection;
@property (nonatomic, copy) NSString *expectedURI;
@property (nonatomic, strong) SGLocalMusicSong *startSong;
@property (nonatomic, strong) id previousLoad;
@property (nonatomic) NSUInteger start;
@property (nonatomic) BOOL finished, acknowledged, confirmed;
- (void)finish:(NSError *)error;
- (void)observe:(id)task;
@end
static SGLocalMusicCommand *sg_command;
@implementation SGLocalMusicCommand
- (void)finish:(NSError *)error {
    if (self.finished) return;
    self.finished = YES;
    if (self.cancelResolution) self.cancelResolution();
    self.cancelResolution = nil;
    void (^done)(NSError *) = self.done;
    self.done = nil; self.task = nil; self.wrapper = nil;
    sg_command = nil;
    if (self.account != SGAccountScope.current) {
        done([NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]); return;
    }
    if (error) SGLog(@"local music: command refused (%@ %ld)", error.domain, (long)error.code);
    else SGLog(@"local music: command confirmed");
    done(error);
    if (!error && self.partialSelection)
        [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicSkippedSongsNotification object:self.partialSelection];
}
- (void)changedAccount { [self finish:unavailable()]; }
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (self.finished || !self.expectedURI || self.confirmed || !state.isPlaying || state.isPaused || state.isLoading ||
        !state.playbackId || [self.previousLoad isEqual:state.playbackId] ||
        ![self.expectedURI isEqual:SGURIString(state.track.URI)]) return;
    if (SGPlayerPlaybackIsRemote()) { [self finish:musicError(SGLocalMusicRemote)]; return; }
    // The index already verified both directions. A playback path, when present,
    // must still agree. It can arrive later than the first playing report.
    NSString *path = playerPath(state.track, self.expectedURI);
    if (path && ![SGLocalMusicPathKey(localPath(path, SGLocalAudioFolder()).lastPathComponent)
                    isEqual:SGLocalMusicPathKey(self.startSong.name)]) {
        [self finish:musicError(SGLocalMusicAmbiguous)];
        return;
    }
    self.confirmed = YES;
    if (self.acknowledged) [self finish:nil];
}
- (void)observe:(id)task {
    if (self.finished) return;
    if (![task respondsToSelector:@selector(addCallback:on:)] || ![task respondsToSelector:@selector(addErrorCallback:on:)]) {
        [self finish:unavailable()]; return;
    }
    self.task = task;
    __weak typeof(self) weakSelf = self;
    [task addCallback:^(id value) {
        SGLocalMusicCommand *command = weakSelf;
        command.acknowledged = YES;
        if (!command.expectedURI || command.confirmed) [command finish:nil];
    } on:dispatch_get_main_queue()];
    [task addErrorCallback:^(NSError *error) { [weakSelf finish:error ?: unavailable()]; } on:dispatch_get_main_queue()];
}
@end

// Import membership, physical identity and prior assignments are checked before
// asking Spotify about a path and again after the last asynchronous answer.
static BOOL validateSongs(NSArray<SGLocalMusicSong *> *songs, uint64_t *revision,
                          NSMutableDictionary *known, NSDictionary *resolved) {
    NSURL *folder = SGLocalAudioFolder();
    NSSet *names = [NSSet setWithArray:SGLocalAudioImportedNames(folder, NSUserDefaults.standardUserDefaults)];
    if (!names.count) return NO;
    *revision = atomic_load(&sg_mappingRevision);
    if (*revision & 1) return NO;
    NSDictionary *mappings = SGLocalMusicPlaybackMappings();
    NSCountedSet *uses = [NSCountedSet new];
    if (known) for (NSString *name in mappings) {
        id entry = mappings[name];
        if (![entry isKindOfClass:NSDictionary.class] || ![names containsObject:name]) continue;
        NSString *uri = SGLocalMusicVerifiedURI(mappings, name, entry[@"identity"]);
        if (uri) [uses addObject:uri];
    }
    for (SGLocalMusicSong *song in songs) {
        @autoreleasepool {
            if (![names containsObject:song.name]) return NO;
            NSArray *identity = SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:song.name]);
            if (![identity isEqual:song.fileIdentity]) return NO;
            NSString *verified = SGLocalMusicVerifiedURI(mappings, song.name, identity);
            if (song.playbackURI && ![verified isEqual:song.playbackURI]) return NO;
            if (resolved[song.name] && verified && ![verified isEqual:resolved[song.name]]) return NO;
            // Spotify may assign two imports the same URI. Do not guess which
            // copy the player will load, even in a filtered view of one of them.
            if (known && verified && [uses countForObject:verified] == 1) known[song.name] = verified;
        }
    }
    return *revision == atomic_load(&sg_mappingRevision);
}

typedef void (^SGLocalSubmit)(SGLocalMusicCommand *, NSArray<SPTPlayerTrack *> *);

static BOOL currentCommand(SGLocalMusicCommand *request) {
    if (request.finished) return NO;
    if (request.account != SGAccountScope.current || !SGLocalMusicPlaybackAvailable()) {
        [request finish:unavailable()]; return NO;
    }
    if (SGPlayerPlaybackIsRemote()) { [request finish:musicError(SGLocalMusicRemote)]; return NO; }
    return YES;
}

static void submitSongs(SGLocalMusicCommand *request, NSArray<SGLocalMusicSong *> *songs, NSUInteger selected,
                        NSDictionary *uris, NSSet *conflicts, uint64_t revision, SGLocalSubmit submit) {
    if (!currentCommand(request)) return;
    // Shuffle chooses from verified tracks only. An explicit tap must always
    // play that exact file, even if the rest of the album is already ready.
    SGLocalMusicSong *chosen = selected == NSNotFound ? nil : songs[selected];
    if (chosen && !uris[chosen.name]) {
        [request finish:musicError([conflicts containsObject:chosen.name] ? SGLocalMusicAmbiguous : SGLocalMusicIndexing)];
        return;
    }
    NSMutableArray *tracks = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (SGLocalMusicSong *song in songs) {
        NSString *uri = uris[song.name];
        if (!uri) continue;
        if ([seen containsObject:uri]) { [request finish:musicError(SGLocalMusicAmbiguous)]; return; }
        [seen addObject:uri];
        SPTPlayerTrack *track = [[NSClassFromString(@"SPTPlayerTrack") alloc]
            initWithURI:[NSURL URLWithString:uri] albumURI:nil artistURI:nil andUID:nil];
        if (!track) { [request finish:unavailable()]; return; }
        if (song == chosen || (!chosen && arc4random_uniform((uint32_t)tracks.count + 1) == 0)) {
            request.start = tracks.count;
            request.startSong = song;
        }
        [tracks addObject:track];
    }
    if (!tracks.count) {
        [request finish:musicError(conflicts.count ? SGLocalMusicAmbiguous : SGLocalMusicIndexing)];
        return;
    }
    if (tracks.count != songs.count) request.partialSelection = songs;
    if (!currentCommand(request)) return;
    if (revision != atomic_load(&sg_mappingRevision)) { [request finish:unavailable()]; return; }
    submit(request, tracks);
}

static void prepare(NSArray<SGLocalMusicSong *> *songs, NSUInteger selected, void (^done)(NSError *), SGLocalSubmit submit) {
    if (sg_command || (selected != NSNotFound && selected >= songs.count) || !SGLocalMusicCanPlaySongs(songs)) {
        done(unavailable()); return;
    }
    if (SGPlayerPlaybackIsRemote()) { done(musicError(SGLocalMusicRemote)); return; }
    SGLocalMusicCommand *request = [SGLocalMusicCommand new];
    request.account = SGAccountScope.current;
    request.done = done;
    sg_command = request;
    [NSNotificationCenter.defaultCenter addObserver:request selector:@selector(changedAccount) name:SGAccountDidChange object:nil];
    __weak SGLocalMusicCommand *weakRequest = request;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kCommandTimeoutSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGLocalMusicCommand *pending = weakRequest;
        [pending finish:pending.expectedURI && pending.acknowledged ? musicError(SGLocalMusicIndexing) : unavailable()];
    });
    dispatch_queue_t worker = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    dispatch_async(worker, ^{
        uint64_t revision = 0;
        NSMutableDictionary *known = [NSMutableDictionary dictionary];
        BOOL valid = validateSongs(songs, &revision, known, nil);
        NSURL *folder = SGLocalAudioFolder();
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!currentCommand(request)) return;
            if (!valid || revision != atomic_load(&sg_mappingRevision)) { [request finish:unavailable()]; return; }
            if (known.count == songs.count) {
                submitSongs(request, songs, selected, known, nil, revision, submit);
                return;
            }
            // Resolve the tapped track first. Preserve the original order in the
            // context even if asynchronous replies arrive out of order.
            NSMutableArray *ordered = [songs mutableCopy];
            if (selected != NSNotFound) [ordered exchangeObjectAtIndex:0 withObjectAtIndex:selected];
            request.cancelResolution = SGLocalMusicResolve(ordered, folder, known, ^(NSDictionary *uris, NSSet *conflicts) {
                request.cancelResolution = nil;
                if (!currentCommand(request)) return;
                dispatch_async(worker, ^{
                    uint64_t fresh = 0;
                    BOOL checked = validateSongs(songs, &fresh, nil, uris);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (!checked) { [request finish:unavailable()]; return; }
                        submitSongs(request, songs, selected, uris, conflicts, fresh, submit);
                    });
                });
            });
        });
    });
}

void SGLocalMusicPlay(NSArray<SGLocalMusicSong *> *songs, BOOL shuffle, NSUInteger startIndex, void (^done)(NSError *)) {
    if (!songs.count || (!shuffle && startIndex >= songs.count)) { done(unavailable()); return; }
    NSUInteger selected = shuffle ? NSNotFound : startIndex;
    prepare(songs, selected, done, ^(SGLocalMusicCommand *request, NSArray<SPTPlayerTrack *> *tracks) {
        SPTPlayerContext *context = [NSClassFromString(@"SPTPlayerContext") contextWithTracks:tracks];
        context.URI = [NSURL URLWithString:@"spotify:local-files"];
        SPTPlayerOptionOverrides *overrides = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
        overrides.shufflingContext = @(shuffle);
        SPTPlayOptions *options = [NSClassFromString(@"SPTPlayOptions") new];
        options.playerOptionsOverride = overrides;
        NSURL *start = tracks[request.start].URI;
        SPTSkipToTrack *skip = [[NSClassFromString(@"SPTSkipToTrack") alloc] initWithTrackURI:start];
        if (!context || !options || !overrides || !skip) { [request finish:unavailable()]; return; }
        options.skipTo = skip;
        if (!request.startSong.playbackURI) {
            request.expectedURI = start.absoluteString;
            request.previousLoad = SGPlayerState().playbackId;
            SGAddPlayerStateObserver(request);
        }
        SGLog(@"local music: native %@ %lu songs", shuffle ? @"shuffle" : @"play", (unsigned long)tracks.count);
        [request observe:[(id<SGLocalMusicPlayer>)SGPlayer() playContext:context options:options]];
    });
}

void SGLocalMusicQueue(SGLocalMusicSong *song, BOOL next, void (^done)(NSError *)) {
    if (!song || !SGLocalMusicQueueAvailable()) { done(unavailable()); return; }
    prepare(@[song], 0, done, ^(SGLocalMusicCommand *request, NSArray<SPTPlayerTrack *> *tracks) {
        if (!SGLocalMusicQueueAvailable()) { [request finish:unavailable()]; return; }
        request.wrapper = [[NSClassFromString(@"SPTPlayerQueueWrapperImpl") alloc] initWithPlayer:SGPlayer()];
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
        else SGLog(@"local music: missing player observation selectors");
    });
}
