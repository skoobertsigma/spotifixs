#import "SGLoadingView.h"
#import <QuartzCore/QuartzCore.h>

static NSString *const waveKey = @"sg.loading.wave";
static const CGFloat restingHeights[] = {0.31, 0.62, 0.88, 0.49, 0.72};

@implementation SGLoadingView {
    NSArray<CALayer *> *_bars;
    CGFloat _lastSide;
    BOOL _suspended;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.isAccessibilityElement = NO;
        NSMutableArray *bars = [NSMutableArray array];
        for (NSUInteger i = 0; i < sizeof(restingHeights) / sizeof(*restingHeights); i++) {
            CALayer *bar = [CALayer layer];
            [self.layer addSublayer:bar];
            [bars addObject:bar];
        }
        _bars = bars;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIAccessibilityReduceMotionStatusDidChangeNotification,
                                 UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification]) {
            [center addObserver:self selector:@selector(motionChanged:) name:name object:nil];
        }
    }
    return self;
}

- (void)motionChanged:(NSNotification *)note {
    if ([note.name isEqual:UIApplicationDidEnterBackgroundNotification]) _suspended = YES;
    if ([note.name isEqual:UIApplicationWillEnterForegroundNotification]) _suspended = NO;
    [self updateWave];
}

- (BOOL)allowsMotion {
    return self.window && !UIAccessibilityIsReduceMotionEnabled();
}

- (void)updateWave {
    if (!_bars) return;
    CGRect box = self.bounds;
    CGFloat side = MAX(0, MIN(46, MIN(box.size.width, box.size.height)));
    BOOL play = side > 0 && !_suspended && !self.hidden && self.alpha > 0.01 && [self allowsMotion];
    CGFloat width = side * 0.115;
    UIColor *color = [self.tintColor resolvedColorWithTraitCollection:self.traitCollection];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < _bars.count; i++) {
        CALayer *bar = _bars[i];
        bar.backgroundColor = color.CGColor;
        bar.bounds = CGRectMake(0, 0, width, side * restingHeights[i]);
        bar.cornerRadius = width * 0.5;
        bar.position = CGPointMake(CGRectGetMidX(box) + ((CGFloat)i - 2) * side * 0.207, CGRectGetMidY(box));
        if (!play) {
            [bar removeAnimationForKey:waveKey];
            continue;
        }
        if (_lastSide == side && [bar animationForKey:waveKey]) continue;
        // A crest and a softer second pulse travel along the row. Varying
        // bounds instead of scaling keeps the two pill ends round throughout.
        CAKeyframeAnimation *wave = [CAKeyframeAnimation animationWithKeyPath:@"bounds.size.height"];
        wave.values = @[@(side * 0.22), @(side * 0.91), @(side * 0.34), @(side * 0.57), @(side * 0.22), @(side * 0.22)];
        wave.keyTimes = @[@0, @0.24, @0.43, @0.59, @0.79, @1];
        CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        wave.timingFunctions = @[ease, ease, ease, ease, ease];
        wave.duration = 1.14;
        wave.timeOffset = wave.duration - i * 0.104;
        wave.repeatCount = HUGE_VALF;
        [bar addAnimation:wave forKey:waveKey];
    }
    _lastSide = side;
    [CATransaction commit];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateWave];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updateWave];
}

- (void)tintColorDidChange {
    [super tintColorDidChange];
    [self updateWave];
}

- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self updateWave];
}

- (void)setAlpha:(CGFloat)alpha {
    [super setAlpha:alpha];
    [self updateWave];
}
@end
