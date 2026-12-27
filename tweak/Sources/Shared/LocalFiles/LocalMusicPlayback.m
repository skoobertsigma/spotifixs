#import "LocalMusicPlayback.h"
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
        [NSClassFromString(@"SPTPlayerTrack") instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)] &&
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

// Spotify's loaded track supplies the URI and physical path together. Edits and guessed tag URIs
// never grant playback, and replacing the imported file invalidates its recorded identity.
@interface SGLocalMusicIdentityObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGLocalMusicIdentityObserver {
    SGLocalMusicObservations *_observations;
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
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!state.isPlaying || state.isLoading || state.position <= 0 || !SGPlayerPlaybackIsLocal()) return;
    NSString *uri = SGURIString(state.track.URI);
    id rawPath = state.track.metadata[@"local_file_path"];
    if (![uri hasPrefix:@"spotify:local:"] || ![rawPath isKindOfClass:NSString.class]) return;
    NSString *path = [rawPath stringByStandardizingPath];
    NSURL *folder = SGLocalAudioFolder();
    NSString *name = path.lastPathComponent;
    if (![[folder URLByAppendingPathComponent:name].path.stringByStandardizingPath isEqual:path]) return;
    SGAccountScope *account = SGAccountScope.current;
    NSDictionary *observation = [_observations captureURI:uri path:path playbackID:state.playbackId session:account
        readIdentity:^{ return SGLocalMusicFileIdentity([NSURL fileURLWithPath:path]); }];
    if (!observation) return;
    // The import registry is device-local. Discard pending work if the player session changes.
    dispatch_async(_queue, ^{
        // A new load can repeat an already verified assignment. Compare on the writer queue
        // so a preceding load's write is visible, before scanning or pruning the import list.
        NSString *version = spotifyVersion();
        if (!SGLocalMusicSupportsVersion(version) || account != SGAccountScope.current) return;
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSDictionary *mappings = [defaults dictionaryForKey:kIdentitiesKey];
        NSDictionary *mapping = @{@"uri": observation[@"uri"], @"identity": observation[@"identity"], @"version": version};
        if ([mapping isEqual:mappings[name]]) return;
        NSSet *names = [NSSet setWithArray:SGLocalAudioImportedNames(folder, defaults)];
        if (![names containsObject:name]) return;
        NSArray *identity = SGLocalMusicFileIdentity([NSURL fileURLWithPath:path]);
        if (![self->_observations verifiedObservation:observation currentIdentity:identity]) return;
        NSMutableDictionary *entries = [mappings mutableCopy] ?: [NSMutableDictionary dictionary];
        for (NSString *old in mappings) if (![names containsObject:old]) [entries removeObjectForKey:old];
        entries[name] = mapping;
        if (account != SGAccountScope.current) return;
        atomic_fetch_add(&sg_mappingRevision, 1);
        [defaults setObject:entries forKey:kIdentitiesKey];
        atomic_fetch_add(&sg_mappingRevision, 1);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"local music: Spotify assigned %@ to %@", uri, name);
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
void SGLocalMusicPlay(NSArray<SGLocalMusicSong *> *songs, BOOL shuffle, void (^done)(NSError *)) {
    prepare(songs, done, ^(SGLocalMusicCommand *request, NSArray<SPTPlayerTrack *> *tracks) {
        SPTPlayerContext *context = [NSClassFromString(@"SPTPlayerContext") contextWithTracks:tracks];
        context.URI = [NSURL URLWithString:@"spotify:local-files"];
        SPTPlayerOptionOverrides *overrides = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
        overrides.shufflingContext = @(shuffle);
        SPTPlayOptions *options = [NSClassFromString(@"SPTPlayOptions") new];
        options.playerOptionsOverride = overrides;
        NSUInteger start = shuffle ? arc4random_uniform((uint32_t)tracks.count) : 0;
        options.skipTo = [[NSClassFromString(@"SPTSkipToTrack") alloc] initWithTrackURI:tracks[start].URI];
        SGLog(@"local music: %@ %lu songs", shuffle ? @"shuffle" : @"play", (unsigned long)tracks.count);
        [request observe:[(id<SGLocalMusicPlayer>)SGPlayer() playContext:context options:options]];
    });
}
void SGLocalMusicQueue(SGLocalMusicSong *song, BOOL next, void (^done)(NSError *)) {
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
        else SGLog(@"local music: missing player observation selectors; browse only");
    });
}
