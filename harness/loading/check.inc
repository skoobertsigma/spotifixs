#import "../harness-fail.h"
#import "Redesigned/Kit/SGRPass.m"
#import "App/SGLoadingHooks.m"

// Exercise the wave without a display or changing the runner's accessibility preferences.
@interface SGLoadingFixture : SGLoadingView
@property(nonatomic) BOOL motion;
@end
@implementation SGLoadingFixture
- (BOOL)allowsMotion { return self.motion; }
@end

@interface SGFixtureSpinnerView : UIView
@end
@implementation SGFixtureSpinnerView
@end
@interface SGFixturePlayButton : UIButton
@end
@implementation SGFixturePlayButton
@end
@interface SGFixtureLoadingPage : UIViewController
@end
@implementation SGFixtureLoadingPage
@end

static void SGCheckLoadingView(void) {
    SGLoadingFixture *wave = [[SGLoadingFixture alloc] initWithFrame:CGRectMake(0, 0, 18, 18)];
    wave.tintColor = UIColor.orangeColor;
    [wave layoutIfNeeded];
    HARNESS_CHECK(!wave.userInteractionEnabled && wave.accessibilityElementsHidden);
    NSArray<CALayer *> *bars = wave.layer.sublayers;
    HARNESS_CHECK(bars.count == 5);
    for (CALayer *bar in bars) {
        HARNESS_CHECK(![bar animationForKey:@"sg.loading.wave"] && bar.bounds.size.height > bar.bounds.size.width);
        HARNESS_CHECK(CGRectContainsRect(wave.bounds, bar.frame));
        HARNESS_CHECK(CGColorEqualToColor(bar.backgroundColor, UIColor.orangeColor.CGColor));
    }
    HARNESS_CHECK(bars[2].bounds.size.height > bars[0].bounds.size.height);
    wave.motion = YES;
    wave.frame = CGRectMake(0, 0, 44, 44);
    [wave layoutIfNeeded];
    CAAnimation *first = [bars.firstObject animationForKey:@"sg.loading.wave"];
    CAAnimation *last = [bars.lastObject animationForKey:@"sg.loading.wave"];
    HARNESS_CHECK(first && last && first.timeOffset != last.timeOffset);
    wave.hidden = YES;
    HARNESS_CHECK(![bars.firstObject animationForKey:@"sg.loading.wave"]);
    wave.hidden = NO;
    HARNESS_CHECK([bars.firstObject animationForKey:@"sg.loading.wave"]);
    wave.motion = NO;
    [wave setNeedsLayout];
    [wave layoutIfNeeded];
    HARNESS_CHECK(![bars.firstObject animationForKey:@"sg.loading.wave"]);

    // A missing public SpinnerView class still allows the private nested
    // version to be picked up by the enclosing play button's layout.
    installSpinnerHooks(SGFixtureLoadingPage.class, Nil, SGFixturePlayButton.class);
    UIButton *play = [[SGFixturePlayButton alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    UIImageView *glyph = [[UIImageView alloc] initWithFrame:play.bounds];
    [play addSubview:glyph];
    SGFixtureSpinnerView *spinner = [[SGFixtureSpinnerView alloc] initWithFrame:play.bounds];
    spinner.hidden = YES;
    [play addSubview:spinner];
    CALayer *dot = [CALayer layer];
    [spinner.layer addSublayer:dot];
    [play layoutSubviews];
    SGSpinnerWave *buffer = (id)SGRChildOfClass(spinner, SGSpinnerWave.class);
    HARNESS_CHECK(buffer && buffer.hidden && !buffer.userInteractionEnabled && spinner.hidden);
    HARNESS_CHECK([dot.mask isKindOfClass:SGSpinnerMask.class] && !glyph.layer.mask && !play.layer.mask);
    spinner.hidden = NO;
    HARNESS_CHECK(!buffer.hidden && !spinner.hidden && ![buffer.layer.sublayers.firstObject animationForKey:@"sg.loading.wave"]);
    spinner.alpha = 0;
    HARNESS_CHECK(buffer.hidden);
    spinner.alpha = 1;
    HARNESS_CHECK(!buffer.hidden && !dot.hidden);
    [play layoutSubviews];
    HARNESS_CHECK(spinner.subviews.count == 1 && spinner.subviews.firstObject == buffer);
    [buffer removeFromSuperview];
    HARNESS_CHECK(!dot.mask && !glyph.hidden && play.userInteractionEnabled);
    spinner.hidden = YES;
    HARNESS_CHECK(!buffer.hidden && !dot.mask);

    UIViewController *page = [SGFixtureLoadingPage new];
    page.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 144)];
    UIView *dots = [[UIView alloc] initWithFrame:page.view.bounds];
    CALayer *original = [CALayer layer];
    dots.layer.mask = original;
    [page.view addSubview:dots];
    [page viewDidLayoutSubviews];
    HARNESS_CHECK(SGRChildOfClass(page.view, SGSpinnerWave.class) && [dots.layer.mask isKindOfClass:SGSpinnerMask.class]);
    UIButton *retry = [UIButton new];
    [page.view addSubview:retry];
    [page viewDidLayoutSubviews];
    HARNESS_CHECK(!SGRChildOfClass(page.view, SGSpinnerWave.class) && dots.layer.mask == original);
    HARNESS_CHECK(!retry.layer.mask && !retry.hidden && retry.userInteractionEnabled);
}
