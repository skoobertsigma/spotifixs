// The storyboard supplies the dark first frame. The app draws behind this
// short, touch-transparent wave as soon as its first window comes forward.
#import "Core/SGMotion.h"
#import <QuartzCore/QuartzCore.h>

@interface SGLaunchWave : UIView
@end

static void animateWave(CALayer *layer, NSString *path, NSArray<NSNumber *> *values,
                        NSArray<NSNumber *> *times, CFTimeInterval duration) {
    CAKeyframeAnimation *wave = [CAKeyframeAnimation animationWithKeyPath:path];
    wave.values = values;
    wave.keyTimes = times;
    wave.duration = duration;
    wave.calculationMode = kCAAnimationCubic;
    [layer addAnimation:wave forKey:path];
}

@implementation SGLaunchWave

- (void)dismiss:(NSNotification *)note {
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [self removeFromSuperview];
}

- (void)playInWindow:(UIWindow *)window motion:(SGRMotionMode)motion {
    if (motion == SGRMotionReduced) return;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = [UIColor colorWithRed:11/255.0 green:9/255.0 blue:17/255.0 alpha:1];
    UIView *mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 240, 240)];
    mark.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    mark.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self addSubview:mark];
    [window addSubview:self];
    for (NSString *name in @[UIApplicationDidEnterBackgroundNotification, UIAccessibilityReduceMotionStatusDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dismiss:) name:name object:nil];
    }

    CFTimeInterval duration = motion == SGRMotionSnappy ? 0.51 : 0.68;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    __weak SGLaunchWave *weakSelf = self;
    [CATransaction setCompletionBlock:^{ [weakSelf dismiss:nil]; }];
    CAGradientLayer *bloom = [CAGradientLayer layer];
    bloom.frame = mark.bounds;
    bloom.type = kCAGradientLayerRadial;
    bloom.startPoint = CGPointMake(0.5, 0.5);
    bloom.endPoint = CGPointMake(1, 1);
    UIColor *violet = [UIColor colorWithRed:0.53 green:0.32 blue:1 alpha:1];
    bloom.colors = @[(id)[violet colorWithAlphaComponent:0.29].CGColor,
                     (id)[violet colorWithAlphaComponent:0.10].CGColor,
                     (id)[violet colorWithAlphaComponent:0].CGColor];
    [mark.layer addSublayer:bloom];
    animateWave(bloom, @"opacity", @[@0, @1, @0.75, @0], @[@0, @0.36, @0.6, @1], duration);

    // A single crest rolls across seven rounded bars. Changing the height
    // keeps the caps circular, even as each bar resolves back to a dot.
    const CGFloat crest[] = {22, 40, 64, 46, 58, 36, 20};
    const CGFloat echo[]  = {13, 24, 36, 52, 32, 23, 12};
    for (NSUInteger i = 0; i < sizeof(crest) / sizeof(*crest); ++i) {
        CAGradientLayer *bar = [CAGradientLayer layer];
        bar.bounds = CGRectMake(0, 0, 8, 8);
        bar.cornerRadius = 4;
        bar.position = CGPointMake(120 + ((CGFloat)i - 3) * 13, 120);
        CGFloat t = i / 6.0;
        UIColor *top = [UIColor colorWithRed:0.77 + 0.22*t green:0.88 - 0.18*t blue:1 alpha:1];
        UIColor *base = [UIColor colorWithRed:0.45 + 0.32*t green:0.39 blue:1 alpha:1];
        bar.colors = @[(id)top.CGColor, (id)base.CGColor];
        [mark.layer addSublayer:bar];
        CGFloat delay = 0.18 * t;
        animateWave(bar, @"bounds.size.height", @[@8, @(crest[i]), @(echo[i]), @8],
                    @[@0, @(0.25 + delay), @(0.54 + delay), @1], duration);
    }
    animateWave(mark.layer, @"opacity", @[@0, @1, @1, @0], @[@0, @0.17, @0.62, @1], duration);
    animateWave(mark.layer, @"transform.scale", @[@0.76, @1, @1.03, @1.13], @[@0, @0.38, @0.68, @1], duration);
    // The final model value is transparent even if cleanup waits on a busy main thread.
    self.layer.opacity = 0;
    animateWave(self.layer, @"opacity", @[@1, @1, @0], @[@0, @0.48, @1], duration);
    [CATransaction commit];
}

+ (void)firstWindow:(NSNotification *)note {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if ([note.name isEqual:UIApplicationDidEnterBackgroundNotification]) {
        [center removeObserver:self];
        return;
    }
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] ||
            (scene.activationState != UISceneActivationStateForegroundActive &&
             scene.activationState != UISceneActivationStateForegroundInactive)) continue;
        UIWindow *window = ((UIWindowScene *)scene).keyWindow;
        if (!window.rootViewController || window.hidden || window.windowLevel != UIWindowLevelNormal ||
            CGRectIsEmpty(window.bounds) || [NSStringFromClass(window.class) containsString:@"FLEX"]) continue;
        // Unregister before adding the view. Returning to the app or changing
        // key windows must never replay the launch animation.
        [center removeObserver:self];
        SGRMotionMode motion = SGEffectiveMotion();
        if (motion != SGRMotionReduced) {
            [[[self alloc] initWithFrame:window.bounds] playInWindow:window motion:motion];
        }
        return;
    }
}

@end

__attribute__((constructor)) static void installLaunchWave(void) {
    @autoreleasepool {
        for (NSString *name in @[UIWindowDidBecomeKeyNotification, UISceneWillEnterForegroundNotification,
                                 UISceneDidActivateNotification, UIApplicationDidBecomeActiveNotification,
                                 UIApplicationDidEnterBackgroundNotification]) {
            [NSNotificationCenter.defaultCenter addObserver:SGLaunchWave.class selector:@selector(firstWindow:) name:name object:nil];
        }
    }
}
