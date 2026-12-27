#import "SGRPageAmbient.h"
#import "Core/SGPowerMode.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRFlow.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Player/SGMusicSpectrum.h"
#import "Shared/Player/SGPlayerClock.h"
#import <objc/runtime.h>

static char ambientKey;
static const NSTimeInterval secondsPerTurn[] = {120, 72, 40};
// Match the timer to the distance the field travels. Only the beat needs fast responses.
static const NSTimeInterval driftHz[] = {4, 6, 10};
static const float restingOpacity = 0.42;
// The analyzer publishes about 23 readings a second. A delayed UI tick
// should respond to the last quarter second, never replay older beats.
enum { recentReadings = 6 };

@interface SGRPageAmbient : UIView <SGPlayerStateObserver>
@property (nonatomic, weak) UIView *owner;
@end

@implementation SGRPageAmbient {
    SGRFlowLayer *_field;
    __weak UIImage *_sample;
    NSTimer *_timer;
    BOOL _reading, _appHeld, _sceneHeld, _waitingForPlayback;
    uint64_t _nextReading;
    CGFloat _angle, _pulse;
    CFTimeInterval _lastStep, _period, _driftHz;
}

- (void)readSpeed {
    NSInteger speed = SGRPageAmbientSpeed();
    _period = secondsPerTurn[speed];
    _driftHz = driftHz[speed];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    [self readSpeed];
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.opaque = NO;
    self.clipsToBounds = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // Spotify repaints opaque rows and backgrounds independently of page layout. Add light
    // over the scrolling surface, below the header, without darkening white foreground ink.
    self.layer.compositingFilter = @"plusL";
    _field = [SGRFlowLayer layer];
    _field.opacity = restingOpacity;
    _field.hidden = YES;
    [self.layer addSublayer:_field];
    CAGradientLayer *fade = [CAGradientLayer layer];
    UIColor *glow = [UIColor colorWithWhite:0 alpha:0.55];
    fade.colors = @[(id)glow.CGColor, (id)glow.CGColor, (id)UIColor.clearColor.CGColor];
    fade.locations = @[@0, @0.35, @1];
    self.layer.mask = fade;
    for (NSString *name in @[SGRPageAmbientChanged, SGOptimizedModeDidChange, SGRNowPlayingArtworkDidChangeNotification,
                             SGRPlayerVisibilityDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
                             NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
                             UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                             UIApplicationDidBecomeActiveNotification, UISceneWillDeactivateNotification,
                             UISceneDidEnterBackgroundNotification, UISceneDidActivateNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    __weak typeof(self) weakSelf = self;
    SGRObserveVisibilityForKey(self, &ambientKey, ^{ [weakSelf refresh]; });
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)placeIn:(UIView *)page list:(UIScrollView *)list {
    UIView *content = list;
    while (content.superview != page) content = content.superview;
    if (!CGRectEqualToRect(self.frame, page.bounds)) self.frame = page.bounds;
    NSArray *children = page.subviews;
    NSUInteger index = [children indexOfObjectIdenticalTo:content];
    if (index + 1 >= children.count || children[index + 1] != self)
        [page insertSubview:self aboveSubview:content];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = hypot(self.bounds.size.width, self.bounds.size.height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.mask.frame = self.bounds;
    _field.bounds = CGRectMake(0, 0, side, side);
    _field.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    [CATransaction commit];
    [self refresh];
}

- (void)step {
    CFTimeInterval now = CACurrentMediaTime();
    _angle += (now - _lastStep) * 2 * M_PI / _period;
    _lastStep = now;
    if (_reading) {
        // The spectrum's 0…0.2 bass range is the opacity lift. Keep short peaks between ticks.
        float peak = 0, bands[3];
        uint64_t end = SGMusicSpectrumReadings();
        if (end > recentReadings) _nextReading = MAX(_nextReading, end - recentReadings);
        for (; _nextReading < end; _nextReading++) {
            if (SGMusicSpectrumReading(_nextReading, bands)) peak = MAX(peak, bands[0]);
        }
        _pulse = (_pulse + peak) / 2;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    float opacity = restingOpacity + _pulse;
    if (_field.opacity != opacity) _field.opacity = opacity;
    _field.affineTransform = CGAffineTransformMakeRotation(_angle);
    [CATransaction commit];
}

- (void)setRunning:(BOOL)running {
    BOOL reading = running && SGHidden(SGRKeyPageAmbientBeat);
    if (_reading != reading) {
        if (reading) {
            SGMusicSpectrumAddReader();
            _nextReading = SGMusicSpectrumReadings();
        } else {
            SGMusicSpectrumRemoveReader();
            _pulse = 0;
            if (_field.opacity != restingOpacity) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                _field.opacity = restingOpacity;
                [CATransaction commit];
            }
        }
        _reading = reading;
    }
    NSTimeInterval stepSeconds = running ? 1.0 / (reading ? 12 : _driftHz) : 0;
    if (_timer && _timer.timeInterval != stepSeconds) {
        [_timer invalidate];
        _timer = nil;
    }
    if (running && !_timer) {
        _lastStep = CACurrentMediaTime();
        [self step];
        __weak typeof(self) weakSelf = self;
        _timer = [NSTimer timerWithTimeInterval:stepSeconds repeats:YES block:^(NSTimer *timer) { [weakSelf step]; }];
        _timer.tolerance = stepSeconds * 0.15;
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    }
}

- (void)dealloc { [self setRunning:NO]; }

- (void)refresh {
    UIWindow *window = self.window;
    _waitingForPlayback = NO;
    if (!window || _appHeld || _sceneHeld || CGRectIsEmpty(SGRVisibleRectInWindow(self)) ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        window.windowScene.activationState != UISceneActivationStateForegroundActive ||
        SGRPlayerIsVisible() || SGRPlayerLandscapeCovers(window)) {
        [self setRunning:NO];
        return;
    }
    SPTPlayerState *state = SGPlayerState();
    if (!SGPlayerClockRate(state)) {
        _waitingForPlayback = YES;
        [self setRunning:NO];
        return;
    }
    NSString *track = nil;
    UIImage *image = SGRNowPlayingArtwork(&track, NULL);
    if (![track isEqual:SGURIString(state.track.URI)]) image = nil;
    if (!image || image != _sample) {
        [self setRunning:NO];
        _field.hidden = YES;
        _sample = image;
        if (!image) return;
        __weak typeof(self) weakSelf = self;
        [SGRPalette paletteForImage:image request:(SGRPaletteRequest){.flow = YES} completion:^(SGRPalette *palette) {
            typeof(self) view = weakSelf;
            if (!view || view->_sample != image || !palette.flowColors) return;
            [view->_field setColors:palette.flowColors animated:NO];
            view->_field.hidden = NO;
            [view refresh];
        }];
    } else [self setRunning:!_field.hidden && !UIAccessibilityIsReduceMotionEnabled() &&
                             !SGRMotionHeldForPowerOrHeat() && !SGOptimizedModeActive()];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _sceneHeld = NO;
    [self refresh];
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self refresh]; }

- (void)playerStateDidReport:(SPTPlayerState *)state {
    // A buffering flag can change without DidChange. Recheck the artwork and
    // visibility only at a stop or restart, never on ordinary position updates.
    if (!_timer && !_waitingForPlayback) return;
    BOOL advancing = SGPlayerClockRate(state) > 0;
    if (advancing != (_timer != nil)) [self refresh];
}

- (void)changed:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed:note]; });
        return;
    }
    NSString *name = note.name;
    if ([name isEqual:SGRPageAmbientChanged] && !SGHidden(SGRKeyPageAmbient)) {
        [self removeFromSuperview];
        objc_setAssociatedObject(self.owner, &ambientKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if ([name isEqual:SGRPageAmbientChanged] || [name isEqual:UIApplicationDidBecomeActiveNotification]) [self readSpeed];
    if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification]) _appHeld = YES;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) _appHeld = NO;
    if (note.object == self.window.windowScene) {
        if ([name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification]) _sceneHeld = YES;
        if ([name isEqual:UISceneDidActivateNotification]) _sceneHeld = NO;
    }
    [self refresh];
}
@end

void SGRLayoutPageAmbient(UIView *owner, UIView *page, UIScrollView *list) {
    if (SGCurrentVisualMode()) return;
    if (!SGHidden(SGRKeyPageAmbient)) return;
    SGRPageAmbient *view = objc_getAssociatedObject(owner, &ambientKey);
    if (!page || list == page || ![list isDescendantOfView:page]) {
        [view removeFromSuperview];
        return;
    }
    if (!view) {
        view = [[SGRPageAmbient alloc] initWithFrame:page.bounds];
        view.owner = owner;
        objc_setAssociatedObject(owner, &ambientKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [view placeIn:page list:list];
}
