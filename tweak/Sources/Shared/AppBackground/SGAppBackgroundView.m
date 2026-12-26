#import "SGAppBackgroundView.h"
#import "Core/SGVisualMode.h"
#import "SGAppBackground.h"
#import "SGAppBackgroundStore.h"
#import "SGAppBackgroundPhoto.h"
#import "SGBackgroundContrast.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Settings/SGModPage.h"

@interface SGAppBackgroundLayer : CALayer
@end
@implementation SGAppBackgroundLayer
@end

static NSInteger pictureSample(CGImageRef image, CGFloat aspect, BOOL light) {
    enum { side = 16, count = side * side };
    uint8_t pixels[count][4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, 8, side * 4, space,
        kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(space);
    if (!context) return light ? 0 : 0xFFFFFF;
    CGRect bounds = CGRectMake(0, 0, side, side);
    CGContextSetGrayFillColor(context, light ? 1 : 0, 1);
    CGContextFillRect(context, bounds);
    // Map the page's centered aspect-fill crop, not the entire source, onto the sample grid.
    CGFloat ratio = CGImageGetWidth(image) / (aspect * CGImageGetHeight(image));
    CGFloat width = side * MAX(1, ratio), height = side * MAX(1, 1 / ratio);
    CGContextDrawImage(context, CGRectMake((side - width) / 2, (side - height) / 2, width, height), image);
    CGContextRelease(context);

    // Ignore isolated highlights (shadows in Light), but retain the sample's hue for sRGB blending.
    typedef struct { NSInteger rgb; CGFloat luminance; } Sample;
    Sample samples[count];
    for (int i = 0; i < count; i++) {
        NSInteger rgb = (pixels[i][0] << 16) | (pixels[i][1] << 8) | pixels[i][2];
        samples[i] = (Sample){rgb, SGLuminanceRGB(rgb)};
    }
    qsort_b(samples, count, sizeof(Sample), ^int(const void *a, const void *b) {
        CGFloat x = ((const Sample *)a)->luminance, y = ((const Sample *)b)->luminance;
        return x < y ? -1 : x > y;
    });
    const int quartile = count / 4;
    return samples[light ? quartile : count - 1 - quartile].rgb;
}

// Static mode art is fixed for the launch. A small, main-thread cache shares
// contrast samples across screens without retaining decoded bitmaps.
static NSInteger sceneSample(CGImageRef image, CGFloat aspect, BOOL light) {
    static struct { CGFloat aspect; BOOL light; NSInteger rgb; } cache[8];
    static NSUInteger cursor;
    for (NSUInteger i = 0; i < 8; ++i)
        if (cache[i].aspect == aspect && cache[i].light == light) return cache[i].rgb;
    NSInteger rgb = pictureSample(image, aspect, light);
    cache[cursor] = (typeof(cache[0])){aspect, light, rgb};
    cursor = (cursor + 1) % 8;
    return rgb;
}

@implementation SGAppBackgroundView {
    CALayer *_picture;
    SGAppBackgroundLayer *_region;
    CGFloat _sampleAspect, _target, _sceneStrength;
    BOOL _light;
}

+ (Class)layerClass { return SGAppBackgroundLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.clipsToBounds = YES;
        _picture = [CALayer layer];
        _picture.contentsGravity = kCAGravityResizeAspectFill;
        [self.layer addSublayer:_picture];
    }
    return self;
}

- (void)updatePictureOpacity {
    if (!_picture.contents || CGRectIsEmpty(self.bounds)) return;
    CGFloat aspect = self.bounds.size.width / self.bounds.size.height;
    if (_sampleAspect == aspect) return;
    _sampleAspect = aspect;
    BOOL scene = SGBackgroundEffectiveMode() == SGBackgroundScene;
    CGImageRef image = (__bridge CGImageRef)_picture.contents;
    NSInteger rgb = scene ? sceneSample(image, aspect, _light) : pictureSample(image, aspect, _light);
    _picture.opacity = 1 - SGBackgroundBlend(rgb, _light, _target);
    // Also tame isolated highlights (city windows, water and sky) which
    // the photo sampler deliberately ignores.
    if (scene) {
        _picture.opacity = MIN(_picture.opacity, SGModeSceneOpacity(UIAccessibilityDarkerSystemColorsEnabled())) * _sceneStrength;
    }
    _region.sublayers.firstObject.opacity = _picture.opacity;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _picture.frame = self.bounds;
    [self updatePictureOpacity];
    if (_region.superlayer) [self coverBacking:_region.superlayer];
    [CATransaction commit];
}

// Copy only the displayed wallpaper, never the scrolled rows or header.
// Keep its sampled contrast, strength and exact page-space crop during a handoff.
- (CALayer *)sceneIn:(UIView *)container {
    if (!_picture.contents || _picture.opacity <= 0 || SGBackgroundEffectiveMode() != SGBackgroundScene) return nil;
    CALayer *scene = [CALayer layer];
    scene.bounds = (CGRect){CGPointZero, container.bounds.size};
    scene.backgroundColor = self.layer.backgroundColor;
    CALayer *photo = [CALayer layer];
    photo.frame = CGRectOffset([self convertRect:_picture.frame toView:container],
                               -container.bounds.origin.x, -container.bounds.origin.y);
    photo.contentsGravity = _picture.contentsGravity;
    photo.contents = _picture.contents;
    photo.opacity = _picture.opacity;
    photo.masksToBounds = YES;
    [scene addSublayer:photo];
    return scene;
}

// The sticky header must obscure scrolled rows, but show the same page-space crop.
- (void)coverBacking:(CALayer *)backing {
    if (!_region) {
        _region = [SGAppBackgroundLayer layer];
        _region.zPosition = -1;
        _region.backgroundColor = self.layer.backgroundColor;
        CALayer *copy = [CALayer layer];
        copy.contentsGravity = _picture.contentsGravity;
        copy.contents = _picture.contents;
        copy.opacity = _picture.opacity;
        [_region addSublayer:copy];
    }
    if (_region.superlayer != backing) [backing addSublayer:_region];
    _region.frame = [self.layer convertRect:self.bounds toLayer:backing];
    _region.sublayers.firstObject.frame = _region.bounds;
}

- (void)willMoveToSuperview:(UIView *)newSuperview {
    if (!newSuperview) [_region removeFromSuperlayer];
    [super willMoveToSuperview:newSuperview];
}

- (void)refresh:(id<SGPageTheme>)theme {
    SGBackgroundMode mode = SGBackgroundEffectiveMode();
    BOOL light = theme.style == UIUserInterfaceStyleLight;
    NSNumber *bound = objc_getAssociatedObject((__bridge id)theme.canvas.CGColor, SGBackgroundCanvasKey());
    // Native and stock Dark use white primary text, not a resolved theme palette.
    CGFloat target = bound ? bound.doubleValue : 1.05 / (UIAccessibilityDarkerSystemColorsEnabled() ? 7 : 4.5) - 0.05;
    UIColor *color = theme.canvas ?: UIColor.blackColor;
    UIImage *image = nil;
    if (mode == SGBackgroundSolid) color = SGColorRGB(SGConstrainRGB(SGBackgroundRGB(), light, target));
    else if (mode == SGBackgroundPhoto) image = SGBackgroundPhotoImage();
    else if (mode == SGBackgroundArtwork) image = SGCurrentArtwork();
    else if (mode == SGBackgroundScene) {
        CGFloat strength = SGModePhotoStrength(SGCurrentVisualMode()) / 100.0;
        if (_sceneStrength != strength) _sampleAspect = 0;
        _sceneStrength = strength;
        if (strength > 0) image = SGModeWallpaper();
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (image.CGImage) {
        color = light ? UIColor.whiteColor : UIColor.blackColor;
        if (_light != light || _target != target) _sampleAspect = 0;
        _light = light;
        _target = target;
    }
    self.layer.backgroundColor = color.CGColor;
    _region.backgroundColor = color.CGColor;
    CALayer *copy = _region.sublayers.firstObject;
    id contents = (__bridge id)image.CGImage;
    if (_picture.contents != contents) {
        _sampleAspect = 0;
        [_picture removeAnimationForKey:@"artwork"];
        [copy removeAnimationForKey:@"artwork"];
        if (contents && self.window && mode == SGBackgroundArtwork && !UIAccessibilityIsReduceMotionEnabled()) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = 0.3;
            [_picture addAnimation:fade forKey:@"artwork"];
            [copy addAnimation:fade forKey:@"artwork"];
        }
        _picture.contents = contents;
        copy.contents = contents;
    }
    [self updatePictureOpacity];
    [CATransaction commit];
}
@end
