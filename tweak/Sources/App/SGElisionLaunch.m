// iOS draws the dark storyboard first. The host then has a separate,
// short-lived launch controller of its own.
#import "Core/SGMotion.h"
#import "Core/SGTopController.h"
#import "Redesigned/Kit/SGRPass.h"
#import <QuartzCore/QuartzCore.h>

static UIColor *ink(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0
                            blue:(rgb & 255) / 255.0 alpha:1];
}

static UIColor *background(void) { return ink(0x0B0911); }

// Two phrases close around an omitted beat. Matching cubic control points
// let Core Animation interpolate the fold without stretching a bitmap.
typedef struct { CGFloat gap, height, tip; } Fold;
static const Fold frames[] = {
    {18, 0.32, -5}, {18, 1, 0}, {16, 0.93, 0}, {7, 0.89, 0}, {0, 1.12, 0}, {0, 1, 0},
};

static UIBezierPath *ribbon(Fold frame, NSUInteger face) {
    // Upper and lower edges of the silk, its shadow, and its fine rim.
    static const CGFloat edges[][6] = {
        {-28, -34, -6, 6, -22, -11},
        {-16, -28,  1, 6, -22, -11},
        {-28, -34, -6,-4, -31, -27},
    };
    const CGFloat *edge = edges[face];
    CGFloat t = frame.gap / 18, h = frame.height;
    // Overlap the mirrored tips by one point to avoid a hairline seam.
    CGFloat x = 80.5 - frame.gap, shoulder = x - 28 + 8 * t;
    CGPoint tip = CGPointMake(8, 46 + 19 * h + frame.tip);
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:tip];
    [path addCurveToPoint:CGPointMake(x, 46.5 + edge[2] * (1 - t))
            controlPoint1:CGPointMake(27, 46 + edge[0] * h)
            controlPoint2:CGPointMake(shoulder, 46 + edge[1] * h)];
    [path addLineToPoint:CGPointMake(x, 46.5 + edge[3] * (1 - t))];
    [path addCurveToPoint:tip controlPoint1:CGPointMake(shoulder, 46 + edge[4] * h)
                             controlPoint2:CGPointMake(27, 46 + edge[5] * h)];
    [path closePath];
    return path;
}

static void unfold(CALayer *layer, NSString *key, NSArray *values, CFTimeInterval duration) {
    CAKeyframeAnimation *motion = [CAKeyframeAnimation animationWithKeyPath:key];
    motion.values = values;
    motion.keyTimes = @[@0, @0.26, @0.4, @0.56, @0.69, @1];
    CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    motion.timingFunctions = @[ease, ease, ease, ease, ease];
    motion.duration = duration;
    [layer addAnimation:motion forKey:key];
}

static CAGradientLayer *silkFace(CALayer *parent, NSArray *colors, NSArray *locations, UIBezierPath *path) {
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.frame = parent.bounds;
    gradient.startPoint = CGPointMake(0.05, 0.5);
    gradient.endPoint = CGPointMake(0.5, 0.5);
    gradient.colors = colors;
    gradient.locations = locations;
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = gradient.bounds;
    mask.path = path.CGPath;
    gradient.mask = mask;
    [parent addSublayer:gradient];
    return gradient;
}

static void drawElision(UIView *mark, CFTimeInterval duration) {
    CAGradientLayer *light = [CAGradientLayer layer];
    light.frame = CGRectInset(mark.bounds, -64, -68);
    light.type = kCAGradientLayerRadial;
    light.startPoint = CGPointMake(0.5, 0.5);
    light.endPoint = CGPointMake(1, 1);
    UIColor *violet = ink(0x724FFA);
    light.colors = @[(id)[violet colorWithAlphaComponent:0.16].CGColor,
                     (id)[violet colorWithAlphaComponent:0.055].CGColor,
                     (id)[violet colorWithAlphaComponent:0].CGColor];
    [mark.layer addSublayer:light];

    NSArray *shade = @[(id)ink(0x3323AF).CGColor, (id)ink(0x7638DE).CGColor,
                       (id)[ink(0x6333F2) colorWithAlphaComponent:0].CGColor];
    NSArray *edge = @[(id)ink(0x97B7FF).CGColor, (id)UIColor.whiteColor.CGColor,
                      (id)[UIColor.whiteColor colorWithAlphaComponent:0.18].CGColor];
    const NSUInteger count = sizeof(frames) / sizeof(frames[0]);
    for (NSUInteger side = 0; side < 2; ++side) {
        CALayer *half = [CALayer layer];
        half.frame = mark.bounds;
        if (side) half.transform = CATransform3DMakeRotation(M_PI, 0, 0, 1);
        [mark.layer addSublayer:half];
        NSArray *surface = @[(id)ink(side ? 0x6953FF : 0x7252FC).CGColor,
                             (id)ink(side ? 0xB775F3 : 0xB190FF).CGColor,
                             (id)ink(side ? 0xFFE3FF : 0xE7DFFF).CGColor, (id)ink(0xF6EEFF).CGColor];
        NSArray *colors = @[surface, shade, edge];
        for (NSUInteger face = 0; face < colors.count; ++face) {
            NSArray *stops = face ? @[@0, @0.55, @1] : @[@0, @0.38, @0.75, @1];
            CALayer *gradient = silkFace(half, colors[face], stops, ribbon(frames[count-1], face));
            if (!duration) continue;
            NSMutableArray *paths = [NSMutableArray arrayWithCapacity:count];
            for (NSUInteger i = 0; i < count; ++i) {
                [paths addObject:(__bridge id)ribbon(frames[i], face).CGPath];
            }
            unfold(gradient.mask, @"path", paths, duration);
        }
    }
    // The model always contains the joined shape. Interrupted motion and
    // accessibility changes therefore settle directly to the same design.
    if (!duration) return;
    UIBezierPath *beat = [UIBezierPath bezierPath];
    [beat moveToPoint:CGPointMake(85, 30)];
    [beat addCurveToPoint:CGPointMake(75, 62) controlPoint1:CGPointMake(85, 45) controlPoint2:CGPointMake(85, 52)];
    [beat addCurveToPoint:CGPointMake(85, 30) controlPoint1:CGPointMake(75, 47) controlPoint2:CGPointMake(75, 40)];
    CALayer *middle = silkFace(mark.layer, @[(id)ink(0xB190FF).CGColor, (id)ink(0xF6EEFF).CGColor],
                               @[@0, @1], beat);
    middle.opacity = 0;
    unfold(middle, @"opacity", @[@0, @1, @1, @0, @0, @0], duration);
    unfold(middle, @"transform.scale", @[@0.38, @1, @1.16, @0.08, @0.08, @0.08], duration);
    unfold(mark.layer, @"opacity", @[@0, @1, @1, @1, @1, @1], duration);
}

#pragma mark - Cold launch handoff

// This cover belongs to the host's dedicated launch controller. It leaves
// with that controller even if the main window is still becoming key.
@interface SGLaunchCover : UIView
@end
@implementation SGLaunchCover
@end

static Class launchController;
static Class mainWindow;
static __weak UIView *launchPage;
static BOOL started;

@interface SGElisionLaunch : UIView
@end

@implementation SGElisionLaunch {
    UIView *_mark;
    CFTimeInterval _start;
    BOOL _reduced;
}

+ (void)coverLaunchController:(Class)controllerClass {
    if (launchController || ![controllerClass isSubclassOfClass:UIViewController.class]) return;
    launchController = controllerClass;
    SGRPassController(launchController, ^(UIViewController *controller) {
        UIView *page = controller.viewIfLoaded;
        if (!page) return;
        launchPage = page;
        if (!SGRChildOfClass(page, SGLaunchCover.class)) {
            SGLaunchCover *cover = [[SGLaunchCover alloc] initWithFrame:page.bounds];
            cover.userInteractionEnabled = NO;
            cover.accessibilityElementsHidden = YES;
            cover.backgroundColor = background();
            cover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            cover.layer.zPosition = 1;
            [page addSubview:cover];
        }
    });
}

+ (void)observeHost {
    if (!mainWindow) mainWindow = NSClassFromString(@"_TtC30ContainerUI_RootUIInternalImpl10MainWindow");
    if (!launchController) {
        [self coverLaunchController:NSClassFromString(@"_TtC30ContainerUI_RootUIInternalImpl20LaunchViewController") ?:
                                    NSClassFromString(@"ContainerUI_RootUIInternalImpl.LaunchViewController")];
    }
}

- (void)dismiss:(NSNotification *)note {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center removeObserver:self name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [self removeFromSuperview];
}

- (void)settle:(NSNotification *)note {
    if (!UIAccessibilityIsReduceMotionEnabled()) return;
    _reduced = YES;
    [_mark.layer removeAllAnimations];
    for (CALayer *layer in _mark.layer.sublayers) {
        [layer removeAllAnimations];
        for (CALayer *face in layer.sublayers) [face.mask removeAllAnimations];
    }
}

- (BOOL)contentReady {
    UIWindow *window = self.window;
    if (!window || (launchPage.window == window && SGViewShown(launchPage))) return NO;
    UIViewController *top = SGTopControllerInWindow(window, nil, nil);
    if (!SGViewShown(top.viewIfLoaded) || top.transitionCoordinator) return NO;
    for (UIViewController *vc = top; vc; vc = vc.parentViewController) {
        if ([vc isKindOfClass:launchController]) return NO;
        NSString *name = NSStringFromClass(vc.class);
        if ([vc isKindOfClass:UITabBarController.class] || [vc isKindOfClass:UIAlertController.class] ||
            [name hasSuffix:@"TabBarContainerImpl"] || [name hasSuffix:@"FunkisViewController"] ||
            [name containsString:@"Login"] || [name containsString:@"Welcome"]) return YES;
    }
    // A sign-in flow, deep link or a newer host can have a different root.
    return CACurrentMediaTime() - _start >= 1.1;
}

- (void)handoff {
    if (!self.superview) return;
    // A slow launch stays on the final fold. Bound the wait so an unfamiliar
    // controller or a paused transition can never strand the user here.
    if (![self contentReady] && CACurrentMediaTime() - _start < 2.2) {
        __weak SGElisionLaunch *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [weakSelf handoff];
        });
        return;
    }
    if (_reduced) {
        [self dismiss:nil];
        return;
    }
    [UIView animateWithDuration:0.17 delay:0
        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
        animations:^{ self.alpha = 0; } completion:^(BOOL finished) { [self dismiss:nil]; }];
}

- (void)playInWindow:(UIWindow *)window motion:(SGRMotionMode)motion {
    _start = CACurrentMediaTime();
    _reduced = motion == SGRMotionReduced;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = background();
    self.layer.zPosition = 100;
    _mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 160, 92)];
    _mark.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    _mark.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                             UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self addSubview:_mark];
    [window addSubview:self];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(dismiss:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(settle:) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];

    CFTimeInterval duration = _reduced ? 0 : (motion == SGRMotionSnappy ? 0.60 : 0.78);
    // Time the handoff from the first rendered frame. A busy launch can
    // spend a while on the main thread before committing the first frame.
    __weak SGElisionLaunch *weakSelf = self;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf handoff]; });
    }];
    drawElision(_mark, duration);
    [CATransaction commit];
}

+ (void)firstWindow:(NSNotification *)note {
    if (started) return;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if ([note.name isEqual:UIApplicationDidEnterBackgroundNotification]) {
        started = YES;
        [center removeObserver:self];
        return;
    }
    [self observeHost];
    // The window can draw its first frame before the scene becomes active.
    // Prefer the actual app window even while it is not yet key.
    UIWindow *window = [note.object isKindOfClass:UIWindow.class] ? note.object : SGAppWindow();
    if (!window.rootViewController || window.hidden || window.windowLevel != UIWindowLevelNormal || CGRectIsEmpty(window.bounds)) return;
    if (![window isKindOfClass:mainWindow] &&
        (!window.isKeyWindow || [NSStringFromClass(window.class) containsString:@"FLEX"])) return;
    started = YES;
    [center removeObserver:self];
    [[[self alloc] initWithFrame:window.bounds] playInWindow:window motion:SGEffectiveMotion()];
}

@end

__attribute__((constructor)) static void installElisionLaunch(void) {
    @autoreleasepool {
        [SGElisionLaunch observeHost];
        for (NSString *name in @[UIApplicationDidFinishLaunchingNotification, UIWindowDidBecomeVisibleNotification,
                                 UIWindowDidBecomeKeyNotification, UISceneWillEnterForegroundNotification,
                                 UISceneDidActivateNotification, UIApplicationDidBecomeActiveNotification,
                                 UIApplicationDidEnterBackgroundNotification]) {
            [NSNotificationCenter.defaultCenter addObserver:SGElisionLaunch.class selector:@selector(firstWindow:) name:name object:nil];
        }
    }
}
