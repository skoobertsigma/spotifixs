#pragma once
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"
#import "SGRCinemaFinish.h"
#import <objc/runtime.h>

// The tint is drawn on dark glass. Light browsing pages still use the
// contrast-checked detail palette for text and controls on the page itself.
static inline NSInteger SGRModeColorRGB(SGVisualMode mode) {
    static const NSInteger classic[] = {
        [SGModeNormal] = 0xFFFFFF,
        [SGModeAeroDay] = 0x96DBFF,
        [SGModeAeroNight] = 0x76BCFF,
        [SGModePixelCity] = 0xFFD048,
        [SGModeBubbles] = 0x8DEEDC,
        [SGModeNightCity] = 0xFFA3DF,
        [SGModePeriapsis] = 0xEADBC5,
        [SGModeDigitalRain] = 0x62FF91,
        [SGModeAurora] = 0x79F1D2,
        [SGModeSundown] = 0xFFB65B,
        [SGModeLunaXP] = 0x94E657,
        [SGModeTokyoStereo] = 0x70F7CB,
    };
    if ((NSUInteger)mode < sizeof classic / sizeof *classic) return classic[mode];
    const SGCinemaStyle *film = SGModeCinema(mode);
    return film ? film->accent : 0xFFFFFF;
}

static inline NSInteger SGRModeTintRGBFor(SGVisualMode mode) {
    return SGMixRGB(0xFFFFFF, SGRModeColorRGB(mode), .25);
}

static inline NSInteger SGRModeAccentRGBFor(SGVisualMode mode) {
    return SGMixRGB(0xFFFFFF, SGRModeColorRGB(mode), .735);
}

static inline UIColor *SGRModeTintFor(SGVisualMode mode) {
    return SGColorRGB(SGRModeTintRGBFor(mode));
}

static inline UIColor *SGRModeAccentFor(SGVisualMode mode) {
    return SGColorRGB(SGRModeAccentRGBFor(mode));
}

// The playlist's main action is a brighter tint of the surrounding glass.
// Compositing over white still leaves the same light ink legible in every mode.
static inline UIColor *SGRModePlaylistFillFor(SGVisualMode mode) {
    NSInteger shade = SGMixRGB(SGCinemaBarColors(mode).shade, SGRModeAccentRGBFor(mode), .23);
    return [SGColorRGB(shade) colorWithAlphaComponent:.90];
}

// Cache by stable ID so a temporary mode can be restored without stale colors.
static inline UIColor *SGRModeTint(void) {
    SGVisualMode mode = SGCurrentVisualMode();
    static UIColor *ink[SGModeCount];
    static dispatch_once_t once[SGModeCount];
    dispatch_once(&once[mode], ^{ ink[mode] = SGRModeTintFor(mode); });
    return ink[mode];
}

static inline UIColor *SGRModeAccent(void) {
    SGVisualMode mode = SGCurrentVisualMode();
    static UIColor *ink[SGModeCount];
    static dispatch_once_t once[SGModeCount];
    dispatch_once(&once[mode], ^{ ink[mode] = SGRModeAccentFor(mode); });
    return ink[mode];
}

typedef NS_ENUM(NSInteger, SGRModeSurface) {
    SGRModeBar, SGRModeTabs, SGRModeSelection
};

static inline CGFloat SGRModeSurfaceRadiusFor(SGVisualMode mode, SGRModeSurface role, CGFloat side) {
    return mode && role == SGRModeBar ? MIN(24, side * .36) : side / 2;
}

static inline CGFloat SGRModeSurfaceRadius(SGRModeSurface role, CGFloat side) {
    return SGRModeSurfaceRadiusFor(SGCurrentVisualMode(), role, side);
}

static inline void SGRModeGradientFor(SGVisualMode mode, CAGradientLayer *layer, SGRModeSurface role) {
    if (mode) SGRCinemaBarGradient(mode, layer, role == SGRModeSelection);
    else layer.colors = @[(id)SGColorRGB(0x333337).CGColor, (id)SGColorRGB(0x222226).CGColor];
}

static inline void SGRModeGradient(CAGradientLayer *layer, SGRModeSurface role) {
    SGRModeGradientFor(SGCurrentVisualMode(), layer, role);
}

static inline UIColor *SGRModeMiniInk(SGVisualMode mode) {
    return mode == SGCurrentVisualMode() ? SGRModeAccent() : SGRModeAccentFor(mode);
}

static inline CAGradientLayer *SGRModePlateFor(SGVisualMode mode, SGRModeSurface role) {
    CAGradientLayer *plate = [CAGradientLayer layer];
    SGRModeGradientFor(mode, plate, role);
    plate.masksToBounds = YES;
    return plate;
}

static inline CGFloat SGRModeTileRadius(CGFloat fallback) {
    switch (SGCurrentVisualMode()) {
        case SGModeAeroDay:
        case SGModeAeroNight:
        case SGModePixelCity: return 2;
        case SGModeDigitalRain: return 3;
        case SGModeLunaXP: return 5;
        case SGModeTokyoStereo: return 4;
        case SGModeSundown: return 9;
        case SGModeAurora: return 16;
        case SGModeBubbles: return 22;
        default: return fallback;
    }
}

// Artwork keeps its original print inside the continuous corners.
static inline CGFloat SGRCinemaCoverRadius(CGFloat side) {
    return MIN(7, side * .06);
}

static inline CGFloat SGRModeCoverRadiusFor(SGVisualMode mode, CGFloat side) {
    return mode ? SGRCinemaCoverRadius(side) : MIN(10, side * .075);
}

// Fit a sleeve into a curved card without clipping its two leading corners.
// At 45 degrees the inner and outer arcs touch when sqrt(2)*(R-inset-r)+r = R.
static inline CGFloat SGRMiniCoverFitRadius(CGFloat outer, CGFloat inset) {
    return ceil((M_SQRT2 * (outer - inset) - outer) / (M_SQRT2 - 1));
}

static inline CGFloat SGRModeMiniCoverRadiusFor(SGVisualMode mode, CGFloat side, CGFloat height) {
    if (side <= 0 || height <= 0) return 0;
    if (!mode) return SGRModeCoverRadiusFor(mode, side);
    CGFloat corner = SGRModeSurfaceRadiusFor(mode, SGRModeBar, height);
    CGFloat fit = SGRMiniCoverFitRadius(corner, MAX(0, (height - side) / 2));
    CGFloat jacket = MIN(12, side * .30);
    return MIN(side / 2, MAX(jacket, fit));
}

static inline CGFloat SGRModeCoverRadius(CGFloat side) {
    return SGRModeCoverRadiusFor(SGCurrentVisualMode(), side);
}

void SGRModeRemoveReflection(UIView *art);
void SGRModeFinishCover(UIView *art);
