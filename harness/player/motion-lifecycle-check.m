// The player clip's lifecycle (issue #82), with production code from PlayerField.x and PlayerMotion.x pasted in by
// motion-lifecycle-check.sh. A drag that closes the player a little and is let go back, and Notification Center
// pulled over the player, keep the clip on screen. Switching apps keeps it too, without walking in the background;
// a memory warning, a close that ends and a player that is really gone let it go. The field goes on drawing through a close that
// is dragged; a song without a clip keeps its Still or Colors field while it is walked again; and the field is Fluid
// under the Visualizer and the full-screen cover, whatever was stored before them. Fails through harness-fail.h.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRAnimatedCovers.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Shared/ShaderPort/SGShaderPort.h"
#import "Shared/AnimatedArtwork/SGArtworkSources.h"
#import "Core/SGPowerMode.h"
#import "Core/SGVisualMode.h"
#import "harness-wait.h"

NSString *const SGPlayerTransitionEndedNotification = @"spotifyglass.playerTransitionEnded";
NSNotificationName const SGSceneActivityDidChangeNotification = @"spotifyglass.sceneActivityDidChange";
static UIApplicationState harnessAppState = UIApplicationStateActive;
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
@interface FieldClock : NSObject
@property(nonatomic) BOOL isPlaying, isPaused, isLoading, isBuffering;
@property(nonatomic) double playbackSpeed;
@property(nonatomic, readonly) SPTPlayerTrack *track;
@end
@implementation FieldClock
@end
static FieldClock *fieldClock;
SPTPlayerState *SGPlayerState(void) { return (id)fieldClock; }
static UIView *inkSource;
static UIWindow *coveredWindow;
static BOOL inkMoving, clipMoving, visualiserMoving;
static void SGRBackdropInkSetSource(UIView *source, BOOL moving) { inkSource = source; inkMoving = moving; }
static void SGRBackdropInkFollow(NSTimeInterval duration) {}
static BOOL SGRPlayerMotionMoving(void) { return clipMoving; }
static BOOL SGRPlayerVisualiserMoving(void) { return visualiserMoving; }
static BOOL SGRPlayerLandscapeCovers(UIWindow *window) { return window && window == coveredWindow; }
static void resumeCoverAccent(void) {}
BOOL SGRPlayerTrackHasNoClip(void);
void SGRPlayerHoldField(void);
static BOOL SGRPlayerMotionShowing(void) { return clipMoving; }
static BOOL SGRPlayerVisualiserShowing(void) { return visualiserMoving; }
static BOOL backdropShowing;
static BOOL SGRPlayerBackdropShowing(void) { return backdropShowing; }
static BOOL SGRPlayerNoClipHoldEnabled(void) { return NO; }
#include "kinds.inc"
static BOOL harnessOptimized;
#define SGOptimizedModeActive() (harnessOptimized)
static SGVisualMode activeMode;
static NSInteger backgroundChoice = SGRPlayerBackgroundAnimated, modeChoice = -1, oldMotion = -1;
SGVisualMode SGCurrentVisualMode(void) { return activeMode; }
NSInteger SGInt(NSString *key, NSInteger fallback) {
    NSInteger value = [key isEqual:SGRKeyPlayerBackground] ? backgroundChoice :
        [key isEqual:SGKeyModePlayerBackground] ? modeChoice :
        [key isEqual:SGRKeyPlayerMotion] ? oldMotion : -1;
    return value == -1 ? fallback : value;
}
static SGRPlayerBackgroundKind storedNoClip = SGRPlayerBackgroundColours;
static BOOL stillOn, visualiserOn;
#define SGSetEnabled(key, enabled) (visualiserOn = (enabled))
static SGRPlayerBackgroundKind SGRPlayerNoClipBackground(void) { return storedNoClip; }
static BOOL SGRPlayerStillOn(void) { return stillOn; }
static BOOL SGRPlayerAnimatedVisualiserOn(void) { return visualiserOn; }

// The field in the player: the overlay above it is what Spotify's animator fades to its end alpha.
@interface MotionScreen : UIView
@property UISceneActivationState activationState;
@end
@implementation MotionScreen
- (id)windowScene { return self; }
@end
static MotionScreen *screen;
static BOOL inScreen;
static UIWindow *fixtureWindow(UIView *view) {
    return view && inScreen ? (UIWindow *)screen : nil;
}
BOOL SGViewForegroundActive(UIView *view) {
    return fixtureWindow(view) && harnessAppState == UIApplicationStateActive &&
        screen.activationState == UISceneActivationStateForegroundActive;
}
// Each change of what the field draws (flows, fluid) is counted: one is a blur or palette read again.
static int redraws, holdWrites;
@interface SGRArtworkField : UIView
@property (nonatomic) BOOL offscreen, motionHeld;
@property (nonatomic) BOOL artworkMoving, backdropCovered, covered;
@property (nonatomic) BOOL flows, fluid, showsBackdrop;
@end
@implementation SGRArtworkField
- (void)setMotionHeld:(BOOL)held { holdWrites++; _motionHeld = held; }
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)view { return screen.bounds; }
- (void)setFlows:(BOOL)flows {
    if (flows != _flows) redraws++;
    _flows = flows;
}
- (void)setFluid:(BOOL)fluid {
    if (fluid != _fluid) redraws++;
    _fluid = fluid;
}
@end

#include "field.inc"

#pragma mark - doubles for PlayerMotion.x

NSNotificationName const SGShaderPortMotionChanged = @"SGShaderPortMotionChanged";
static SGShaderPortCoverage coverage;
SGShaderPortCoverage SGShaderPortFieldCoverage(UIView *view) { return view == sg_field ? coverage : SGShaderPortUncovered; }
static void setCoverage(SGShaderPortCoverage next) {
    coverage = next;
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortMotionChanged object:sg_field];
}

#define SGLog(...) do {} while (0)
static const CGFloat kSquareAspect = 1.05, kStillLeastPixels = 300;

@interface SGRPlayerMotionView : UIView
@property (nonatomic, strong) UIImage *stillImage;
@property (nonatomic) BOOL inCover, canvas, stopped;
@property (nonatomic, copy) void (^gaveUp)(NSString *);
- (void)playFile:(NSURL *)file poster:(UIImage *)poster;
- (void)showStill:(UIImage *)cover;
- (void)handover;
- (void)stop;
- (void)appear:(BOOL)animated then:(dispatch_block_t)done;
- (void)disappear:(dispatch_block_t)done;
- (void)setBlurred:(BOOL)blurred animated:(BOOL)animated;
@end
@implementation SGRPlayerMotionView
- (void)playFile:(NSURL *)file poster:(UIImage *)poster {}
- (void)showStill:(UIImage *)cover { self.stillImage = cover; }
- (void)handover {}
- (void)stop { self.stopped = YES; }
- (void)appear:(BOOL)animated then:(dispatch_block_t)done { done(); }
- (void)disappear:(dispatch_block_t)done { done(); }
- (void)setBlurred:(BOOL)blurred animated:(BOOL)animated {}
@end

// The track Spotify reports playing, and whether the follower walks it on a restart, as SGMotionFollower does.
static NSString *harnessPlayingURI;
static BOOL beginTrack(NSString *track);

@interface FollowerDouble : NSObject
@property (nonatomic, copy) NSString *foundSource;
@property (nonatomic) int restarts;
@property (nonatomic) BOOL walks;
@property (nonatomic) BOOL lookup;
- (void)restart;
@end
@implementation FollowerDouble
- (void)restart {
    self.restarts++;
    if (self.walks && harnessPlayingURI) self.lookup = beginTrack(harnessPlayingURI);
}
@end

static SGRPlayerMotionView *sg_motion, *sg_coverClip;
static NSString *sg_track, *sg_shown, *sg_stillOf;
static NSURL *sg_motionFile;
static UIImage *sg_motionPoster;
static BOOL sg_motionCanvas;
static NSDictionary *sg_shownChoice;
#define SGAlbumCoverChoice(uri, error) nil
static NSUInteger sg_begun;
static BOOL sg_inactive;
static FollowerDouble *sg_follower;
static void startFollower(void) { sg_follower = [FollowerDouble new]; }

static int clears, rebuilds, posterReads;
static BOOL lastClearAnimated;
static UIImage *tallPoster;

static void forget(void) {
    sg_motion = sg_coverClip = nil;
    sg_shown = sg_stillOf = nil;
    sg_motionFile = nil;
    sg_motionPoster = nil;
    sg_motionCanvas = NO;
}

static NSString *sg_noClip, *sg_handoverTimedOut;
static const NSTimeInterval kHandOver = 0.4;
static int visualiserUpdates;
static BOOL harnessMotionAllowed = YES;
static BOOL holdPoster;
static void (^pendingPoster)(UIImage *);
static UIImage *harnessArtwork;
static NSString *harnessArtworkURI, *harnessArtworkIdentity;
static BOOL motionAllowed(void) { return harnessMotionAllowed; }
static __weak UIView *sg_customVideo;
BOOL SGRPlayerNativeVideoShowing(void) { return NO; }
static UIImage *SGRNowPlayingArtwork(NSString **uri, NSString **identity) {
    if (uri) *uri = harnessArtworkURI;
    if (identity) *identity = harnessArtworkIdentity;
    return harnessArtwork;
}
static void SGRPlayerVisualiserUpdate(void) { visualiserUpdates++; }

static void SGMotionPoster(NSURL *file, void (^done)(UIImage *poster)) {
    posterReads++;
    if (holdPoster) pendingPoster = [done copy];
    else done(tallPoster);
}

// Production owns both transitions. Only the presentation work is simulated.
static void clipFailed(NSString *track);
static const NSTimeInterval SGRCrossfade = 0;
static BOOL SGRPlayerPageOpen(void) { return NO; }
static void SGRPlayerCoverRolesChanged(void) {}
static void SGRPlayerLyricClipChanged(void) {}
static UIView *coverList;
static UIView *SGRPlayerCoverList(void) { return coverList; }
static void SGRPlayerRefreshCoverSpin(void) {}
static void attachCoverClip(void) {
    HARNESS_CHECK(sg_coverClip.inCover && !sg_motion);
}
static void layOut(void) {
    HARNESS_CHECK(sg_motion && !sg_coverClip);
    rebuilds++;
}

#include "motion.inc"
#include "events.inc"

@interface FixtureTransitionContext : NSObject
@property (nonatomic) BOOL cancelled;
@end
@implementation FixtureTransitionContext
- (BOOL)isCancelled { return self.cancelled; }
@end

@interface FixtureTransitionCoordinator : NSObject
@property (nonatomic) NSTimeInterval transitionDuration;
@property (nonatomic) BOOL initiallyInteractive;
@property (nonatomic, copy) void (^completion)(id);
- (BOOL)animateAlongsideTransition:(void (^)(id))animation completion:(void (^)(id))completion;
@end
@implementation FixtureTransitionCoordinator
- (BOOL)animateAlongsideTransition:(void (^)(id))animation completion:(void (^)(id))completion {
    self.completion = completion;
    return YES;
}
@end

@interface FixtureTransitionController : UIViewController
@property (nonatomic, strong) id fixtureCoordinator;
@end
@implementation FixtureTransitionController
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return self.fixtureCoordinator; }
@end

static void transitionProducer(void) {
    __block int started = 0, ended = 0;
    id startToken = [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { started++; }];
    id endToken = [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionEndedNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) { ended++; }];

    FixtureTransitionController *vc = [FixtureTransitionController new];
    // 1. Non-animated open notifies ended once; a duplicate non-animated open does not spam ended.
    announceTransition(vc, NO, YES, @"opens");
    HARNESS_CHECK(SGPlayerTransitionEnds() == 0 && started == 0 && ended == 1);
    announceTransition(vc, NO, YES, @"opens");
    HARNESS_CHECK(SGPlayerTransitionEnds() == 0 && started == 0 && ended == 1);

    // 2. Animated close interrupted by a coordinator-less open: clears sg_transitionEnds,
    //    posts ended, and invalidates the stale animated completion.
    FixtureTransitionCoordinator *closeCoord = [FixtureTransitionCoordinator new];
    closeCoord.transitionDuration = 0.4;
    vc.fixtureCoordinator = closeCoord;
    announceTransition(vc, YES, NO, @"closes");
    HARNESS_CHECK(SGPlayerTransitionEnds() > 0 && started == 1 && ended == 1 && closeCoord.completion != nil);
    HARNESS_CHECK(SGPlayerRenderHoldEnds() == SGPlayerTransitionEnds());
    vc.fixtureCoordinator = nil;
    announceTransition(vc, YES, YES, @"opens");
    HARNESS_CHECK(SGPlayerTransitionEnds() == 0 && started == 1 && ended == 2);
    FixtureTransitionContext *staleCtx = [FixtureTransitionContext new];
    closeCoord.completion(staleCtx);
    HARNESS_CHECK(SGPlayerTransitionEnds() == 0 && ended == 2);

    // 3. Cancelled animated close restores open state so a following non-animated close notifies ended.
    FixtureTransitionCoordinator *cancelCoord = [FixtureTransitionCoordinator new];
    cancelCoord.transitionDuration = 0.3;
    cancelCoord.initiallyInteractive = YES;
    vc.fixtureCoordinator = cancelCoord;
    announceTransition(vc, YES, NO, @"closes");
    HARNESS_CHECK(SGPlayerTransitionEnds() > 0 && started == 2 && ended == 2);
    HARNESS_CHECK(!SGPlayerRenderHoldEnds());
    FixtureTransitionContext *cancelledCtx = [FixtureTransitionContext new];
    cancelledCtx.cancelled = YES;
    cancelCoord.completion(cancelledCtx);
    HARNESS_CHECK(SGPlayerTransitionEnds() == 0 && ended == 3);
    vc.fixtureCoordinator = nil;
    announceTransition(vc, NO, NO, @"closes");
    HARNESS_CHECK(SGPlayerTransitionEnds() == 0 && ended == 4);

    vc.fixtureCoordinator = closeCoord;
    announceTransition(vc, YES, YES, @"opens");
    HARNESS_CHECK(SGPlayerRenderHoldEnds() > 0);
    closeCoord.completion(staleCtx);
    vc.fixtureCoordinator = cancelCoord;
    announceTransition(vc, YES, NO, @"closes");
    HARNESS_CHECK(!SGPlayerRenderHoldEnds() && SGPlayerTransitionEnds() > 0);
    cancelCoord.completion(staleCtx);
    HARNESS_CHECK(!SGPlayerTransitionEnds() && !SGPlayerRenderHoldEnds() && ended == 6);

    [NSNotificationCenter.defaultCenter removeObserver:startToken];
    [NSNotificationCenter.defaultCenter removeObserver:endToken];
    puts("motion lifecycle: PlayerEvents transition producer passed");
}

#pragma mark - the scenarios

static UIView *overlay;
static int posts;
static NSURL *fileA, *fileB;
static NSString *const kTrack = @"spotify:track:a";

@interface InteractiveFieldController : FixtureFieldController @end
@implementation InteractiveFieldController
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return (id)self; }
- (BOOL)initiallyInteractive { return YES; }
- (UIView *)viewForKey:(UITransitionContextViewKey)key {
    return [key isEqual:UITransitionContextFromViewKey] ? overlay : nil;
}
@end

static UIImage *imageOf(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    UIImage *picture = [UIImage imageWithCGImage:image];
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return picture;
}

static void post(NSNotificationName name) {
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
}

// Spotify's animator writing the overlay's alpha; SGRObserveVisibility reports the setter.
static void overlayAlpha(CGFloat alpha) {
    overlay.alpha = alpha;
    visibilityChanged();
}

// The player open and in front, the clip of the playing track on screen, counters at zero.
static SGRPlayerMotionView *seat(void) {
    harnessAppState = UIApplicationStateActive;
    sg_inactive = NO;
    overlay.alpha = 1;
    field_viewWillAppear();
    field_viewDidAppear();
    HARNESS_CHECK(SGRPlayerIsVisible() && !SGRPlayerClosePending());
    sg_track = sg_shown = kTrack;
    sg_motion = [SGRPlayerMotionView new];
    sg_motionFile = fileA;
    clears = rebuilds = posterReads = posts = 0;
    sg_follower.restarts = 0;
    return sg_motion;
}

static void modeArtwork(void) {
    seat();
    forget();
    for (activeMode = SGModeNormal; activeMode < SGModeCount; activeMode++) {
        backgroundChoice = modeChoice = oldMotion = -1;
        HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundAnimated && clipWanted());
        oldMotion = 0;
        HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundStill);
        oldMotion = 1;
        HARNESS_CHECK(SGRPlayerBackground() == SGRPlayerBackgroundColours);
        for (backgroundChoice = SGRPlayerBackgroundStill; backgroundChoice <= SGRPlayerBackgroundPhoto; backgroundChoice++) {
            HARNESS_CHECK(SGRPlayerBackground() == backgroundChoice);
        }
        backgroundChoice = SGRPlayerBackgroundFluid;
        for (modeChoice = SGRPlayerBackgroundStill; modeChoice <= SGRPlayerBackgroundScene; modeChoice++) {
            HARNESS_CHECK(SGRPlayerBackground() == (activeMode ? modeChoice : backgroundChoice));
            HARNESS_CHECK(!SGRPlayerCoverHidden());
        }
        HARNESS_CHECK(SGRPlayerBackground() == backgroundChoice); // Invalid stored override.
    }

    activeMode = SGModeNightCity;
    backgroundChoice = modeChoice = oldMotion = -1;
    UIView *first = [[UIView alloc] initWithFrame:screen.bounds];
    UIView *next = [[UIView alloc] initWithFrame:screen.bounds];
    coverList = first;
    holdPoster = YES;
    show(kTrack, fileA);
    HARNESS_CHECK(pendingPoster && !SGRPlayerCoverHidden() && !first.layer.mask);
    holdPoster = NO;
    pendingPoster(tallPoster);
    pendingPoster = nil;
    HARNESS_CHECK(sg_motion && SGRPlayerCoverHidden() && first.layer.mask && first.layer.mask.opacity == 0);
    coverList = next;
    setCoverShown(coverWanted(), NO);
    HARNESS_CHECK(!first.layer.mask && next.layer.mask && next.layer.mask.opacity == 0);
    CALayer *foreign = [CALayer layer];
    next.layer.mask = foreign;
    coverList = first;
    setCoverShown(coverWanted(), NO);
    HARNESS_CHECK(next.layer.mask == foreign && first.layer.mask && first.layer.mask.opacity == 0);

    // A fully loaded wallpaper must release a previous Canvas mask and keep the underlying GPU field asleep.
    modeChoice = SGRPlayerBackgroundScene;
    backdropShowing = YES;
    SGRPlayerBackgroundDidChange();
    HARNESS_CHECK(!sg_motion && !sg_follower && !clipWanted() && !SGRPlayerCoverHidden() && !first.layer.mask);
    HARNESS_CHECK(!sg_field.fluid && !sg_field.flows && !sg_field.showsBackdrop && sg_field.motionHeld);
    sg_customVideo = screen;
    HARNESS_CHECK(!SGRPlayerCoverHidden());
    sg_customVideo = nil;
    // A late response from a discarded Canvas lookup must not cover the sleeve either.
    modeChoice = -1;
    backdropShowing = NO;
    SGRPlayerBackgroundDidChange();
    SGRPlayerHoldField();
    HARNESS_CHECK(sg_follower && clipWanted() && sg_field.fluid && !sg_field.motionHeld);
    holdPoster = YES;
    show(kTrack, fileB);
    HARNESS_CHECK(pendingPoster && !first.layer.mask);
    modeChoice = SGRPlayerBackgroundScene;
    backdropShowing = YES;
    SGRPlayerBackgroundDidChange();
    holdPoster = NO;
    pendingPoster(tallPoster);
    pendingPoster = nil;
    HARNESS_CHECK(!sg_motion && !SGRPlayerCoverHidden() && !first.layer.mask);
    activeMode = SGModeNormal;
    backdropShowing = NO;
    backgroundChoice = SGRPlayerBackgroundAnimated;
    SGRPlayerBackgroundDidChange();
    HARNESS_CHECK(sg_follower && clipWanted());
    modeChoice = -1;
    coverList = nil;
    puts("motion lifecycle: all modes inherit the player, wallpaper releases Canvas and reused pagers keep their covers");
}

static void canvasArtwork(void) {
    seat();
    forget();
    harnessPlayingURI = kTrack;
    sg_follower.walks = YES;
    coverList = [[UIView alloc] initWithFrame:screen.bounds];
    post(UIApplicationDidBecomeActiveNotification);
    sg_follower.foundSource = SGArtworkCanvas;
    motion_found(kTrack, fileA);
    SGRPlayerMotionView *full = sg_motion;
    HARNESS_CHECK(full.canvas && !sg_coverClip && SGRPlayerCoverHidden() && coverList.layer.mask);
    int walks = sg_follower.restarts;
    setCoverage(SGShaderPortFieldOnly);
    HARNESS_CHECK(full.stopped && !sg_motion && !sg_coverClip && sg_field.covered);
    HARNESS_CHECK(!coverList.layer.mask && !SGRPlayerCoverHidden() && alreadyShowing(kTrack, fileA));
    setCoverage(SGShaderPortFieldOnly);
    motion_found(kTrack, fileA);
    HARNESS_CHECK(!sg_motion && !sg_coverClip && posterReads == 1 && sg_follower.restarts == walks);
    setCoverage(SGShaderPortUncovered);
    HARNESS_CHECK(sg_motion.canvas && !sg_coverClip && SGRPlayerCoverHidden() && coverList.layer.mask);
    HARNESS_CHECK(posterReads == 1 && sg_follower.restarts == walks);

    // Even a square Canvas uses the field. Capture its source before the
    // asynchronous poster arrives, including a shader taking the field mid-read.
    holdPoster = YES;
    motion_found(kTrack, fileB);
    setCoverage(SGShaderPortFieldOnly);
    HARNESS_CHECK(pendingPoster);
    sg_follower.foundSource = SGArtworkApple;
    pendingPoster(imageOf(100, 100));
    pendingPoster = nil;
    holdPoster = NO;
    HARNESS_CHECK(!sg_motion && !sg_coverClip && !coverList.layer.mask && alreadyShowing(kTrack, fileB));
    setCoverage(SGShaderPortUncovered);
    HARNESS_CHECK(sg_motion.canvas && !sg_coverClip && SGRPlayerCoverHidden() && coverList.layer.mask);

    // A deferred Canvas must never move onto a new track or a selected cover.
    setCoverage(SGShaderPortFieldOnly);
    harnessPlayingURI = @"spotify:track:next";
    HARNESS_CHECK(beginTrack(harnessPlayingURI) && !sg_motionFile && !sg_motionPoster);
    setCoverage(SGShaderPortUncovered);
    HARNESS_CHECK(!sg_motion && !sg_coverClip && !coverList.layer.mask);
    holdPoster = YES;
    motion_found(harnessPlayingURI, fileB);
    HARNESS_CHECK(pendingPoster);
    pendingPoster(imageOf(100, 100));
    pendingPoster = nil;
    holdPoster = NO;
    HARNESS_CHECK(sg_coverClip.inCover && !sg_motion && !sg_motionCanvas && !coverList.layer.mask);
    clear(NO);
    sg_follower.walks = NO;
    sg_follower.foundSource = nil;
    coverList = nil;
    harnessPlayingURI = nil;
    puts("motion lifecycle: Canvas fills the player, defers to a chosen effect and releases on skip");
}

static void shaderArtwork(void) {
    seat();
    forget();
    harnessPlayingURI = kTrack;
    sg_follower.walks = YES;
    coverList = [[UIView alloc] initWithFrame:screen.bounds];
    post(UIApplicationDidBecomeActiveNotification);
    sg_follower.foundSource = SGArtworkApple;
    show(kTrack, fileA);
    SGRPlayerMotionView *full = sg_motion;
    HARNESS_CHECK(full && coverList.layer.mask && SGRPlayerCoverHidden());
    int walks = sg_follower.restarts;
    setCoverage(SGShaderPortFieldOnly);
    SGRPlayerMotionView *album = sg_coverClip;
    HARNESS_CHECK(full.stopped && !sg_motion && album.inCover && sg_field.covered);
    HARNESS_CHECK(!coverList.layer.mask && !SGRPlayerCoverHidden() && alreadyShowing(kTrack, fileA));
    setCoverage(SGShaderPortFieldOnly);
    show(kTrack, fileA);
    HARNESS_CHECK(sg_coverClip == album && posterReads == 1 && sg_follower.restarts == walks);
    setCoverage(SGShaderPortUncovered);
    HARNESS_CHECK(album.stopped && sg_motion && !sg_coverClip && SGRPlayerCoverHidden());
    HARNESS_CHECK(coverList.layer.mask && posterReads == 1 && sg_follower.restarts == walks);

    // A field change while the next poster is pending must use the current slot.
    holdPoster = YES;
    show(kTrack, fileB);
    setCoverage(SGShaderPortFieldOnly);
    HARNESS_CHECK(pendingPoster);
    pendingPoster(tallPoster);
    holdPoster = NO;
    pendingPoster = nil;
    HARNESS_CHECK(sg_coverClip.inCover && alreadyShowing(kTrack, fileB) && !coverList.layer.mask);
    SGRPlayerMotionCoverReplaced(YES);
    HARNESS_CHECK(!consumerVisible() && !sg_motion && !sg_coverClip && !sg_follower.lookup);
    SGRPlayerMotionCoverReplaced(NO);
    HARNESS_CHECK(sg_follower.lookup && !SGRPlayerCoverHidden());
    show(kTrack, fileB);

    // Full-screen fallback cannot draw behind Prism. Keep the real sleeve
    // visible and respect the saved switch, including under Reduce Motion.
    stillOn = YES;
    SGRPlayerStillChanged();
    harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"shader-cover";
    harnessArtwork = imageOf(600, 600);
    harnessMotionAllowed = NO;
    HARNESS_CHECK(!showStill() && !sg_motion && !sg_coverClip && !sg_follower.lookup);
    HARNESS_CHECK(!SGRPlayerCoverHidden() && !coverList.layer.mask && sg_field.covered && stillOn);
    setCoverage(SGShaderPortUncovered);
    HARNESS_CHECK(sg_motion.stillImage == harnessArtwork && coverList.layer.mask && SGRPlayerCoverHidden());
    setCoverage(SGShaderPortFieldOnly);
    HARNESS_CHECK(!sg_motion && !SGRPlayerCoverHidden() && !coverList.layer.mask);
    stillOn = NO;
    SGRPlayerStillChanged();
    HARNESS_CHECK(!sg_follower.lookup && !SGRPlayerCoverHidden());

    CALayer *foreign = [CALayer layer];
    coverList.layer.mask = foreign;
    harnessMotionAllowed = YES;
    setCoverage(SGShaderPortFieldAndCover);
    HARNESS_CHECK(!consumerVisible() && !sg_follower.lookup && coverList.layer.mask == foreign);
    coverList.layer.mask = nil;
    setCoverage(SGShaderPortVideo);
    show(kTrack, fileA);
    HARNESS_CHECK(sg_motion && !sg_coverClip && SGRPlayerCoverHidden() && coverList.layer.mask);
    setCoverage(SGShaderPortUncovered);
    clear(NO);
    HARNESS_CHECK(!coverList.layer.mask && !sg_field.covered);
    coverList = nil;
    sg_follower.walks = NO;
    sg_follower.foundSource = nil;
    harnessArtwork = nil;
    harnessArtworkURI = harnessArtworkIdentity = harnessPlayingURI = nil;
    puts("motion lifecycle: Prism leaves artwork visible, releases the full-screen sampler and restores the selected presentation");
}

static void playbackHolds(void) {
    seat();
    sg_motion = nil;
    SGRPlayerHoldField();
    HARNESS_CHECK(sg_field.fluid && !sg_field.motionHeld);
    int paints = redraws, writes = holdWrites;
    for (int i = 0; i < 120; i++) field_report(SGPlayerState());
    HARNESS_CHECK(holdWrites == writes);
    fieldClock.isBuffering = YES;
    field_report(SGPlayerState());
    HARNESS_CHECK(sg_field.motionHeld && holdWrites == writes + 1);
    fieldClock.isLoading = YES;
    fieldClock.isBuffering = NO;
    field_report(SGPlayerState());
    fieldClock.playbackSpeed = 0;
    fieldClock.isLoading = NO;
    field_report(SGPlayerState());
    HARNESS_CHECK(sg_field.motionHeld && holdWrites == writes + 1);
    fieldClock.playbackSpeed = 1;
    field_report(SGPlayerState());
    HARNESS_CHECK(!sg_field.motionHeld && holdWrites == writes + 2 && redraws == paints);
    fieldClock.isBuffering = YES;
    field_report(SGPlayerState());
    clipMoving = YES;
    fieldClock.isBuffering = NO;
    field_report(SGPlayerState());
    HARNESS_CHECK(sg_field.motionHeld);
    clipMoving = NO;
    SGRPlayerHoldField();
    HARNESS_CHECK(!sg_field.motionHeld);
    puts("motion lifecycle: report-only holds and resumes leave the palette and covering clip in place");
}

static void owningScene(void) {
    SGRPlayerMotionView *clip = seat();
    harnessPlayingURI = kTrack;
    sg_follower.walks = YES;
    screen.activationState = UISceneActivationStateForegroundInactive;
    HARNESS_CHECK(!consumerVisible() && !beginTrack(kTrack) && sg_motion == clip && !clip.stopped);
    motion_found(kTrack, fileB);
    HARNESS_CHECK(!posterReads && !clears);
    screen.activationState = UISceneActivationStateBackground;
    [NSNotificationCenter.defaultCenter postNotificationName:UISceneDidEnterBackgroundNotification object:screen];
    motion_found(kTrack, fileB);
    HARNESS_CHECK(!sg_follower.lookup && sg_motion == clip && !posterReads);
    int walks = sg_follower.restarts;
    [NSNotificationCenter.defaultCenter postNotificationName:SGSceneActivityDidChangeNotification object:screen];
    HARNESS_CHECK(sg_follower.restarts == walks);
    screen.activationState = UISceneActivationStateForegroundActive;
    [NSNotificationCenter.defaultCenter postNotificationName:SGSceneActivityDidChangeNotification object:overlay];
    HARNESS_CHECK(sg_follower.restarts == walks);
    [NSNotificationCenter.defaultCenter postNotificationName:SGSceneActivityDidChangeNotification object:screen];
    HARNESS_CHECK(sg_follower.lookup && sg_motion == clip && sg_follower.restarts == walks + 1);
    sg_follower.walks = NO;
    harnessPlayingURI = nil;
    puts("motion lifecycle: the owning scene suspends lookup without an app-wide background transition");
}

static void dragLetGoBack(void) {
    SGRPlayerMotionView *clip = seat();
    field_viewWillDisappear();
    overlayAlpha(0);   // the close's end alpha, given as the drag starts
    HARNESS_CHECK(!SGRPlayerIsVisible() && SGRPlayerClosePending());
    HARNESS_CHECK(clears == 0 && sg_motion == clip);
    int restartsHeld = sg_follower.restarts;
    // A walk's answer while held is not shown (the player cannot be seen), and nothing is read for it.
    show(kTrack, fileA);
    HARNESS_CHECK(posterReads == 0 && rebuilds == 0 && sg_motion == clip);
    overlayAlpha(1);   // the animator ends where it began
    field_viewWillAppear();
    field_viewDidAppear();
    HARNESS_CHECK(SGRPlayerIsVisible() && !SGRPlayerClosePending());
    HARNESS_CHECK(clears == 0 && sg_motion == clip);
    HARNESS_CHECK(sg_follower.restarts > restartsHeld);   // walked again once seen
    // The walk finds the file on screen: the clip plays on, no poster is read and no copy fades in.
    show(kTrack, fileA);
    HARNESS_CHECK(posterReads == 0 && rebuilds == 0 && sg_motion == clip && [sg_shown isEqualToString:kTrack]);
    // Another file for the track (its Canvas came late) still replaces it.
    show(kTrack, fileB);
    HARNESS_CHECK(posterReads == 1 && rebuilds == 1 && sg_motion && sg_motion != clip);
    puts("motion lifecycle: a close dragged a little and let go back keeps the clip");
}

// The field goes on drawing while the close is dragged, and stops once the close is over.
static void fieldThroughDrag(void) {
    seat();
    SGRArtworkField *field = sg_field;
    HARNESS_CHECK(!field.offscreen);
    FixtureFieldController *automatic = fieldController;
    fieldController = [InteractiveFieldController new];
    fieldController.view = overlay;
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(SGRPlayerIsVisible() && !field.offscreen);
    overlayAlpha(1);
    field_viewWillAppear();
    field_viewDidAppear();
    fieldController.view = nil;
    fieldController = automatic;
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(!SGRPlayerIsVisible() && SGRPlayerClosePending() && !field.offscreen);
    overlayAlpha(0.5);
    HARNESS_CHECK(!field.offscreen);
    overlayAlpha(1);
    field_viewWillAppear();
    field_viewDidAppear();
    HARNESS_CHECK(!field.offscreen);
    // Let go to close: ended by viewDidDisappear.
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(!field.offscreen);
    field_viewDidDisappear();
    HARNESS_CHECK(!SGRPlayerClosePending() && field.offscreen);
    // Ended by the coordinator alone.
    seat();
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(!field.offscreen);
    post(SGPlayerTransitionEndedNotification);
    HARNESS_CHECK(!SGRPlayerClosePending() && field.offscreen);
    // The field out of its window mid close.
    seat();
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(!field.offscreen);
    inScreen = NO;
    visibilityChanged();
    HARNESS_CHECK(!SGRPlayerClosePending() && field.offscreen);
    inScreen = YES;
    overlayAlpha(1);
    field_viewWillAppear();
    field_viewDidAppear();
    HARNESS_CHECK(!field.offscreen);
    puts("motion lifecycle: the field draws through a dragged close and stops when the close is over");
}

// A song whose walk found no clip, with Colors chosen for it: walking it again (Notification Center, a dragged close
// let go back) keeps the Colors field, and only an answer changes it.
static void noClipWalkedAgain(void) {
    seat();
    forget();
    storedNoClip = SGRPlayerBackgroundColours;
    harnessPlayingURI = kTrack;
    beginTrack(kTrack);
    motion_found(kTrack, nil);
    SGRArtworkField *field = sg_field;
    HARNESS_CHECK(SGRPlayerTrackHasNoClip() && field.flows && !field.fluid);
    redraws = 0;
    sg_follower.walks = YES;
    int restarts = sg_follower.restarts;
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateInactive;
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_follower.restarts == restarts + 2);
    HARNESS_CHECK(SGRPlayerTrackHasNoClip() && redraws == 0 && field.flows && !field.fluid);
    motion_found(kTrack, nil);
    HARNESS_CHECK(redraws == 0 && field.flows);
    field_viewWillDisappear();
    overlayAlpha(0);
    overlayAlpha(1);
    field_viewWillAppear();
    field_viewDidAppear();
    HARNESS_CHECK(sg_follower.restarts > restarts + 2);
    HARNESS_CHECK(SGRPlayerTrackHasNoClip() && redraws == 0 && field.flows);
    motion_found(kTrack, nil);
    HARNESS_CHECK(redraws == 0 && field.flows && !field.fluid);
    // A clip found for it later (its Canvas came late): Fluid under the clip, and the Visualizer told.
    int updates = visualiserUpdates;
    motion_found(kTrack, fileA);
    HARNESS_CHECK(!SGRPlayerTrackHasNoClip() && field.fluid && !field.flows && visualiserUpdates > updates && sg_motion);
    motion_found(kTrack, nil);
    HARNESS_CHECK(SGRPlayerTrackHasNoClip() && field.flows);
    // Another track has no answer yet: Fluid until its walk gives one.
    harnessPlayingURI = @"spotify:track:b";
    beginTrack(harnessPlayingURI);
    HARNESS_CHECK(!SGRPlayerTrackHasNoClip() && field.fluid && !field.flows);
    motion_found(harnessPlayingURI, nil);
    HARNESS_CHECK(SGRPlayerTrackHasNoClip() && field.flows && !field.fluid);
    sg_follower.walks = NO;
    harnessPlayingURI = nil;
    sg_noClip = nil;
    puts("motion lifecycle: a song without a clip keeps its Colors field while it is walked again");
}

// Still or Colors stored before the Visualizer or the full-screen cover was chosen leaves the field Fluid under them.
static void fieldUnderStandIns(void) {
    SGRArtworkField *field = [[SGRArtworkField alloc] initWithFrame:CGRectZero];
    for (NSNumber *stored in @[@(SGRPlayerBackgroundStill), @(SGRPlayerBackgroundColours)]) {
        storedNoClip = stored.integerValue;
        SGRPlayerConfigureField(field, YES);
        HARNESS_CHECK(field.flows == (storedNoClip == SGRPlayerBackgroundColours) && !field.fluid);
        visualiserOn = YES;
        SGRPlayerConfigureField(field, YES);
        HARNESS_CHECK(field.fluid && !field.flows);
        visualiserOn = NO;
        stillOn = YES;
        SGRPlayerConfigureField(field, NO);
        HARNESS_CHECK(field.fluid && !field.flows);
        SGRPlayerConfigureField(field, YES);
        HARNESS_CHECK(field.fluid && !field.flows);
        stillOn = NO;
    }
    storedNoClip = SGRPlayerBackgroundColours;
    puts("motion lifecycle: the field is Fluid under the Visualizer and the full-screen cover");
}

static void closeEnds(void) {
    seat();
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(clears == 0 && sg_motion);
    int before = posts;
    field_viewDidDisappear();
    HARNESS_CHECK(posts == before + 1);   // the end of the close is told, though the player was already unseen
    HARNESS_CHECK(clears == 1 && !lastClearAnimated && !sg_motion);
    HARNESS_CHECK(!SGRPlayerClosePending());
    puts("motion lifecycle: a close that ends lets the clip go at once");
}

static void coveredInk(void) {
    seat();
    HARNESS_CHECK(inkSource == sg_field);
    HARNESS_CHECK(!inkMoving);
    clipMoving = YES;
    SGRPlayerHoldField();
    HARNESS_CHECK(inkMoving);
    clipMoving = NO;
    visualiserMoving = YES;
    SGRPlayerHoldField();
    HARNESS_CHECK(inkMoving);
    visualiserMoving = NO;
    sg_field.artworkMoving = YES;
    SGRPlayerHoldField();
    HARNESS_CHECK(inkMoving);
    sg_field.artworkMoving = NO;
    SGRPlayerHoldField();
    HARNESS_CHECK(!inkMoving);
    coveredWindow = fixtureWindow(sg_field);
    post(SGRPlayerVisibilityDidChangeNotification);
    HARNESS_CHECK(posts == 1 && !inkSource && sg_field.offscreen);
    post(UIApplicationWillResignActiveNotification);
    post(UIApplicationDidBecomeActiveNotification);
    __block BOOL activeDelivered = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ activeDelivered = YES; });
    HARNESS_AWAIT(activeDelivered);
    HARNESS_CHECK(!inkSource);
    coveredWindow = nil;
    post(SGRPlayerVisibilityDidChangeNotification);
    HARNESS_CHECK(posts == 2 && inkSource == sg_field && !sg_field.offscreen);
    puts("backdrop ink: landscape holds sampling across activation and releases it without a second notification");
}

static void closeEndedByCoordinator(void) {
    seat();
    field_viewWillDisappear();
    overlayAlpha(0);
    HARNESS_CHECK(clears == 0 && sg_motion);
    post(SGPlayerTransitionEndedNotification);   // no didDisappear: the coordinator's end alone
    HARNESS_CHECK(clears == 1 && !lastClearAnimated && !sg_motion);
    puts("motion lifecycle: a close the coordinator ended lets the clip go");
}

static void coveredSkip(void) {
    SGRPlayerMotionView *outgoing = seat();
    UIView *host = [UIView new];
    [host addSubview:outgoing];
    HARNESS_CHECK(outgoing.superview == host && !outgoing.window && !sg_field.window);
    coveredWindow = fixtureWindow(sg_field);
    post(SGRPlayerVisibilityDidChangeNotification);
    harnessPlayingURI = @"spotify:track:covered-skip";
    HARNESS_CHECK(!beginTrack(harnessPlayingURI));
    HARNESS_CHECK(outgoing.stopped && !outgoing.superview && !host.subviews.count);
    sg_follower.walks = YES;
    coveredWindow = nil;
    int before = sg_follower.restarts;
    post(SGRPlayerVisibilityDidChangeNotification);
    HARNESS_CHECK(sg_follower.lookup && sg_follower.restarts == before + 1);
    holdPoster = YES;
    motion_found(harnessPlayingURI, fileB);
    HARNESS_CHECK(pendingPoster);
    post(SGRPlayerVisibilityDidChangeNotification); // the fade finished during the poster read
    HARNESS_CHECK(sg_follower.restarts == before + 1);
    pendingPoster(tallPoster);
    HARNESS_CHECK([sg_shown isEqualToString:harnessPlayingURI] && [sg_motionFile isEqual:fileB]);
    pendingPoster = nil;
    holdPoster = sg_follower.walks = NO;
    harnessPlayingURI = nil;
    puts("motion lifecycle: both dismissal notifications share one lookup and the covered skip's poster survives");
}

static void notificationCenter(SGRPlayerMotionView *(^put)(void)) {
    SGRPlayerMotionView *clip = put();
    post(UIApplicationWillResignActiveNotification);   // still active as it is posted
    harnessAppState = UIApplicationStateInactive;
    HARNESS_CHECK(sg_inactive && clears == 0 && sg_follower.restarts == 0);
    HARNESS_CHECK(sg_motion == clip || sg_coverClip == clip);
    show(kTrack, fileA);
    HARNESS_CHECK(posterReads == 0 && rebuilds == 0);
    visibilityChanged();   // PlayerField.x's own pass changes nothing
    HARNESS_CHECK(clears == 0);
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(!sg_inactive && clears == 0 && sg_follower.restarts == 1);
    HARNESS_CHECK(sg_motion == clip || sg_coverClip == clip);
    show(kTrack, fileA);
    HARNESS_CHECK(posterReads == 0 && rebuilds == 0 && (sg_motion == clip || sg_coverClip == clip));
}

static void background(UIApplicationState stateAtPost, BOOL square) {
    SGRPlayerMotionView *clip = seat();
    if (square) {
        sg_coverClip = clip;
        sg_motion = nil;
    }
    harnessPlayingURI = kTrack;
    sg_follower.walks = sg_follower.lookup = YES;
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = stateAtPost;
    post(UIApplicationDidEnterBackgroundNotification);
    HARNESS_CHECK((square ? sg_coverClip : sg_motion) == clip && clears == 0);
    HARNESS_CHECK(!sg_follower.lookup);
    HARNESS_CHECK(square || SGRPlayerCoverHidden());
    motion_found(kTrack, fileB);
    HARNESS_CHECK(posterReads == 0 && rebuilds == 0);
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_follower.lookup && (square || SGRPlayerCoverHidden()));
    motion_found(kTrack, fileA);
    HARNESS_CHECK((square ? sg_coverClip : sg_motion) == clip && clears == 0 && posterReads == 0 && rebuilds == 0);
    sg_follower.walks = NO;
    harnessPlayingURI = nil;
    forget();
}

static void backgroundMemoryWarning(void) {
    seat();
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateBackground;
    post(UIApplicationDidEnterBackgroundNotification);
    HARNESS_CHECK(SGRPlayerCoverHidden());
    post(UIApplicationDidReceiveMemoryWarningNotification);
    HARNESS_CHECK(!sg_motion && !sg_coverClip && !SGRPlayerCoverHidden() && !lastClearAnimated);
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    puts("motion lifecycle: a memory warning releases the held clip and uncovers the cover");
}

static void inactiveOverHiddenPlayer(void) {
    seat();
    overlay.alpha = 0;   // the player not on screen, and no close under way
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(clears == 1 && !sg_motion);
    harnessAppState = UIApplicationStateActive;
    overlay.alpha = 1;
    post(UIApplicationDidBecomeActiveNotification);
    puts("motion lifecycle: an inactive app over a player that is not seen lets the clip go");
}

static void inactiveWithoutClip(void) {
    seat();
    forget();
    post(UIApplicationWillResignActiveNotification);
    HARNESS_CHECK(clears == 1 && sg_follower.restarts == 1);   // as before: nothing held, the walk begun again
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_follower.restarts == 2);
}

static void squareClipStillPreference(void) {
    seat();
    forget();
    UIImage *savedPoster = tallPoster;
    UIImage *squarePoster = imageOf(100, 100);
    tallPoster = squarePoster;
    stillOn = NO;
    show(kTrack, fileA);
    HARNESS_CHECK(sg_coverClip != nil && !sg_motion && [sg_motionFile isEqual:fileA] && alreadyShowing(kTrack, fileA));
    SGRPlayerMotionView *square = sg_coverClip;
    HARNESS_CHECK(square.inCover && !square.stopped && !SGRPlayerCoverHidden());
    stillOn = YES;
    HARNESS_CHECK(!alreadyShowing(kTrack, fileA));
    show(kTrack, fileA);
    HARNESS_CHECK(sg_motion != nil && !sg_coverClip && [sg_motionFile isEqual:fileA] && alreadyShowing(kTrack, fileA));
    SGRPlayerMotionView *full = sg_motion;
    HARNESS_CHECK(square.stopped && !full.stopped && SGRPlayerCoverHidden());
    stillOn = NO;
    HARNESS_CHECK(!alreadyShowing(kTrack, fileA));
    show(kTrack, fileA);
    HARNESS_CHECK(sg_coverClip != nil && !sg_motion && [sg_motionFile isEqual:fileA] && alreadyShowing(kTrack, fileA));
    HARNESS_CHECK(full.stopped && sg_coverClip != square && !sg_coverClip.stopped && !SGRPlayerCoverHidden());
    // A delayed failure from either retired view must leave the current copy of the same clip alone.
    SGRPlayerMotionView *current = sg_coverClip;
    HARNESS_CHECK(square.gaveUp && full.gaveUp);
    square.gaveUp(@"late square failure");
    full.gaveUp(@"late full-screen failure");
    HARNESS_CHECK(sg_coverClip == current && !current.stopped && alreadyShowing(kTrack, fileA));
    tallPoster = savedPoster;
    show(kTrack, fileB);
    HARNESS_CHECK(sg_motion != nil && !sg_coverClip && alreadyShowing(kTrack, fileB));
    stillOn = YES;
    HARNESS_CHECK(alreadyShowing(kTrack, fileB));
    stillOn = NO;
    forget();
    puts("motion lifecycle: 1:1 clips route full-screen when stillOn is enabled and in-cover when disabled");
}

static void motionHeldOffWithStill(void) {
    seat();
    forget();
    UIImage *cover = imageOf(600, 600);
    harnessArtwork = cover;
    harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"id-hold";
    stillOn = YES;
    harnessMotionAllowed = YES;
    sg_noClip = kTrack;
    HARNESS_CHECK(showStill() && sg_motion != nil && [sg_stillOf isEqualToString:@"id-hold"]);
    SGRPlayerMotionView *existingStill = sg_motion;
    clears = rebuilds = 0;
    // Flipping motionAllowed off keeps an already-showing static still without lookup or rebuild.
    harnessMotionAllowed = NO;
    HARNESS_CHECK(!beginTrack(kTrack) && sg_motion == existingStill && clears == 0 && rebuilds == 0);
    // Flipping motionAllowed off while a video clip plays tears down the clip and replaces it with the static still.
    sg_noClip = nil;
    sg_stillOf = nil;
    sg_motionFile = fileA;
    sg_motion = [SGRPlayerMotionView new];
    sg_shown = kTrack;
    HARNESS_CHECK(!beginTrack(kTrack) && sg_motion != nil && !sg_motionFile && [sg_stillOf isEqualToString:@"id-hold"]);
    // With stillOn disabled, motionAllowed off clears an active clip and declines lookup.
    stillOn = NO;
    sg_stillOf = nil;
    sg_motionFile = fileA;
    sg_motion = [SGRPlayerMotionView new];
    sg_shown = kTrack;
    HARNESS_CHECK(!beginTrack(kTrack) && !sg_motion && !sg_coverClip);
    harnessMotionAllowed = YES;
    harnessArtwork = nil;
    harnessArtworkURI = harnessArtworkIdentity = nil;
    sg_noClip = nil;
    forget();
    puts("motion lifecycle: motion hold-off preserves or substitutes static stills and blocks clip lookups");
}

static void optimizedBackground(void) {
    seat();
    harnessPlayingURI = harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"id-power";
    harnessArtwork = imageOf(600, 600);
    stillOn = YES;
    sg_follower.walks = YES;
    harnessMotionAllowed = NO;
    post(NSProcessInfoPowerStateDidChangeNotification);
    HARNESS_AWAIT(sg_stillOf && sg_motion);

    // Switching optimization during Low Power Mode changes the renderer even though clips stay off.
    harnessOptimized = YES;
    post(SGOptimizedModeDidChange);
    HARNESS_AWAIT(!sg_motion && !sg_field.fluid && !sg_field.flows && !sg_field.showsBackdrop);
    HARNESS_CHECK(!sg_follower.lookup && stillOn && backgroundChoice == SGRPlayerBackgroundAnimated);
    for (NSInteger i = SGRPlayerBackgroundStill; i <= SGRPlayerBackgroundPhoto; i++) {
        backgroundChoice = (SGRPlayerBackgroundKind)i;
        SGRPlayerHoldField();
        HARNESS_CHECK(!sg_field.fluid && !sg_field.flows && !sg_field.showsBackdrop);
        HARNESS_CHECK(SGRPlayerRenderedBackground() == (i <= SGRPlayerBackgroundVisualiser ? SGRPlayerBackgroundStill : i));
    }
    backgroundChoice = SGRPlayerBackgroundAnimated;
    harnessOptimized = NO;
    post(SGOptimizedModeDidChange);
    HARNESS_AWAIT(sg_stillOf && sg_motion && sg_field.fluid && sg_field.showsBackdrop);
    HARNESS_CHECK(!sg_follower.lookup);
    harnessMotionAllowed = YES;
    post(NSProcessInfoPowerStateDidChangeNotification);
    HARNESS_AWAIT(sg_follower.lookup);
    sg_follower.walks = NO;
    stillOn = NO;
    harnessArtwork = nil;
    harnessPlayingURI = harnessArtworkURI = harnessArtworkIdentity = nil;
    forget();
    puts("motion lifecycle: optimized mode suspends artwork effects and restores the selected background");
}

static void posterFailureFallsBackToStill(void) {
    seat();
    forget();
    UIImage *cover = imageOf(600, 600);
    harnessArtwork = cover;
    harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"id-poster-fail";
    harnessPlayingURI = kTrack;
    stillOn = YES;
    holdPoster = YES;
    int updates = visualiserUpdates;
    motion_found(kTrack, fileA);
    HARNESS_CHECK(pendingPoster != nil);
    pendingPoster(nil);
    pendingPoster = nil;
    holdPoster = NO;
    HARNESS_CHECK(SGRPlayerTrackHasNoClip() && sg_motion != nil && [sg_stillOf isEqualToString:@"id-poster-fail"]
                  && sg_motion.stillImage == cover && visualiserUpdates > updates);
    harnessPlayingURI = @"spotify:track:failed-poster-before-art";
    HARNESS_CHECK(beginTrack(harnessPlayingURI));
    holdPoster = YES;
    motion_found(harnessPlayingURI, fileB);
    HARNESS_CHECK(pendingPoster != nil);
    pendingPoster(nil);
    pendingPoster = nil;
    holdPoster = NO;
    HARNESS_CHECK(sg_motion.stillImage == cover && SGRPlayerCoverHidden());
    harnessArtworkURI = harnessPlayingURI;
    harnessArtworkIdentity = @"id-new-art";
    harnessArtwork = imageOf(600, 600);
    HARNESS_CHECK(showStill() && sg_motion.stillImage == harnessArtwork);
    stillOn = NO;
    harnessPlayingURI = nil;
    harnessArtwork = nil;
    harnessArtworkURI = harnessArtworkIdentity = nil;
    sg_noClip = nil;
    forget();
    puts("motion lifecycle: clip poster failure falls back to the full-screen still");
}

static void stillSurvivesBackgroundAndHandover(void) {
    seat();
    forget();
    UIImage *coverA = imageOf(600, 600), *coverB = imageOf(600, 600);
    stillOn = YES;
    harnessPlayingURI = kTrack;
    harnessArtwork = coverA;
    harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"id-bg-a";
    sg_noClip = kTrack;
    HARNESS_CHECK(showStill() && sg_motion != nil && [sg_stillOf isEqualToString:@"id-bg-a"]);
    SGRPlayerMotionView *stillA = sg_motion;
    clears = rebuilds = 0;
    sg_follower.walks = sg_follower.lookup = YES;

    // Backgrounding preserves the static still and cancels follower lookups; returning keeps it.
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateBackground;
    post(UIApplicationDidEnterBackgroundNotification);
    HARNESS_CHECK(sg_motion == stillA && [sg_stillOf isEqualToString:@"id-bg-a"] && clears == 0
                  && !sg_follower.lookup && SGRPlayerCoverHidden());
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_motion == stillA && [sg_stillOf isEqualToString:@"id-bg-a"] && clears == 0 && sg_follower.lookup);

    // Backgrounding under motion hold-off preserves the still and resumes without starting a video lookup.
    harnessMotionAllowed = NO;
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateBackground;
    post(UIApplicationDidEnterBackgroundNotification);
    HARNESS_CHECK(sg_motion == stillA && !sg_follower.lookup);
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_motion == stillA && !sg_follower.lookup);
    harnessMotionAllowed = YES;

    // B2: Valid replacement artwork for the same track arriving while backgrounded retains the still without
    // clearing, and updates it in place on resume (even when the still is shown without a confirmed miss).
    UIImage *coverA2 = imageOf(600, 600);
    sg_noClip = nil;
    clears = rebuilds = 0;
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateBackground;
    post(UIApplicationDidEnterBackgroundNotification);
    HARNESS_CHECK(sg_motion == stillA && [sg_stillOf isEqualToString:@"id-bg-a"] && clears == 0);
    harnessArtwork = coverA2;
    harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"id-bg-a2";
    HARNESS_CHECK(!showStill() && sg_motion == stillA && [sg_stillOf isEqualToString:@"id-bg-a"] && clears == 0
                  && SGRPlayerCoverHidden());
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_motion == stillA && sg_motion.stillImage == coverA2 && [sg_stillOf isEqualToString:@"id-bg-a2"]
                  && clears == 0 && rebuilds == 0);

    // Invalid/removed artwork while backgrounded revokes the retained still immediately.
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateBackground;
    post(UIApplicationDidEnterBackgroundNotification);
    harnessArtwork = nil;
    harnessArtworkURI = harnessArtworkIdentity = nil;
    HARNESS_CHECK(!showStill() && !sg_motion && !sg_stillOf && !SGRPlayerCoverHidden() && !lastClearAnimated);
    harnessAppState = UIApplicationStateActive;
    harnessArtwork = coverA;
    harnessArtworkURI = kTrack;
    harnessArtworkIdentity = @"id-bg-a";
    sg_noClip = kTrack;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_motion != nil && [sg_stillOf isEqualToString:@"id-bg-a"] && SGRPlayerCoverHidden());

    // Memory warning releases the backgrounded still, and returning restores it immediately for a confirmed no-clip track.
    post(UIApplicationWillResignActiveNotification);
    harnessAppState = UIApplicationStateBackground;
    post(UIApplicationDidEnterBackgroundNotification);
    post(UIApplicationDidReceiveMemoryWarningNotification);
    HARNESS_CHECK(!sg_motion && !sg_stillOf && !SGRPlayerCoverHidden());
    harnessAppState = UIApplicationStateActive;
    post(UIApplicationDidBecomeActiveNotification);
    HARNESS_CHECK(sg_motion != nil && [sg_stillOf isEqualToString:@"id-bg-a"] && SGRPlayerCoverHidden());

    // The artwork source and the clip follower observe the same state in either order.
    harnessPlayingURI = harnessArtworkURI = @"spotify:track:same-record";
    HARNESS_CHECK(!showStill() && SGRPlayerCoverHidden());
    SGRPlayerMotionView *sameRecord = sg_motion;
    HARNESS_CHECK(beginTrack(harnessPlayingURI));
    motion_found(harnessPlayingURI, nil);
    HARNESS_CHECK(sg_motion == sameRecord && sg_motion.stillImage == coverA && SGRPlayerCoverHidden());
    harnessPlayingURI = @"spotify:track:miss-before-art";
    HARNESS_CHECK(beginTrack(harnessPlayingURI));
    motion_found(harnessPlayingURI, nil);
    HARNESS_CHECK(SGRPlayerCoverHidden() && sg_motion.stillImage == coverA);
    harnessArtworkURI = harnessPlayingURI;
    harnessArtwork = coverA2;
    harnessArtworkIdentity = @"id-miss-before-art";
    HARNESS_CHECK(showStill() && sg_motion.stillImage == coverA2 && SGRPlayerCoverHidden());

    // Handover to track B: track B's artwork arriving while lookup is pending must not clear track A's outgoing still,
    // and handover timeout transitions to track B's full-screen still instead of snapping to the small cover.
    SGRPlayerMotionView *outgoingStill = sg_motion;
    NSString *trackB = @"spotify:track:handover-b";
    harnessPlayingURI = trackB;
    clears = 0;
    HARNESS_CHECK(beginTrack(trackB) && sg_motion == outgoingStill && clears == 0);
    harnessArtwork = coverB;
    harnessArtworkURI = trackB;
    harnessArtworkIdentity = @"id-bg-b";
    HARNESS_CHECK(!showStill() && sg_motion == outgoingStill && clears == 0);
    HARNESS_AWAIT([sg_shown isEqualToString:trackB] && [sg_stillOf isEqualToString:@"id-bg-b"]);
    HARNESS_CHECK(sg_motion != nil && [sg_stillOf isEqualToString:@"id-bg-b"] && clears == 0 && SGRPlayerCoverHidden());

    // A late-arriving clip replaces the handover still cleanly.
    motion_found(trackB, fileB);
    HARNESS_CHECK(sg_motion != nil && !sg_stillOf && [sg_motionFile isEqual:fileB]);

    // B1: Track C's artwork is absent at handover timeout (clearing outgoing track B), then arrives later while
    // track C's clip lookup is still pending: showStill() displays track C's full-screen still, and a late clip
    // still replaces it without subsequent artwork notifications clobbering the clip.
    NSString *trackC = @"spotify:track:handover-c";
    UIImage *coverC = imageOf(600, 600);
    harnessPlayingURI = trackC;
    clears = 0;
    HARNESS_CHECK(beginTrack(trackC) && sg_motion != nil && [sg_shown isEqualToString:trackB]);
    HARNESS_AWAIT(!sg_motion && !sg_stillOf);
    HARNESS_CHECK([sg_handoverTimedOut isEqualToString:trackC] && !SGRPlayerTrackHasNoClip());
    harnessArtwork = coverC;
    harnessArtworkURI = trackC;
    harnessArtworkIdentity = @"id-bg-c";
    HARNESS_CHECK(showStill() && sg_motion != nil && [sg_shown isEqualToString:trackC]
                  && [sg_stillOf isEqualToString:@"id-bg-c"] && SGRPlayerCoverHidden());
    motion_found(trackC, fileA);
    HARNESS_CHECK(sg_motion != nil && !sg_stillOf && !sg_handoverTimedOut && [sg_motionFile isEqual:fileA]);
    SGRPlayerMotionView *clipC = sg_motion;
    HARNESS_CHECK(!showStill() && sg_motion == clipC && !sg_stillOf);

    // Revoking the current track's still artwork clears immediately.
    motion_found(trackC, nil);
    HARNESS_CHECK(sg_motion != nil && [sg_stillOf isEqualToString:@"id-bg-c"]);
    harnessArtwork = nil;
    harnessArtworkURI = harnessArtworkIdentity = nil;
    HARNESS_CHECK(!showStill() && !sg_motion && !sg_stillOf && !lastClearAnimated);

    sg_follower.walks = NO;
    stillOn = NO;
    harnessPlayingURI = nil;
    sg_noClip = nil;
    sg_handoverTimedOut = nil;
    forget();
    puts("motion lifecycle: static stills survive backgrounding and handover while revoking invalid artwork immediately");
}

int main(void) { @autoreleasepool {
    screen = [[MotionScreen alloc] initWithFrame:CGRectMake(0, 0, 402, 874)];
    screen.traitOverrides.displayScale = 3;
    overlay = [[UIView alloc] initWithFrame:screen.bounds];
    SGRArtworkField *field = [[SGRArtworkField alloc] initWithFrame:screen.bounds];
    [overlay addSubview:field];
    inScreen = YES;
    sg_field = field;
    fieldClock = [FieldClock new];
    fieldClock.isPlaying = YES;
    fieldClock.playbackSpeed = 1;
    fieldController = [FixtureFieldController new];
    sg_follower = [FollowerDouble new];
    tallPoster = imageOf(90, 160);
    fileA = [NSURL fileURLWithPath:@"/tmp/a.mp4"];
    fileB = [NSURL fileURLWithPath:@"/tmp/b.mp4"];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRPlayerVisibilityDidChangeNotification object:nil queue:nil
                                                usingBlock:^(NSNotification *note) { posts++; }];
    field_observe();
    motion_observe();

    modeArtwork();
    canvasArtwork();
    shaderArtwork();
    playbackHolds();
    coveredInk();
    coveredSkip();
    owningScene();
    dragLetGoBack();
    closeEnds();
    closeEndedByCoordinator();
    notificationCenter(^{ return seat(); });
    notificationCenter(^{
        seat();
        SGRPlayerMotionView *square = [SGRPlayerMotionView new];
        sg_motion = nil;
        sg_coverClip = square;
        return square;
    });
    puts("motion lifecycle: Notification Center pulled over the player pauses the clip and goes on with it");
    background(UIApplicationStateBackground, NO);
    background(UIApplicationStateInactive, YES);
    puts("motion lifecycle: switching apps keeps the same clip without revealing the cover");
    backgroundMemoryWarning();
    inactiveOverHiddenPlayer();
    inactiveWithoutClip();
    fieldThroughDrag();
    noClipWalkedAgain();
    fieldUnderStandIns();
    squareClipStillPreference();
    motionHeldOffWithStill();
    optimizedBackground();
    posterFailureFallsBackToStill();
    stillSurvivesBackgroundAndHandover();
    transitionProducer();
    puts("motion lifecycle: all checks passed");
    return 0;
} }
