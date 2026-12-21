#import "SGPortEditions.h"
#include "SGPortMotionPaint.h"

BOOL SGPortIsEdition(NSString *layout) {
    return [layout isEqual:@"Messages"] || [layout isEqual:@"Newspaper"] || [layout isEqual:@"Duotone"];
}

// Print the actual sleeve once per cover. Interpolate in sRGB between paper
// and ink, with a small halftone screen for the newspaper photograph.
static UIImage *printSleeve(UIImage *cover, BOOL news) {
    const size_t side = news ? 280 : 356;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, side, side, 8, side * 4, space,
        kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!ctx) return cover;
    box(ctx, 0, 1, 0, 0, side, side);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(0, 0, side, side), cover.CGImage);
    uint8_t *pixels = CGBitmapContextGetData(ctx);
    static const uint8_t screen[4][4] = {{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};
    for (size_t y = 0; y < side; ++y) {
        for (size_t x = 0; x < side; ++x) {
            uint8_t *p = pixels + 4 * (y * side + x);
            int luma = (54 * p[0] + 183 * p[1] + 19 * p[2]) >> 8;
            int grain = news ? 4 * screen[y % 4][x % 4] - 30 : 0;
            int k = (luma * 295 >> 8) + grain - 14;
            k = MAX(0, MIN(k, 255));
            p[0] = news ? 34 + k * 206 / 255 : 23 + k * 232 / 255;
            p[1] = news ? 29 + k * 198 / 255 : 16 + k * 103 / 255;
            p[2] = news ? 25 + k * 176 / 255 : 57 + k * 20 / 255;
        }
    }
    CGImageRef printed = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!printed) return cover;
    UIImage *image = [UIImage imageWithCGImage:printed];
    CGImageRelease(printed);
    return image;
}

static void newspaper(Canvas c, UIImage *cover) {
    const Ink ink = 0x231d19;
    box(c, 0xf2e8d5, 1, 0, 0, 480, 640);
    UIFont *face = [UIFont fontWithName:@"Didot-Bold" size:57] ?: [UIFont boldSystemFontOfSize:54];
    NSDictionary *attributes = @{NSFontAttributeName:face, NSKernAttributeName:@(-2),
        NSForegroundColorAttributeName:[UIColor colorWithRed:.14 green:.11 blue:.10 alpha:1]};
    NSString *masthead = @"Spotifix";
    CGFloat w = [masthead sizeWithAttributes:attributes].width;
    [masthead drawAtPoint:CGPointMake(round((480 - w) / 2), 30) withAttributes:attributes];
    for (int i = 0; i < 2; ++i) {
        CGFloat x = i ? 240 + w / 2 + 17 : 25;
        box(c, ink, 1, x, 64, 198 - w / 2, 1);
        box(c, ink, 1, x, 68, 198 - w / 2, 1);
    }
    box(c, ink, 1, 24, 101, 432, 3);
    UIImage *photo = printSleeve(cover, YES);
    [photo drawInRect:CGRectMake(100, 111, 280, 280)];
    // The narrow outer columns carry the opposite edges of the same print.
    for (int i = 0; i < 2; ++i) {
        CGFloat x = i ? 389 : 24;
        CGContextSaveGState(c);
        CGContextClipToRect(c, CGRectMake(x, 111, 67, 280));
        [photo drawInRect:CGRectMake(i ? x : x - 213, 111, 280, 280)];
        box(c, 0x7c2414, .52, x, 111, 67, 280);
        CGContextRestoreGState(c);
    }
    box(c, ink, 1, 24, 397, 432, 1);
    box(c, ink, 1, 24, 589, 432, 2);
    box(c, ink, 1, 24, 594, 432, 1);
    for (int i = -1; i <= 1; ++i) diamond(c, ink, .90, 240 + 13 * i, 611, 4, 4);
}

static void duotone(Canvas c, UIImage *cover) {
    box(c, 0x171039, 1, 0, 0, 480, 640);
    UIImage *print = printSleeve(cover, NO);
    [print drawInRect:CGRectMake(62, 32, 356, 356)];
    // Offset, progressively narrower repeats along the edges of the print.
    for (int i = 0; i < 4; ++i) {
        CGFloat x = i * 16, y = 32 + (4 - i) * 19;
        for (int side = 0; side < 2; ++side) {
            CGFloat edge = side ? 480 - x - 12 : x;
            CGContextSaveGState(c);
            CGContextClipToRect(c, CGRectMake(edge, y, 12, 420 - 2 * y));
            [print drawInRect:CGRectMake(edge - (side ? 306 - x : 38 + x), 32, 356, 356)
                    blendMode:kCGBlendModeNormal alpha:.28 + .19 * i];
            CGContextRestoreGState(c);
        }
    }
    for (int i = 0; i < 7; ++i) box(c, 0xff774d, .98, 28 + i * 14, 592, 3 + i * 1.35, 13);
    box(c, 0xff774d, .6, 137, 598, 315, 1);
}

static void messages(Canvas c, UIImage *cover) {
    box(c, 0x070a11, 1, 0, 0, 480, 640);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(23, 39, 276, 276) cornerRadius:32] addClip];
    [cover drawInRect:CGRectMake(23, 39, 276, 276)];
    CGContextRestoreGState(c);
    paint(c, 0x242936, 1);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(23, 325, 229, 62) cornerRadius:31] fill];
    paint(c, 0x182944, 1);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(368, 245, 88, 52) cornerRadius:26] fill];
    for (int i = 0; i < 3; ++i) oval(c, 0xaacbff, .28, 393 + 19 * i, 274, 5, 5);
    for (int i = 0; i < 31; ++i) {
        CGFloat h = 3 + 11 * scatter(i + 101);
        box(c, 0xaad9ff, .35, 77 + 5 * i, 356 - h, 3, 2 * h);
    }
    // A compact voice message replies to the sleeve.
    paint(c, 0xe9f2ff, 1);
    CGContextMoveToPoint(c, 48, 346);
    CGContextAddLineToPoint(c, 64, 356);
    CGContextAddLineToPoint(c, 48, 366);
    CGContextFillPath(c);
}

UIImage *SGPortEditionBackground(NSString *layout, UIImage *cover, CGSize size) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = YES;
    format.scale = 1;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        Canvas c = context.CGContext;
        if ([layout isEqual:@"Newspaper"]) newspaper(c, cover);
        else if ([layout isEqual:@"Duotone"]) duotone(c, cover);
        else messages(c, cover);
    }];
}
