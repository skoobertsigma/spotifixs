// Test Home shortcut sizing, cover reuse, the Spotifix tint layer and Showcase posters.
// The palette returns one color per strength. Run with glass on and off and on both sides of iOS 26.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Core/SGLegacyGlass.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Home/HomeArtwork.h"
#import "Redesigned/Home/HomeCinema.h"
#import "Redesigned/Home/HomeCinemaLight.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "../harness-fail.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"

static SGBackgroundMode backgroundMode;
SGBackgroundMode SGBackgroundEffectiveMode(void) { return backgroundMode; }
NSNotificationName const SGAppBackgroundChanged = @"SGAppBackgroundChanged";

@interface SGRThemePalette ()
@property (nonatomic) UIUserInterfaceStyle style;
@property (nonatomic, strong) UIColor *canvas, *card, *primary, *secondary, *accent, *hairline;
@end
@implementation SGRThemePalette
@end

CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) {}
UIColor *SGRAccentColor(void) { return nil; }
// Kit/SGRRestyle.m rolls the player's digits, which no tile has.
void SGRRollingDigitsMovedToWindow(UILabel *label) {}
void SGRRollingDigitsTextChanged(UILabel *label, NSAttributedString *before) {}
BOOL SGRRollingDigitsWatched(UILabel *label) { return NO; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGRedesignAvailable(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:@"harness.below26"]; }

static UIColor *strongTint(void) { return UIColor.redColor; }
static UIColor *weakTint(void) { return UIColor.blueColor; }

// The tiles only ask for a tint.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation SGRPalette
+ (void)tintForImage:(UIImage *)image surface:(UIColor *)surface strong:(BOOL)strong completion:(void (^)(UIColor *))completion {
    completion(strong ? strongTint() : weakTint());
}
@end
#pragma clang diagnostic pop

static void setPreference(NSString *key, NSNumber *on) {
    if (on) [NSUserDefaults.standardUserDefaults setBool:on.boolValue forKey:key];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    SGPrefsChanged();
}

// Glass shortcuts: unset, it is what the Home look is, on or off; set, its own whatever the look.
static void checkShortcutGlassPreference(void) {
    setPreference(SGRKeyHomeShortcutGlass, nil);
    setPreference(SGRKeyHomeLook, @NO);
    HARNESS_CHECK(!SGRHomeShortcutGlassStored());
    setPreference(SGRKeyHomeLook, @YES);
    HARNESS_CHECK(SGRHomeShortcutGlassStored());
    setPreference(SGRKeyHomeShortcutGlass, @NO);
    HARNESS_CHECK(!SGRHomeShortcutGlassStored());
    setPreference(SGRKeyHomeLook, @NO);
    setPreference(SGRKeyHomeShortcutGlass, @YES);
    HARNESS_CHECK(SGRHomeShortcutGlassStored());
    // As an existing user has it, neither key written: the launch read is glass, which the tiles below are styled with.
    setPreference(SGRKeyHomeShortcutGlass, nil);
    setPreference(SGRKeyHomeLook, nil);
    HARNESS_CHECK(SGRHomeShortcutGlass());
    NSLog(@"[harness] PASS Glass shortcuts follows the Home look until set");
}

static UIColor *tintFor(UIImage *image, BOOL strong) {
    __block UIColor *answer;
    SGRHomeTintForCover(image, strong, ^(UIColor *color) { answer = color; });
    return answer;
}

// One cover asked for at both strengths: Top picks' strong tint is not the shortcuts' weak one cached first, nor the
// other way round.
static UIImage *greenCover(void);
static void checkTintStrengths(void) {
    UIImage *cover = greenCover();
    HARNESS_CHECK([tintFor(cover, NO) isEqual:weakTint()]);
    HARNESS_CHECK([tintFor(cover, YES) isEqual:strongTint()]);
    HARNESS_CHECK([tintFor(cover, NO) isEqual:weakTint()]);
    NSLog(@"[harness] PASS a cover's tint is kept apart per strength");
}

typedef struct {
    UIView *tile, *fill, *row, *square;
    UIImageView *cover;
    UILabel *title;
} Tile;

// A tile as Spotify lays one out (HomeTiles.m's tree): the fill, then the row with the cover's square and the title.
static Tile makeTile(UIView *tile) {
    Tile parts = {.tile = tile};
    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    parts.fill = [[UIView alloc] initWithFrame:tile.bounds];
    [tile addSubview:parts.fill];
    parts.row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 181, 48)];
    [tile addSubview:parts.row];
    parts.square = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    [parts.row addSubview:parts.square];
    UIView *holder = [[UIView alloc] initWithFrame:parts.square.bounds];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    [parts.square addSubview:holder];
    parts.cover = [[UIImageView alloc] initWithFrame:holder.bounds];
    [holder addSubview:parts.cover];
    parts.title = [[UILabel alloc] initWithFrame:CGRectMake(56, 0, 100, 48)];
    parts.title.accessibilityIdentifier = @"Shortcut.Card.Home.Content.title-internal";
    parts.title.text = @"Shortcut";
    [parts.row addSubview:parts.title];
    return parts;
}

static void checkReuse(BOOL measured) {
    Tile parts = makeTile([[UIView alloc] initWithFrame:CGRectMake(0, 0, measured ? 181 : 0, 48)]);
    UIView *tile = parts.tile, *fill = parts.fill, *square = parts.square;
    UILabel *title = parts.title;

    SGRHomeStyleTile(tile);
    if (measured) HARNESS_CHECK(!CGAffineTransformIsIdentity(square.transform));
    tile.accessibilityIdentifier = @"Components.UI.HomeCard";
    SGRHomeUnstyleTile(tile);
    tile.bounds = CGRectMake(0, 0, 181, 48);
    fill.frame = tile.bounds;
    parts.cover.image = [UIImage systemImageNamed:@"music.note"];
    HARNESS_CHECK(tile.subviews.count == 2);
    HARNESS_CHECK(CGAffineTransformIsIdentity(square.transform));
    HARNESS_CHECK(CGAffineTransformIsIdentity(title.transform));
    HARNESS_CHECK(title.alpha == 1);
    NSLog(@"[harness] PASS image update leaves %@ reused card unstyled", measured ? @"measured" : @"not-yet-measured");

    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    SGRHomeStyleTile(tile);
    HARNESS_CHECK(!CGAffineTransformIsIdentity(square.transform));
    NSLog(@"[harness] PASS reused card can become a shortcut again");
}

// The view the styling put between Spotify's fill and its row.
static UIView *surfaceOf(Tile parts) {
    NSArray<UIView *> *subviews = parts.tile.subviews;
    NSUInteger fill = [subviews indexOfObject:parts.fill], row = [subviews indexOfObject:parts.row];
    HARNESS_CHECK(fill != NSNotFound && row == fill + 2);
    return subviews[fill + 1];
}

static UIImage *greenCover(void) {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    format.scale = 1;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.greenColor setFill];
        [context fillRect:CGRectMake(0, 0, 8, 8)];
    }];
}

static uint8_t artworkAlpha(UIView *square, CGFloat point) {
    uint8_t pixel[4] = {};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, -point, -point);
    [square.layer renderInContext:context];
    CGContextRelease(context);
    CGColorSpaceRelease(rgb);
    return pixel[3];
}

static void checkArtworkReuse(void) {
    Tile parts = makeTile([[UIView alloc] initWithFrame:CGRectMake(0, 0, 181, 48)]);
    UIView *square = parts.square;
    UIColor *backing = [UIColor.blackColor colorWithAlphaComponent:0.9];
    square.backgroundColor = backing;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIImage *portrait = [[[UIGraphicsImageRenderer alloc] initWithSize:square.bounds.size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIBezierPath bezierPathWithOvalInRect:square.bounds] fill];
        }];
    parts.tile.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    SGRHomeStyleTile(parts.tile);
    parts.cover.image = portrait;
    HARNESS_CHECK(artworkAlpha(square, 6) == 0 && artworkAlpha(square, 24) == 255);
    parts.tile.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    square.backgroundColor = backing;
    SGRHomeStyleTile(parts.tile);
    HARNESS_CHECK(artworkAlpha(square, 6) == 0);
    parts.cover.image = nil;
    HARNESS_CHECK([square.backgroundColor isEqual:backing]);
    parts.cover.image = greenCover();
    HARNESS_CHECK(artworkAlpha(square, 6) == 255 && square.clipsToBounds);
    HARNESS_CHECK(CGRectEqualToRect(square.frame, CGRectMake(5, 5, 38, 38)));
    HARNESS_CHECK(fabs(square.layer.cornerRadius * square.transform.a - (SGRHomeShortcutGlass() ? SGRHomeTileRadius - 5 : 4)) < 0.01);
    parts.cover.image = portrait;
    HARNESS_CHECK(artworkAlpha(square, 6) == 0);
    SGRHomeUnstyleTile(parts.tile);
    HARNESS_CHECK([square.backgroundColor isEqual:backing]);
    NSLog(@"[harness] PASS transparent artist corners, square cover reuse and backing restoration");
}

static Tile styledButtonTile(UIView *host) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(16, 120, 181, 48);
    [host addSubview:button];
    Tile parts = makeTile(button);
    parts.cover.image = greenCover();
    SGRHomeStyleTile(button);
    return parts;
}

static void checkShortcutLight(UIView *surface) {
    HARNESS_CHECK([surface.layer isKindOfClass:CAGradientLayer.class]);
    HARNESS_CHECK(!surface.userInteractionEnabled && surface.accessibilityElementsHidden && !surface.subviews.count);
    CAGradientLayer *light = (CAGradientLayer *)surface.layer;
    HARNESS_CHECK(CGPointEqualToPoint(light.startPoint, CGPointMake(0.5, 0)));
    HARNESS_CHECK(CGPointEqualToPoint(light.endPoint, CGPointMake(0.5, 1)));
    HARNESS_CHECK(light.shadowOpacity == 0 && !light.mask);
    HARNESS_CHECK(surface.backgroundColor);
    CGFloat alpha = CGColorGetAlpha(surface.backgroundColor.CGColor);
    if (UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled()) {
        HARNESS_CHECK(alpha == 1 && !light.colors.count && !light.borderWidth);
        return;
    }
    HARNESS_CHECK(alpha > 0 && alpha <= 0.65);
    HARNESS_CHECK(light.borderWidth > 0 && light.borderWidth <= 0.5 && light.borderColor && CGColorGetAlpha(light.borderColor) <= 0.08);
    HARNESS_CHECK(light.colors.count == light.locations.count && light.colors.count >= 4);
    HARNESS_CHECK(light.locations[1].doubleValue <= 0.06);
    for (id color in light.colors) HARNESS_CHECK(CGColorGetAlpha((__bridge CGColorRef)color) <= 0.09);
}

// Check the same tile before and after reuse with both shortcut surface styles.
static void checkGlass(UIView *host) {
    Tile parts = styledButtonTile(host);
    UIView *surface = surfaceOf(parts);
    UIColor *original = surface.backgroundColor;
    backgroundMode = SGBackgroundSolid;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
    if (!UIAccessibilityIsReduceTransparencyEnabled() && !UIAccessibilityDarkerSystemColorsEnabled()) {
        CGFloat opacity = CGColorGetAlpha(surface.backgroundColor.CGColor);
        HARNESS_CHECK(opacity > 0 && opacity < 0.5);
        parts.cover.image = greenCover();
        HARNESS_CHECK(CGColorGetAlpha(surface.backgroundColor.CGColor) < 0.5);
    }
    backgroundMode = SGBackgroundDefault;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
    HARNESS_CHECK([surface.backgroundColor isEqual:original]);
    SGRHomeStyleTile(parts.tile);
    HARNESS_CHECK(surfaceOf(parts) == surface && CGRectEqualToRect(surface.frame, parts.tile.bounds));
    if (SGRHomeShortcutGlass()) {
        checkShortcutLight(surface);
    } else {
        HARNESS_CHECK(![surface.layer isKindOfClass:CAGradientLayer.class]);
        HARNESS_CHECK([surface.backgroundColor isEqual:weakTint()]);
    }
    SGRHomeUnstyleTile(parts.tile);
    HARNESS_CHECK(!surface.superview && parts.tile.subviews.count == 2);
    SGRHomeStyleTile(parts.tile);
    HARNESS_CHECK(CGRectEqualToRect(surfaceOf(parts).frame, parts.tile.bounds));
    [parts.tile removeFromSuperview];
}

// The simulator harness has no Encore loader or Swift field reader.
@interface TileImageHolder : UIView
@property (nonatomic, strong) UIImage *original;
@end
@implementation TileImageHolder
@end

@interface SGStoredField : NSObject <SGRHomeImageFields>
@end
@implementation SGStoredField
+ (id)field:(NSString *)name on:(id)object ofClass:(Class)expected {
    HARNESS_CHECK([name isEqual:@"image"] && expected == UIImage.class);
    return [object isKindOfClass:TileImageHolder.class] ? ((TileImageHolder *)object).original : nil;
}
@end

static UIImage *testCover(CGFloat width, CGFloat height) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width, height)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.redColor setFill];
        [context fillRect:CGRectMake(0, 0, width, height)];
    }];
}

static void checkShowcaseReuse(BOOL measured) {
    UIView *tile = [[UIView alloc] initWithFrame:CGRectMake(0, 0, measured ? 181 : 0, 48)];
    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    UIView *fill = [[UIView alloc] initWithFrame:tile.bounds];
    [tile addSubview:fill];
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 181, 48)];
    [tile addSubview:row];
    UIView *square = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    [row addSubview:square];
    TileImageHolder *holder = [[TileImageHolder alloc] initWithFrame:square.bounds];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    [square addSubview:holder];
    UIImageView *cover = [[UIImageView alloc] initWithFrame:holder.bounds];
    [holder addSubview:cover];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(56, 0, 100, 48)];
    title.accessibilityIdentifier = @"Shortcut.Card.Home.Content.title-internal";
    title.text = @"Shortcut";
    [row addSubview:title];

    // Spotify places the indicator after its own label, possibly nested in its stack.
    UIView *group = [[UIView alloc] initWithFrame:CGRectMake(56, 0, 117, 48)];
    [row addSubview:group];
    UIView *playing = [[UIView alloc] initWithFrame:CGRectMake(70, 12, 12, 12)];
    playing.accessibilityIdentifier = @"Shortcut.Card.Home.Content.playback";
    [group addSubview:playing];

    SGRHomeStyleTile(tile);
    if (measured) {
        HARNESS_CHECK(!CGAffineTransformIsIdentity(square.transform));
        UIView *surface = tile.subviews[1];
        checkShortcutLight(surface);
        HARNESS_CHECK(fabs(square.layer.cornerRadius * square.transform.a - (SGRHomeTileRadius - 5)) < 0.01);
        UILabel *label = (UILabel *)tile.subviews.lastObject;
        HARNESS_CHECK([label isKindOfClass:UILabel.class] && !label.userInteractionEnabled);
        HARNESS_CHECK(CGRectEqualToRect(label.frame, CGRectMake(51, 0, 100, 48)));
        CGRect indicator = [playing convertRect:playing.bounds toView:tile];
        HARNESS_CHECK(CGRectEqualToRect(indicator, CGRectMake(159, 18, 12, 12)));
        SGRHomeStyleTile(tile);
        HARNESS_CHECK(CGRectEqualToRect([playing convertRect:playing.bounds toView:tile], indicator));
        playing.hidden = YES;
        SGRHomeStyleTile(tile);
        HARNESS_CHECK(CGRectGetMaxX(label.frame) == 171);
        playing.hidden = NO;
        square.center = CGPointMake(157, 24);
        group.center = CGPointMake(58.5, 24);
        SGRHomeStyleTile(tile);
        HARNESS_CHECK(tile.subviews[1] == surface);
        checkShortcutLight(surface);
        HARNESS_CHECK(CGRectEqualToRect(label.frame, CGRectMake(30, 0, 100, 48)));
        HARNESS_CHECK(CGRectEqualToRect([playing convertRect:playing.bounds toView:tile], CGRectMake(10, 18, 12, 12)));
        HARNESS_CHECK(label.textAlignment == NSTextAlignmentRight);
    }
    tile.accessibilityIdentifier = @"Components.UI.HomeCard";
    SGRHomeUnstyleTile(tile);
    tile.bounds = CGRectMake(0, 0, 181, 48);
    fill.frame = tile.bounds;
    cover.image = [UIImage systemImageNamed:@"music.note"];
    HARNESS_CHECK(tile.subviews.count == 2);
    HARNESS_CHECK(CGAffineTransformIsIdentity(square.transform));
    HARNESS_CHECK(CGAffineTransformIsIdentity(title.transform));
    HARNESS_CHECK(CGAffineTransformIsIdentity(playing.transform));
    HARNESS_CHECK(title.alpha == 1);
    NSLog(@"[harness] PASS image update leaves %@ reused card unstyled", measured ? @"measured" : @"not-yet-measured");

    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    SGRHomeStyleTile(tile);
    HARNESS_CHECK(!CGAffineTransformIsIdentity(square.transform));
    UIView *compact = tile.subviews[1];
    checkShortcutLight(compact);
    UIColor *tint = compact.backgroundColor;
    compact.layer.borderWidth = 2;
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    HARNESS_CHECK([compact.backgroundColor isEqual:tint]);
    checkShortcutLight(compact);
    NSLog(@"[harness] PASS reused card can become a shortcut again");

    tile.bounds = CGRectMake(0, 0, 84, 104);
    fill.frame = tile.bounds;
    SGRHomeStyleTile(tile);
    UIView *surface = tile.subviews[1];
    UIImageView *art = (UIImageView *)surface.subviews.firstObject;
    UILabel *caption = (UILabel *)tile.subviews.lastObject;
    HARNESS_CHECK([art isKindOfClass:UIImageView.class] && art.image == cover.image);
    if (!UIAccessibilityIsReduceTransparencyEnabled() && !UIAccessibilityDarkerSystemColorsEnabled()) {
        CAGradientLayer *light = (CAGradientLayer *)surface.layer;
        HARNESS_CHECK(CGColorGetAlpha((__bridge CGColorRef)light.colors.lastObject) > 0.50);
    }
    HARNESS_CHECK(square.alpha == 0 && !art.userInteractionEnabled && !surface.userInteractionEnabled);
    HARNESS_CHECK(CGRectEqualToRect(art.frame, CGRectMake(4, 4, 76, 76)));
    HARNESS_CHECK(art.contentMode == UIViewContentModeScaleAspectFit);
    holder.original = testCover(180, 180);
    HARNESS_CHECK(SGRHomeSquareCover(cover) == cover.image); // music.note
    cover.image = testCover(338, 150);
    HARNESS_CHECK(SGRHomeSquareCover(cover) == holder.original && art.image == holder.original);
    cover.image = testCover(48, 104);
    HARNESS_CHECK(art.image == holder.original);
    cover.accessibilityIdentifier = @"SGR.DJArtwork";
    HARNESS_CHECK(SGRHomeSquareCover(cover) == cover.image);
    cover.accessibilityIdentifier = nil;
    cover.image = nil;
    HARNESS_CHECK(!art.image);
    holder.original = testCover(100, 60);
    cover.image = testCover(60, 60);
    HARNESS_CHECK(art.image == cover.image);
    holder.original = nil;
    cover.image = testCover(48, 104);
    HARNESS_CHECK(art.image == cover.image);
    NSLog(@"[harness] PASS Showcase originals, missing sources and poster reuse");
    HARNESS_CHECK(CGRectGetMaxY(art.frame) <= CGRectGetMinY(caption.frame));
    HARNESS_CHECK(caption.numberOfLines == 1 && [caption.text isEqual:title.text]);
    CGRect bars = [playing convertRect:playing.bounds toView:tile];
    HARNESS_CHECK(CGRectContainsRect(art.frame, bars) && !CGRectIntersectsRect(bars, caption.frame));
    HARNESS_CHECK(CGRectGetMidX(bars) > CGRectGetMidX(art.frame));
    SGRHomeStyleTile(tile);
    HARNESS_CHECK(surface.subviews.count == 1 && CGRectEqualToRect(bars, [playing convertRect:playing.bounds toView:tile]));
    tile.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    tile.bounds = CGRectMake(0, 0, 68, 112);
    fill.frame = tile.bounds;
    SGRHomeStyleTile(tile);
    bars = [playing convertRect:playing.bounds toView:tile];
    HARNESS_CHECK(CGRectContainsRect(art.frame, bars) && CGRectGetMidX(bars) < CGRectGetMidX(art.frame));
    HARNESS_CHECK(caption.numberOfLines == 2 && CGRectGetMaxY(art.frame) <= CGRectGetMinY(caption.frame));
    tile.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    tile.bounds = CGRectMake(0, 0, 181, 48);
    fill.frame = tile.bounds;
    SGRHomeStyleTile(tile);
    HARNESS_CHECK(square.alpha == 1 && surface.superview == nil);
    checkShortcutLight(tile.subviews[1]);
    HARNESS_CHECK(((UILabel *)tile.subviews.lastObject).numberOfLines == 2);
    SGRHomeUnstyleTile(tile);
    HARNESS_CHECK(title.alpha == 1 && tile.subviews.count == 2);
    NSLog(@"[harness] PASS Showcase poster reverts to a standard shortcut");
}

@interface HomeCinemaDefaults : NSObject
@end
@implementation HomeCinemaDefaults
+ (void)load {
    if ([NSProcessInfo.processInfo.arguments containsObject:@"cinema"])
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGKeyVisualMode:@(SGModeArrakis),
            SGRKeyHomeShortcutGlass:@YES} forName:NSArgumentDomain];
}
@end

static CAGradientLayer *checkShelfCaption(UIControl *card, UIView *art, CGRect labels) {
    CAGradientLayer *shade = (id)card.layer.sublayers.firstObject;
    HARNESS_CHECK([shade isKindOfClass:CAGradientLayer.class] && !shade.hidden);
    HARNESS_CHECK(CGRectContainsRect(card.bounds, shade.frame) && !CGRectIntersectsRect(art.frame, shade.frame));
    HARNESS_CHECK(CGRectContainsRect(shade.frame, labels));
    HARNESS_CHECK(CGRectGetMinX(shade.frame) < CGRectGetMinX(labels) && CGRectGetMaxX(shade.frame) > CGRectGetMaxX(labels));
    HARNESS_CHECK(CGRectGetMinY(shade.frame) < CGRectGetMinY(labels) && CGRectGetMaxY(shade.frame) > CGRectGetMaxY(labels));
    if (SGRHomeSolidGlass()) {
        HARNESS_CHECK(shade.cornerRadius > 0 && shade.backgroundColor && CGColorGetAlpha(shade.backgroundColor) == 1);
    } else {
        HARNESS_CHECK(!shade.backgroundColor && [shade.type isEqual:kCAGradientLayerRadial]);
        HARNESS_CHECK(CGPointEqualToPoint(shade.startPoint, CGPointMake(.5, .5)) && CGPointEqualToPoint(shade.endPoint, CGPointMake(1, 1)));
        HARNESS_CHECK(shade.colors.count == 3 && CGColorGetAlpha((__bridge CGColorRef)shade.colors.lastObject) == 0);
        CGFloat alpha = CGColorGetAlpha((__bridge CGColorRef)shade.colors.firstObject);
        HARNESS_CHECK(alpha > 0 && alpha <= .18);
        // Transparent endpoints alone allow a dark middle stop or a hard edge.
        // The outer half of each radius must fade continuously to the wallpaper.
        CGFloat middle = CGColorGetAlpha((__bridge CGColorRef)shade.colors[1]);
        NSArray<NSNumber *> *stops = shade.locations;
        HARNESS_CHECK(middle > 0 && middle <= alpha && stops.count == 3);
        HARNESS_CHECK(stops.firstObject.doubleValue == 0 && stops[1].doubleValue > 0 &&
                      stops[1].doubleValue <= .5 && stops.lastObject.doubleValue == 1);
        // A separate rectangular fill behind the labels would defeat that fade.
        HARNESS_CHECK(!shade.sublayers.count && (!card.layer.backgroundColor || CGColorGetAlpha(card.layer.backgroundColor) == 0));
        for (CALayer *layer in card.layer.sublayers) {
            if (layer == shade || layer.hidden || !CGRectIntersectsRect(layer.frame, labels)) continue;
            HARNESS_CHECK(!layer.backgroundColor || CGColorGetAlpha(layer.backgroundColor) == 0);
        }
    }
    return shade;
}

static void checkCinema(void) {
    HARNESS_CHECK(SGRHomeCinema() && SGCurrentVisualMode() == SGModeArrakis);
    NSUInteger films = 0;
    for (NSInteger mode = 0; mode < SGModeCount; mode++) {
        if (!SGModeCinema(mode)) continue;
        films++;
        float peak = 0;
        for (int i = 0; i < 160; i++) {
            float x = i / 159.f;
            HARNESS_CHECK(homeGlassAlpha(mode, x, .5f) <= .09f);
            for (int j = 0; j < 80; j++) {
                float alpha = homeGlassAlpha(mode, x, j / 79.f);
                HARNESS_CHECK(isfinite(alpha) && alpha >= 0 && alpha <= .36f);
                peak = fmaxf(peak, alpha);
            }
        }
        HARNESS_CHECK(peak > .12f);
    }
    HARNESS_CHECK(films == 20);

    // Each cell has one original image, with no effect over its contents.
    backgroundMode = SGBackgroundPhoto;
    UIControl *card = [[UIControl alloc] initWithFrame:CGRectMake(0, 0, 149, 195)];
    UIView *holder = [UIView new];
    holder.layer.cornerRadius = 3;
    [card addSubview:holder];
    UIImageView *bitmap = [[UIImageView alloc] initWithImage:greenCover()];
    [holder addSubview:bitmap];
    UILabel *detail = [[UILabel alloc] initWithFrame:CGRectMake(2, 154, 145, 34)];
    detail.text = @"Artist and more";
    [card addSubview:detail];
    NSUInteger count = card.layer.sublayers.count;
    SGRHomeCinemaShelf(card, holder);
    holder.frame = CGRectMake(2, 0, 145, 145);
    bitmap.frame = holder.bounds;
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(holder.layer.sublayers.count == 1 && holder.layer.sublayers.firstObject == bitmap.layer);
    HARNESS_CHECK(card.layer.sublayers.count == count + 2);
    NSUInteger index = [card.layer.sublayers indexOfObject:holder.layer];
    CALayer *edge = card.layer.sublayers[index - 1];
    HARNESS_CHECK(CGRectContainsRect(edge.frame, holder.frame));
    if (!SGRHomeSolidGlass()) HARNESS_CHECK(edge.contents && edge.bounds.size.width > 145);
    float resting = edge.opacity;
    [card sendActionsForControlEvents:UIControlEventTouchDown];
    if (!SGRHomeSolidGlass() && !SGRReduceMotion() && SGEnabled(SGRKeyGlassInteractive))
        HARNESS_CHECK(edge.opacity > resting);
    [card sendActionsForControlEvents:UIControlEventTouchCancel];
    HARNESS_CHECK(edge.opacity == resting);
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(card.layer.sublayers.count == count + 2 && edge.superlayer == card.layer);
    checkShelfCaption(card, holder, detail.frame);

    detail.text = @"Playlist • Spotify";
    SGRHomeCinemaShelf(card, holder);
    CAGradientLayer *caption = checkShelfCaption(card, holder, detail.frame);
    HARNESS_CHECK(!edge.superlayer && CGRectEqualToRect(caption.frame, CGRectMake(0, 149, 149, 44)));
    if (!SGRHomeSolidGlass()) {
        CGColorRef tint = (__bridge CGColorRef)caption.colors.firstObject;
        HARNESS_CHECK(CGColorEqualToColor(tint, [strongTint() colorWithAlphaComponent:.16].CGColor));
        UIColor *saved = [UIColor colorWithCGColor:tint];
        bitmap.image = nil;
        HARNESS_CHECK(!CGColorEqualToColor((__bridge CGColorRef)caption.colors.firstObject, saved.CGColor));
        bitmap.image = greenCover();
        HARNESS_CHECK(CGColorEqualToColor((__bridge CGColorRef)caption.colors.firstObject, saved.CGColor));
    }
    // A three-line card can become a two-line playlist, including a literal
    // one-character name. Keep the exact label and cover geometry in either direction.
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(2, 153, 145, 17)];
    [card addSubview:title];
    UILabel *type = [[UILabel alloc] initWithFrame:CGRectMake(2, 153, 145, 17)];
    [card addSubview:type];
    type.text = @"Playlist";
    title.text = @"Deftones Trance";
    detail.text = @"Akxne";
    title.frame = CGRectMake(2, 171, 145, 17);
    detail.frame = CGRectMake(2, 189, 145, 17);
    card.frame = CGRectMake(-47, 0, 149, 220);
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(checkShelfCaption(card, holder, CGRectUnion(detail.frame, type.frame)) == caption);
    HARNESS_CHECK(CGRectEqualToRect(caption.frame, CGRectMake(0, 148, 149, 63)));
    [type removeFromSuperview];
    card.frame = CGRectMake(0, 0, 149, 195);
    title.frame = CGRectMake(2, 153, 145, 17);
    detail.text = @"Playlist • Spotify";
    detail.frame = CGRectMake(2, 171, 145, 17);
    UIImage *original = bitmap.image;
    for (NSString *name in @[@"I", @"ð", @"ś"]) {
        title.text = name;
        card.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        SGRHomeCinemaShelf(card, holder);
        HARNESS_CHECK(checkShelfCaption(card, holder, CGRectUnion(detail.frame, title.frame)) == caption);
        HARNESS_CHECK([title.text isEqual:name] && CGRectEqualToRect(title.frame, CGRectMake(2, 153, 145, 17)) &&
                      bitmap.image == original && CGRectEqualToRect(bitmap.frame, holder.bounds));
    }
    title.hidden = YES;
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(checkShelfCaption(card, holder, detail.frame) == caption && CGRectGetMinY(caption.frame) == 166);
    detail.hidden = YES;
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(!caption.superlayer && card.layer.sublayers.count == count + 2); // title + cover light
    [title removeFromSuperview];
    detail.hidden = NO;
    detail.frame = CGRectMake(2, 154, 145, 34);
    card.semanticContentAttribute = UISemanticContentAttributeUnspecified;
    SGRHomeCinemaShelf(card, holder);
    caption = checkShelfCaption(card, holder, detail.frame);
    for (NSNumber *value in @[@(SGBackgroundSolid), @(SGBackgroundDefault), @(SGBackgroundScene), @(SGBackgroundArtwork)]) {
        backgroundMode = value.integerValue;
        [NSNotificationCenter.defaultCenter postNotificationName:SGAppBackgroundChanged object:nil];
        SGRHomeCinemaShelf(card, holder);
        if (backgroundMode == SGBackgroundDefault || backgroundMode == SGBackgroundSolid) {
            HARNESS_CHECK(!caption.superlayer && card.layer.sublayers.count == count + 1);
        } else {
            caption = checkShelfCaption(card, holder, detail.frame);
        }
        if (backgroundMode == SGBackgroundScene) {
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            id saved = [defaults objectForKey:SGKeyModeStrengths];
            [defaults setObject:@{SGModePhotoKey(SGCurrentVisualMode()):@0} forKey:SGKeyModeStrengths];
            [NSNotificationCenter.defaultCenter postNotificationName:SGModeStrengthDidChange object:nil];
            SGRHomeCinemaShelf(card, holder);
            HARNESS_CHECK(!caption.superlayer && card.layer.sublayers.count == count + 1);
            if (saved) [defaults setObject:saved forKey:SGKeyModeStrengths];
            else [defaults removeObjectForKey:SGKeyModeStrengths];
            [NSNotificationCenter.defaultCenter postNotificationName:SGModeStrengthDidChange object:nil];
            SGRHomeCinemaShelf(card, holder);
            caption = checkShelfCaption(card, holder, detail.frame);
        }
    }
    card.backgroundColor = UIColor.blackColor;
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(!caption.superlayer && card.layer.sublayers.count == count + 1);
    card.backgroundColor = UIColor.clearColor;
    SGRHomeCinemaShelf(card, holder);
    caption = checkShelfCaption(card, holder, detail.frame);
    detail.text = @"Album • Artist";
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(!caption.superlayer && card.layer.sublayers.count == count + 2);
    checkShelfCaption(card, holder, detail.frame);
    card.frame = CGRectMake(-53, 0, 95, 138);
    holder.frame = CGRectMake(2, 0, 91, 91);
    detail.frame = CGRectMake(2, 99, 91, 34);
    SGRHomeCinemaShelf(card, holder);
    checkShelfCaption(card, holder, detail.frame);
    index = [card.layer.sublayers indexOfObject:holder.layer];
    HARNESS_CHECK(!card.layer.sublayers[index - 1].contents && fabs(holder.layer.cornerRadius - 91 * .06) < .01);
    holder.frame = CGRectMake(2, 0, 91, 60);
    SGRHomeCinemaShelf(card, holder);
    HARNESS_CHECK(card.layer.sublayers.count == count && holder.layer.cornerRadius == 3 && !holder.clipsToBounds);
    backgroundMode = SGBackgroundDefault;
    NSLog(@"[harness] PASS Home shelf caption bounds, title preservation, tint, background changes and reuse");

    Tile tile = makeTile([[UIControl alloc] initWithFrame:CGRectMake(0, 0, 181, 48)]);
    tile.cover.image = greenCover();
    SGRHomeStyleTile(tile.tile);
    UIView *panel = tile.tile.subviews[1];
    HARNESS_CHECK(panel.layer.sublayers.count == 1 && tile.square.layer.sublayers.count == 1);
    HARNESS_CHECK(fabs(tile.square.layer.cornerRadius - tile.square.bounds.size.height * .06) < .01);
    if (!SGRHomeSolidGlass()) HARNESS_CHECK(panel.layer.sublayers.firstObject.contents == edge.contents);
    SGRHomeStyleTile(tile.tile);
    HARNESS_CHECK(panel.layer.sublayers.count == 1 && tile.title.alpha == 0);
    SGRHomeUnstyleTile(tile.tile);
    HARNESS_CHECK(!panel.superview && !panel.layer.sublayers.count && tile.title.alpha == 1);
}

@interface HomeTilesController : UIViewController
@end
@implementation HomeTilesController
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"cinema"]) {
        checkCinema();
        puts("PASS Home tiles");
        exit(0);
    }
    // Launched with the shortcuts' glass set off, the preference's own checks would read that launch argument.
    if (![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyHomeShortcutGlass]) checkShortcutGlassPreference();
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"harness.showcase"]) {
        setPreference(SGRKeyHomeLayout, @1);
        HARNESS_CHECK(SGRHomeShowcase());
        setPreference(SGRKeyHomeLayout, nil);
        HARNESS_CHECK(SGRHomeShowcase());  // Layout changes wait for the next launch.
        checkShowcaseReuse(YES);
        checkShowcaseReuse(NO);
        puts("PASS Home tiles");
        exit(0);
    }
    checkTintStrengths();
    checkReuse(YES);
    checkReuse(NO);
    checkArtworkReuse();
    checkGlass(self.view);
    puts("PASS Home tiles");
    exit(0);
}
@end

@interface HomeTilesDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation HomeTilesDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.traitOverrides.displayScale = 1;
    self.window.rootViewController = [HomeTilesController new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HomeTilesDelegate.class));
    }
}
