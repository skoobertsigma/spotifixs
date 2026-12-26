#import "SGRModeFinish.h"

// The picker draws just its displayed sample. Scrolling lists share the launch
// mode's one small lighting texture, independent of the underlying artwork.
static UIImage *compactSpine(void) {
    static dispatch_once_t once;
    static UIImage *index;
    dispatch_once(&once, ^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64,64) format:format];
        index = [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
            CGContextRef ctx = drawing.CGContext;
            CGContextSetRGBFillColor(ctx,0.035,0.05,0.06,0.91);
            CGContextFillRect(ctx,CGRectMake(0,0,7,64));
            CGContextSetRGBFillColor(ctx,1,0.49,0.16,1);
            CGContextFillRect(ctx,CGRectMake(1,7,5,15));
            CGContextSetRGBFillColor(ctx,0.44,0.97,0.80,1);
            CGContextFillRect(ctx,CGRectMake(1,24,5,7));
        }];
    });
    return index;
}

UIImage *SGRModeCoverTexture(SGVisualMode mode, CGFloat side) {
    if (mode == SGModeTokyoStereo && side <= 72) return compactSpine();
    // Home lights the outside of the jacket. Keep the same clear print in
    // lists and the player, where only the layer's hairline fits.
    if (!mode || SGModeCinema(mode)) return nil;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(160, 160) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        CGContextRef ctx = drawing.CGContext;
        if (mode == SGModeLunaXP) {
            // Raised photo border, with the darker bevel on the bottom and right.
            CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 0.92);
            CGContextStrokeRectWithWidth(ctx, CGRectMake(3, 3, 154, 154), 6);
            CGContextSetRGBStrokeColor(ctx, 0.23, 0.40, 0.64, 0.88);
            CGContextSetLineWidth(ctx, 2);
            CGContextMoveToPoint(ctx, 2, 158);
            CGContextAddLineToPoint(ctx, 158, 158);
            CGContextAddLineToPoint(ctx, 158, 2);
            CGContextStrokePath(ctx);
            return;
        }
        if (mode == SGModeTokyoStereo) {
            SGRTokyoStereoSleeve(ctx);
            return;
        }
        if (mode == SGModeAurora) {
            SGRAuroraReflection(ctx);
            return;
        }
        if (mode == SGModeSundown) {
            SGRSundownReflection(ctx);
            return;
        }
        if (mode == SGModePixelCity) {
            // Dither the painted edge only, so small type on album art stays readable.
            CGContextSetGrayFillColor(ctx, 0, 0.26);
            for (int y = 0; y < 160; y += 4)
                for (int x = y % 8; x < 160; x += 8)
                    if (x < 8 || x >= 152 || y < 8 || y >= 152)
                        CGContextFillRect(ctx, CGRectMake(x, y, 4, 4));
            return;
        }
        if (mode == SGModeBubbles) {
            // Iridescence at the edges only. The square print often runs
            // right to the bottom of a Mix or an album jacket.
            CGFloat rim[] = {.72,.94,1,.38, .72,.94,1,0, 1,.65,.95,0, 1,.65,.95,.25};
            CGFloat stops[] = {0,.045,.955,1};
            CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
            CGGradientRef glow = CGGradientCreateWithColorComponents(rgb, rim, stops, 4);
            CGContextDrawLinearGradient(ctx, glow, CGPointZero, CGPointMake(0,160), 0);
            CGGradientRelease(glow);
            CGColorSpaceRelease(rgb);
            return;
        }
        CGContextAddEllipseInRect(ctx, CGRectMake(-130,-90,350,163));
        CGContextClip(ctx);
        CGFloat shine[] = {1, 0.29, 1, 0.045};
        CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
        CGGradientRef gloss = CGGradientCreateWithColorComponents(gray, shine, NULL, 2);
        CGContextDrawLinearGradient(ctx, gloss, CGPointZero, CGPointMake(0,74), 0);
        CGGradientRelease(gloss);
        CGColorSpaceRelease(gray);
    }];
}

static UIImage *SGRModeReflection(SGVisualMode mode, CGFloat side) {
    if (mode == SGModeTokyoStereo && side <= 72) return compactSpine();
    static UIImage *texture;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        texture = SGRModeCoverTexture(mode, 160);
    });
    return texture;
}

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
- (void)observeValueForKeyPath:(NSString *)path ofObject:(CALayer *)layer change:(NSDictionary *)change context:(void *)context {
    if (CGRectIsEmpty(layer.bounds)) return;
    [layer removeObserver:self forKeyPath:@"bounds"];
    self.waiting = nil;
    UIView *view = (id)layer.delegate;
    if ([view isKindOfClass:UIView.class] && view.layer == layer) SGRModeFinishCover(view);
}
@end

void SGRModeRemoveReflection(UIView *art) {
    if (!SGCurrentVisualMode() || !art) return;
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
    if (!mode || !art) return;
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
        shine.cornerRadius == host.cornerRadius && shine.cornerCurve == host.cornerCurve && host.masksToBounds) return;
    // A recycled 160pt jacket can shrink to 32pt with the old 18pt radius
    // still attached. Only Spotify's own round outline denotes a portrait.
    BOOL styled = shine.superlayer == host && host.cornerRadius == shine.cornerRadius;
    BOOL circle = host.cornerRadius >= (styled ? shine.bounds.size.width : side) / 2 - .5;
    if (circle && mode == SGModeTokyoStereo) {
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
    CGFloat radius = circle ? side/2 : SGRModeCoverRadiusFor(mode, side);
    BOOL cinema = SGModeCinema(mode) != NULL;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (host.cornerRadius != radius) host.cornerRadius = radius;
    if (circle && host.cornerCurve != kCACornerCurveCircular) host.cornerCurve = kCACornerCurveCircular;
    if (!circle && (cinema || mode == SGModeBubbles)) host.cornerCurve = kCACornerCurveContinuous;
    if (!host.masksToBounds) host.masksToBounds = YES;
    if (!cinema && (!shine.superlayer || mode == SGModeTokyoStereo))
        shine.contents = (__bridge id)SGRModeReflection(mode, side).CGImage;
    if (!shine.superlayer) {
        shine.zPosition = 1;
        UIColor *rim = [UIColor colorWithWhite:1 alpha:0.66];
        if (mode == SGModeBubbles) rim = [UIColor colorWithRed:.72 green:.94 blue:1 alpha:.58];
        if (mode == SGModeTokyoStereo) rim = [UIColor colorWithWhite:0.86 alpha:0.62];
        if (mode == SGModeLunaXP) rim = [UIColor colorWithRed:0.19 green:0.39 blue:0.7 alpha:0.78];
        if (mode == SGModeAurora) rim = [UIColor colorWithRed:0.63 green:1 blue:0.92 alpha:0.45];
        if (mode == SGModeSundown) rim = [UIColor colorWithRed:1 green:0.714 blue:0.357 alpha:0.68];
        if (SGModeFilmStyle(mode)) rim = [SGColorRGB(SGModeCinema(mode)->accent) colorWithAlphaComponent:.56];
        if (mode == SGModeNightCity) rim = [UIColor colorWithRed:0.73 green:0.65 blue:1 alpha:0.64];
        if (mode == SGModePeriapsis) rim = [UIColor colorWithRed:0.918 green:0.86 blue:0.773 alpha:0.62];
        if (mode == SGModeDigitalRain) rim = [UIColor colorWithRed:0.38 green:1 blue:0.57 alpha:0.6];
        shine.borderColor = rim.CGColor;
        if (mode == SGModePixelCity) shine.magnificationFilter = kCAFilterNearest;
        [host addSublayer:shine];
    }
    shine.borderWidth = cinema ? .5 : MIN(side / 72, 1) * (mode == SGModePixelCity ? 1.5 : 0.9);
    shine.frame = bounds;
    shine.cornerCurve = host.cornerCurve;
    shine.cornerRadius = radius;
    [CATransaction commit];
}
