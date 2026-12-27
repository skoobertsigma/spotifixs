#import <UIKit/UIKit.h>

// Compensate for very dark, original-colour ink over a dark photo, without
// recolouring a trademark. Ignore transparent pixels when sampling.
static inline BOOL SGMarkDarkInk(UIImage *image) {
    if (!image.CGImage) return NO;
    enum { side = 32 };
    uint8_t data[side*side][4] = {};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(data,side,side,8,4*side,space,
        kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!ctx) return NO;
    CGContextDrawImage(ctx,CGRectMake(0,0,side,side),image.CGImage);
    CGContextRelease(ctx);
    CGFloat luminance = 0, weight = 0;
    for (NSUInteger i=0; i<side*side; ++i) {
        luminance += .2126*data[i][0] + .7152*data[i][1] + .0722*data[i][2];
        weight += data[i][3];
    }
    return weight > 0 && luminance < .22*weight;
}
