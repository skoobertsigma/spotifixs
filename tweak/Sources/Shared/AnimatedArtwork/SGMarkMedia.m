#import "SGMarks.h"
#import "SGMarkInk.h"
#import <ImageIO/ImageIO.h>

static CGContextRef pixelsFor(CGImageRef image) {
    size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
    CGColorSpaceRef rgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL,w,h,8,w*4,rgb,kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (ctx) CGContextDrawImage(ctx, CGRectMake(0,0,w,h), image);
    return ctx;
}
static UIImage *trim(CGContextRef ctx, CGFloat *quality) {
    size_t w = CGBitmapContextGetWidth(ctx), h = CGBitmapContextGetHeight(ctx);
    uint8_t *bytes = CGBitmapContextGetData(ctx);
    size_t x0=w, y0=h, x1=0, y1=0, ink=0, clear=0, solid=0;
    for (size_t y=0; y<h; y++) for (size_t x=0; x<w; x++) {
        uint8_t alpha = bytes[(y*w+x)*4+3];
        if (alpha <= 12) { clear++; continue; }
        if (alpha < 36) continue;
        if (alpha >= 140) solid++;
        x0 = MIN(x0,x); y0 = MIN(y0,y); x1 = MAX(x1,x+1); y1 = MAX(y1,y+1); ink++;
    }
    if (solid < 28 || clear < .055*w*h || x1 <= x0+15 || y1 <= y0+5) return nil;
    CGFloat width=x1-x0, height=y1-y0, ratio=width/height, density=ink/(width*height);
    if (ratio < .2 || ratio > 28 || density > .99 || density < .005) return nil;
    if (quality) *quality = MIN(5,width/160) + (ratio >= 1.5 && ratio <= 7 ? 6 : 0) +
        (density >= .07 && density <= .72 ? 3 : 0);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGImageRef cropped = image ? CGImageCreateWithImageInRect(image, CGRectMake(x0,y0,width,height)) : NULL;
    UIImage *result = cropped ? [UIImage imageWithCGImage:cropped] : nil;
    CGImageRelease(cropped); CGImageRelease(image);
    return result;
}

UIImage *SGMarkDecode(NSData *data, BOOL photo, CGFloat *quality) {
    if (!data.length || data.length > (photo ? 32 : 4)*1024*1024) return nil;
    __attribute__((objc_precise_lifetime)) id handle = CFBridgingRelease(CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL));
    CGImageSourceRef src = (__bridge CGImageSourceRef)handle;
    if (!src || CGImageSourceGetCount(src)!=1) return nil;
    NSString *type = (__bridge NSString *)CGImageSourceGetType(src);
    if (![type isEqual:@"public.png"] && !(photo && ( [type isEqual:@"public.jpeg"] || [type isEqual:@"public.heic"] ))) return nil;
    NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
    uint64_t w = [props[(id)kCGImagePropertyPixelWidth] unsignedLongLongValue];
    uint64_t h = [props[(id)kCGImagePropertyPixelHeight] unsignedLongLongValue];
    if (!w || !h || w>16384 || h>16384 || w*h > (photo ? 50 : 16)*1024*1024) return nil;
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (id)kCGImageSourceCreateThumbnailWithTransform:@YES, (id)kCGImageSourceThumbnailMaxPixelSize:photo ? @2048 : @1024};
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)options);
    UIImage *result = nil;
    if (image && CGImageSourceGetStatusAtIndex(src,0) == kCGImageStatusComplete) {
        if (photo) result = [UIImage imageWithCGImage:image];
        else {
            CGContextRef ctx = pixelsFor(image);
            if (ctx) { result = trim(ctx,quality); CGContextRelease(ctx); }
        }
    }
    CGImageRelease(image);
    return result;
}

UIImage *SGMarkExtract(UIImage *photo, CGRect area, CGPoint sample, CGFloat tolerance) {
    CGImageRef input = photo.CGImage;
    if (!input || !CGRectContainsPoint(area,sample)) return nil;
    CGFloat w = CGImageGetWidth(input), h = CGImageGetHeight(input);
    CGRect crop = CGRectIntersection(CGRectMake(0,0,w,h),CGRectIntegral(CGRectMake(area.origin.x*w,area.origin.y*h,
        area.size.width*w,area.size.height*h)));
    if (CGRectIsEmpty(crop)) return nil;
    CGImageRef cut = CGImageCreateWithImageInRect(input,crop);
    if (!cut) return nil;
    CGContextRef ctx = pixelsFor(cut);
    CGImageRelease(cut);
    if (!ctx) return nil;
    int x = floor(sample.x*w)-crop.origin.x, y = floor(sample.y*h)-crop.origin.y;
    BOOL ok = x>=0 && x<crop.size.width && y>=0 && y<crop.size.height &&
        SGMarkIsolate(CGBitmapContextGetData(ctx),crop.size.width,crop.size.height,y*(int)crop.size.width+x,tolerance);
    UIImage *mark = ok ? trim(ctx,NULL) : nil;
    CGContextRelease(ctx);
    return mark;
}

// Find a narrow, high-contrast ridge for an initial ink sample. This is a
// starting point for manual review, never evidence that a stroke is genuine.
BOOL SGMarkSample(UIImage *photo, CGRect *area, CGPoint *point) {
    if (!photo.CGImage) return NO;
    CGContextRef ctx = pixelsFor(photo.CGImage);
    if (!ctx) return NO;
    int w = (int)CGBitmapContextGetWidth(ctx), h = (int)CGBitmapContextGetHeight(ctx);
    const uint8_t *p = CGBitmapContextGetData(ctx);
    int radius = MAX(3,MIN(w,h)/100), best = 260, sx=0, sy=0;
    for (int y=radius; y<h-radius; y+=2) for (int x=radius; x<w-radius; x+=2) {
        const uint8_t *center = p+4*(y*w+x);
        if (center[3] < 230) continue;
        for (int axis=0; axis<2; axis++) {
            int stride = axis ? 4*w : 4;
            int contrast=0;
            for (int c=0;c<3;c++) {
                int left = center[c-radius*stride], right = center[c+radius*stride];
                int edge = 2*center[c]-left-right;
                contrast += abs(edge)-abs(left-right)-2*abs(center[c]-center[c+stride]);
            }
            if (contrast>best) { best=contrast; sx=x; sy=y; }
        }
    }
    CGContextRelease(ctx);
    if (!sx) return NO;
    *point = CGPointMake((sx+.5)/w,(sy+.5)/h);
    *area = CGRectMake(MIN(.18,MAX(0,point->x-.41)),MIN(.5,MAX(0,point->y-.25)),.82,.5);
    return YES;
}
