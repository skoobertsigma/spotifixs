// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
// UIKit owns the live surfaces. The same renderer, without a view or display link, writes the
// Lock Screen movie in SGShaderPortClip.m. All view and library access stays on main.
#import "SGPortHost.h"
#import "SGPortPerformance.h"
#import "SGPortLyricAudio.h"
#import "SGPortLyricMotion.h"
#import "SGPortBarLighting.h"
#import "SGPortBarBeats.h"

#import <CoreMotion/CoreMotion.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// One player snapshot per frame. The shipped bars only need playback
// status and track identity, even when both pieces of glass are visible.
static SGPortFrame portSnapshotForState(CGSize size, CGFloat scale, SPTPlayerState *state, NSString *uri, BOOL playing, double rate, BOOL bar) {
    SGPortFrame frame = {
        .size = size, .scale = scale, .playing = playing, .focusLine = -1,
        .trackSeed = (uri.hash & 0xffffff) / 16777216.f,
    };
    if (!bar) {
        frame.position = state.position;
        frame.duration = state.duration;
        frame.rate = rate;
        frame.reduceMotion = UIAccessibilityIsReduceMotionEnabled();
        frame.isTablet = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    }
    return frame;
}

SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    SPTPlayerState *state = SGPlayerState();
    return portSnapshotForState(size, scale, state, SGURIString(state.track.URI), state.isPlaying && !state.isPaused, state.playbackSpeed, NO);
}

SGShaderPortFeed *SGShaderPortCurrentFeed(void) {
    static SGShaderPortFeed *feed;
    if (!feed) feed = [SGShaderPortFeed new];
    return feed;
}

static dispatch_queue_t preparationQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("retrine.shader.prepare",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return queue;
}

@interface SGShaderPortView : UIView <UIGestureRecognizerDelegate, SGPlayerStateObserver>
@property (nonatomic) BOOL replacesCover;
@property (nonatomic, readonly) SGPortShader *shader;
- (instancetype)initWithShader:(SGPortShader *)shader;
- (void)stop;
- (void)updateMotion;
- (void)requestFrame;
- (void)updateBarLayout:(SGPortBarLayout)layout;
@end

@interface SGPortLyricsMask : UIView
@end
@implementation SGPortLyricsMask
+ (Class)layerClass { return CAGradientLayer.class; }
@end

@interface SGPortControlsStage : NSObject
@property (nonatomic, weak) UIView *player;
@property (nonatomic) CGRect frame;
@property (nonatomic, copy) NSArray<NSNumber *> *locations;
@end
@implementation SGPortControlsStage
@end

static char kViewKey, kSpotKey, kTopKey, kControlsStageKey;
static NSHashTable<UIView *> *hosts;
NSNotificationName const SGShaderPortMotionChanged = @"SGShaderPortMotionChanged";

// Main-thread only. A selection does not take over until its lyrics view can render.
static NSHashTable<UIView *> *activeLyrics;

static void refreshPlayers(void) {
    for (UIView *host in hosts.allObjects) {
        SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
        if (view.shader.spot == SGShaderPortSpotPlayer) [view updateMotion];
    }
}

static BOOL shaderVisible(UIView *view) {
    for (UIView *host = view; host; host = host.superview) {
        if (host.hidden || host.alpha < .01) return NO;
    }
    return YES;
}

static BOOL lyricsCoverPlayer(UIWindow *window) {
    for (UIView *lyrics in activeLyrics) {
        UIWindow *other = lyrics.window;
        if (!other || !shaderVisible(lyrics)) continue;
        if (other == window || (other.windowScene && other.windowScene == window.windowScene &&
                                other.windowLevel > window.windowLevel)) return YES;
    }
    return NO;
}

// A Metal completion can check for a stalled still without retaining the UIKit
// view or hopping to its queue on every frame. Only the main thread writes it.
@interface SGPortStillPermit : NSObject
@property (atomic) BOOL waiting;
@end
@implementation SGPortStillPermit
@end

@implementation SGShaderPortView {
    NSProgress *_preparation, *_edrJob;
    SGPortRenderer *_renderer;
    CADisplayLink *_link;
    CFTimeInterval _started, _lastFrame, _frozenAt;
    NSInteger _stillPositionMs;
    SGPerformanceLimits _limits;
    float _frameRate;
    uint32_t _index;
    uint64_t _analysis;
    float _levels[3];
    float _spectrum[128], _wave[256], _pulse, _average, _bpm, _motion;
    NSUInteger _beats;
    CFTimeInterval _beatAt, _trackAt, _sampleAt;
    UITapGestureRecognizer *_tap;
    CGPoint _tapUV;
    CFTimeInterval _tapAt;
    NSUInteger _tapCount, _tapStreak, _newTaps;
    NSString *_track;
    CMMotionManager *_tilt;
    AVPlayerItemVideoOutput *_output;
    __weak AVPlayerItem *_item;
    AVQueuePlayer *_scenePlayer;
    AVPlayerLooper *_sceneLoop;
    BOOL _sceneChecked;
    AVURLAsset *_loadingScene;
    NSMapTable<AVPlayerItem *, AVPlayerItemVideoOutput *> *_replicaOutputs;
    CFTimeInterval _lastSceneSample;
    BOOL _retriedScene;
    NSMutableData *_lyricEnvelope;
    SGPortShaderParam *_lyricVisualiser, *_lyricResponse, *_lyricBrightness;
    CFTimeInterval _lastLyricBackground;
    CGSize _lastLyricSize;
    float _lastLyricAnchor, _lastLyricEm;
    float _keys[12], _lyricHz;
    BOOL _audioActive;
    CVMetalTextureCacheRef _cache;
    CVMetalTextureRef _video;
    __weak id<SGPortLyricsHost> _page;
    __weak UIView *_canvas;
    CAMetalLayer *_backdrop;
    BOOL _hdr, _extended, _edrUnavailable;
    BOOL _noDrawable, _reading;
    BOOL _ownsField, _inactive, _sceneInactive, _stillQueued, _needsStill;
    SGPortStillPermit *_stillPermit;
    BOOL _suppressed;
    NSUInteger _attempt;
    SGKaraokeLine *_line;
    NSArray<SGKaraokeLine *> *_lyricSource;
    NSInteger _lyricFocus;
    CFTimeInterval _askLyricsAt;
    SGPortBarFrame _bar;
    SGBarBeats _barBeats;
    BOOL _musicBar;
    SGPortShaderParam *_barSpeed, *_barResponse;
    CFTimeInterval _selectedAt, _morphAt, _playChangedAt, _barPreviewUntil;
    BOOL _hasBarLayout, _barPlaying, _hasPlaybackState;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithShader:(SGPortShader *)shader {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _stillPermit = [SGPortStillPermit new];
    _shader = shader;
    _musicBar = shader.spot == SGShaderPortSpotTabBar && (shader.bundledTabEffect || shader.builtInPrism);
    if (_musicBar) {
        for (SGPortShaderParam *p in shader.params) {
            if ([p.identifier isEqual:@"speed"]) _barSpeed = p;
            if ([p.identifier isEqual:@"response"]) _barResponse = p;
        }
    }
    _bar.layout.selected = -1;
    _bar.tab = (simd_float4){-1, -1, 10000, 0};
    _hdr = [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortHDR];
    self.userInteractionEnabled = NO;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    if (shader.linePass && [shader.manifest[@"smoothAudio"] isEqual:@YES]) {
        _lyricEnvelope = [NSMutableData dataWithLength:sizeof(SGPortLyricAudio)];
        for (SGPortShaderParam *param in shader.params) {
            if (param.toggle && [param.identifier isEqual:@"visualiser"]) _lyricVisualiser = param;
            if ([param.identifier isEqual:@"response"]) _lyricResponse = param;
            if ([param.identifier isEqual:@"atmosphere"]) _lyricBrightness = param;
        }
    }
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (shader.usesSceneVideo)
        [center addObserver:self selector:@selector(sceneVideoChanged:) name:SGPortSceneVideoChanged object:nil];
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                             UIApplicationDidEnterBackgroundNotification, UIApplicationDidReceiveMemoryWarningNotification,
                             NSProcessInfoPowerStateDidChangeNotification,
                             NSProcessInfoThermalStateDidChangeNotification, SGPerformanceChanged, UIScreenBrightnessDidChangeNotification,
                             UIAccessibilityReduceMotionStatusDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                             UISceneDidActivateNotification, UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                             UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeHiddenNotification,
                             SGRPlayerVisibilityDidChangeNotification, SGShaderPortPaletteReadyNotification,
                             SGKaraokeLinesKeptNotification, SGShaderPortDidChangeNotification])
        [center addObserver:self selector:@selector(stateChanged:) name:name object:nil];

    return self;
}

- (void)prepareRenderer {
    if (_preparation) return;
    self.hidden = YES;
    _track = SGURIString(SGPlayerState().track.URI);
    SGPortShader *shader = _shader;
    NSProgress *job = _preparation = [NSProgress discreteProgressWithTotalUnitCount:1];
    __weak SGShaderPortView *weak = self;
    dispatch_async(preparationQueue(), ^{
        if (job.cancelled) return;
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader job:job];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = weak;
            if (!view || job != view->_preparation) return;
            if (![view eligible]) { [view stop]; return; }
            [view compiled:renderer];
        });
    });
}

- (void)fail:(SGPortFailure)failure message:(NSString *)message {
    message = message ?: SGL(@"clover.metal.render", @"Metal failed to render this shader.");
    SGLog(@"shader port: %@ failed: %@", _shader.identifier, message);
    if (failure == SGPortFailureRetryable) {
        _suppressed = YES;
        [self stop];
        _renderer = nil;
        _tilt = nil;
        _line = nil;
        _trackAt = 0;
        _index = 0;
        return;
    }
    _shader.problem = message;
    _shader.canRetry = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortRenderFailedNotification object:_shader];
    for (UIView *host in hosts.allObjects) {
        SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
        if (view.shader != _shader) continue;
        [view stop];
        [view removeFromSuperview];
        [host setNeedsLayout];
    }
}

- (void)compiled:(SGPortRenderer *)renderer {
    _preparation = nil;
    if (_shader.problem) return;
    if (renderer.problem || !renderer) {
        [self fail:renderer ? renderer.failure : SGPortFailureRetryable message:renderer.problem];
        return;
    }
    _renderer = renderer;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    metal.device = renderer.device;
    metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metal.framebufferOnly = !renderer.feedback;
    metal.opaque = NO;
    _started = CACurrentMediaTime();
    _frozenAt = 0;
    NSArray *uses = _shader.manifest[@"uses"];
    if ([uses isKindOfClass:NSArray.class] && [uses containsObject:@"tilt"]) {
        _tilt = [CMMotionManager new];
    }
    [self applyProfile];
    [self requestFrame];
}

- (void)applyProfile {
    if (!_renderer) return;
    SGPerformanceMode mode = SGSelectedMode();
    _limits = SGLimits(mode == SGAutomatic ? SGDeviceMode(_renderer.device) : mode, NSProcessInfo.processInfo.thermalState);
    _renderer.backgroundScale = MIN(_shader.backgroundScale ?: 1, _limits.scale);
    _needsStill = YES;
    [self setNeedsLayout];
}

- (void)invalidateAttempt {
    _attempt++;
    SGPortCancelPreparation(_preparation);
    _preparation = nil;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI);
    BOOL changed = uri != _track && ![_track isEqual:uri];
    if (_suppressed) {
        if (!uri.length || !changed) return;
        _suppressed = NO;
    }
    if (changed) [self invalidateAttempt];
    if (_index && !_shader.linePass && !_shader.bundledTabEffect && [_track isEqual:uri] && !SGPlayerClockRate(state)) {
        // Detaching video inputs must not repaint the last drawable with the static cover.
        if (_link && _reading) {
            _stillPositionMs = SGPlayerClockPositionMs(state);
            _needsStill = NO;
            [self freeze];
            return;
        }
        // DidReport may already have frozen it before DidChange.
        if (!_link && !self.hidden && SGPlayerClockPositionMs(state) == _stillPositionMs) return;
    }
    [self requestFrame];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (self.hidden || !_renderer) return;
    // Buffering can start and end without a change to the play/pause flags.
    if (_reading != (SGPlayerClockRate(state) > 0)) {
        [self playerStateDidChange:state];
        return;
    }
    // Tab ambience has no position-dependent content to refresh on a paused seek.
    if (_shader.spot == SGShaderPortSpotTabBar || _link) return;
    if (SGPlayerClockPositionMs(state) != _stillPositionMs) [self requestFrame];
}

- (void)requestFrame {
    _needsStill = YES;
    [self updateMotion];
}

- (void)updateBarLayout:(SGPortBarLayout)layout {
    if (_shader.spot != SGShaderPortSpotTabBar) return;
    layout.tabCount = MIN(6, MAX(0, layout.tabCount));
    layout.islandCount = MIN(6, MAX(0, layout.islandCount));
    if (layout.selected < 0 || layout.selected >= layout.tabCount) layout.selected = -1;
    SGPortBarLayout *old = &_bar.layout;
    if (_hasBarLayout && !memcmp(old, &layout, sizeof(layout))) return;
    CFTimeInterval now = CACurrentMediaTime();
    BOOL interaction = layout.interactionAt > old->interactionAt && layout.previewUntil > now;
    if (interaction) _barPreviewUntil = layout.previewUntil;
    if (!_hasBarLayout || layout.selected != old->selected || interaction) {
        _bar.tab.x = old->selected;
        _bar.tab.y = layout.selected;
        if ((interaction || _hasBarLayout) && layout.selected >= 0) {
            _selectedAt = interaction ? layout.interactionAt : now;
            _bar.tab.w++;
        }
    }
    if (_hasBarLayout && (layout.contracted >= .5) != (old->contracted >= .5)) {
        _morphAt = CACurrentMediaTime();
        _bar.morph.z++;
    }
    _bar.morph.x = layout.contracted >= .5;
    _bar.layout = layout;
    _hasBarLayout = YES;
    // Geometry changes alone get one still. Explicit interactions briefly
    // reuse this surface's display link even when there's no player state.
    if (!_link) [self requestFrame];
}

- (void)prepareBarFrame:(SGPortFrame *)frame at:(CFTimeInterval)now {
    if (_hasPlaybackState && _barPlaying != frame->playing) {
        _playChangedAt = now;
        _bar.track.y++;
    }
    _hasPlaybackState = YES;
    _barPlaying = frame->playing;
    _bar.tab.z = _selectedAt ? now - _selectedAt : 10000;
    _bar.morph.y = _morphAt ? now - _morphAt : 10000;
    _bar.track.x = _playChangedAt ? now - _playChangedAt : 10000;
    frame->bar = &_bar;
    CGRect focus = _bar.layout.capsule;
    if (CGRectIsEmpty(focus) && _bar.layout.selected >= 0)
        focus = _bar.layout.tabs[_bar.layout.selected];
    if (!CGRectIsEmpty(focus)) {
        frame->focusX = CGRectGetMidX(focus) / frame->size.width;
        frame->focusY = 1 - CGRectGetMidY(focus) / frame->size.height;
    }
    frame->focusRadius = CGRectIsEmpty(_bar.layout.capsule) ? .3 :
        CGRectGetHeight(_bar.layout.capsule) / MIN(frame->size.width, frame->size.height);
}

- (void)stateChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stateChanged:note]; });
        return;
    }
    NSString *name = note.name;
    if ([name isEqual:UIApplicationDidReceiveMemoryWarningNotification]) {
        _lastLyricBackground = 0;
        [_renderer purgeLiveTextures];
        return;
    }
    if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification]) _inactive = YES;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) {
        if (_inactive) _suppressed = NO;
        _inactive = NO;
    }
    if ([name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification] ||
        [name isEqual:UISceneDidActivateNotification]) {
        if (note.object != self.window.windowScene) return;
        if (_sceneInactive && [name isEqual:UISceneDidActivateNotification]) _suppressed = NO;
        _sceneInactive = ![name isEqual:UISceneDidActivateNotification];
    }
    if ([name isEqual:SGShaderPortDidChangeNotification] && note.object && ![note.object isEqual:@(_shader.spot)]) return;
    if ([name isEqual:SGShaderPortPaletteReadyNotification] && ((_shader.builtInPrism && !_musicBar) || _renderer.wantsClip)) return;
    if ([name isEqual:SGKaraokeLinesKeptNotification] && !_renderer.wantsLyrics && _shader.spot != SGShaderPortSpotLyrics) return;
    if ([name isEqual:SGShaderPortDidChangeNotification])
        _hdr = [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortHDR];
    if ([name isEqual:SGPerformanceChanged] || [name isEqual:NSProcessInfoThermalStateDidChangeNotification] ||
        [name isEqual:UIApplicationDidBecomeActiveNotification]) [self applyProfile];
    if (!_hdr && ([name isEqual:UIScreenBrightnessDidChangeNotification] ||
        ([name isEqual:UIAccessibilityReduceTransparencyStatusDidChangeNotification] && _shader.spot != SGShaderPortSpotTabBar))) return;
    if ([name isEqual:SGShaderPortDidChangeNotification] || [name isEqual:SGShaderPortPaletteReadyNotification] ||
        [name isEqual:SGKaraokeLinesKeptNotification] || [name isEqual:UIAccessibilityReduceMotionStatusDidChangeNotification]) {
        _lastLyricBackground = 0;
        _needsStill = YES;
    }
    [self updateMotion];
    // A change to Reduce Motion can leave playback and the display rate unchanged.
    if ([name isEqual:UIAccessibilityReduceMotionStatusDidChangeNotification]) [self updateTiltInput];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (void)recordTap:(UITapGestureRecognizer *)gesture {
    CGPoint p = [gesture locationInView:self];
    if (!_reading || !CGRectContainsPoint(self.bounds,p)) return;
    CFTimeInterval now = CACurrentMediaTime();
    _tapStreak = now-_tapAt < .35 ? _tapStreak+1 : 1;
    _tapAt = now;
    _tapUV = CGPointMake(p.x/self.bounds.size.width,1-p.y/self.bounds.size.height);
    _tapCount++;
    _newTaps++;
}

- (void)updateAudioInput {
    BOOL needed = _reading && _renderer.wantsAudio;
    if (_barResponse) needed &= _barResponse.value > 0;
    if (_shader.bundledLyricVisualiser && _lyricVisualiser && _lyricResponse && _lyricBrightness)
        needed &= SGPortLyricNeedsAudio(UIAccessibilityIsReduceMotionEnabled(), _lyricVisualiser.value,
                                         _lyricResponse.value, _lyricBrightness.value);
    if (needed == _audioActive) return;
    if (_musicBar) {
        _barBeats = (SGBarBeats){0};
        _bar.hits = (simd_float4){0};
        _beatAt = _pulse = _beats = _bpm = 0;
        memset(_levels, 0, sizeof(_levels));
        if (needed) _analysis = SGRShaderSound(0, (float[SGPortBands]){}, NULL, NULL);
    }
    _audioActive = needed;
    SGRNeedSpectrumReader(needed);
    if (_renderer.wantsDetailedAudio)
        SGRShaderDetailReader(needed, _renderer.wantsSpectrum || _renderer.wantsKeys, _renderer.wantsWaveform);
}

- (void)stopInputs {
    _reading = NO;
    [self updateAudioInput];
    [_tap.view removeGestureRecognizer:_tap];
    _tap = nil;
    [_tilt stopDeviceMotionUpdates];
    [self detachVideo];
}

- (void)updateTiltInput {
    if (!_tilt) return;
    BOOL needed = _reading && !UIAccessibilityIsReduceMotionEnabled() && _tilt.deviceMotionAvailable;
    if (needed == _tilt.deviceMotionActive) return;
    if (needed) [_tilt startDeviceMotionUpdates];
    else [_tilt stopDeviceMotionUpdates];
}

- (void)startInputs {
    _reading = YES;
    [self updateAudioInput];
    if (_shader.spot == SGShaderPortSpotPlayer &&
        [_shader.manifest[@"uses"] isKindOfClass:NSArray.class] && [_shader.manifest[@"uses"] containsObject:@"touch"]) {
        _tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(recordTap:)];
        _tap.delegate = self;
        _tap.cancelsTouchesInView = NO;
        _tap.delaysTouchesEnded = NO;
        [self.window addGestureRecognizer:_tap];
    }
    [self updateTiltInput];
}

- (void)freeze {
    if (_started && !_frozenAt) _frozenAt = CACurrentMediaTime();
    if (_reading) [self stopInputs];
    [_link invalidate];
#if SG_DRIVER
    if (_link) SGLog(@"shader port: %@ display link invalidated at frame %u", _shader.identifier, _index);
#endif
    _link = nil;
    if (_musicBar && _backdrop) {
        [_backdrop removeFromSuperlayer];
        _backdrop = nil;
        _bar.miniPlayer = CGRectZero;
    }
}

- (void)stop {
    _barPreviewUntil = 0;
    [self invalidateAttempt];
    [self freeze];
    [self setExtended:NO];
    _stillPermit.waiting = NO;
    self.replacesCover = NO;
    [self setOwnedField:nil];
    self.hidden = YES;
    if ([activeLyrics containsObject:self]) {
        [activeLyrics removeObject:self];
        refreshPlayers();
    }
    [_backdrop removeFromSuperlayer];
    _backdrop = nil;
    [_renderer purgeLiveTextures];
    _canvas = nil;
    [_page sg_restoreWords];
    _page = nil;
    _renderer.lines = nil;
}

- (void)setReplacesCover:(BOOL)active {
    if (_replacesCover == active) return;
    _replacesCover = active;
    SGPortCoverChanged(self.superview);
    [self.superview setNeedsLayout];
    [self.superview.superview setNeedsLayout];
}

- (void)setOwnedField:(UIView *)field {
    UIView *old = _ownsField ? (_shader.backgroundPass ? _canvas : self.superview) : nil;
    if (_ownsField == (field != nil)) return;
    _ownsField = field != nil;
    SGPortOwnField(self, field);
    if (_shader.spot != SGShaderPortSpotTabBar)
        [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortMotionChanged object:field ?: old];
}

- (SGShaderPortCoverage)coverageOf:(UIView *)field {
    if (!_ownsField || (_shader.backgroundPass ? _canvas : self.superview) != field) return SGShaderPortUncovered;
    if (_renderer.wantsClip && !_shader.usesSceneVideo) return SGShaderPortVideo;
    return _replacesCover ? SGShaderPortFieldAndCover : SGShaderPortFieldOnly;
}

- (BOOL)eligible {
    UIWindow *window = self.window;
    if (_shader.spot == SGShaderPortSpotTabBar &&
        (UIAccessibilityIsReduceMotionEnabled() || UIAccessibilityIsReduceTransparencyEnabled())) return NO;
    return !_shader.problem && window && !CGRectIsEmpty(self.bounds) &&
        !_inactive && !_sceneInactive && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive) &&
        !SGCloverPaused() && shaderVisible(self.superview) &&
        CGRectIntersectsRect(self.bounds, [self convertRect:window.bounds fromView:window]) &&
        SGRShaderHostVisible(self.superview, _shader.spot) && (_shader.spot != SGShaderPortSpotPlayer || !lyricsCoverPlayer(window));
}

static void configureOutput(CAMetalLayer *layer, BOOL extended) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(extended ? kCGColorSpaceExtendedLinearSRGB : kCGColorSpaceSRGB);
    layer.pixelFormat = extended ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
    layer.colorspace = space;
    layer.wantsExtendedDynamicRangeContent = extended;
    CGColorSpaceRelease(space);
}

- (void)setExtended:(BOOL)extended {
    if (!extended && _edrJob) {
        SGPortCancelPreparation(_edrJob);
        _edrJob = nil;
    }
    if (!extended && _renderer.edr) [_renderer releaseEDR];
    if (extended == _extended) return;
    if (extended && !_renderer.edr) {
        if (_edrJob) return;
        NSProgress *job = _edrJob = [NSProgress discreteProgressWithTotalUnitCount:1];
        id<MTLDevice> device = _renderer.device;
        __weak SGShaderPortView *weak = self;
        dispatch_async(preparationQueue(), ^{
            id<MTLRenderPipelineState> pipeline = [SGPortRenderer prepareEDRForDevice:device job:job];
            dispatch_async(dispatch_get_main_queue(), ^{
                SGShaderPortView *view = weak;
                if (!view || job != view->_edrJob) return;
                if (![view eligible]) { [view stop]; return; }
                view->_edrJob = nil;
                view->_edrUnavailable = !pipeline;
                view->_renderer.edr = pipeline;
                [view requestFrame];
            });
        });
        return;
    }
    configureOutput((CAMetalLayer *)self.layer, extended);
    if (_backdrop) configureOutput(_backdrop, extended);
    _lastLyricBackground = 0;
    _extended = extended;
}

- (void)updateHeadroom {
    UIScreen *screen = self.window.screen;
    BOOL safe = _hdr && !_edrUnavailable && !UIAccessibilityIsReduceTransparencyEnabled() &&
        NSProcessInfo.processInfo.thermalState == NSProcessInfoThermalStateNominal;
    // Current headroom can stay at one until the first EDR layer opts in.
    CGFloat capacity = safe ? screen.potentialEDRHeadroom : 1;
    [self setExtended:capacity > 1];
    if (_extended) {
        if (_shader.spot == SGShaderPortSpotTabBar) capacity = MIN(2, capacity);
        _renderer.headroom = MIN(capacity, MAX(1, screen.currentEDRHeadroom));
    }
}

- (void)updateMotion {
    if (_suppressed) return;
    if (![self eligible]) {
        if (!_renderer && !_preparation && !self.hidden && !CGRectIsEmpty(self.bounds)) SGPortSkipPreparation();
        [self stop];
        return;
    }
    if (!_renderer) { [self prepareRenderer]; return; }
    if (_hdr || _extended || _edrJob) {
        float previous = _renderer.headroom;
        [self updateHeadroom];
        if (_renderer.headroom != previous) _needsStill = YES;
    }
    if (self.hidden || _link) _needsStill = YES;
    self.hidden = NO;
    SPTPlayerState *state = SGPlayerState();
    BOOL playing = SGPlayerClockRate(state) > 0;
    if (playing) _barPreviewUntil = 0;
    if (!playing && _barPreviewUntil <= CACurrentMediaTime()) {
        [self freeze];
        if (_needsStill && !_stillQueued) {
            _stillQueued = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_stillQueued = NO;
                if (!self->_link && !self.hidden) {
                    self->_needsStill = NO;
                    [self step:nil];
                }
            });
        }
        return;
    }
    float rate = MIN(self.window.screen.maximumFramesPerSecond, MIN(_limits.fps, _shader.fps ?: 60));
    if (!playing) rate = MIN(rate, 20);
    if (!playing && _reading) [self stopInputs];
    else if (_reading) [self updateAudioInput];
    if (_shader.bundledLyricVisualiser) rate = MIN(_limits.fps, MAX(rate, _lyricHz));
    if (_link && _frameRate == rate && _reading == playing) return;
    BOOL fresh = !_link;
    if (fresh) {
        _lastFrame = CACurrentMediaTime();
        _lastLyricBackground = 0;
        if (_frozenAt) _started += _lastFrame - _frozenAt;
        _frozenAt = 0;
        _stillPermit.waiting = NO;
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    }
    _frameRate = rate;
    _link.preferredFrameRateRange = CAFrameRateRangeMake(MIN(rate, 15), rate, rate);
    _tilt.deviceMotionUpdateInterval = 1. / MIN(_limits.motionHz, rate);
    if (fresh) {
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    if (playing && !_reading) [self startInputs];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _sceneInactive = NO;
    if (_shader.backgroundPass && self.window) [self.superview setNeedsLayout];
    [self setNeedsLayout];
    [self updateMotion];
}

- (BOOL)syncDrawableSize {
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    CGFloat factor = _shader.scale ?: 1;
    if ((_shader.spot == SGShaderPortSpotPlayer || _shader.spot == SGShaderPortSpotTabBar) && _renderer)
        factor = MIN(factor, _limits.scale);
    CGFloat scale = (self.window.screen.scale ?: self.contentScaleFactor) * factor;
    BOOL changed = metal.contentsScale != scale;
    if (changed) metal.contentsScale = scale;
    CGSize size = self.bounds.size;
    CGSize pixels = CGSizeMake(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
    if (!CGSizeEqualToSize(metal.drawableSize, pixels)) {
        metal.drawableSize = pixels;
        changed = YES;
    }
    return changed;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if ([self syncDrawableSize]) _needsStill = YES;
    [self updateMotion];
}

- (void)detachOutput {
    if (_output && [_item.outputs containsObject:_output]) [_item removeOutput:_output];
    _output = nil;
    _item = nil;
}

- (void)detachVideo {
    [_loadingScene cancelLoading];
    _loadingScene = nil;
    [_scenePlayer pause];
    for (AVPlayerItem *replica in _replicaOutputs.keyEnumerator) {
        AVPlayerItemVideoOutput *output = [_replicaOutputs objectForKey:replica];
        if ([replica.outputs containsObject:output]) [replica removeOutput:output];
    }
    _replicaOutputs = nil;
    _lastSceneSample = 0;
    [self detachOutput];
    [_sceneLoop disableLooping];
    _sceneLoop = nil;
    _scenePlayer = nil;
    _sceneChecked = NO;
    _renderer.clip = nil;
    if (_video) { CFRelease(_video); _video = NULL; }
    if (_cache) { CFRelease(_cache); _cache = NULL; }
}

- (void)sceneVideoChanged:(NSNotification *)note {
    // A library rescan during export may have replaced the shader instance.
    SGPortShader *changed = note.object;
    if (![changed.identifier isEqual:_shader.identifier]) return;
    _retriedScene = NO;
    [self detachVideo];
    [self requestFrame];
}

// The bars belong to different UIKit hierarchies. Project the real glass
// into this frame, including the gap, even when the player moves inline.
- (id<CAMetalDrawable>)miniPlayerFor:(SGPortFrame *)frame {
    _bar.miniPlayer = CGRectZero;
    id<SGPortBarLighting> host = (id)self.superview;
    BOOL visible = _link && (!_shader.bundledTabEffect || _bar.layout.islandCount);
    UIView *glass = visible && [host conformsToProtocol:@protocol(SGPortBarLighting)] ? [host sg_miniPlayerGlass] : nil;
    CGRect rect = CGRectZero;
    if (glass && glass.window == self.window && shaderVisible(glass)) {
        CALayer *shown = glass.layer.presentationLayer, *canvas = self.layer.presentationLayer;
        rect = shown && canvas ? [shown convertRect:shown.bounds toLayer:canvas]
                               : [self convertRect:glass.bounds fromView:glass];
    }
    if (CGRectIsEmpty(rect) || !CGRectIntersectsRect(rect, [self convertRect:self.window.bounds fromView:self.window])) {
        [_backdrop removeFromSuperlayer];
        _backdrop = nil;
        return nil;
    }
    if (!_backdrop) {
        _backdrop = [CAMetalLayer layer];
        _backdrop.device = _renderer.device;
        _backdrop.opaque = NO;
        // This viewport is attached to the mini, outside the tab canvas.
        _backdrop.opacity = [host sg_barLightOpacity];
        configureOutput(_backdrop, _extended);
    }
    CGSize size = glass.bounds.size;
    // Only the light behind the controls is downsampled. Its viewport
    // still projects to the same point coordinates as the tab row.
    CGFloat scale = MIN(frame->scale, _limits.miniScale);
    CGSize pixels = CGSizeMake(MAX(1,round(size.width*scale)), MAX(1,round(size.height*scale)));
    CGFloat radius = glass.layer.cornerRadius;
    if (_backdrop.superlayer != glass.layer || !CGRectEqualToRect(_backdrop.frame,glass.bounds) ||
        !CGSizeEqualToSize(_backdrop.drawableSize,pixels) || _backdrop.cornerRadius != radius) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (_backdrop.superlayer != glass.layer) [glass.layer addSublayer:_backdrop];
        _backdrop.frame = glass.bounds;
        _backdrop.cornerRadius = radius;
        _backdrop.cornerCurve = glass.layer.cornerCurve;
        _backdrop.masksToBounds = YES;
        if (!CGSizeEqualToSize(_backdrop.drawableSize,pixels)) _backdrop.drawableSize = pixels;
        [CATransaction commit];
    }
    id<CAMetalDrawable> drawable = [_backdrop nextDrawable];
    if (drawable) {
        _bar.miniPlayer = rect;
        _bar.miniRadius = radius;
    }
    return drawable;
}

// The stage is between the title and scrubber. Its background belongs behind
// both, so use a separate drawable without moving the interactive lyrics view.
static CGSize lyricBackdropPixels(CGSize size, float scale, float factor) {
    return CGSizeMake(SGPortLyricPixels(size.width, scale, factor), SGPortLyricPixels(size.height, scale, factor));
}

- (id<CAMetalDrawable>)backdropFor:(SGPortFrame *)frame {
    if (!_shader.backgroundPass) return nil;
    UIView *page = self.superview;
    if (!_canvas || _canvas.window != self.window) {
        [self setOwnedField:nil];
        [_backdrop removeFromSuperlayer];
        _canvas = [(id<SGPortLyricsHost>)page sg_shaderCanvas];
    }
    UIView *canvas = _canvas;
    if (!canvas || canvas.window != self.window) return nil;
    if (!_backdrop) {
        _backdrop = [CAMetalLayer layer];
        _backdrop.device = _renderer.device;
        _backdrop.pixelFormat = MTLPixelFormatBGRA8Unorm;
        if (_extended) configureOutput(_backdrop, YES);
        _backdrop.framebufferOnly = !_renderer.feedback;
        _backdrop.opaque = NO;
        _backdrop.magnificationFilter = kCAFilterLinear;
    }
    CGRect full = [canvas convertRect:self.window.bounds fromView:self.window];
    if (CGRectIsEmpty(full)) return nil;
    CGSize pixels = lyricBackdropPixels(full.size, frame->scale, _renderer.lyricBackdropScale);
    BOOL attach = _backdrop.superlayer != canvas.layer;
    BOOL resized = !CGRectEqualToRect(_backdrop.frame, full);
    if (attach || resized || _backdrop.hidden || !CGSizeEqualToSize(_backdrop.drawableSize, pixels)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (attach) {
            if ([page isDescendantOfView:canvas]) {
                _backdrop.zPosition = 0;
                [canvas.layer insertSublayer:_backdrop atIndex:0];
            } else {
                _backdrop.zPosition = 2;
                [canvas.layer addSublayer:_backdrop];
            }
        }
        if (resized) _backdrop.frame = full;
        // Updating the frame may have resized the drawable at the layer's native scale.
        if (!CGSizeEqualToSize(_backdrop.drawableSize, pixels)) _backdrop.drawableSize = pixels;
        if (_backdrop.hidden) _backdrop.hidden = NO;
        [CATransaction commit];
    }
    return [_backdrop nextDrawable];
}

- (void)maskLines {
    UIView *page = self.superview;
    CAGradientLayer *source = [(id<SGPortLyricsHost>)page sg_shaderFade];
    SGPortControlsStage *controls = objc_getAssociatedObject(page, &kControlsStageKey);
    UIView *player = controls.player;
    CGRect stage = player ? [self convertRect:controls.frame fromView:player] : [self convertRect:page.bounds fromView:page];
    // Move with UIKit's layout spring, including the inverse offset of a window-sized canvas.
    if (!self.maskView) {
        self.maskView = [[SGPortLyricsMask alloc] initWithFrame:stage];
        ((CAGradientLayer *)self.maskView.layer).colors = source.colors;
    } else if (!CGRectEqualToRect(self.maskView.frame, stage)) {
        self.maskView.frame = stage;
    }
    CAGradientLayer *mask = (CAGradientLayer *)self.maskView.layer;
    NSArray *locations = controls.locations ?: source.locations;
    if ([mask.locations isEqualToArray:locations]) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.locations = locations;
    [CATransaction commit];
}

- (void)placeLinesInWindow:(SGPortFrame *)frame {
    UIView *page = self.superview;
    CGPoint offset = CGPointMake(-self.frame.origin.x,-self.frame.origin.y);
    _renderer.stagePixels = CGRectMake(offset.x*frame->scale,offset.y*frame->scale,
                                       page.bounds.size.width*frame->scale,page.bounds.size.height*frame->scale);
    frame->anchor += offset.y;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    frame->safeArea = (simd_float4){safe.top,safe.right,safe.bottom,safe.left};
    for (SGPortLine *item in _renderer.lines) {
        SGPortLineRecord r = item.record;
        r.rect.x += offset.x;
        r.rect.y += offset.y;
        item.record = r;
    }
}

static AVPlayerItemVideoOutput *newVideoOutput(AVPlayerItem *item) {
    AVPlayerItemVideoOutput *output = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:@{
        (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA), (id)kCVPixelBufferMetalCompatibilityKey:@YES}];
    [item addOutput:output];
    return output;
}

// AVPlayerLooper queues copies, each of which needs its own output. Prepare
// the upcoming copies before the first frame and again at item changes.
- (void)prepareReplicas {
    for (AVPlayerItem *replica in _sceneLoop.loopingPlayerItems) {
        if (![_replicaOutputs objectForKey:replica])
            [_replicaOutputs setObject:newVideoOutput(replica) forKey:replica];
    }
}

- (void)loadScene:(NSURL *)url {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    _loadingScene = asset;
    __weak typeof(self) weak = self;
    NSArray *keys = @[@"duration", @"playable", @"tracks"];
    [asset loadValuesAsynchronouslyForKeys:keys completionHandler:^{
        BOOL ready = YES;
        for (NSString *key in keys)
            if ([asset statusOfValueForKey:key error:nil] != AVKeyValueStatusLoaded) ready = NO;
        ready = ready && asset.playable && CMTIME_IS_NUMERIC(asset.duration) &&
            CMTimeGetSeconds(asset.duration) > 0 && [asset tracksWithMediaType:AVMediaTypeVideo].count;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = weak;
            if (!view || view->_loadingScene != asset) return;
            view->_loadingScene = nil;
            if (!ready || !view.window || SGCloverPaused() || UIAccessibilityIsReduceMotionEnabled()) return;
            AVQueuePlayer *player = [AVQueuePlayer new];
            player.muted = YES;
            player.preventsDisplaySleepDuringVideoPlayback = NO;
            player.allowsExternalPlayback = NO;
            view->_scenePlayer = player;
            view->_replicaOutputs = [NSMapTable weakToStrongObjectsMapTable];
            view->_sceneLoop = [AVPlayerLooper playerLooperWithPlayer:player templateItem:[AVPlayerItem playerItemWithAsset:asset]];
            [view prepareReplicas];
            view->_lastSceneSample = CACurrentMediaTime();
            if (view->_reading) [player play];
        });
    }];
}

- (AVPlayerItem *)sceneItem {
    if (!_sceneChecked) {
        _sceneChecked = YES;
        NSURL *url = SGPortScenePlaybackURL(_shader, SGPortSceneVideoURL(_shader));
        if (url) [self loadScene:url];
    }
    if (!_scenePlayer) return nil;
    AVPlayerItem *item = _scenePlayer.currentItem;
    if (_sceneLoop.status == AVPlayerLooperStatusFailed || _scenePlayer.status == AVPlayerStatusFailed ||
        item.status == AVPlayerItemStatusFailed || CACurrentMediaTime() - _lastSceneSample > 3.0) {
        // Recover once from a stalled decoder, then keep the built-in scene.
        // A normal Spotify pause resets the sample clock on resume.
        [self detachVideo];
        _sceneChecked = _retriedScene;
        _retriedScene = YES;
        return nil;
    }
    return item;
}

- (void)videoAt:(CFTimeInterval)time {
    BOOL local = _shader.usesSceneVideo;
    AVPlayerItem *item = local ? [self sceneItem] : SGRShaderMotionItem();
    if (local && !item) return;
    if (_item != item || (!item && _output)) {
        if (!local) [self detachVideo];
        if (!item) return;
        if (!_cache && CVMetalTextureCacheCreate(NULL,NULL,_renderer.device,NULL,&_cache) != kCVReturnSuccess) {
            [self detachVideo];
            _sceneChecked = local;
            return;
        }
        _item = item;
        if (local) {
            [self prepareReplicas];
            _output = [_replicaOutputs objectForKey:item];
            if (!_output) {
                _output = newVideoOutput(item);
                [_replicaOutputs setObject:_output forKey:item];
            }
        } else _output = newVideoOutput(item);
    }
    if (!_output) return;
    CMTime when = [_output itemTimeForHostTime:time];
    if (!CMTIME_IS_NUMERIC(when) || ![_output hasNewPixelBufferForItemTime:when]) return;
    CVPixelBufferRef pixels = [_output copyPixelBufferForItemTime:when itemTimeForDisplay:NULL];
    if (!pixels) return;
    CVMetalTextureRef next = NULL;
    if (CVMetalTextureCacheCreateTextureFromImage(NULL,_cache,pixels,NULL,MTLPixelFormatBGRA8Unorm,
        CVPixelBufferGetWidth(pixels),CVPixelBufferGetHeight(pixels),0,&next) == kCVReturnSuccess) {
        if (_video) CFRelease(_video);
        if (local) _lastSceneSample = CACurrentMediaTime();
        _video = next;
        _renderer.clip = CVMetalTextureGetTexture(next);
    }
    CVPixelBufferRelease(pixels);
}

- (void)audio:(SGPortFrame *)frame at:(CFTimeInterval)now {
    float bands[SGPortBands];
    uint64_t analysis = frame->playing ? SGRShaderSound(_analysis, bands, NULL, NULL) : 0;
    if (_shader.builtInPrism && !_musicBar) {
        if (analysis > _analysis) {
            _analysis = analysis;
            _sampleAt = now;
            _levels[0] = 0;
            for (int i=0; i<8; i++) _levels[0] += fmaxf(0,(bands[i]+60)/60)/8;
        } else if (!frame->playing || now-_sampleAt > .1) _levels[0] *= .88f;
        frame->bass = MIN(1,_levels[0]);
        return;
    }
    if (analysis > _analysis) {
        _analysis = analysis;
        _sampleAt = now;
        if (_renderer.wantsDetailedAudio)
            SGRSpectrumShaderRead(_renderer.wantsSpectrum ? _spectrum : NULL,
                                  _renderer.wantsWaveform ? _wave : NULL, _renderer.wantsKeys ? _keys : NULL);
        memset(_levels,0,sizeof(_levels));
        for (int i=0; i<SGPortBands; i++) _levels[i/8] += fmaxf(0,(bands[i]+60)/60)/8;
        float kick = _levels[0];
        _Static_assert((int)SGPortBands == (int)SGBarBandCount, "Bar analysis expects the playback spectrum");
        BOOL attack = _musicBar ? SGBarDetectBeat(&_barBeats, now, bands)
                                : kick > .12 && kick > _average*1.25 && now-_beatAt > .27;
        if (attack) {
            double interval = now-_beatAt;
            if (interval < 1.1) _bpm = _bpm ? _bpm*.8+12/interval : 60/interval;
            _beatAt = now;
            _pulse = 1;
            _beats++;
        }
        _average += (kick-_average)*.12f;
    } else if (!frame->playing || now-_sampleAt > .1) {
        for (int i=0; i<3; i++) _levels[i] *= .88f;
        if (_renderer.wantsSpectrum) {
            for (int i=0; i<128; i++) _spectrum[i] *= .88f;
        }
        if (_renderer.wantsWaveform) memset(_wave,0,sizeof(_wave));
        if (_renderer.wantsKeys) memset(_keys,0,sizeof(_keys));
    }
    frame->bass = MIN(1,_levels[0]);
    frame->mid = MIN(1,_levels[1]);
    frame->treble = MIN(1,_levels[2]);
    frame->bpm = _bpm;
    frame->beat = _musicBar ? SGBarAttack(&_barBeats,now) : _pulse;
    if (_musicBar) {
        float speed = _barSpeed ? _barSpeed.value : 1;
        for (int i=0; i<SGBarWaveCount; i++) _bar.hits[i] = SGBarWave(&_barBeats,i,now,speed);
        _bar.hits.w = _barResponse ? _barResponse.value : 1;
    }
    frame->beatCount = _beats;
    frame->beatPhase = fmin(1,(now-_beatAt)*_bpm/60);
    frame->beatConfidence = _bpm && frame->playing ? fmax(0,1-fmax(0,now-_beatAt-60/_bpm)) : 0;
    _pulse *= expf(-frame->delta*6);
    if (_renderer.wantsKeys) memcpy(frame->keys,_keys,sizeof(_keys));
    if (_renderer.wantsSound) {
        if (_lyricEnvelope) {
            SGPortLyricAudio *light = _lyricEnvelope.mutableBytes;
            if (!frame->index) memset(light, 0, sizeof(*light));
            float delta = SGPortLyricSampleDelta(_lastLyricBackground, frame->displayTarget, frame->delta);
            SGPortSmoothLyrics(light, delta, frame->bass, frame->mid,
                               _renderer.wantsSpectrum ? _spectrum : NULL, _renderer.wantsWaveform ? _wave : NULL);
            frame->bass = light->bass;
            frame->mid = light->mid;
            [_renderer takeSound:light->spectrum wave:light->wave];
        } else {
            [_renderer takeSound:_spectrum wave:_wave];
        }
    }
}

- (void)playerLyrics:(SGPortFrame *)frame at:(CFTimeInterval)now {
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (_renderer.wantsLyrics && track && !lines && now >= _askLyricsAt) {
        _askLyricsAt = now+5;
        if (!SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
        lines = SGKaraokeLinesForTrack(track);
    }
    NSInteger ms = SGKaraokePositionMs();
    SGKaraokeTiming timing = SGKaraokePublishedTiming(lines);
    if (ms >= 0) {
        ms -= SGKaraokeDelayMs();
        if (_renderer.wantsLyrics) frame->position = MAX(0,ms)*.001;
        if (timing != SGKaraokeTimingNone) {
            NSInteger index = SGKaraokePublishedInterval(lines, ms).index;
            frame->focusLine = index;
            if (index >= 0) frame->sinceLine = MAX(0, ms - lines[index].start) / 1000.f;
            if (index + 1 < (NSInteger)lines.count) frame->nextLineIn = MAX(0, lines[index + 1].start - ms) / 1000.f;
        }
    }
    NSInteger focus = frame->focusLine;
    frame->lineCount = lines.count;
    if (!_renderer.wantsLyrics || (_lyricSource == lines && _lyricFocus == focus)) return;
    _lyricSource = lines;
    _lyricFocus = focus;
    if (!_renderer.wantsWordAtlas) {
        SGKaraokeLine *line = (NSUInteger)focus < lines.count ? lines[focus] : nil;
        if (line != _line) {
            _line = line;
            [_renderer takeLyrics:line ? SGKaraokeLineText(line) : nil];
        }
        return;
    }
    if (!lines.count || timing == SGKaraokeTimingNone) {
        [_renderer takeLyricRows:nil timing:0];
        return;
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (NSInteger i=focus-1; i<=focus+2; i++) {
        NSMutableArray *row = [NSMutableArray array];
        [rows addObject:row];
        if ((NSUInteger)i >= lines.count) continue;
        SGKaraokeLine *line = lines[i];
        for (SGKaraokeWord *word in line.words) {
            SGPortWord *w = [SGPortWord new];
            w.text = word.text;
            w.flags = word.joined;
            w.start = word.start*.001;
            w.end = MAX(word.start+1,word.end)*.001;
            [row addObject:w];
        }
    }
    [_renderer takeLyricRows:rows timing:timing == SGKaraokeTimingWords ? 2 : 1];
}

- (void)step:(CADisplayLink *)link {
    if (link != _link) return;
    if (![self eligible]) { [self stop]; return; }
    SPTPlayerState *state = SGPlayerState();
    CFTimeInterval now = CACurrentMediaTime();
    double rate = SGPlayerClockRate(state);
    BOOL playing = rate > 0;
    if ((link != nil) != (playing || _barPreviewUntil > now) || (link && _reading != playing)) {
        if (_reading && !playing) [self playerStateDidChange:state];
        else [self updateMotion];
        return;
    }
    if (link && now - _lastFrame < .92 / _frameRate) return;
    // Renderer delivery and paused one-shots can precede UIKit's next layout.
    // A paused surface has no display tick to retry a missing first drawable.
    if (!link || !_index) [self syncDrawableSize];
    // Arm before trying the slots so we can't miss the final GPU completion.
    // Playing surfaces already get another opportunity on the next display tick.
    if (!link) _stillPermit.waiting = YES;
    if (![_renderer beginFrame]) return;
    if (!link) _stillPermit.waiting = NO;
    if (_hdr) [self updateHeadroom];
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    NSString *uri = SGURIString(state.track.URI);
    SGPortFrame frame = portSnapshotForState(self.bounds.size, metal.contentsScale, state, uri, playing, rate, _musicBar);
    if (!link) _stillPositionMs = SGPlayerClockPositionMs(state);
    frame.delta = link ? MIN(.1, now - _lastFrame) : 0;
    frame.time = (_frozenAt ?: now) - _started;
    frame.index = _index;
    _lastFrame = now;
    SGShaderPortFeed *feed = SGShaderPortCurrentFeed();
    if (!_trackAt || (uri != _track && ![uri isEqual:_track])) {
        _track = uri;
        _askLyricsAt = 0;
        _lyricSource = nil;
        _lyricFocus = NSIntegerMin;
        _trackAt = now;
        _barBeats = (SGBarBeats){0};
        _bar.hits = (simd_float4){0};
        _beatAt = _average = _bpm = _pulse = _beats = _sampleAt = 0;
        memset(_keys, 0, sizeof(_keys));
        if (_lyricEnvelope) memset(_lyricEnvelope.mutableBytes, 0, _lyricEnvelope.length);
        memset(_spectrum, 0, sizeof(_spectrum));
        memset(_wave, 0, sizeof(_wave));
        memset(_levels, 0, sizeof(_levels));
        if (_renderer.wantsAudio) _analysis = SGRShaderSound(0, (float[SGPortBands]){}, NULL, NULL);
        _index = frame.index = 0;
    }
    frame.sinceTrackChange = now-_trackAt;
    frame.tapX = _tapUV.x;
    frame.tapY = _tapUV.y;
    frame.tapAge = now-_tapAt;
    frame.tapStreak = _tapStreak;
    frame.tapCount = _tapCount;
    frame.newTaps = _newTaps;
    if (frame.playing) _motion += frame.delta*(1+_pulse*.5f);
    frame.motion = _motion;
    if (!_musicBar) {
        UIEdgeInsets safe = self.safeAreaInsets;
        frame.safeArea = (simd_float4){safe.top,safe.right,safe.bottom,safe.left};
    }
    if (_shader.spot == SGShaderPortSpotTabBar)
        [self prepareBarFrame:&frame at:now];
    if (!_shader.builtInPrism && _shader.spot == SGShaderPortSpotPlayer) {
        CGRect cover = SGRShaderCover(self);
        if (!CGRectIsNull(cover) && !CGRectIsEmpty(cover)) {
            frame.focusX = CGRectGetMidX(cover)/frame.size.width;
            frame.focusY = 1-CGRectGetMidY(cover)/frame.size.height;
            frame.focusRadius = cover.size.width/MIN(frame.size.width,frame.size.height);
        }
    }
    CMDeviceMotion *motion = frame.reduceMotion ? nil : _tilt.deviceMotion;
    if (motion) {
        frame.tiltX = motion.gravity.x;
        frame.tiltY = motion.gravity.y;
        CMRotationRate rate = motion.rotationRate;
        frame.gyro = (simd_float4){rate.x,rate.y,rate.z,0};
    }
    if (!_shader.builtInPrism || _musicBar) [_renderer takeFeed:feed];
    if (link && _renderer.wantsClip) {
        if (_shader.usesSceneVideo && frame.reduceMotion) {
            if (_scenePlayer || _loadingScene) [self detachVideo];
        } else [self videoAt:link.targetTimestamp];
    }
    if (!_shader.builtInPrism && (_renderer.wantsLyrics || (_shader.spot == SGShaderPortSpotLyrics && !_shader.bundledLyricVisualiser))) [self playerLyrics:&frame at:now];
    frame.displayTarget = link.targetTimestamp;
    // The word overlay may run faster than the background on high refresh displays.
    // In the bundled SDR effects all time terms are multiplied by the motion
    // response, and the shader exits before animation at zero visualiser power.
    BOOL staticLyric = _shader.bundledLyricVisualiser && !_audioActive && _lyricVisualiser &&
        _lyricResponse && _lyricBrightness && _renderer.lyricBackdropScale < 1 && _lastLyricBackground > 0 &&
        (frame.reduceMotion || _lyricResponse.value == 0 || _lyricBrightness.value * _lyricVisualiser.value < .001f);
    frame.lyricTextOnly = link && _shader.bundledLyricVisualiser && !_renderer.feedback &&
        _ownsField && _index && !_backdrop.hidden && _backdrop.superlayer && _canvas.window == self.window &&
        CGSizeEqualToSize(_backdrop.drawableSize, lyricBackdropPixels(frame.size, frame.scale, _renderer.lyricBackdropScale)) &&
        (staticLyric || SGPortReuseLyricBackground(_lastLyricBackground, frame.displayTarget, _shader.fps));
    if (_audioActive && !frame.lyricTextOnly) [self audio:&frame at:now];
    id<CAMetalDrawable> drawable = [metal nextDrawable];
    if (!drawable) {
        if (!_noDrawable) SGLog(@"shader port: %@ has no drawable", _shader.identifier);
        _noDrawable = YES;
        [_renderer cancelFrame];
        return;
    }
    _noDrawable = NO;
    id<CAMetalDrawable> background = _musicBar ? [self miniPlayerFor:&frame] :
        frame.lyricTextOnly ? nil : [self backdropFor:&frame];
    // If one drawable is busy, keep the last complete pair on screen.
    if (_musicBar && _backdrop && !background) {
        [_renderer cancelFrame];
        return;
    }
    // The full-size opaque pass must never land in front of the player controls,
    // even during presentation when the background field has not attached yet.
    if (_shader.backgroundPass && !background && !frame.lyricTextOnly) {
        [_renderer cancelFrame];
        if (!_backdrop.superlayer) {
            [_page sg_restoreWords];
            _page = nil;
        }
        return;
    }
    if (_shader.linePass) {
        _page = (id)self.superview;
        [self maskLines];
        _renderer.lines = [_page sg_shaderLines:_shader device:_renderer.device frame:&frame];
        if (background || frame.lyricTextOnly) [self placeLinesInWindow:&frame];
        if (frame.lyricTextOnly && staticLyric && (frame.anchor != _lastLyricAnchor || frame.em != _lastLyricEm ||
            !CGSizeEqualToSize(frame.size, _lastLyricSize) ||
            !CGRectEqualToRect(_backdrop.frame, [_canvas convertRect:self.window.bounds fromView:self.window]))) {
            frame.lyricTextOnly = NO;
            background = [self backdropFor:&frame];
            if (!background) { [_renderer cancelFrame]; return; }
        }
        if (link && _lyricHz != frame.lyricHz) {
            _lyricHz = frame.lyricHz;
            [self updateMotion];
        }
    }
    _renderer.backdrop = background.texture;
    id<MTLCommandBuffer> command = [_renderer draw:frame into:drawable.texture opaque:NO];
    _renderer.backdrop = nil;
    if (!command) {
        if (_renderer.problem) [self fail:_renderer.failure message:_renderer.problem];
        else {
            [_page sg_restoreWords];
            _page = nil;
            SGLog(@"shader port: %@: %@", _shader.identifier, SGL(@"clover.metal.frame", @"Could not encode the Metal frame."));
        }
        return;
    }
    if (background && _shader.bundledLyricVisualiser) {
        _lastLyricBackground = frame.displayTarget;
        _lastLyricAnchor = frame.anchor;
        _lastLyricEm = frame.em;
        _lastLyricSize = frame.size;
    }
    BOOL player = _shader.workshop && _shader.spot == SGShaderPortSpotPlayer;
    BOOL first = _index++ == 0;
    BOOL takeField = !_ownsField && _shader.spot != SGShaderPortSpotTabBar && _shader.drawsBackground;
    BOOL coverPlayer = _shader.spot == SGShaderPortSpotLyrics && _shader.drawsBackground && ![activeLyrics containsObject:self];
    BOOL reveal = player && !_replacesCover;
    CVMetalTextureRef held = _video ? (CVMetalTextureRef)CFRetain(_video) : NULL;
    NSUInteger attempt = _attempt;
    SGPortStillPermit *permit = _stillPermit;
    BOOL updateVisibility = first || reveal || takeField || coverPlayer;
    __weak SGShaderPortView *weak = self;
    [command addCompletedHandler:^(id<MTLCommandBuffer> result) {
        if (held) CFRelease(held);
        BOOL completed = result.status == MTLCommandBufferStatusCompleted;
        if (completed && !updateVisibility && !permit.waiting) return;
        NSError *error = completed ? nil : result.error;
        if (!completed) SGLog(@"shader port: GPU error: %@", error);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = weak;
            if (!view || view.shader.problem) return;
            // A command from a previous track can free the last shared slot.
            if (permit.waiting) [view requestFrame];
            if (view->_attempt != attempt) return;
            // A buffer submitted just before suspension can be refused even after we resume.
            SGPortFailure failure = completed ? SGPortFailureNone : SGPortCommandFailure(error);
            if (!completed) view->_lastLyricBackground = 0;
            if (!completed && failure != SGPortFailureSuspended) {
                [view fail:failure message:error.localizedDescription];
                return;
            }
            if (completed && updateVisibility) {
                BOOL visible = !view.hidden && [view eligible];
                BOOL takeLyrics = coverPlayer && visible && ![activeLyrics containsObject:view];
                if (takeLyrics) {
                    if (!activeLyrics) activeLyrics = [NSHashTable weakObjectsHashTable];
                    [activeLyrics addObject:view];
                }
                if (reveal && visible) view.replacesCover = YES;
                if (takeField && visible) [view setOwnedField:view.shader.backgroundPass ? view->_canvas : view.superview];
                if (takeLyrics) refreshPlayers();
                if (first) SGLog(@"shader port: first frame %@ on %@", view.shader.identifier, NSStringFromClass(view.superview.class));
            }
        });
    }];
    if (background) [command presentDrawable:background];
    [command presentDrawable:drawable];
    _newTaps = 0;
    [command commit];
}

- (void)dealloc {
    SGPortCancelPreparation(_preparation);
    SGPortCancelPreparation(_edrJob);
    [self stopInputs];
    [_backdrop removeFromSuperlayer];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_link invalidate];
}
@end

// A field, the fullscreen page and a landscape window can coexist. Never reparent the same
// CAMetalLayer among them. Remember even the hosts with no pick so enabling applies immediately.
BOOL SGShaderPortReplacesCover(UIView *host) {
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    return view.replacesCover;
}

SGShaderPortCoverage SGShaderPortFieldCoverage(UIView *field) {
    if (!field) return SGShaderPortUncovered;
    for (SGShaderPortView *lyrics in activeLyrics) {
        SGShaderPortCoverage coverage = [lyrics coverageOf:field];
        if (coverage != SGShaderPortUncovered) return coverage;
    }
    SGShaderPortView *view = objc_getAssociatedObject(field, &kViewKey);
    return [view coverageOf:field];
}

void SGPortLyricsStage(UIView *page, UIView *player, CGRect stage, BOOL tucking) {
    if (!page) return;
    SGPortControlsStage *controls = nil;
    if (player) {
        controls = [SGPortControlsStage new];
        controls.player = player;
        controls.frame = stage;
        if (tucking) controls.locations = [(id<SGPortLyricsHost>)page sg_shaderFade].locations;
    }
    objc_setAssociatedObject(page, &kControlsStageKey, controls, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGShaderPortView *view = objc_getAssociatedObject(page, &kViewKey);
    [UIView performWithoutAnimation:^{ [view maskLines]; }];
    [view requestFrame];
}

void SGPortLyricsChanged(UIView *host) {
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    [view requestFrame];
}

void SGShaderPortBarLayout(UIView *host, SGPortBarLayout layout) {
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    [view updateBarLayout:layout];
}

void SGShaderPortAttach(UIView *host, SGShaderPortSpot spot, BOOL onTop) {
    if (!host) return;
    if (!hosts) {
        hosts = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                dispatch_block_t refresh = ^{
                    NSNumber *changed = note.object;
                    BOOL enabled = SGShaderPortOn();
                    [UIView performWithoutAnimation:^{
                        for (UIView *view in hosts.allObjects) {
                            NSNumber *spot = objc_getAssociatedObject(view, &kSpotKey);
                            BOOL field = [objc_getAssociatedObject(view, &kTopKey) boolValue];
                            if (!enabled) {
                                SGShaderPortAttach(view, spot.integerValue, field);
                                continue;
                            }
                            if (changed && ![spot isEqual:changed] && !(field &&
                                (changed.integerValue == SGShaderPortSpotPlayer || changed.integerValue == SGShaderPortSpotLyrics))) continue;
                            [view setNeedsLayout];
                            if (field) [view.superview setNeedsLayout];
                            if (view.window) {
                                if (field) [view.superview layoutIfNeeded];
                                [view layoutIfNeeded];
                            }
                        }
                    }];
                };
                if (NSThread.isMainThread) refresh();
                else dispatch_async(dispatch_get_main_queue(), refresh);
            }];
    }
    if (![objc_getAssociatedObject(host, &kSpotKey) isEqual:@(spot)]) {
        [hosts addObject:host];
        objc_setAssociatedObject(host, &kSpotKey, @(spot), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(host, &kTopKey, @(onTop), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGPortShader *pick = spot == SGShaderPortSpotTabBar
        ? (host.window ? SGShaderPortPick(spot) : nil)
        : (SGShaderPortOn() ? SGShaderPortPick(spot) : nil);
    if (pick.linePass != [host conformsToProtocol:@protocol(SGPortLyricsHost)]) pick = nil;
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    if (view.shader != pick) {
        [view stop];
        [view removeFromSuperview];
        view = pick ? [[SGShaderPortView alloc] initWithShader:pick] : nil;
        objc_setAssociatedObject(host, &kViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view) {
            SGLog(@"shader port: attaching %@ to %@", pick.identifier, NSStringFromClass(host.class));
            // The visualizer can bring itself to the front every layout. Avoid a reorder loop.
            if (onTop) view.layer.zPosition = 1;
            if (onTop) [host addSubview:view];
            else [host insertSubview:view atIndex:0];
        }
    }
    if (!view || view.shader.problem) return;
    CGRect frame = host.bounds;
    if (pick.backgroundPass && host.window) {
        frame = [host convertRect:host.window.bounds fromView:host.window];
    } else if (onTop && host.window) frame.size.height = host.window.bounds.size.height;
    if (!CGRectEqualToRect(view.frame, frame)) view.frame = frame;
    if (view.hidden || !view.window || (spot == SGShaderPortSpotTabBar && !shaderVisible(host)))
        [view updateMotion];
    if (pick.linePass) [view maskLines];
    if (!onTop && host.subviews.firstObject != view) [host sendSubviewToBack:view];
}
