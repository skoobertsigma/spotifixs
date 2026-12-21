// AutoMixMark.h: two records overlapping, the part they share filled, drawn as one template shape and kept per size.
#import "AutoMixMark.h"
#import "Core/SGBrand.h"

UIImage *SGAutoMixMark(CGFloat height) {
    static NSMutableDictionary<NSString *, UIImage *> *made;
    if (!(height >= 1)) return [UIImage new];
    CGFloat scale = UIScreen.mainScreen.scale;
    NSString *key = [NSString stringWithFormat:@"%.1f-%.1f", height, scale];
    UIImage *image = made[key];
    if (image) return image;
    // Each ring is `h` across to its outer edge; their centers are two thirds of that apart, so they share a third.
    CGFloat h = height, stroke = MAX(1.5, h / 9), outer = h / 2, inner = outer - stroke, apart = h * 2 / 3;
    // On whole pixels, the mark in the middle of them.
    CGSize size = CGSizeMake(ceil(h * 5 / 3 * scale - 0.001) / scale, ceil(h * scale - 0.001) / scale);
    CGPoint a = CGPointMake((size.width - (h + apart)) / 2 + outer, size.height / 2), b = CGPointMake(a.x + apart, a.y);
    // One path, filled once by the even-odd rule, so no edge is drawn twice: the outline of the two records together,
    // then the hole of each, which is its inside less the other record. What is left between the holes is the lens.
    // Angles run clockwise from the right, y down, as UIBezierPath has them.
    UIBezierPath *mark = [UIBezierPath bezierPath];
    mark.usesEvenOddFillRule = YES;
    CGFloat meet = acos(apart / 2 / outer);
    [mark addArcWithCenter:a radius:outer startAngle:meet endAngle:2 * M_PI - meet clockwise:YES];
    [mark addArcWithCenter:b radius:outer startAngle:M_PI + meet endAngle:M_PI - meet clockwise:YES];
    [mark closePath];
    // At a size too small for its stroke a record has no hole left; then the mark is the two discs.
    if (inner > 0 && apart < outer + inner) {
        // Where a record's inner edge crosses the other's outer edge, seen from its own center and from the other's.
        CGFloat x = (apart * apart + inner * inner - outer * outer) / (2 * apart), y = sqrt(inner * inner - x * x);
        CGFloat mine = atan2(y, x), theirs = atan2(y, apart - x);
        UIBezierPath *left = [UIBezierPath bezierPath];
        [left addArcWithCenter:a radius:inner startAngle:mine endAngle:2 * M_PI - mine clockwise:YES];
        [left addArcWithCenter:b radius:outer startAngle:M_PI + theirs endAngle:M_PI - theirs clockwise:NO];
        [left closePath];
        [mark appendPath:left];
        UIBezierPath *right = [UIBezierPath bezierPath];
        [right addArcWithCenter:b radius:inner startAngle:M_PI + mine endAngle:M_PI - mine clockwise:YES];
        [right addArcWithCenter:a radius:outer startAngle:theirs endAngle:-theirs clockwise:NO];
        [right closePath];
        [mark appendPath:right];
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.scale = scale;
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blackColor set];
        [mark fill];
    }];
    image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (!made) made = [NSMutableDictionary dictionary];
    made[key] = image;
    return image;
}

// An overlap in the same proportions as the small glyph. The two labels remain visible as the discs meet.
UIImage *SGAutoMixRecords(BOOL on, CGFloat height) {
    if (height < 1) return [UIImage new];
    CGSize size = CGSizeMake(round(height * 5 / 3), height);
    UIColor *ink = [UIColor colorWithWhite:0.075 alpha:1];
    UIColor *silver = [UIColor colorWithWhite:0.63 alpha:1];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        for (int i = 0; i < 2; i++) {
            UIColor *edge = on ? (i ? SGBrandLilac() : SGBrandSpot()) : silver;
            CGRect disc = CGRectMake(i ? size.width - height : 0, 0, height, height);
            CGPoint center = CGPointMake(CGRectGetMidX(disc), CGRectGetMidY(disc));
            [edge setFill];
            [[UIBezierPath bezierPathWithOvalInRect:disc] fill];
            [ink setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectInset(disc, height * 0.065, height * 0.065)] fill];
            for (int side = 0; side < 2; side++) {
                CGFloat start = side * M_PI + 0.32;
                for (int band = 0; band < 2; band++) {
                    CGFloat r = height * (0.30 + 0.07 * band);
                    UIBezierPath *groove = [UIBezierPath bezierPathWithArcCenter:center radius:r
                        startAngle:start endAngle:start + 0.88 clockwise:YES];
                    groove.lineWidth = height * 0.038;
                    groove.lineCapStyle = kCGLineCapRound;
                    [[edge colorWithAlphaComponent:band ? 0.75 : 0.5] setStroke];
                    [groove stroke];
                }
            }
            [edge setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectInset(disc, height * 0.30, height * 0.30)] fill];
            [ink setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectInset(disc, height * 0.44, height * 0.44)] fill];
        }
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}
