// A still album page shared by the Appearance and Mini player galleries. Both
// harnesses build their own settings file in isolation. Keep this drawing local
// and free of player, artwork and live glass dependencies.
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRField.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

static const NSInteger sampleCoverRGB = 0xFF9864;
static NSString *const sampleTitle = @"Slow Orbit";
static NSString *const sampleArtist = @"Iris Vale";
static NSString *const sampleArtists = @"Iris Vale, Sol";

typedef struct {
    NSInteger accent;
    SGRGlassMaterial material;
    SGRGlassTint tint;
    SGRSavedMark mark;
    SGRExplicitBadgeStyle badge;
    BOOL flat;
} SGRAlbumSample;

static SGRAlbumSample sampleSettings(void) {
    return (SGRAlbumSample){
        .accent = SGFlag(SGRKeyAccentAuto, NO) ? sampleCoverRGB : SGRAccentRGB(),
        .material = SGRStoredGlassMaterial(), .tint = SGRStoredGlassTint(),
        .mark = SGRSavedMarkFrom(SGInt(SGRKeySavedMark, -1), SGHidden(SGRKeyPlainCheck)),
        .badge = SGRExplicitBadgeStyleNow(), .flat = SGFlag(SGRKeyFlatHeaderButtons, NO),
    };
}

static void sampleFade(CGContextRef ctx, NSArray *colors, CGFloat top, CGFloat bottom) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, top), CGPointMake(0, bottom),
                               kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}

// The same local print on every card, even with no song playing. Its sunset
// supplies the page color for Automatic and the mini player's Follow the cover.
static UIImage *sampleCover(void) {
    static UIImage *print;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
        format.scale = 1;
        format.opaque = YES;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(512, 512) format:format];
        print = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            sampleFade(context.CGContext, @[(id)SGColorRGB(0x34245F).CGColor, (id)SGColorRGB(0xBE608D).CGColor,
                                           (id)SGColorRGB(sampleCoverRGB).CGColor], 0, 337);
            [SGColorRGB(0xFFDFAC) setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(160, 106, 192, 192)] fill];
            for (NSInteger i = 0; i < 4; i++) {
                CGFloat y = 253 + i * 48;
                UIBezierPath *ridge = [UIBezierPath bezierPath];
                [ridge moveToPoint:CGPointMake(0, y)];
                [ridge addCurveToPoint:CGPointMake(512, y - 14) controlPoint1:CGPointMake(170, y - 136 + 70 * i)
                          controlPoint2:CGPointMake(333, y + 195 - 105 * i)];
                [ridge addLineToPoint:CGPointMake(512, 512)];
                [ridge addLineToPoint:CGPointMake(0, 512)];
                [SGColorRGB((NSInteger[]){0xCC5268, 0x873661, 0x492453, 0x201B38}[i]) setFill];
                [ridge fill];
            }
        }];
    });
    return print;
}

static void sampleSymbol(NSString *name, CGFloat x, CGFloat y, CGFloat size, UIColor *color) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size
        weight:[name isEqual:@"checkmark"] ? UIImageSymbolWeightBold : UIImageSymbolWeightMedium];
    UIImage *image = [[UIImage systemImageNamed:name withConfiguration:config]
        imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    [image drawAtPoint:CGPointMake(x - image.size.width / 2, y - image.size.height / 2)];
}

static void sampleLine(NSString *text, CGFloat x, CGFloat y, CGFloat width, CGFloat size, UIFontWeight weight, UIColor *ink) {
    UIFont *font = [UIFont systemFontOfSize:size weight:weight];
    NSDictionary *attributes = @{NSFontAttributeName:font, NSForegroundColorAttributeName:ink};
    CGFloat length = [text sizeWithAttributes:attributes].width;
    if (width == 0) x -= length / 2;
    else if (length > width) attributes = @{NSFontAttributeName:[font fontWithSize:size * width / length],
                                          NSForegroundColorAttributeName:ink};
    [text drawAtPoint:CGPointMake(x, y - [text sizeWithAttributes:attributes].height / 2) withAttributes:attributes];
}

// Static layers approximate the two materials without mounting a backdrop.
// Tint opacities match SGRGlassEffect, including the system-only Accent film.
static void sampleGlass(UIBezierPath *path, SGRAlbumSample style) {
    BOOL clear = style.material == SGRGlassMaterialClear;
    [[UIColor colorWithWhite:.22 alpha:clear ? .18 : .78] setFill];
    [path fill];
    UIColor *tint = style.tint == SGRGlassTintLight ? [UIColor colorWithWhite:1 alpha:.30] :
                    style.tint == SGRGlassTintDark ? [UIColor colorWithWhite:0 alpha:.45] :
                    style.tint == SGRGlassTintAccent ? [SGColorRGB(style.accent) colorWithAlphaComponent:.20] : nil;
    if (tint) { [tint setFill]; [path fill]; }
    [[UIColor colorWithWhite:1 alpha:clear ? .55 : .25] setStroke];
    [path stroke];
}

static void sampleSavedMark(SGRSavedMark mark, CGFloat x, CGFloat y, UIColor *ink) {
    switch (SGRAddGlyphFor(YES, YES, NO, SGRPlayerAddStyleOff, mark)) {
        case SGRAddGlyphPlainCheck: sampleSymbol(@"checkmark", x, y, 19, ink); break;
        case SGRAddGlyphDot: sampleSymbol(@"circle.fill", x, y, 10, ink); break;
        case SGRAddGlyphSavedHeart: sampleSymbol(@"heart.fill", x, y, 18, ink); break;
        default: sampleSymbol(@"checkmark.circle.fill", x, y, 21, ink); break;
    }
}

// Redraw at the gallery's new bounds on rotation. A wide card sets the track
// list alongside the artwork so that its first songs and the bar stay visible.
static void drawAlbumSample(CGSize size, SGRAlbumSample style, void (^miniPlayer)(CGRect frame)) {
    BOOL wide = size.width > size.height;
    CGFloat unit = wide ? MIN(size.width / 700, size.height / 390) : MIN(size.width / 390, size.height / 600);
    if (unit <= 0) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    CGContextScaleCTM(ctx, unit, unit);
    CGFloat width = size.width / unit, height = size.height / unit;
    CGFloat header = wide ? width * .48 : width;
    CGFloat controls = wide ? height - 55 : height * .51;
    UIColor *accent = SGColorRGB(style.accent), *white = UIColor.whiteColor;
    UIColor *detail = [white colorWithAlphaComponent:.68];
    sampleFade(ctx, @[(id)SGColorRGB(0x45233F).CGColor, (id)SGColorRGB(0x14101D).CGColor,
                      (id)SGColorRGB(0x0B0A10).CGColor], controls - 20, height);
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, CGRectMake(0, 0, header, controls));
    CGFloat side = MAX(header, controls);
    [sampleCover() drawInRect:CGRectMake((header - side) / 2, (controls - side) / 2, side, side)];
    sampleFade(ctx, @[(id)[SGColorRGB(0x45233F) colorWithAlphaComponent:0].CGColor,
                      (id)SGColorRGB(0x45233F).CGColor], controls - 162, controls - 18);
    CGContextRestoreGState(ctx);
    for (NSInteger i = 0; i < 2; i++) {
        CGFloat x = i ? header - 42 : 42, y = wide ? 44 : 66;
        sampleGlass([UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - 22, y - 22, 44, 44)], style);
        sampleSymbol(i ? @"ellipsis" : @"chevron.backward", x, y, 19, white);
        x = header / 2 + (i ? 114 : -114);
        UIBezierPath *button = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - 24, controls - 24, 48, 48)];
        if (style.flat) { [SGRFlatControlFill() setFill]; [button fill]; }
        else sampleGlass(button, style);
        sampleSymbol(i ? @"arrow.down.circle" : @"shuffle", x, controls, 21, i ? white : accent);
    }
    sampleLine(@"Daybreak", header / 2, controls - 91, 0, 28, UIFontWeightBold, white);
    sampleLine(sampleArtist, header / 2, controls - 62, 0, 18, UIFontWeightMedium, detail);
    [white setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(header / 2 - 74, controls - 24, 148, 48) cornerRadius:24] fill];
    NSInteger play = SGEnabled(SGRKeyPlayInPageColour) ? sampleCoverRGB : style.accent;
    CGFloat contrast = UIAccessibilityDarkerSystemColorsEnabled() ? 7 : 4.5;
    sampleSymbol(@"play.fill", header / 2 + 1, controls, 21, SGColorRGB(SGConstrainRGB(play, NO, 1.05 / contrast - .05)));

    CGFloat left = (wide ? header : 0) + 24, right = width - 24;
    CGFloat end = height - (miniPlayer ? 112 : 25);
    NSArray *songs = @[sampleTitle, @"Northbound", @"Soft Focus", @"Sundial", @"Tidal Light", @"Half Moon", @"Coda"];
    UIColor *playing = SGEnabled(SGRKeyPlayingTrackInPageColour) ? SGColorRGB(sampleCoverRGB) : accent;
    CGFloat y = wide ? 58 : controls + 74;
    for (NSUInteger i = 0; i < songs.count && y + 24 <= end; i++, y += 62) {
        if (i == 0) sampleSymbol(@"waveform", left + 9, y, 15, playing);
        else sampleLine(@(i + 1).stringValue, left + 9, y, 0, 15, UIFontWeightMedium, detail);
        sampleLine(songs[i], left + 38, y - 10, right - left - 112, 18, UIFontWeightSemibold, i ? white : playing);
        CGFloat x = left + 38;
        if (i % 2 == 0 && style.badge != SGRExplicitBadgeHidden) {
            CGRect badge = CGRectMake(x, y + 5, 15, 15);
            if (style.badge == SGRExplicitBadgeSpotify) {
                [detail setFill];
                [[UIBezierPath bezierPathWithRoundedRect:badge cornerRadius:2] fill];
                sampleLine(@"E", x + 7.5, y + 12.5, 0, 11, UIFontWeightBold, UIColor.blackColor);
            } else [SGRExplicitBadgeImage(style.badge, 15, detail) drawInRect:badge];
            x += 20;
        }
        sampleLine(i ? sampleArtist : sampleArtists, x, y + 12, right - x - 72, 15, UIFontWeightRegular, detail);
        if (i % 3 != 1) sampleSavedMark(style.mark, right - 55, y, accent);
        sampleSymbol(@"ellipsis", right - 10, y, 17, detail);
    }
    if (miniPlayer) miniPlayer(CGRectMake(left - 8, height - 96, right - left + 16, 64));
    CGContextRestoreGState(ctx);
}
