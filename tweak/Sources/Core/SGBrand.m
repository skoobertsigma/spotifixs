#import "SGBrand.h"
#import "SGLocalize.h"

static UIColor *hex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

UIColor *SGBrandUltraviolet(void) { return hex(0x7C3AED); }
UIColor *SGBrandLilac(void) { return hex(0xB794FF); }
UIColor *SGBrandSpot(void) { return hex(0xFF8FCB); }
UIColor *SGBrandMirror(void) { return hex(0xE9E4F5); }
UIColor *SGBrandOnAir(void) { return hex(0xFF3B5C); }

UIColor *SGBrandAccentText(void) {
    return UIAccessibilityDarkerSystemColorsEnabled() ? UIColor.whiteColor : SGBrandLilac();
}

UIFont *SGBrandDisplayFont(CGFloat size, UIFontTextStyle style) {
    UIFont *font = [UIFont systemFontOfSize:size weight:UIFontWeightHeavy width:UIFontWidthExpanded];
    return [[UIFontMetrics metricsForTextStyle:style ?: UIFontTextStyleTitle1] scaledFontForFont:font maximumPointSize:size * 1.6];
}

// A single disc with two independent light sources. The diagonal seam stays
// visible with both switches on. The waves are cut through to the background.
UIImage *SGBrandStatusMark(BOOL dj, BOOL autoMix) {
    static UIImage *marks[4];
    NSInteger state = (dj ? 1 : 0) | (autoMix ? 2 : 0);
    if (marks[state]) return marks[state];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)];
    marks[state] = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        CGContextScaleCTM(g, 0.64, 0.64);
        CGContextAddEllipseInRect(g, CGRectMake(1, 1, 98, 98));
        CGContextClip(g);
        for (int half = 0; half < 2; half++) {
            BOOL lit = half ? autoMix : dj;
            CGFloat edge = half ? 101 : -1, cut = half ? 1.6 : -1.6;
            CGContextSaveGState(g);
            CGContextMoveToPoint(g, edge, 0);
            CGContextAddLineToPoint(g, 60 + cut, 0);
            CGContextAddLineToPoint(g, 40 + cut, 100);
            CGContextAddLineToPoint(g, edge, 100);
            CGContextClip(g);
            UIColor *bright = lit ? hex(half ? 0xCCEEFF : 0xF0DFFF) : hex(0x898993);
            UIColor *deep = lit ? hex(half ? 0x6062F7 : 0x843AF3) : hex(0x3A3945);
            NSArray *colors = @[(id)bright.CGColor, (id)deep.CGColor];
            CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, NULL);
            CGContextDrawLinearGradient(g, gradient, CGPointMake(38, 0), CGPointMake(62, 100),
                                        kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
            CGGradientRelease(gradient);
            CGContextRestoreGState(g);
        }
        CGContextSetBlendMode(g, kCGBlendModeClear);
        CGContextSetLineCap(g, kCGLineCapRound);
        for (int i = 0; i < 3; i++) {
            CGFloat y = 34 + 16 * i;
            CGContextSetLineWidth(g, 9.5 - i * 1.35);
            CGContextMoveToPoint(g, 19 + 4 * i, y);
            CGContextAddQuadCurveToPoint(g, 49, y - 10 + i * 1.5, 81 - i * 6, y + 6);
            CGContextStrokePath(g);
        }
    }];
    return marks[state];
}

// Draw at the requested screen scale. Keep the knobs on the curves as the rails
// taper, and leave enough space for their silhouettes at 24 pt.
UIImage *SGBrandSettingsMark(CGFloat side) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef canvas = context.CGContext;
        CGContextScaleCTM(canvas, side / 100, side / 100);
        CGContextSetLineCap(canvas, kCGLineCapRound);
        [UIColor.whiteColor setStroke];
        [UIColor.whiteColor setFill];
        CGContextSetLineWidth(canvas, 6.5);
        CGContextStrokeEllipseInRect(canvas, CGRectMake(3.5, 3.5, 93, 93));
        const struct { CGPoint a, control, b; CGFloat position, weight; } rails[] = {
            {{20,35}, {50,23}, {81,40}, 0.30, 7.2},
            {{23,52}, {50,42}, {76,57}, 0.68, 6.4},
            {{27,69}, {50,61}, {71,73}, 0.36, 5.6}
        };
        for (int i = 0; i < 3; i++) {
            CGPoint a = rails[i].a, c = rails[i].control, b = rails[i].b;
            CGFloat t = rails[i].position, u = 1 - t;
            CGFloat x = u*u*a.x + 2*u*t*c.x + t*t*b.x;
            CGFloat y = u*u*a.y + 2*u*t*c.y + t*t*b.y;
            CGContextSetLineWidth(canvas, rails[i].weight);
            CGContextMoveToPoint(canvas, a.x, a.y);
            CGContextAddQuadCurveToPoint(canvas, c.x, c.y, b.x, b.y);
            CGContextStrokePath(canvas);
            CGContextFillEllipseInRect(canvas, CGRectMake(x - 7, y - 7, 14, 14));
        }
    }];
}

// The icon gallery can change while the app is running. Always use the same mark inside Spotifix.
UIImage *SGBrandLogo(CGFloat side) {
    static NSCache<NSNumber *, UIImage *> *cache;
    if (!cache) cache = [NSCache new];
    UIImage *image = [cache objectForKey:@(side)];
    if (image) return image;
    static UIImage *master;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [SGResourceBundle() pathForResource:@"SpotifixMark" ofType:@"png"];
        if (path) master = [UIImage imageWithContentsOfFile:path];
        if (!master) master = [UIImage imageNamed:@"Disco_Violet"];
    });
    CGRect box = CGRectMake(0, 0, side, side);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box.size];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        if (master) {
            [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:side * 0.225] addClip];
            [master drawInRect:box];
        } else {
            // Simulator harnesses and standalone installs without resources.
            [SGBrandLilac() setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectInset(box, side * 0.07, side * 0.07)] fill];
            [UIColor.blackColor setStroke];
            // The three arcs use the same proportions as the globe on the Home Screen.
            for (int i = 0; i < 3; i++) {
                CGFloat y = side * (0.36 + i * 0.135);
                UIBezierPath *arc = [UIBezierPath bezierPath];
                [arc moveToPoint:CGPointMake(side * (0.25 + i * 0.016), y)];
                [arc addQuadCurveToPoint:CGPointMake(side * (0.78 - i * 0.052), y + side * 0.07)
                            controlPoint:CGPointMake(side * (0.52 - i * 0.016), y - side * 0.06)];
                arc.lineCapStyle = kCGLineCapRound;
                arc.lineWidth = side * (0.08 - i * 0.014);
                [arc stroke];
            }
        }
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    [cache setObject:image forKey:@(side)];
    return image;
}
