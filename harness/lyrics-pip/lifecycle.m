// Compile the real engine, replacing only its system PiP transport. No real PiP/audio session starts.
#import "tests.h"
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>
#import "../dispatch-clock.h"
#import "Shared/LyricsPiP/LyricsPiPText.h"
#import "Shared/Lyrics/KaraokeTiming.h"
static NSUInteger selections;
static SGKaraokeLeadInterval countedLead(NSArray *lines, NSInteger ms) { selections++; return SGKaraokePublishedInterval(lines, ms); }
#define SGKaraokePublishedInterval countedLead
#import "Shared/LyricsPiP/LyricsPiPText.m"
#undef SGKaraokePublishedInterval
static NSUInteger timebaseTimeSets, timebaseRateSets;
static BOOL controlledPiPClock;
static CMTime controlledPiPTime;
static CMTime countedTimebaseGetTime(CMTimebaseRef tb) {
    return controlledPiPClock ? controlledPiPTime : CMTimebaseGetTime(tb);
}
static OSStatus countedTimebaseSetTime(CMTimebaseRef tb, CMTime time) {
    timebaseTimeSets++;
    if (controlledPiPClock) controlledPiPTime = time;
    return CMTimebaseSetTime(tb, time);
}
static OSStatus countedTimebaseSetRate(CMTimebaseRef tb, Float64 rate) {
    timebaseRateSets++;
    return CMTimebaseSetRate(tb, rate);
}
#define CMTimebaseGetTime countedTimebaseGetTime
#define CMTimebaseSetTime countedTimebaseSetTime
#define CMTimebaseSetRate countedTimebaseSetRate
#define dispatch_time HarnessTime
#define dispatch_after HarnessAfter
#import "../../tweak/Sources/Shared/LyricsPiP/LyricsPiP.m"
#undef dispatch_after
#undef dispatch_time
#undef CMTimebaseSetRate
#undef CMTimebaseSetTime
#undef CMTimebaseGetTime

static NSTimer *boundaryTimer;
static double wallSeconds, nextFire, repeatSeconds;
static NSUInteger boundaryFires, boundaryArms;
static IMP makeTimer;
static NSTimer *drivenTimer(id cls, SEL cmd, double interval, BOOL repeats, void (^block)(NSTimer *)) {
    NSTimer *timer = ((id (*)(id,SEL,double,BOOL,id))makeTimer)(cls,cmd,interval,repeats,block);
    timer.fireDate = NSDate.distantFuture;
    boundaryTimer = timer;
    boundaryArms++;
    nextFire = wallSeconds + interval;
    repeatSeconds = repeats ? interval : 0;
    return timer;
}
static void advanceBoundary(double seconds) {
    wallSeconds += seconds;
    while (boundaryTimer.valid && nextFire <= wallSeconds) {
        boundaryFires++;
        nextFire = repeatSeconds ? nextFire + repeatSeconds : INFINITY;
        [boundaryTimer fire];
    }
}

static BOOL paused = YES, loading;
static double testSpeed = 1;
static NSNumber *testBuffering; // nil simulates Spotify versions without the selector
static BOOL beforeFirstReport;
static NSInteger testDelay;
static BOOL loadFailed;
static NSString *retriedTrack;
BOOL SGLyricsLoadFailed(NSString *track) { return loadFailed; }
void SGLyricsRetry(NSString *track) { retriedTrack = track; }
static NSInteger requestedSeek;
static NSArray<SGKaraokeLine *> *testLines;
@interface CountedSourceWord : SGKaraokeWord
@property NSUInteger textReads;
@end
@implementation CountedSourceWord
- (NSString *)text { self.textReads++; return super.text; }
@end
static NSUInteger translationReads, pronunciationReads;
static NSMutableArray<void (^)(void)> *heldTranslationLoads;
static BOOL rulePresent, ruleTranslation, rulePronunciation;
@implementation SPTPlayerTrack
- (id)URI { return SGTestTrackURI(); }
@end
@implementation SPTPlayerState
@dynamic isBuffering;
- (SPTPlayerTrack *)track { return [SPTPlayerTrack new]; }
- (BOOL)isPlaying { return !paused && !loading; }
- (BOOL)isPaused { return paused; }
- (BOOL)isLoading { return loading; }
- (double)duration { return 180; }
- (double)playbackSpeed { return testSpeed; }
@end
@interface TestBufferingState : SPTPlayerState
@end
@implementation TestBufferingState
- (BOOL)isBuffering { return testBuffering.boolValue; }
@end
// The first player can still answer -state after a different player takes over the same track.
@interface TestRetainedState : SPTPlayerState
@property (nonatomic) BOOL stalled;
@end
@implementation TestRetainedState
- (BOOL)isPlaying { return YES; }
- (BOOL)isPaused { return NO; }
- (BOOL)isLoading { return NO; }
- (BOOL)isBuffering { return _stalled; }
- (double)playbackSpeed { return 1; }
@end
@interface TestPlayer : NSObject
@property (nonatomic) NSUInteger pauses, resumes;
@property (nonatomic, strong) TestRetainedState *retainedState;
@end
@implementation TestPlayer
- (SPTPlayerState *)state { return _retainedState ?: SGPlayerState(); }
- (id)pause:(id)options { _pauses++; paused = YES; return nil; }
- (id)resume:(id)options { _resumes++; paused = NO; return nil; }
@end
static TestPlayer *player;
static NSInteger position = 1500;
static NSString *credit = @"Spicy Lyrics · Maker · Uploader https://example.org/credit";
NSString *SGURIString(id uri) { return [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : uri; }
SPTPlayerState *SGPlayerState(void) {
    if (beforeFirstReport) return nil;
    return testBuffering ? [TestBufferingState new] : [SPTPlayerState new];
}
void SGAddPlayerStateObserver(id observer) {}
NSString *SGKaraokePlayingTrack(void) {
    return [SGTestTrackURI() hasPrefix:@"spotify:track:"] ? [SGTestTrackURI() substringFromIndex:14] : SGTestTrackURI();
}
id SGKaraokePlayer(void) { return player; }
static NSUInteger clockReads;
NSInteger SGKaraokePositionMs(void) { clockReads++; return position; }
NSInteger SGKaraokeDelayMs(void) { return testDelay; }
void SGKaraokeSeek(NSInteger ms) { requestedSeek = ms; loading = YES; }
NSArray *SGKaraokeLinesForTrack(NSString *track) { return testLines; }
static NSUInteger lyricsRequests;
static NSString *lastRequestedTrack;
void SGKaraokeRequestLyrics(NSString *track) { lyricsRequests++; lastRequestedTrack = track; }
static NSString *translationLanguage = @"en";
NSString *SGLyricsGeminiLanguage(void) { return translationLanguage; }
void SGLyricsSyncSavedTranslation(NSString *track, NSString *language, NSArray<SGKaraokeLine *> *lines) {
    translationReads++;
    for (SGKaraokeLine *line in lines) if (!line.translation.length) line.translation = @"Saved translation";
}
void SGLyricsLoadTranslation(NSString *track, NSString *language, NSArray<SGKaraokeLine *> *lines,
                             BOOL (^current)(void), void (^done)(void)) {
    void (^load)(void) = ^{
        if (!current()) return;
        SGLyricsSyncSavedTranslation(track, language, lines);
        done();
    };
    if (heldTranslationLoads) [heldTranslationLoads addObject:[load copy]];
    else dispatch_async(dispatch_get_main_queue(), load);
}
NSDictionary *SGLyricsAIValues(NSString *kind, NSString *track, NSString *notation) {
    pronunciationReads++;
    return @{@"Original": @"Saved pronunciation"};
}
NSString *SGLyricsSongLanguage(NSString *track, NSArray *lines) { return @"ko"; }
BOOL SGLyricsLanguageRule(NSString *language, BOOL *translation, BOOL *pronunciation) {
    if (!rulePresent) return NO;
    *translation = ruleTranslation; *pronunciation = rulePronunciation; return YES;
}
NSNotificationName const SGLyricsTranslationSavedNotification = @"test.translation.saved";
NSNotificationName const SGLyricsTranslationsDidChangeNotification = @"test.translation.changed";
NSNotificationName const SGLyricsAIResultDidChangeNotification = @"test.ai.saved";
NSNotificationName const SGLyricsLanguageDidChangeNotification = @"test.language";
NSString *SGLyricsCreditFor(NSString *track) { return credit; }
NSArray *SGLyricsCreditLinks(NSString *text) { return @[]; }
void SGLyricsOpenCreditLinks(NSArray *links, UIView *from) {}
NSNotificationName const SGKaraokeLinesKeptNotification = @"test.lines";
NSNotificationName const SGKaraokeLookupReadyNotification = @"test.lookupReady";
NSNotificationName const SGLyricsOffsetsDidChangeNotification = @"test.offset";
NSNotificationName const SGPlayerSpeedDidChangeNotification = @"test.speed";
NSNotificationName const SGLyricsDidReloadNotification = @"test.reload";
NSNotificationName const SGNowPlayingInfoDidChangeNotification = @"test.artwork";
NSString *SGL(NSString *key, NSString *english) { return english; }
NSBundle *SGResourceBundle(void) { return nil; }
BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key]; return value ? [value boolValue] : fallback;
}
BOOL SGEnabled(NSString *key) { return SGFlag(key, YES); }
void SGPresentDark(UIViewController *controller) {}
// SGPageStyle's accent preferences are not part of the PiP transport fixture.
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
BOOL SGRedesignedUI(void) { return NO; }

static NSUInteger alerts;
static UIAlertAction *lyricsRetry;
static UIAlertController *retryAlert;
@interface TestPresenter : UIViewController
@end
@implementation TestPresenter
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    if ([controller isKindOfClass:UIAlertController.class]) {
        UIAlertController *alert = (id)controller;
        if ([alert.title isEqual:@"Couldn't load lyrics · Retry"]) {
            retryAlert = alert;
            lyricsRetry = alert.actions.firstObject;
            return;
        }
        SGTestAssert([alert.title isEqual:@"Picture in Picture lyrics"] &&
            [alert.message isEqual:@"Turn on lyrics in Spotifix settings, under Picture in Picture, then restart Spotify."],
            [NSString stringWithFormat:@"disabled tap gives exact activation and restart guidance (got %@: %@)", alert.title, alert.message]);
        alerts++;
    }
    if (completion) completion();
}
@end
static TestPresenter *presenter;
UIViewController *SGTopController(void) { return presenter; }
// The engine needs only window identity and a presenter; creating a real UIWindow would require
// NSApplication/UIApplicationMain and turn this host-only lifecycle check into an application run.
@interface TestWindow : NSObject
@end
@implementation TestWindow
- (UIViewController *)rootViewController { return presenter; }
@end
static TestWindow *window;
@interface TestSource : UIView
@end
@implementation TestSource
- (UIWindow *)window { return (id)window; }
@end
UIView *SGTestSourceView(void) { return [TestSource new]; }
NSUInteger SGTestDisabledAlerts(void) { return alerts; }

@interface TestPiP : NSObject
@property (nonatomic, getter=isPictureInPicturePossible) BOOL pictureInPicturePossible;
@property (nonatomic, strong) id contentSource;
@property (nonatomic) NSUInteger starts, stops, invalidations;
@end
@implementation TestPiP
- (void)startPictureInPicture { _starts++; }
- (void)stopPictureInPicture { _stops++; }
- (void)invalidatePlaybackState { _invalidations++; }
@end

@interface TestLayer : AVSampleBufferDisplayLayer
@property (nonatomic) NSUInteger frames, flushes;
@property (nonatomic) CGSize raster;
@property (nonatomic, copy) NSData *pixels;
@property (nonatomic) BOOL blocked;
@property (nonatomic, copy) dispatch_block_t ready;
@end
@implementation TestLayer
- (BOOL)isReadyForMoreMediaData { return !_blocked; }
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(dispatch_block_t)block { self.ready = block; }
- (void)stopRequestingMediaData { self.ready = nil; }
- (AVQueuedSampleBufferRenderingStatus)status { return AVQueuedSampleBufferRenderingStatusRendering; }
- (void)enqueueSampleBuffer:(CMSampleBufferRef)sample {
    SGTestAssert(CMSampleBufferGetImageBuffer(sample) != NULL, @"real engine enqueues a rendered pixel buffer");
    CVPixelBufferRef pixel = CMSampleBufferGetImageBuffer(sample);
    _raster = CGSizeMake(CVPixelBufferGetWidth(pixel), CVPixelBufferGetHeight(pixel));
    CVPixelBufferLockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    _pixels = [NSData dataWithBytes:CVPixelBufferGetBaseAddress(pixel) length:CVPixelBufferGetBytesPerRow(pixel) * CVPixelBufferGetHeight(pixel)];
    CVPixelBufferUnlockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    _frames++;
}
- (void)flushAndRemoveImage { _flushes++; }
@end

@interface TestEngine : SGLyricsPiPEngine
@property (nonatomic, strong) TestLayer *testLayer;
@property (nonatomic, readonly) CMTimebaseRef clock;
@end
@implementation TestEngine
- (CMTimebaseRef)clock { return _timebase; }
- (void)occupyPool:(CVPixelBufferRef *)pixels {
    for (int i = 0; i < 3; i++) {
        CVReturn result = CVPixelBufferPoolCreatePixelBuffer(NULL, _pool, &pixels[i]);
        SGTestAssert(result == kCVReturnSuccess, @"hold display buffers");
    }
}
- (AVSampleBufferDisplayLayer *)displayLayer { return self.testLayer; }
- (BOOL)prepareIn:(UIWindow *)source {
    self.testLayer = [TestLayer new];
    if (!_timebase) CMTimebaseCreateWithSourceClock(kCFAllocatorDefault, CMClockGetHostTimeClock(), &_timebase);
    [self preparePool:SGLyricsPiPReadStyle().raster];
    TestPiP *pip = [TestPiP new];
    pip.pictureInPicturePossible = YES;
    [pip addObserver:self forKeyPath:@"pictureInPicturePossible" options:0 context:kPossibleContext];
    self.pip = (id)pip;
    return _pool && _timebase;
}
@end

void SGTestPiPState(BOOL enabled, BOOL active, BOOL starting) {
    [sg_engine finish];
    sg_engine = [TestEngine new];
    [sg_engine prepareIn:(id)window];
    sg_enabled = enabled;
    sg_engine.active = active;
    sg_engine.starting = starting;
}

static void prepareLifecycle(void) {
    player = [TestPlayer new];
    presenter = [TestPresenter new];
    window = [TestWindow new];
    // Report supported without constructing or starting a real system PiP controller.
    Method supported = class_getClassMethod(AVPictureInPictureController.class, @selector(isPictureInPictureSupported));
    method_setImplementation(supported, imp_implementationWithBlock(^BOOL(id object) { return YES; }));
}

static void reportAndDrain(TestEngine *engine) {
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return !engine.refreshPending; }), @"PiP playback report drained");
}

static void testClockHandoff(TestEngine *engine) {
    controlledPiPClock = YES;
    position = 4000;
    testDelay = 250; // Later begins at 9000 ms, so 5250 ms of media time remain.
    player.retainedState = [TestRetainedState new];
    beforeFirstReport = YES;
    [engine refresh];
    NSTimer *initial = engine.timer;
    SGTestAssert(initial.valid && CMTimebaseGetRate(engine.clock) == 1 && fabs(nextFire - wallSeconds - 5.25) < 1e-9,
        @"before the first publication PiP follows the original player and the track delay");
    beforeFirstReport = NO;
    player.retainedState.stalled = YES;
    testBuffering = @YES;
    reportAndDrain(engine);
    SGTestAssert(!initial.valid && !engine.timer && CMTimebaseGetRate(engine.clock) == 0,
        @"the original player is buffering at handoff");

    testBuffering = @NO;
    reportAndDrain(engine);
    NSTimer *running = engine.timer;
    SGTestAssert(running.valid && CMTimebaseGetRate(engine.clock) == 1 && fabs(nextFire - wallSeconds - 5.25) < 1e-9,
        @"a same-track report from the running player restores the deadline while the first player still buffers");
    NSUInteger arms = boundaryArms, sets = timebaseTimeSets;
    reportAndDrain(engine);
    SGTestAssert(engine.timer == running && boundaryArms == arms && timebaseTimeSets == sets,
        @"an unchanged report after handoff leaves the running clock alone");
    testSpeed = 2;
    reportAndDrain(engine);
    SGTestAssert(!running.valid && engine.timer.valid && CMTimebaseGetRate(engine.clock) == 2 &&
        fabs(nextFire - wallSeconds - 2.625) < 1e-9, @"a faster report retargets the delayed cue");
    testSpeed = .5;
    reportAndDrain(engine);
    SGTestAssert(engine.timer.valid && CMTimebaseGetRate(engine.clock) == .5 && boundaryArms == arms + 2 &&
        fabs(nextFire - wallSeconds - 10.5) < 1e-9, @"a slower report retargets the same cue once");
    player.retainedState.stalled = NO;
    testBuffering = @YES;
    reportAndDrain(engine);
    SGTestAssert(!engine.timer && CMTimebaseGetRate(engine.clock) == 0 &&
        ![engine pictureInPictureControllerIsPlaybackPaused:engine.pip],
        @"only the new player's buffer holds the clock, even after the original resumes");
    testBuffering = nil;
    paused = YES;
    reportAndDrain(engine);
    SGTestAssert(!engine.timer && [engine pictureInPictureControllerIsPlaybackPaused:engine.pip],
        @"a pause from the new player wins over the still-playing original");
    paused = NO;
    player.retainedState = nil;
    testSpeed = 1;
    testDelay = 0;
    controlledPiPClock = NO;
}

static void testStalledClock(TestEngine *engine) {
    controlledPiPClock = YES;
    position = 8999; // one millisecond before Later
    [engine refresh];
    NSTimer *previous = engine.timer;
    SGTestAssert(previous.valid && ![SGPlayerState() respondsToSelector:@selector(isBuffering)] &&
        fabs(nextFire - wallSeconds - .001) < 1e-9, @"a running player without isBuffering arms the next cue");
    testSpeed = 0;
    reportAndDrain(engine);
    SGTestAssert(CMTimebaseGetRate(engine.clock) == 0 && !previous.valid && !engine.timer &&
        ![engine pictureInPictureControllerIsPlaybackPaused:engine.pip] && [engine.shown[0] isEqual:@"Original"],
        @"zero playback speed freezes PiP at the current lyric while Pause stays available");

    NSUInteger fires = boundaryFires, arms = boundaryArms, sets = timebaseTimeSets, rates = timebaseRateSets, reads = selections;
    for (NSNumber *speed in @[@0, @-1, @(NAN), @(INFINITY), @(-INFINITY)]) {
        testSpeed = speed.doubleValue;
        advanceBoundary(1);
        reportAndDrain(engine);
    }
    SGTestAssert(boundaryFires == fires && boundaryArms == arms && timebaseTimeSets == sets &&
        timebaseRateSets == rates && selections == reads && !engine.timer,
        @"unchanged stalls and invalid rates leave the timebase, lyric and timer untouched");
    position = 9000;
    reportAndDrain(engine);
    SGTestAssert([engine.shown[0] isEqual:@"Later"] && CMTimebaseGetRate(engine.clock) == 0 && !engine.timer,
        @"a new position at an invalid rate still selects the correct lyric");
    position = 8999;
    reportAndDrain(engine);
    SGTestAssert([engine.shown[0] isEqual:@"Original"] && !engine.timer, @"a stopped clock can scrub back across a cue");
    testSpeed = 1;
    reportAndDrain(engine);
    SGTestAssert(CMTimebaseGetRate(engine.clock) == 1 && engine.timer.valid && boundaryArms == arms + 1 &&
        fabs(nextFire - wallSeconds - .001) < 1e-9, @"a playback report alone restores the remaining millisecond");

    testBuffering = @YES;
    reportAndDrain(engine);
    SGTestAssert(CMTimebaseGetRate(engine.clock) == 0 && !engine.timer &&
        ![engine pictureInPictureControllerIsPlaybackPaused:engine.pip], @"buffering stops a positive-rate clock");
    paused = YES;
    reportAndDrain(engine);
    SGTestAssert([engine pictureInPictureControllerIsPlaybackPaused:engine.pip], @"a real pause during buffering reaches PiP");
    paused = NO;
    reportAndDrain(engine);
    SGTestAssert(![engine pictureInPictureControllerIsPlaybackPaused:engine.pip] && !engine.timer,
        @"resuming during buffering updates the control while the clock waits");
    testBuffering = @NO;
    reportAndDrain(engine);
    SGTestAssert(CMTimebaseGetRate(engine.clock) == 1 && engine.timer.valid && boundaryArms == arms + 2,
        @"clearing only the buffering flag resumes the PiP clock and deadline");

    player.retainedState = [TestRetainedState new]; // The old 1x player must not set the seek or acknowledgement rate.
    testSpeed = 2;
    reportAndDrain(engine);
    __block NSUInteger completions = 0;
    __block double acknowledgedRate = -1;
    CMTimebaseRef clock = engine.clock;
    void (^acknowledge)(void) = ^{
        completions++;
        acknowledgedRate = CMTimebaseGetRate(clock);
    };
    [engine pictureInPictureController:engine.pip skipByInterval:CMTimeMake(-2, 1) completionHandler:acknowledge];
    advanceBoundary(.001);
    SGTestAssert(boundaryFires == fires && !engine.timer, @"a skip immediately retires the old cue's timer");
    testSpeed = 0;
    reportAndDrain(engine);
    SGTestAssert(!completions && CMTimebaseGetRate(clock) == 2 && !engine.timer,
        @"a loading seek retains the preceding 2x clock without a lyric timer");
    [engine pictureInPictureController:engine.pip skipByInterval:CMTimeMake(-3, 1) completionHandler:acknowledge];
    reportAndDrain(engine);
    SGTestAssert(completions == 1 && requestedSeek == 3999 && CMTimebaseGetRate(clock) == 2 && !engine.timer,
        @"a replacement skip keeps the pre-seek rate across transient loading reports");
    position = requestedSeek;
    loading = NO;
    reportAndDrain(engine);
    SGTestAssert(completions == 2 && acknowledgedRate == 0 && !engine.timer &&
        ![engine pictureInPictureControllerIsPlaybackPaused:engine.pip] && !player.pauses && !player.resumes,
        @"a seek landing in a stall acknowledges the stopped clock without touching playback");
    testSpeed = .5;
    reportAndDrain(engine);
    SGTestAssert(completions == 2 && CMTimebaseGetRate(clock) == .5 && engine.timer.valid &&
        fabs(nextFire - wallSeconds - 10.002) < 1e-9, @"the first running report after landing scales the next cue to 0.5x");
    HarnessStartClock();
    [engine pictureInPictureController:engine.pip skipByInterval:CMTimeMake(2, 1) completionHandler:acknowledge];
    loading = NO;
    testBuffering = @YES;
    HarnessAdvanceClock(2 * NSEC_PER_SEC);
    HarnessStopClock();
    SGTestAssert(completions == 3 && acknowledgedRate == 0 && !engine.timer,
        @"a timeout during buffering reports the current rate to AVKit before the next refresh");
    player.retainedState = nil;
    testSpeed = 1;
    testBuffering = nil;
    controlledPiPClock = NO;
}

void SGTestLifecycle(void) {
    prepareLifecycle();
    SGTestSetTrack(@"spotify:track:A", nil);
    testLines = @[];
    SGTestPiPState(NO, NO, NO);
    SGLyricsPiPToggle(SGTestSourceView());
    SGTestAssert(alerts == 1 && !SGLyricsPiPStarting(), @"disabled action never force-enables or starts");
    SGTestPiPState(YES, NO, NO);
    TestEngine *engine = (id)sg_engine;
    [engine refresh];
    SGTestAssert(engine.testLayer.frames == 0 && engine.background.image == nil, @"inactive refresh creates no frame or artwork");
    SGLyricsPiPToggle(SGTestSourceView());
    SGTestAssert(SGTestPump(^BOOL { return engine.shown != nil; }), @"user open prepares first production frame");
    TestPiP *pip = (id)engine.pip;
    SGTestAssert(pip.starts == 1 && engine.starting && !engine.active, @"readiness starts only once after first frame");
    SGTestAssert([SGLyricsPiPMenuTitle() isEqual:@"Close lyrics Picture in Picture"], @"starting action is cancel/close");
    SGTestAssert([engine.shown[2] isEqual:credit], @"provider maker/uploader credit is never filtered");
    testLines = nil;
    loadFailed = YES;
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Couldn't load lyrics · Retry"]; }),
        @"PiP renders failure distinctly from healthy absence");
    engine.window = (id)window;
    engine.restoreCredit = YES;
    [engine showRestoredCredit];
    SGTestAssert(lyricsRetry != nil, @"restoring failed PiP offers retry");
    void (^retry)(UIAlertAction *) = [lyricsRetry valueForKey:@"handler"];
    SGTestAssert(retry != nil, @"retry action exposes a runnable handler");
    if (retry) retry(lyricsRetry);
    SGTestAssert([retriedTrack isEqual:@"A"], @"PiP retry uses the shared keeper for the displayed track");
    lyricsRetry = nil;
    retryAlert = nil;
    loadFailed = NO;
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"No lyrics available"]; }),
        @"PiP returns to genuine absence after a healthy miss");
    NSUInteger frames = engine.testLayer.frames;
    SGLyricsPiPStyle *steady = engine.style;
    for (int i = 0; i < 20; i++) [engine refresh];
    SGTestAssert(engine.style == steady, @"unchanged line keeps the same prepared style");
    SGTestAssert(engine.testLayer.frames == frames, @"unchanged content and background do not repeat frames");
    [engine pictureInPictureControllerDidStartPictureInPicture:(id)pip];
    SGTestAssert(engine.active && !engine.starting && engine.timer == nil, @"paused active session has no render timer");
    extern NSString *SGFixtureAlbum;
    extern NSURL *SGFixtureStill;
    SGFixtureAlbum = @"spotify:album:pip";
    SGFixtureStill = [NSURL fileURLWithPath:@"/pip-fixture.still.jpg"];
    SGTestSetTrack(@"spotify:track:A", nil);
    [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:SGFixtureAlbum];
    SGTestAssert(SGTestPump(^BOOL { return SGTestArtworkRequests() > 0; }), @"paused PiP requests the chosen still without a Spotify URL");
    UIImage *custom = SGTestCover();
    SGTestTakeArtwork()(custom);
    SGTestAssert(SGTestPump(^BOOL { return engine.background.cover == custom && engine.background.image; }), @"paused PiP publishes the custom background");
    SGFixtureStill = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:nil];
    SGTestAssert(SGTestPump(^BOOL { return !engine.background.cover && engine.background.image; }), @"Remove All restores the coverless PiP background");
    SGTestSetting(@"spotifyglass.lyrics.pip.background.darkness", @60);
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
    SGTestAssert(SGTestPump(^BOOL { return engine.testLayer.frames > frames; }), @"paused defaults notification refreshes actual engine");
    frames = engine.testLayer.frames;
    SGTestSetTrack(@"spotify:track:A", @"https://i.scdn.co/image/late");
    [NSNotificationCenter.defaultCenter postNotificationName:SGNowPlayingInfoDidChangeNotification object:nil];
    SGTestAssert(SGTestPump(^BOOL { return SGTestArtworkRequests() > 0; }), @"late artwork notification refreshes paused source");
    SGTestTakeArtwork()(SGTestCover());
    SGTestAssert(SGTestPump(^BOOL { return engine.testLayer.frames > frames; }), @"late cover refreshes actual paused frame");
    for (NSNumber *layout in @[@1, @2, @0]) {
        frames = engine.testLayer.frames;
        SGTestSetting(SGKeyPiPLayout, layout);
        [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
        SGTestAssert(SGTestPump(^BOOL { return engine.testLayer.frames > frames; }), @"paused aspect change enqueues a new frame");
        SGTestAssert(CGSizeEqualToSize(engine.testLayer.raster, SGLyricsPiPReadStyle().raster) &&
            CGImageGetWidth(engine.background.image.CGImage) == engine.testLayer.raster.width &&
            CGImageGetHeight(engine.background.image.CGImage) == engine.testLayer.raster.height,
            @"pool, background and enqueued pixel dimensions change together");
    }
    SGTestSetting(SGKeyPiPLayout, nil);
    frames = engine.testLayer.frames;
    NSData *oldPixels = engine.testLayer.pixels;
    SGTestSetting(SGKeyPiPFont, @"Georgia");
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
    SGTestAssert(SGTestPump(^BOOL { return engine.testLayer.frames > frames; }) &&
        ![oldPixels isEqual:engine.testLayer.pixels], @"paused font change invalidates style cache and changes real pixels");
    frames = engine.testLayer.frames;
    for (NSUInteger i = 0; i < 10; i++) [engine refresh];
    SGTestAssert(engine.testLayer.frames == frames, @"new style identity is cached after one frame");
    SGTestSetting(SGKeyPiPFont, @"library:fixture");
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:nil];
    SGTestAssert(SGTestPump(^BOOL { return [engine.style.font isEqual:@"system"]; }), @"unregistered selection draws in system font");
    frames = engine.testLayer.frames;
    steady = engine.style;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSUInteger i = 0; i < 10; i++)
        [center postNotificationName:SGFontLibraryChangedNotification object:nil userInfo:@{@"identifier": @"fixture"}];
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    SGTestAssert(SGTestPump(^BOOL { return drained; }) && engine.style == steady && engine.testLayer.frames == frames,
                 @"download progress does not rebuild style or redraw a paused frame");
    extern NSString *SGTestRegisteredFamily;
    SGTestRegisteredFamily = @"Georgia";
    [center postNotificationName:SGFontLibraryChangedNotification object:nil userInfo:@{@"identifier": @"fixture"}];
    SGTestAssert(SGTestPump(^BOOL { return [engine.style.font isEqual:@"Georgia"] && engine.testLayer.frames > frames; }),
                 @"registration of the selected family refreshes paused PiP");
    SGTestRegisteredFamily = nil;
    SGTestSetting(SGKeyPiPFont, nil);

    CountedSourceWord *word = [CountedSourceWord new]; word.text = @"Original";
    SGKaraokeLine *line = [SGKaraokeLine new]; line.words = @[word]; line.start = 1000; line.end = 4000;
    line.timing = SGKaraokeTimingLine; testLines = @[line];
    SGTestSetting(@"spotifyglass.redesign.lyricsTranslation", @YES);
    SGTestSetting(@"spotifyglass.redesign.lyricsPronunciation", @YES);
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[4] isEqual:@"Saved translation"]; }) &&
        [engine.shown[3] isEqual:@"Saved pronunciation"] &&
        !line.translation && !line.pronunciation, @"saved supplements appear without modifying shared source lines");
    word.textReads = 0;
    [engine refresh];
    SGTestAssert(word.textReads == 1 && [engine.shown[4] isEqual:@"Saved translation"],
        @"displaying a distinct translation reads the original text only once");
    line.translation = @"ORIGINAL!";
    [engine lyricsChanged:[NSNotification notificationWithName:SGLyricsTranslationSavedNotification object:nil]];
    SGTestAssert(SGTestPump(^BOOL { return ![engine.shown[4] length]; }), @"equivalent translation is omitted from the frame");
    line.translation = nil;
    [engine lyricsChanged:[NSNotification notificationWithName:SGLyricsTranslationSavedNotification object:nil]];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[4] isEqual:@"Saved translation"]; }), @"distinct translation returns after an edit");
    NSUInteger reads = translationReads + pronunciationReads;
    clockReads = 0;
    for (NSUInteger i = 0; i < 10; i++) [engine refresh];
    SGTestAssert(clockReads == 10, @"text and annotation share the frame's single clock sample");
    SGTestAssert(translationReads + pronunciationReads == reads, @"saved supplements are not reread from storage on each tick");
    Method timerFactory = class_getClassMethod(NSTimer.class,@selector(timerWithTimeInterval:repeats:block:));
    makeTimer = method_setImplementation(timerFactory,(IMP)drivenTimer);
    paused = NO;
    selections = 0;
    [engine playerStateDidChange:SGPlayerState()];
    [engine playerStateDidReport:SGPlayerState()];
    __block BOOL reportsDrained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ reportsDrained = YES; });
    SGTestAssert(SGTestPump(^BOOL { return reportsDrained; }) && selections == 1,
                 @"a report/change pair selects the sung line once");
    advanceBoundary(60);
    SGTestAssert(!boundaryFires, @"final line-timed lyric stays visible without render callbacks");
    SGKaraokeLine *later = [line copy]; later.start = 9000; later.end = 19000;
    SGKaraokeWord *laterWord = [SGKaraokeWord new]; laterWord.text = @"Later"; later.words = @[laterWord];
    testLines = @[line,later];
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[1] isEqual:@"Later"]; }), @"next line arrives");
    // Player reports are consumed on the next main-queue turn. Advance the two
    // clocks together so a busy run loop cannot turn a normal report into a seek.
    controlledPiPClock = YES;
    controlledPiPTime = CMTimeMake(position, 1000);
    NSUInteger tbSets = timebaseTimeSets, tbRates = timebaseRateSets, arms = boundaryArms, selBefore = selections;
    for (int i = 0; i < 5; i++) {
        position += 100;
        controlledPiPTime = CMTimeAdd(controlledPiPTime, CMTimeMake(100, 1000));
        advanceBoundary(.1);
        [engine playerStateDidReport:SGPlayerState()];
        __block BOOL drained = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
        SGTestAssert(SGTestPump(^BOOL { return drained; }), @"periodic report drained");
    }
    SGTestAssert(timebaseTimeSets == tbSets && timebaseRateSets == tbRates && boundaryArms == arms && selections == selBefore,
                 @"ordinary PiP playback reports do not reset timebase, boundary timer or selection");
    // Small forward and backward seeks, speed change, pause/resume and late lyrics update promptly.
    position += 150;
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return timebaseTimeSets == tbSets + 1 && boundaryArms == arms + 1 &&
                                        CMTimeCompare(controlledPiPTime, CMTimeMake(position, 1000)) == 0; }),
                 @"small forward seek updates PiP timebase and deadline");
    tbSets = timebaseTimeSets; arms = boundaryArms;
    position -= 150;
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return timebaseTimeSets == tbSets + 1 && boundaryArms == arms + 1 &&
                                        CMTimeCompare(controlledPiPTime, CMTimeMake(position, 1000)) == 0; }),
                 @"small backward seek updates PiP timebase and deadline");
    tbSets = timebaseTimeSets; arms = boundaryArms;
    testSpeed = 2;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerSpeedDidChangeNotification object:nil];
    SGTestAssert(SGTestPump(^BOOL { return timebaseTimeSets == tbSets + 1 && boundaryArms == arms + 1 && CMTimebaseGetRate(engine.clock) == 2; }),
                 @"rate change updates PiP timebase rate and deadline");
    testSpeed = 1;
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return CMTimebaseGetRate(engine.clock) == 1; }), @"rate restore updates PiP timebase");
    // B1/B2/B5 under a controlled PiP timebase: intro stays unbounded below, exact +/-50 ms
    // in-interval jitter stays quiet, >50 ms rearms, and forward/backward boundary crossings update.
    position = 20;
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Instrumental"] && [engine.shown[1] isEqual:@"Original"]; }),
                 @"B1 PiP setup displays instrumental intro before first lyric at 1000 ms");
    tbSets = timebaseTimeSets; arms = boundaryArms; selBefore = selections;
    position = 0; // backward report to 0 ms stays in the unbounded instrumental intro
    [engine playerStateDidReport:SGPlayerState()];
    {
        __block BOOL drained = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
        SGTestAssert(SGTestPump(^BOOL { return drained; }) &&
                     timebaseTimeSets == tbSets && boundaryArms == arms && selections == selBefore &&
                     [engine.shown[0] isEqual:@"Instrumental"],
                     @"B1: intro jitter back to 0 ms stays quiet without timebase reset or rearm");
    }
    position = 4000;
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Original"] && [engine.shown[1] isEqual:@"Later"]; }),
                 @"B2 PiP setup displays first line well inside [1000, 9000)");
    tbSets = timebaseTimeSets; arms = boundaryArms; selBefore = selections;
    for (NSNumber *sample in @[@4050, @3950]) {
        position = sample.integerValue; // exact +/-50 ms jitter well inside the displayed interval
        [engine playerStateDidReport:SGPlayerState()];
        __block BOOL drained = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
        SGTestAssert(SGTestPump(^BOOL { return drained; }), @"B2 quiet-jitter report drained");
    }
    SGTestAssert(timebaseTimeSets == tbSets && boundaryArms == arms && selections == selBefore &&
                 [engine.shown[0] isEqual:@"Original"],
                 @"B2: exact +/-50 ms jitter inside PiP displayed interval causes no timebase reset or rearm");
    position = 4051; // +51 ms exceeds the 50 ms jitter endpoint
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return timebaseTimeSets == tbSets + 1 && boundaryArms == arms + 1; }),
                 @"B2: 51 ms drift still updates PiP timebase and deadline");
    position = 8985;
    [engine refresh];
    position = 9010; // +25 ms forward crossing past 9000 ms boundary
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Later"]; }),
                 @"B5: forward boundary crossing within 50 ms updates PiP displayed line");
    position = 8985; // -25 ms backward crossing back below 9000 ms boundary
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Original"]; }),
                 @"B5: backward boundary crossing within 50 ms reverts PiP displayed line");
    controlledPiPClock = NO;
    position = 1500;
    [engine refresh];
    advanceBoundary(7.25);
    SGTestAssert(!boundaryFires, @"long line has no 250 ms callbacks before its successor");
    position = 9000;
    advanceBoundary(.25);
    SGTestAssert(boundaryFires == 1 && SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Later"]; }),
        @"successor boundary alone renders the next lyric");
    __block BOOL landed = NO;
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(-5,1) completionHandler:^{ landed = YES; }];
    position = 4000; loading = NO;
    [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return landed && [engine.shown[0] isEqual:@"Original"]; }),
        @"playing seek lands back inside the long lyric");
    position = 9000;
    advanceBoundary(5);
    SGTestAssert(boundaryFires == 2 && SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Later"]; }),
        @"playing seek landing arms the next lyric without a further report");
    testClockHandoff(engine);
    testStalledClock(engine);
    method_setImplementation(timerFactory,makeTimer);
    boundaryTimer = nil;
    paused = YES; position = 1500; testLines = @[line];
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Original"] && ![engine.shown[1] length]; }),
                 @"paused seek restores first line");
    engine.testLayer.blocked = YES;
    NSString *oldCredit = credit;
    credit = @"Updated credit";
    HarnessStartClock();
    [engine refresh];
    clockReads = 0;
    HarnessAdvanceClock(NSEC_PER_SEC);
    SGTestAssert(clockReads == 0 && engine.testLayer.ready != nil, @"paused blocked layer requests readiness without clock refreshes");
    engine.testLayer.blocked = NO;
    if (engine.testLayer.ready) engine.testLayer.ready();
    SGTestAssert([engine.shown[2] isEqual:credit] && !clockReads, @"layer readiness delivers the pending paused frame directly");
    HarnessStopClock();
    CVPixelBufferRef heldPixels[3];
    [engine occupyPool:heldPixels];
    credit = oldCredit;
    [engine refresh];
    clockReads = 0;
    SGTestAssert(![engine.shown[2] isEqual:credit], @"allocation threshold defers the frame");
    for (unsigned i = 0; i < 3; i++) CVPixelBufferRelease(heldPixels[i]);
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[2] isEqual:credit]; }) && !clockReads,
        @"releasing a pool buffer delivers the pending paused frame directly");
    heldTranslationLoads = [NSMutableArray array];
    frames = engine.testLayer.frames;
    NSData *translatedPixels = engine.testLayer.pixels;
    NSUInteger tbBeforeDefaults = timebaseTimeSets, selBeforeDefaults = selections;
    [engine backgroundChanged:[NSNotification notificationWithName:NSUserDefaultsDidChangeNotification object:nil]];
    __block BOOL refreshed = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ refreshed = YES; });
    SGTestAssert(SGTestPump(^BOOL { return refreshed; }) && !heldTranslationLoads.count
                 && timebaseTimeSets == tbBeforeDefaults && selections == selBeforeDefaults,
        @"unrelated defaults changes keep prepared lines and skip refresh");
    translationLanguage = @"ko";
    [engine backgroundChanged:[NSNotification notificationWithName:NSUserDefaultsDidChangeNotification object:nil]];
    SGTestAssert(SGTestPump(^BOOL { return heldTranslationLoads.count == 1; }), @"defaults refresh reaches the held saved-translation read");
    SGTestAssert([engine.shown[4] isEqual:@"Saved translation"] && [engine.testLayer.pixels isEqual:translatedPixels]
        && engine.testLayer.frames == frames, @"a pending defaults read never removes the translated presentation");
    void (^releaseTranslation)(void) = heldTranslationLoads.firstObject;
    heldTranslationLoads = nil;
    if (releaseTranslation) releaseTranslation();
    SGTestAssert(engine.testLayer.frames == frames && [engine.shown[4] isEqual:@"Saved translation"],
        @"an unchanged prepared result does not publish a duplicate frame");
    rulePresent = YES; ruleTranslation = NO; rulePronunciation = YES;
    // followLanguageRule in the lyrics view owns applying defaults to the effective switches.
    SGTestSetting(@"spotifyglass.redesign.lyricsTranslation", @NO);
    reads = translationReads;
    [engine backgroundChanged:[NSNotification notificationWithName:NSUserDefaultsDidChangeNotification object:nil]];
    SGTestAssert(SGTestPump(^BOOL { return translationReads > reads; }), @"translation preference changes reprepare source lines");
    SGTestAssert(SGTestPump(^BOOL { return ![engine.shown[4] length]; }) && [engine.shown[3] length],
        @"effective language-rule switches independently hide translation");
    SGTestSetting(@"spotifyglass.redesign.lyricsPronunciation", @NO);
    [engine backgroundChanged:[NSNotification notificationWithName:NSUserDefaultsDidChangeNotification object:nil]];
    SGTestAssert(SGTestPump(^BOOL { return ![engine.shown[3] length]; }), @"manual display change wins after the song language default");
    rulePresent = NO;
    SGTestSetting(@"spotifyglass.redesign.lyricsTranslation", nil);
    SGTestSetting(@"spotifyglass.redesign.lyricsPronunciation", nil);
    testLines = nil;
    [engine lyricsChanged:[NSNotification notificationWithName:SGKaraokeLinesKeptNotification object:nil]];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"No lyrics available"]; }) &&
        ![engine.shown[3] length] && ![engine.shown[4] length], @"nil lyrics clear stale supplements and use honest no-lyrics state");

    // B1: transient lookup failure leaves PiP with no boundary timer and unchanged reports stay quiet,
    // while SGKaraokeLookupReadyNotification for the current track re-requests lyrics and recovers.
    // The fake player stays at 1500 ms. Keep its PiP clock there too so a slow
    // render cannot turn the unchanged report into an apparent seek.
    controlledPiPClock = YES;
    paused = NO; loading = NO; position = 1500;
    SGTestSetTrack(@"spotify:track:pip-b1", nil);
    testLines = nil;
    loadFailed = YES;
    [engine refresh];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Couldn't load lyrics · Retry"]; }),
        @"B1: transient failure displays retry state without lyrics");
    NSUInteger reqBefore = lyricsRequests, tbBefore = timebaseTimeSets;
    reportAndDrain(engine);
    SGTestAssert(lyricsRequests == reqBefore && timebaseTimeSets == tbBefore,
        @"B1: unchanged report after lookup failure does not re-request or reset timebase");
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLookupReadyNotification object:@"other-track"];
    {
        __block BOOL drained = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
        SGTestAssert(SGTestPump(^BOOL { return drained && !engine.refreshPending; }) && lyricsRequests == reqBefore,
            @"B1: lookup-ready notification for another track does not re-request current track");
    }
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLookupReadyNotification object:@"pip-b1"];
    SGTestAssert(SGTestPump(^BOOL { return lyricsRequests == reqBefore + 1; }) && [lastRequestedTrack isEqual:@"pip-b1"],
        @"B1: lookup-ready notification for current track re-requests lyrics");
    loadFailed = NO;
    SGKaraokeWord *recoveredWord = [SGKaraokeWord new]; recoveredWord.text = @"Recovered PiP line";
    SGKaraokeLine *recoveredLine = [SGKaraokeLine new]; recoveredLine.words = @[recoveredWord];
    recoveredLine.start = 1000; recoveredLine.end = 5000; recoveredLine.timing = SGKaraokeTimingLine;
    testLines = @[recoveredLine];
    [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:@"pip-b1"];
    SGTestAssert(SGTestPump(^BOOL { return [engine.shown[0] isEqual:@"Recovered PiP line"]; }),
        @"B1: PiP renders recovered lyrics after lookup-ready retry completes");
    controlledPiPClock = NO;
    testLines = nil;
    SGTestSetTrack(@"spotify:track:A", nil);
    [engine refresh];

    // Invoke real delegate interactions. Only Spotify's asynchronous transport is simulated.
    paused = NO; loading = NO; position = 30000; [engine refresh];
    __block NSUInteger completions = 0;
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(-10, 1) completionHandler:^{ completions++; }];
    SGTestAssert(requestedSeek == 20000 && completions == 0, @"backward skip waits for Spotify acknowledgement, not request dispatch");
    [engine refresh]; // loading report still contains the old position
    SGTestAssert(![engine pictureInPictureControllerIsPlaybackPaused:(id)pip] &&
        CMTimebaseGetRate(engine.clock) == 1 && completions == 0, @"seek-loading report preserves pre-seek playing rate");
    position = requestedSeek; loading = NO; [engine playerStateDidReport:SGPlayerState()];
    SGTestAssert(SGTestPump(^BOOL { return completions == 1; }) && !paused && player.resumes == 0 &&
        CMTimeGetSeconds(CMTimebaseGetTime(engine.clock)) >= 20, @"backward seek completes after landing without blind resume");
    paused = YES; position = 175000; [engine refresh];
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ completions++; }];
    SGTestAssert(requestedSeek == 180000 && completions == 1, @"forward skip clamps to duration and remains pending");
    position = requestedSeek; loading = NO; [engine refresh];
    SGTestAssert(completions == 2 && paused && CMTimebaseGetRate(engine.clock) == 0 && player.resumes == 0,
        @"paused forward seek stays paused when completion runs");
    position = 2000; [engine refresh];
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(-10, 1) completionHandler:^{ completions++; }];
    SGTestAssert(requestedSeek == 0, @"backward skip clamps at zero");
    position = 0; loading = NO; [engine refresh];
    SGTestAssert(completions == 3, @"zero-bound seek completes");
    paused = NO; position = 50000; [engine refresh];
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ completions++; }];
    [engine pictureInPictureController:(id)pip setPlaying:NO];
    position = requestedSeek; loading = NO; [engine refresh];
    SGTestAssert(completions == 4 && paused && player.pauses == 1 && player.resumes == 0,
        @"a user pause after skip is never overwritten by its completion");
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ completions++; }];
    SGTestSetTrack(@"spotify:track:seek-switch", nil); loading = NO; position = 0; [engine refresh];
    SGTestAssert(completions == 5 && paused && player.resumes == 0, @"track switch releases stale completion without resuming another song");
    NSInteger lastSeek = requestedSeek;
    [engine pictureInPictureController:(id)[TestPiP new] skipByInterval:CMTimeMake(10, 1) completionHandler:^{ completions++; }];
    SGTestAssert(completions == 6 && requestedSeek == lastSeek, @"stale controller acknowledges without seeking");
    [engine pictureInPictureController:(id)pip skipByInterval:kCMTimeInvalid completionHandler:^{ completions++; }];
    SGTestAssert(completions == 7 && requestedSeek == lastSeek, @"invalid interval acknowledges without seeking");
    __block NSUInteger replaced = 0;
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ replaced++; }];
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ replaced++; }];
    SGTestAssert(requestedSeek == 20000 && replaced == 1, @"rapid skips accumulate the target and acknowledge superseded requests once");
    position = requestedSeek; loading = NO; [engine refresh];
    SGTestAssert(replaced == 2 && paused && player.resumes == 0, @"newest rapid skip completes at its own target");
    HarnessStartClock();
    [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ completions++; }];
    HarnessAdvanceClock(2 * NSEC_PER_SEC - 1);
    SGTestAssert(completions == 7, @"unacknowledged seek stays pending before its deadline");
    HarnessAdvanceClock(1);
    HarnessStopClock();
    SGTestAssert(completions == 8 && player.resumes == 0,
        @"unacknowledged seek times out once without starting audio");
    loading = NO; [engine refresh];
    NSUInteger pausesBeforeClose = player.pauses;
    SGLyricsPiPToggle(SGTestSourceView());
    SGTestAssert(pip.stops == 1 && player.pauses == pausesBeforeClose, @"close stops PiP without pausing Spotify");
    [engine pictureInPictureControllerDidStopPictureInPicture:(id)pip];
    SGTestAssert(!engine.active && engine.background.image == nil, @"stop clears pending background ownership");
    SGTestSetTrack(@"spotify:track:B", nil);
    SGLyricsPiPToggle(SGTestSourceView());
    TestPiP *cancelled = (id)engine.pip;
    SGLyricsPiPToggle(SGTestSourceView());
    SGTestAssert(!engine.starting && !engine.active && cancelled.stops == 1, @"second tap cancels pending start");
    SGLyricsPiPToggle(SGTestSourceView());
    TestPiP *newAttempt = (id)engine.pip;
    [engine pictureInPictureControllerDidStartPictureInPicture:(id)cancelled];
    [engine pictureInPictureControllerDidStopPictureInPicture:(id)cancelled];
    SGTestAssert(engine.pip == (id)newAttempt && engine.starting && !engine.active, @"stale delegate cannot start or tear down next attempt");
    [engine finish];
    SGTestPiPState(NO, NO, NO);
    SGTestSetTrack(@"spotify:track:menus", nil);
}

void SGTestIntent(void) {
    prepareLifecycle();
    paused = YES; loading = NO; position = 1500;
    SGKaraokeWord *word = [SGKaraokeWord new]; word.text = @"Original";
    SGKaraokeLine *line = [SGKaraokeLine new]; line.words = @[word];
    line.start = 1000; line.end = 4000; line.timing = SGKaraokeTimingLine;
    testLines = @[line];
    rulePresent = YES;
    for (NSNumber *manual in @[@NO, @YES]) {
        ruleTranslation = !manual.boolValue;
        rulePronunciation = !manual.boolValue;
        SGTestSetTrack(manual.boolValue ? @"spotify:track:manual-show" : @"spotify:track:manual-hide", nil);
        SGTestSetting(@"spotifyglass.redesign.lyricsTranslation", manual);
        SGTestSetting(@"spotifyglass.redesign.lyricsPronunciation", manual);
        SGTestPiPState(YES, NO, NO);
        TestEngine *engine = (id)sg_engine;
        NSDictionary *preferences = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
        for (NSUInteger opening = 0; opening < 2; opening++) {
            SGLyricsPiPToggle(SGTestSourceView());
            SGTestAssert(SGTestPump(^BOOL { return engine.shown != nil; }), @"manual-choice open/reopen renders");
            SGTestAssert(([engine.shown[4] length] > 0) == manual.boolValue &&
                ([engine.shown[3] length] > 0) == manual.boolValue,
                @"open/reopen preserves manual hide/show despite the opposite language default");
            SGTestAssert([preferences isEqual:NSUserDefaults.standardUserDefaults.dictionaryRepresentation],
                @"opening PiP never writes global display preferences");
            if (!opening) [engine finish];
        }
        SGTestSetTrack(manual.boolValue ? @"spotify:track:next-hide" : @"spotify:track:next-show", nil);
        [engine refresh];
        // Model the existing rule owner's queued switch update after track arrival, not a
        // second implementation of its per-song ledger. PiP must consume it even with cached lines.
        SGTestSetting(@"spotifyglass.redesign.lyricsTranslation", @(ruleTranslation));
        SGTestSetting(@"spotifyglass.redesign.lyricsPronunciation", @(rulePronunciation));
        preferences = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
        [engine refresh];
        SGTestAssert(SGTestPump(^BOOL {
            return engine.shown != nil && ([engine.shown[4] length] > 0) == ruleTranslation &&
                ([engine.shown[3] length] > 0) == rulePronunciation;
        }),
            @"next-song effective language defaults replace the previous song's manual choice");
        SGTestAssert([preferences isEqual:NSUserDefaults.standardUserDefaults.dictionaryRepresentation],
            @"next-song refresh only reads the rule owner's preferences");
        [engine finish];
    }
    rulePresent = NO;
    SGTestSetting(@"spotifyglass.redesign.lyricsTranslation", nil);
    SGTestSetting(@"spotifyglass.redesign.lyricsPronunciation", nil);
    testLines = @[];
    for (NSNumber *delta in @[@10, @-10]) {
        SGTestSetTrack(@"spotify:track:old-seek", nil);
        position = 100000; paused = YES; loading = NO;
        SGTestPiPState(YES, NO, NO);
        TestEngine *engine = (id)sg_engine;
        SGLyricsPiPToggle(SGTestSourceView());
        SGTestAssert(SGTestPump(^BOOL { return engine.shown != nil; }), @"queued-track seek fixture opens");
        TestPiP *pip = (id)engine.pip;
        __block NSUInteger oldDone = 0, newDone = 0;
        [engine pictureInPictureControllerDidStartPictureInPicture:(id)pip];
        HarnessStartClock();
        [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(10, 1) completionHandler:^{ oldDone++; }];
        SGTestAssert(requestedSeek == 110000 && oldDone == 0, @"old track has an unacknowledged seek target");
        SGTestSetTrack(@"spotify:track:new-seek", nil);
        position = 3000; paused = YES; loading = NO;
        [engine playerStateDidReport:SGPlayerState()]; // refresh queued, deliberately not pumped yet
        [engine pictureInPictureController:(id)pip skipByInterval:CMTimeMake(delta.intValue, 1) completionHandler:^{ newDone++; }];
        NSInteger expected = delta.intValue > 0 ? 13000 : 0;
        SGTestAssert(requestedSeek == expected && oldDone == 1 && newDone == 0,
            @"second skip before queued refresh bases forward/backward bounds on actual new-track position");
        SGTestAssert(paused && player.resumes == 0 && player.pauses == 0 && CMTimebaseGetRate(engine.clock) == 0,
            @"retiring old seek does not change the new song's paused playback");
        // The refresh queued before the second skip belongs to the frames that skip reset, so the
        // engine drops it; Spotify's report after the seek settles is what acknowledges it. The
        // seek timeout runs on the driven clock and cannot fire here.
        position = requestedSeek; loading = NO;
        [engine playerStateDidReport:SGPlayerState()];
        SGTestAssert(SGTestPump(^BOOL { return newDone == 1; }) && oldDone == 1,
            @"the settled report acknowledges only the new track's target");
        HarnessAdvanceClock(2100 * NSEC_PER_MSEC);
        HarnessStopClock();
        SGTestAssert(oldDone == 1 && newDone == 1 && paused && player.resumes == 0 && player.pauses == 0,
            @"stale seek timeout callbacks cannot repeat completion or change playback");
        [engine finish];
    }
    testLines = nil;
    // finish closes the session, not the launch-time enable gate. Restore the fixture too.
    SGTestPiPState(NO, NO, NO);
    SGTestAssert(!SGLyricsPiPEnabled() && !SGLyricsPiPActive() && !SGLyricsPiPStarting(),
        @"intent fixture restores disabled idle state before menu tests");
}
