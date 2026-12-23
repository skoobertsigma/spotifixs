#import "SGRModeFinish.h"

// One shared, small lighting texture for all sizes of a cover, independent
// of which bitmap the image loader or an animated cover is displaying.
static UIImage *SGRModeReflection(void) {
    static UIImage *texture;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(160, 160) format:format];
        texture = [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
            CGContextRef ctx = drawing.CGContext;
            if (SGCurrentVisualMode() == SGModePixelCity) {
                CGContextSetGrayFillColor(ctx, 0, 0.20);
                for (int y = 0; y < 160; y += 4)
                    for (int x = y % 8; x < 160; x += 8) CGContextFillRect(ctx, CGRectMake(x, y, 4, 4));
                return;
            }
            BOOL bubble = SGCurrentVisualMode() == SGModeBubbles;
            if (bubble) {
                CGFloat rim[] = {0,0,0,0, 0,0,0,0.34, 0.72,0.94,1,0.56};
                CGFloat stops[] = {0,0.84,1};
                CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
                CGGradientRef glow = CGGradientCreateWithColorComponents(rgb, rim, stops, 3);
                CGPoint center = CGPointMake(80,80);
                CGContextDrawRadialGradient(ctx, glow, center, 38, center, 80, kCGGradientDrawsAfterEndLocation);
                CGGradientRelease(glow);
                CGColorSpaceRelease(rgb);
            }
            CGContextAddEllipseInRect(ctx, bubble ? CGRectMake(19,5,122,68) : CGRectMake(-130,-90,350,163));
            CGContextClip(ctx);
            CGFloat shine[] = {1, bubble ? 0.57 : 0.29, 1, 0.045};
            CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
            CGGradientRef gloss = CGGradientCreateWithColorComponents(gray, shine, NULL, 2);
            CGContextDrawLinearGradient(ctx, gloss, CGPointZero, CGPointMake(0,74), 0);
            CGGradientRelease(gloss);
            CGColorSpaceRelease(gray);
        }];
    });
    return texture;
}

static char reflectionKey;

void SGRModeRemoveReflection(UIView *art) {
    if (!SGCurrentVisualMode() || !art) return;
    CALayer *shine = objc_getAssociatedObject(art, &reflectionKey);
    if (!shine) return;
    [shine removeFromSuperlayer];
    objc_setAssociatedObject(art, &reflectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGRModeFinishCover(UIView *art) {
    SGVisualMode mode = SGCurrentVisualMode();
    if (!mode || !art) return;
    CALayer *shine = objc_getAssociatedObject(art, &reflectionKey);
    CGSize size = art.bounds.size;
    CGFloat side = MIN(size.width, size.height);
    if (side < 22 || fabs(size.width - size.height) > 2) {
        if (shine) shine.hidden = YES;
        return;
    }
    BOOL circle = mode == SGModeBubbles || art.layer.cornerRadius >= side/2 - 0.5;
    CGFloat radius = circle ? side/2 : mode == SGModePixelCity ? 0 : MIN(10, side * 0.075);
    if (art.layer.cornerRadius != radius) art.layer.cornerRadius = radius;
    if (circle && art.layer.cornerCurve != kCACornerCurveCircular) art.layer.cornerCurve = kCACornerCurveCircular;
    if (!art.layer.masksToBounds) art.layer.masksToBounds = YES;
    if (shine && !shine.hidden && CGRectEqualToRect(shine.frame, art.bounds) && shine.cornerRadius == radius) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!shine) {
        shine = [CALayer layer];
        shine.contents = (__bridge id)SGRModeReflection().CGImage;
        shine.zPosition = 1;
        shine.borderColor = [UIColor colorWithWhite:1 alpha:0.66].CGColor;
        shine.borderWidth = mode == SGModePixelCity ? 1.5 : 0.8;
        if (mode == SGModePixelCity) shine.magnificationFilter = kCAFilterNearest;
        [art.layer addSublayer:shine];
        objc_setAssociatedObject(art, &reflectionKey, shine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    shine.hidden = NO;
    shine.frame = art.bounds;
    shine.cornerCurve = art.layer.cornerCurve;
    shine.cornerRadius = radius;
    [CATransaction commit];
}
