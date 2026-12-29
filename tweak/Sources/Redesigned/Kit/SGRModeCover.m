#import "SGRModeFinish.h"

static char reflectionKey;

// Keep the original outline on the one layer we already allocate. A recycled
// cell can become a folder, an action, or a rectangular video in the same pass.
@interface SGRModeCoverLayer : CALayer
@property(nonatomic) CGFloat originalRadius;
@property(nonatomic, copy) CALayerCornerCurve originalCurve;
@property(nonatomic) BOOL originalClip;
@property(nonatomic, weak) CALayer *waiting;
@end

@implementation SGRModeCoverLayer
- (instancetype)init {
    if ((self = [super init]))
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(modeChanged:) name:SGVisualModeDidChange object:nil];
    return self;
}
- (void)modeChanged:(NSNotification *)note {
    CALayer *host = self.waiting ?: self.superlayer;
    UIView *view = (id)host.delegate;
    if ([view isKindOfClass:UIView.class] && view.layer == host) SGRModeFinishCover(view);
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(CALayer *)layer change:(NSDictionary *)change context:(void *)context {
    if (CGRectIsEmpty(layer.bounds)) return;
    [layer removeObserver:self forKeyPath:@"bounds"];
    self.waiting = nil;
    UIView *view = (id)layer.delegate;
    if ([view isKindOfClass:UIView.class] && view.layer == layer) SGRModeFinishCover(view);
}
@end

void SGRModeRemoveReflection(UIView *art) {
    if (!art) return;
    SGRModeCoverLayer *shine = objc_getAssociatedObject(art, &reflectionKey);
    if (!shine) return;
    [shine.waiting removeObserver:shine forKeyPath:@"bounds"];
    if (shine.superlayer) {
        CALayer *host = art.layer;
        if (host.cornerRadius == shine.cornerRadius) host.cornerRadius = shine.originalRadius;
        if (host.cornerCurve == shine.cornerCurve) host.cornerCurve = shine.originalCurve;
        if (host.masksToBounds) host.masksToBounds = shine.originalClip;
    }
    [shine removeFromSuperlayer];
    objc_setAssociatedObject(art, &reflectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGRModeFinishCover(UIView *art) {
    SGVisualMode mode = SGCurrentVisualMode();
    if (!art) return;
    if (!mode) { SGRModeRemoveReflection(art); return; }
    SGRModeCoverLayer *shine = objc_getAssociatedObject(art, &reflectionKey);
    CALayer *host = art.layer;
    CGRect bounds = art.bounds;
    CGSize size = bounds.size;
    CGFloat side = MIN(size.width, size.height);
    if (side <= 0) {
        // Only observe an empty slot, and only up to its first real layout.
        if (!shine) {
            shine = [SGRModeCoverLayer layer];
            objc_setAssociatedObject(art, &reflectionKey, shine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!shine.waiting) {
            shine.waiting = host;
            [host addObserver:shine forKeyPath:@"bounds" options:0 context:NULL];
        }
        return;
    }
    if (side < 22 || fabs(size.width - size.height) > MAX(2, side * 0.04)) {
        if (shine) SGRModeRemoveReflection(art);
        return;
    }
    if (shine && shine.superlayer == host && CGRectEqualToRect(shine.frame, bounds) &&
        shine.cornerRadius == SGRModeCoverRadiusFor(mode, side) &&
        shine.cornerRadius == host.cornerRadius && shine.cornerCurve == host.cornerCurve && host.masksToBounds) return;
    // A recycled 160pt jacket can shrink to 32pt with the old 18pt radius
    // still attached. Only Spotify's own round outline denotes a portrait.
    BOOL styled = shine.superlayer == host && host.cornerRadius == shine.cornerRadius;
    BOOL circle = host.cornerRadius >= (styled ? shine.bounds.size.width : side) / 2 - .5;
    if (circle) {
        if (shine) SGRModeRemoveReflection(art);
        return;
    }
    if (!shine) {
        shine = [SGRModeCoverLayer layer];
        objc_setAssociatedObject(art, &reflectionKey, shine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!styled) {
        shine.originalRadius = host.cornerRadius;
    }
    if (!shine.superlayer) {
        shine.originalCurve = host.cornerCurve;
        shine.originalClip = host.masksToBounds;
    }
    CGFloat radius = SGRModeCoverRadiusFor(mode, side);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (host.cornerRadius != radius) host.cornerRadius = radius;
    if (host.cornerCurve != kCACornerCurveContinuous) host.cornerCurve = kCACornerCurveContinuous;
    if (!host.masksToBounds) host.masksToBounds = YES;
    if (!shine.superlayer) {
        shine.zPosition = 1;
        shine.borderColor = [UIColor colorWithWhite:1 alpha:.18].CGColor;
        shine.borderWidth = 1 / MAX(1, art.traitCollection.displayScale);
        [host addSublayer:shine];
    }
    shine.frame = bounds;
    shine.cornerCurve = host.cornerCurve;
    shine.cornerRadius = radius;
    [CATransaction commit];
}
