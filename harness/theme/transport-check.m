// Use the same placement, symbols and colors as the full player.
#import "Core/SGVisualMode.m"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Player/PlayerTransport.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "../shared/mode-color.h"
#import "../harness-fail.h"

BOOL SGRedesignedUI(void) { return YES; }
SGRThemePalette *SGRThemeForPage(NSString *page) { return nil; }
void (*SGRThemeStyle)(UIView *, UIColor *, UIColor *);
#import "glyph.inc"

static void checkTint(UIColor *ink, NSInteger accent, CGFloat share) {
    CGFloat r, g, b, a;
    HARNESS_CHECK([ink getRed:&r green:&g blue:&b alpha:&a] && a == 1);
    CGFloat channels[] = { b, g, r };
    for (int i = 0; i < 3; ++i) {
        CGFloat sample = ((accent >> (8 * i)) & 255) / 255.0;
        HARNESS_CHECK(fabs(channels[i] - (1 - share + share * sample)) <= .501 / 255);
    }
}

static void checkPalette(SGVisualMode mode) {
    NSInteger rgb = SGRModeColorRGB(mode);
    HARNESS_CHECK(rgb != 0 && rgb != 0xFFFFFF);
    checkTint(SGRModeTintFor(mode), rgb, .25);
    checkTint(SGRModeAccentFor(mode), rgb, .735);
    CGFloat light = SGLuminanceRGB(SGRModeTintRGBFor(mode));
    CGFloat dark = SGLuminanceRGB(SGCinemaBarColors(mode).shade);
    HARNESS_CHECK((light + .05) / (dark + .05) >= 4.5);
    HARNESS_CHECK((SGLuminanceRGB(SGRModeAccentRGBFor(mode)) + .05) / (dark + .05) >= 3);
    for (NSInteger role = SGRModeBar; role <= SGRModeSelection; role++) {
        CAGradientLayer *glass = SGRModePlateFor(mode, (SGRModeSurface)role);
        HARNESS_CHECK(glass.colors.count && glass.locations.count == glass.colors.count);
        HARNESS_CHECK(!glass.contents && !glass.sublayers.count && !glass.animationKeys.count);
        if (role != SGRModeSelection) HARNESS_CHECK(!glass.borderWidth);
    }
}

static void checkPlacement(NSString *name, BOOL rtl) {
    UIControl *button = [UIControl new];
    button.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    button.isAccessibilityElement = YES;
    button.accessibilityLabel = name;
    UIImage *symbol = [UIImage systemImageNamed:name];
    HARNESS_CHECK(symbol.isSymbolImage);
    UIImageView *glyph = [[UIImageView alloc] initWithImage:symbol];
    UIImage *originalImage = glyph.image;
    NSUInteger before = button.subviews.count;
    for (NSNumber *width in @[@44, @56, @70, @64, @44]) {
        CGFloat size = width.doubleValue;
        button.bounds = CGRectMake(2, 3, size, size);
        CGRect original = button.frame;
        for (int pass = 0; pass < 3; ++pass) {
            SGRPlayerPlaceGlyph(glyph, button, pass == 1 ? 1 : 0);
            HARNESS_CHECK(CGRectEqualToRect(original, button.frame));
            HARNESS_CHECK(glyph.center.x == CGRectGetMidX(button.bounds));
            HARNESS_CHECK(glyph.center.y == CGRectGetMidY(button.bounds) + (pass == 1 ? 1 : 0));
            HARNESS_CHECK(button.subviews.count == before + 1 && button.subviews.lastObject == glyph);
            HARNESS_CHECK([button hitTest:glyph.center withEvent:nil] == button);
            HARNESS_CHECK(button.isAccessibilityElement && [button.accessibilityLabel isEqual:name]);
            HARNESS_CHECK([glyph.tintColor isEqual:SGRModeTint()] && glyph.image == originalImage);
        }
    }
}

int main(void) {
    @autoreleasepool {
        HARNESS_CHECK(SGRModeTintRGBFor(SGModeNormal) == 0xFFFFFF);
        HARNESS_CHECK(SGRModeColorRGB(SGModeNightCity) == 0xFFA3DF);
        for (SGVisualMode mode = SGModeAeroDay; mode < SGModeCount; ++mode) checkPalette(mode);

        // Set the fixture launch choice once, before resolving any cached ink.
        sg_modeAtLaunch = SGModeNightCity;
        checkTint(SGRModeTint(), 0xFFA3DF, .25);
        HARNESS_CHECK([SGRTransportPlaySymbol(YES) isEqual:@"play.fill"]);
        HARNESS_CHECK([SGRTransportPlaySymbol(NO) isEqual:@"pause.fill"]);
        HARNESS_CHECK(SGRTransportPlayPoints(64) == 44 && SGRTransportPlayPoints(44) == 30);
        HARNESS_CHECK(SGRTransportPlayOffset(NO, 64) == 0 && SGRTransportPlayOffset(YES, 64) == 2);
        HARNESS_CHECK([SGRTransportSkipSymbol(NO) isEqual:@"backward.fill"]);
        HARNESS_CHECK([SGRTransportSkipSymbol(YES) isEqual:@"forward.fill"]);
        for (NSString *symbol in @[SGRTransportPlaySymbol(YES), SGRTransportPlaySymbol(NO),
                                    SGRTransportSkipSymbol(NO), SGRTransportSkipSymbol(YES)]) {
            checkPlacement(symbol, NO);
            checkPlacement(symbol, YES);
        }
        printf("Mode controls passed for %ld palettes, four symbols and both layout directions\n", (long)SGModeCount - 1);
    }
    return 0;
}
