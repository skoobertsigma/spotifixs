// A loader owns its own visibility, accessibility and lifetime. Replace only
// its drawing, keeping SpinnerView visible to the player's play-state checks.
#import "Shared/Loading/SGLoadingView.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRPass.h"
#import <QuartzCore/QuartzCore.h>

static char kSpinnerSignal;
static NSArray<NSString *> *spinnerKeys(void) { return @[@"hidden", @"opacity", @"sublayers"]; }

static BOOL spinnerOnly(UIView *root) {
    if ([root isKindOfClass:UIControl.class] || [root isKindOfClass:UILabel.class] ||
        [root isKindOfClass:UIScrollView.class] || root.gestureRecognizers.count) return NO;
    for (UIView *child in root.subviews) if (!spinnerOnly(child)) return NO;
    return YES;
}

@interface SGSpinnerWave : SGLoadingView
- (void)refresh;
@end

// The empty masks hide the stock dots without altering their state, geometry
// or animations. Restore any existing masks when Spotify reuses those layers.
@interface SGSpinnerMask : CALayer
@property(nonatomic, strong) CALayer *original;
@end
@implementation SGSpinnerMask
@end

@implementation SGSpinnerWave {
    __weak CALayer *_host;
    NSHashTable<CALayer *> *_masked;
}

- (void)restoreOutside:(CALayer *)host {
    for (CALayer *layer in _masked.allObjects) {
        if (host && layer.superlayer == host) continue;
        if ([layer.mask isKindOfClass:SGSpinnerMask.class]) layer.mask = ((SGSpinnerMask *)layer.mask).original;
        [_masked removeObject:layer];
    }
}

- (void)refresh {
    CALayer *host = _host;
    if (!host) return;
    if (!spinnerOnly(self.superview)) host = nil;
    BOOL hidden = !host || host.hidden || host.opacity <= 0.01;
    if (self.hidden != hidden) self.hidden = hidden;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self restoreOutside:host];
    for (CALayer *layer in host.sublayers) {
        if (layer == self.layer || [layer.mask isKindOfClass:SGSpinnerMask.class]) continue;
        SGSpinnerMask *blank = [SGSpinnerMask layer];
        blank.original = layer.mask;
        layer.mask = blank;
        [_masked addObject:layer];
    }
    [CATransaction commit];
}

- (void)detachSpinnerHost {
    for (NSString *key in spinnerKeys()) [_host removeObserver:self forKeyPath:key context:&kSpinnerSignal];
    _host = nil;
    [self restoreOutside:nil];
    _masked = nil;
}

- (void)dealloc { [self detachSpinnerHost]; }

- (void)willMoveToSuperview:(UIView *)parent {
    [self detachSpinnerHost];
    [super willMoveToSuperview:parent];
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    _host = self.superview.layer;
    if (!_host) return;
    _masked = [NSHashTable weakObjectsHashTable];
    for (NSString *key in spinnerKeys()) [_host addObserver:self forKeyPath:key options:0 context:&kSpinnerSignal];
    [self refresh];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == &kSpinnerSignal) [self refresh];
    else [super observeValueForKeyPath:key ofObject:object change:change context:context];
}
@end

static void replaceSpinner(UIView *host) {
    if (!host) return;
    SGSpinnerWave *wave = (id)SGRChildOfClass(host, SGSpinnerWave.class);
    if (!spinnerOnly(host)) {
        [wave removeFromSuperview];
        return;
    }
    if (!wave) {
        wave = [[SGSpinnerWave alloc] initWithFrame:host.bounds];
        wave.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [host addSubview:wave];
    }
    UIColor *accent = SGGreen();
    if (![wave.tintColor isEqual:accent]) wave.tintColor = accent;
    [wave refresh];
}

static UIView *findSpinner(UIView *root, NSUInteger depth) {
    if (!root) return nil;
    if ([root isKindOfClass:UIActivityIndicatorView.class] ||
        [NSStringFromClass(root.class) hasSuffix:@"SpinnerView"]) return root;
    if (!depth) return nil;
    for (UIView *child in root.subviews) {
        UIView *spinner = findSpinner(child, depth - 1);
        if (spinner) return spinner;
    }
    return nil;
}

static void styleSpinnerPage(UIViewController *page) {
    // Only the dedicated loading child of Tome. Its parent also presents
    // content and error screens and must never receive a wave or a mask.
    UIView *root = page.viewIfLoaded;
    UIView *spinner = findSpinner(root, 4) ?: root;
    if (spinner != root) [SGRChildOfClass(root, SGSpinnerWave.class) removeFromSuperview];
    replaceSpinner(spinner);
}

static void installSpinnerHooks(Class pageClass, Class spinnerClass, Class playClass) {
    SGRPassController(pageClass, ^(UIViewController *page) {
        styleSpinnerPage(page);
    });
    SGRPassView(spinnerClass, ^(UIView *spinner) {
        replaceSpinner(spinner);
    });
    // Some builds use a private nested SpinnerView in the play button.
    SGRPassView(playClass, ^(UIView *button) {
        replaceSpinner(findSpinner(button, 3));
    });
}

__attribute__((constructor)) static void installLoadingWaves(void) {
    Class pageClass = NSClassFromString(@"Tome_PageLoaderViewImpl.SpinnerLoadingView") ?:
                      NSClassFromString(@"_TtC23Tome_PageLoaderViewImpl18SpinnerLoadingView");
    Class spinnerClass = NSClassFromString(@"EncoreConsumerMobile_BaseKit.SpinnerView") ?:
                         NSClassFromString(@"_TtC28EncoreConsumerMobile_BaseKit11SpinnerView");
    Class playClass = NSClassFromString(@"_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView") ?:
                      NSClassFromString(@"EncoreConsumerMobile_BaseKit.PlayButtonView");
    installSpinnerHooks(pageClass, spinnerClass, playClass);
}
