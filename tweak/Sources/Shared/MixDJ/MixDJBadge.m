#import "MixDJBadge.h"
#import "Core/SGBrand.h"

// A single arch with two soft ear pads around Echo's three bars. The bars
// rise when Echo is on. At toolbar sizes the cutouts stay at least a pixel wide.
static void headset(CGContextRef g, BOOL color, BOOL on) {
    UIBezierPath *band = [UIBezierPath bezierPath];
    [band moveToPoint:CGPointMake(11, 61)];
    [band addLineToPoint:CGPointMake(11, 55)];
    [band addArcWithCenter:CGPointMake(60, 55) radius:49 startAngle:M_PI endAngle:2 * M_PI clockwise:YES];
    [band addLineToPoint:CGPointMake(109, 61)];
    band.lineWidth = 11;
    band.lineCapStyle = kCGLineCapRound;
    [UIColor.whiteColor setStroke];
    [band stroke];
    [UIColor.whiteColor setFill];
    for (int side = -1; side <= 1; side += 2) {
        CGContextSaveGState(g);
        CGContextTranslateCTM(g, 60 + side * 45, 73);
        CGContextRotateCTM(g, side * 0.15);
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(-12, -22, 24, 44) cornerRadius:11] fill];
        CGContextRestoreGState(g);
    }
    if (color) {
        CGContextSaveGState(g);
        CGContextSetBlendMode(g, kCGBlendModeSourceIn);
        UIColor *light = on ? SGBrandMirror() : [UIColor colorWithRed:0.93 green:0.92 blue:1 alpha:1];
        UIColor *dark = on ? SGBrandUltraviolet() : [UIColor colorWithRed:0.60 green:0.56 blue:0.75 alpha:1];
        NSArray *colors = @[(id)light.CGColor, (id)dark.CGColor];
        CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(g, gradient, CGPointMake(42, 0), CGPointMake(78, 100),
                                    kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
        CGGradientRelease(gradient);
        CGContextRestoreGState(g);
    }
    [(color && on ? SGBrandLilac() : UIColor.whiteColor) setFill];
    for (int i = -1; i <= 1; i++) {
        CGFloat height = i == 0 ? (on ? 62 : 43) : (on ? 35 : 22);
        CGRect bar = CGRectMake(54 + 18 * i, 64 - height / 2, 12, height);
        [[UIBezierPath bezierPathWithRoundedRect:bar cornerRadius:6] fill];
    }
}

static UIImage *mark(BOOL on, CGFloat height, BOOL color) {
    if (!(height >= 1)) return [UIImage new];
    static NSMutableDictionary<NSString *, UIImage *> *made;
    if (!made) made = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%d-%d-%.1f", on, color, height];
    UIImage *image = made[key];
    if (image) return image;
    CGSize size = CGSizeMake(round(height * 1.2), height);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        CGContextScaleCTM(g, size.width / 120, height / 100);
        headset(g, color, on);
    }];
    image = [image imageWithRenderingMode:color ? UIImageRenderingModeAlwaysOriginal : UIImageRenderingModeAlwaysTemplate];
    made[key] = image;
    return image;
}

UIImage *SGMixDJBadge(BOOL on, CGFloat height) {
    return mark(on, height, NO);
}

UIImage *SGMixDJBall(BOOL lit, CGFloat height) {
    return mark(lit, height, YES);
}
