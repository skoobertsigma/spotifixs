#import "Shared/QueuePresets/PresetStore.h"
#import "Shared/QueuePresets/PresetPlayback.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/TrackPlayback.h"
#import "../harness-fail.h"

static NSString *const a = @"spotify:track:0000000000000000000001";
static NSString *const b = @"spotify:track:0000000000000000000002";
static SGAccountScope *account;
NSNotificationName const SGAccountDidChange = @"account";
NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"location";

@implementation SGAccountScope
+ (instancetype)current { return account; }
@end

@implementation SPTPlayerTrack
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid {
    if ((self = [super init])) {
        _URI = uri;
        _UID = uid;
        _trackTitle = @"Example";
        _artistName = @"Artist";
        _provider = [uid hasPrefix:@"manual"] ? @"queue" : @"context";
    }
    return self;
}
@end

static SPTPlayerTrack *track(NSString *uri, NSString *uid) {
    return [[SPTPlayerTrack alloc] initWithURI:[NSURL URLWithString:uri] albumURI:nil artistURI:nil andUID:uid];
}

@interface SPTPlayerContext ()
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *tracks;
@end
@implementation SPTPlayerContext
+ (instancetype)contextWithTracks:(NSArray *)tracks {
    SPTPlayerContext *context = [self new];
    context.tracks = tracks;
    return context;
}
@end
@implementation SPTPlayerOptionOverrides
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@implementation SPTPlayOptions @end
@implementation SPTSkipToTrack
- (instancetype)initWithTrackURI:(NSURL *)uri { HARNESS_CHECK([uri.absoluteString isEqual:a]); return [super init]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end
@interface SPTCommandOptions : NSObject
@end
@implementation SPTCommandOptions @end

@interface TestState : NSObject
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *future;
@property (nonatomic, copy) NSString *contextURI, *playbackId;
@property (nonatomic) double position, positionAsOfTimestamp, duration;
@property (nonatomic) BOOL isPaused, isPlaying, isLoading;
@property (nonatomic, strong) SPTPlayerOptions *options;
@end
@implementation TestState @end

@interface Snapshot : NSObject <NSCopying>
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, copy) NSArray *nextTracks;
@end
@implementation Snapshot
- (id)copyWithZone:(NSZone *)zone {
    Snapshot *copy = [Snapshot new];
    copy.track = self.track;
    copy.nextTracks = self.nextTracks;
    return copy;
}
@end

static TestState *state;
static BOOL remote;
static __weak id<SGPlayerStateObserver> observer;
static SPTPlayerContext *context;
static NSUInteger plays, seeks, edits;
static uint64_t serial;

@interface TestPlayer : NSObject
@end
@implementation TestPlayer
- (TestState *)state { return state; }
- (id)playContext:(SPTPlayerContext *)value options:(SPTPlayOptions *)options {
    context = value;
    HARNESS_CHECK([options.playerOptionsOverride.shufflingContext isEqual:@NO]);
    HARNESS_CHECK([options.playerOptionsOverride.repeatingTrack isEqual:@NO]);
    HARNESS_CHECK([options.playerOptionsOverride.repeatingContext isEqual:@NO]);
    plays++;
    return [NSObject new];
}
- (void)seekTo:(double)seconds {
    HARNESS_CHECK(seconds == 12.375);
    seeks++;
}
- (void)fetchQueue:(void (^)(Snapshot *))reply on:(dispatch_queue_t)queue {
    Snapshot *snapshot = [Snapshot new];
    snapshot.track = state.track;
    snapshot.nextTracks = state.future;
    reply(snapshot);
}
- (id)setQueue:(Snapshot *)queue options:(id)options {
    HARNESS_CHECK(queue.track == state.track && options && queue.nextTracks.count == 2);
    edits++;
    state.future = queue.nextTracks;
    return [NSObject new];
}
@end

static TestPlayer *player;
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }
id SGPlayer(void) { return player; }
id<SPTPlayer> SGPublishedPlayer(void) { return (id)player; }
NSString *SGURIString(id value) { return [value isKindOfClass:NSURL.class] ? [value absoluteString] : value; }
SPTPlayerState *SGPlayerState(void) { return (id)state; }
uint64_t SGPlayerPublicationSerial(void) { return serial; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> item) { observer = item; }
BOOL SGCurrentPlayerPublication(SPTPlayerState *snapshot, id<SPTPlayer> *source) {
    *source = (id)player;
    return snapshot == (id)state;
}
static void publish(void) {
    ++serial;
    [observer playerStateDidReport:(id)state];
}

static void storage(NSDictionary *record) {
    NSURL *folder = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    NSURL *one = [folder URLByAppendingPathComponent:@"first.plist"], *two = [folder URLByAppendingPathComponent:@"second.plist"];
    HARNESS_CHECK(!SGPresetRead(nil) && SGPresetWrite(one, nil, record));
    HARNESS_CHECK(!SGPresetRead(two).count && [SGPresetRead(one).firstObject isEqual:record]);
    HARNESS_CHECK(!SGPresetWrite(one, nil, record));
    NSMutableDictionary *copy = [record mutableCopy];
    copy[@"name"] = @"Renamed";
    HARNESS_CHECK(SGPresetWrite(one, record, copy));
    HARNESS_CHECK(!SGPresetWrite(one, record, nil));
    HARNESS_CHECK(SGPresetWrite(one, copy, nil));
    HARNESS_CHECK(!SGPresetRead(one).count);
    for (int i = 0; i < SGPresetLimit; i++) {
        copy[@"id"] = NSUUID.UUID.UUIDString;
        HARNESS_CHECK(SGPresetWrite(one, nil, copy));
    }
    copy[@"id"] = NSUUID.UUID.UUIDString;
    HARNESS_CHECK(!SGPresetWrite(one, nil, copy) && SGPresetRead(one).count == SGPresetLimit);
    copy[@"seconds"] = @(-1);
    HARNESS_CHECK(!SGPresetWrite(two, nil, copy));
    HARNESS_CHECK([@[@"broken"] writeToURL:two error:nil]);
    HARNESS_CHECK(!SGPresetRead(two) && !SGPresetWrite(two, nil, record));
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:folder error:nil]);
}

int main(void) {
    @autoreleasepool {
        account = [SGAccountScope new];
        player = [TestPlayer new];
        state = [TestState new];
        state.duration = 205;
        state.position = 41;
        state.positionAsOfTimestamp = 12.375;
        state.isPaused = YES;
        state.contextURI = @"spotify:internal:spotifyglass";
        state.playbackId = @"previous";
        state.track = track(@"spotify:local:artist:album:title:22", @"local");
        state.future = @[];
        HARNESS_CHECK(!SGPresetCapture((id)state));
        state.track = track(a, @"original");
        SPTPlayerTrack *manual = track(b, @"manual-1");
        state.future = @[manual, NSNull.null, track(@"spotify:delimiter", @"d"), track(@"spotify:local:x", @"l"),
                         track(@"spotify:episode:y", @"e"), track([b stringByAppendingString:@"?x"], @"b2")];
        NSMutableDictionary *record = [SGPresetCapture((id)state) mutableCopy];
        record[@"name"] = @"Trip";
        HARNESS_CHECK(SGPresetValid(record) && [record[@"skipped"] isEqual:@2]);
        HARNESS_CHECK([record[@"seconds"] doubleValue] == 12.375);
        HARNESS_CHECK(([[record[@"songs"] valueForKey:@"uri"] isEqual:@[a,b,b]]));
        storage(record);
        NSMutableArray *longList = [NSMutableArray array];
        for (int i = 0; i < SGPresetUpcomingLimit + 3; ++i) [longList addObject:manual];
        state.future = longList;
        NSDictionary *limited = SGPresetCapture((id)state);
        HARNESS_CHECK([limited[@"songs"] count] == SGPresetUpcomingLimit + 1 && [limited[@"skipped"] isEqual:@3]);
        state.future = @[manual];
        __block NSInteger outcome = -1;
        void (^done)(SGPresetOutcome) = ^(SGPresetOutcome result) { outcome = result; };
        remote = YES;
        SGPresetRestore(record, account, done);
        HARNESS_CHECK(!plays && outcome == SGPresetUnavailable);
        remote = NO;
        outcome = -1;
        SGPresetRestore(record, account, done);
        HARNESS_CHECK(plays == 1 && outcome == -1 && context.tracks.count == 3);
        HARNESS_CHECK(![context.tracks[1].UID isEqual:context.tracks[2].UID]);
        state.isPaused = NO;
        state.isPlaying = YES;
        publish();
        HARNESS_CHECK(!seeks && !edits); // same URI, old occurrence
        state.track = context.tracks.firstObject;
        state.playbackId = @"new";
        state.position = 0;
        state.future = @[manual, context.tracks[1], context.tracks[2]];
        publish();
        HARNESS_CHECK(seeks == 1 && edits == 1 && state.future.count == 2 && outcome == -1);
        state.position = 12.6;
        publish();
        HARNESS_CHECK(outcome == SGPresetRestored && seeks == 1);
        state.future = @[manual];
        outcome = -1;
        SGPresetRestore(record, account, done);
        state.playbackId = @"third";
        state.track = context.tracks.firstObject;
        state.future = @[track(b, @"manual-later"), context.tracks[1], context.tracks[2]];
        publish();
        HARNESS_CHECK(seeks == 2 && edits == 1 && outcome == -1);
        state.track = track(b, @"other");
        publish();
        HARNESS_CHECK(outcome == SGPresetUnconfirmed && seeks == 2 && edits == 1);
        SGPresetRestore(record, account, done);
        account = [SGAccountScope new];
        state.track = context.tracks.firstObject;
        publish();
        HARNESS_CHECK(seeks == 2 && edits == 1);
        puts("PASS Queue Presets storage, limits, capture, repeat occurrences, order, seek and session guards");
    }
    return 0;
}
