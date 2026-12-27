#pragma once
#import "Core/SGCinemaBar.h"
#import "Settings/SGModPage.h"

// Only tint the glass. UIKit supplies the outside edge, refraction and lens.
// Only the pre-26 selection needs an inner fill.
static inline void SGRCinemaBarGradient(SGVisualMode mode, CAGradientLayer *layer, BOOL key) {
    SGCinemaBarPalette palette = SGCinemaBarColors(mode);
    CGFloat r, g, b, red, green, blue;
    [SGColorRGB(palette.shade) getRed:&r green:&g blue:&b alpha:NULL];
    [SGColorRGB(palette.ink) getRed:&red green:&green blue:&blue alpha:NULL];
    id (^reflection)(CGFloat) = ^id(CGFloat amount) {
        return (id)[UIColor colorWithRed:r + (red-r)*amount green:g + (green-g)*amount
                                    blue:b + (blue-b)*amount alpha:1].CGColor;
    };
    layer.colors = key ? @[reflection(.23), reflection(.18), reflection(.14), reflection(.17)]
                       : @[reflection(.045), reflection(.015), reflection(0), reflection(.015)];
    layer.locations = @[@0, @.16, @.86, @1];
    if (key) {
        layer.borderWidth = .5;
        layer.borderColor = [UIColor colorWithWhite:1 alpha:.16].CGColor;
    }
    layer.cornerCurve = kCACornerCurveContinuous;
    layer.masksToBounds = YES;
}

static inline CGFloat SGRCinemaBarOpacity(void) {
    if (UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled()) return 1;
    // Preserve 4.5:1 for the selected tab even over a white cover.
    return .79;
}
