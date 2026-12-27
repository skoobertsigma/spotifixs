#pragma once
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"
#import "SGRAurora.h"
#import "SGRSundown.h"
#import "SGRNightCity.h"
#import "SGRTokyoStereo.h"
#import "SGRPeriapsis.h"
#import "SGRCinemaFinish.h"
#import <objc/runtime.h>

// All decorations live on the original controls. No additional hit targets,
// observers, artwork copies or animation clocks.
typedef NS_ENUM(NSInteger, SGRModeSurface) {
    SGRModeBar, SGRModeTabs, SGRModeSelection, SGRModePlay, SGRModeSkip, SGRModeMiniPlay
};

// The selected tab, its ink mask and the shader cutout follow the same
// edges. A detached single button is never wider than the space it has.
static inline CGFloat SGRModeSurfaceRadiusFor(SGVisualMode mode, SGRModeSurface role, CGFloat side) {
    CGFloat half = side / 2;
    BOOL bar = role == SGRModeBar || role == SGRModeTabs, selected = role == SGRModeSelection;
    if ((bar || selected || role == SGRModeMiniPlay) && SGModeCinema(mode))
        return role == SGRModeBar ? MIN(24, side * .36) : half;
    if (role == SGRModePlay) {
        const SGRCinemaFinish *face = SGRCinemaFinishFor(mode);
        if (face) return MIN(half, face->keyRadius);
        if (mode == SGModeLunaXP || mode == SGModeNightCity) return MIN(half, 8);
        if (mode == SGModeTokyoStereo) return MIN(half, 5);
        if (mode == SGModeSundown) return MIN(half, 13);
    }
    if (role == SGRModeMiniPlay) role = SGRModePlay;
    const SGRCinemaFinish *finish = SGRCinemaFinishFor(mode);
    if (finish) {
        if (finish->material == SGRCinemaConsole) return MIN(half, 5);
        if (finish->material == SGRCinemaTicket) return MIN(half, finish->keyRadius);
        return half;
    }
    switch (mode) {
        case SGModePixelCity: return MIN(half, selected ? 1 : 2);
        case SGModeDigitalRain: return MIN(half, bar ? 3 : 1);
        case SGModeTokyoStereo: return MIN(half, bar ? 8 : selected ? 4 : role == SGRModePlay ? half : 5);
        case SGModeLunaXP: return MIN(half, bar ? 9 : selected ? 7 : role == SGRModePlay ? half : 5);
        case SGModeSundown: return MIN(half, bar ? 13 : selected ? 8 : half);
        case SGModePeriapsis: return MIN(half, bar ? 11 : selected ? 5 : half);
        case SGModeAeroDay:
        case SGModeAeroNight: return MIN(half, bar ? 18 : selected ? 15 : half);
        default: return half;
    }
}

static inline CGFloat SGRModeSurfaceRadius(SGRModeSurface role, CGFloat side) {
    return SGRModeSurfaceRadiusFor(SGCurrentVisualMode(), role, side);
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

static inline BOOL SGRModePlaylistLeading(SGVisualMode mode) {
    // Keep round and glass treatments centred. Align the harder-edged
    // lettering and controls with the track list like a printed sleeve.
    switch (mode) {
        case SGModePixelCity: case SGModeNightCity: case SGModeDigitalRain:
        case SGModeLunaXP: case SGModeTokyoStereo: case SGModeTheSignal:
        case SGModeBlueSession: case SGModeBlackout: case SGModeSixthStation:
        case SGModeLastFloor: case SGModeCaravan: case SGModeTimeSignal:
        case SGModeArrakis: case SGModeTotem: return YES;
        default: return NO;
    }
}

// Keep the caller's measured point size. The caller gives a chosen font priority.
static inline UIFont *SGRModeLabelFontFor(SGVisualMode mode, UIFont *fallback, UIFontWeight weight) {
    BOOL bold = weight >= UIFontWeightSemibold;
    NSString *name;
    switch (mode) {
        case SGModeAeroDay:
        case SGModeAeroNight: name = bold ? @"Verdana-Bold" : @"Verdana"; break;
        case SGModeAurora: name = bold ? @"AvenirNext-DemiBold" : @"AvenirNext-Regular"; break;
        case SGModeNightCity:
        case SGModeAfterHours:
        case SGModeLastRide:
        case SGModeTheSignal:
        case SGModeCaravan:
            name = bold ? @"AvenirNextCondensed-DemiBold" : @"AvenirNextCondensed-Medium";
            break;
        case SGModeBlueSession:
        case SGModeTwistContest:
        case SGModeLastFloor:
            name = bold ? @"Futura-Medium" : @"Futura-Book";
            break;
        case SGModeSixthStation:
        case SGModeWildfire:
            name = bold ? @"Baskerville-SemiBold" : @"Baskerville";
            break;
        case SGModeArrakis:
        case SGModeTotem:
        case SGModeWingsOfLight:
            name = bold ? @"AvenirNext-DemiBold" : @"AvenirNext-Regular";
            break;
        case SGModeLunaXP: name = bold ? @"TrebuchetMS-Bold" : @"TrebuchetMS"; break;
        case SGModeTokyoStereo:
            name = bold ? @"AvenirNextCondensed-DemiBold" : @"Menlo-Regular";
            break;
        case SGModeSundown: name = bold ? @"Georgia-Bold" : @"Georgia"; break;
        case SGModeDigitalRain: name = bold ? @"Menlo-Bold" : @"Menlo-Regular"; break;
        case SGModeBlackout:
        case SGModeTimeSignal:
        case SGModePixelCity:
            return [UIFont monospacedSystemFontOfSize:fallback.pointSize weight:bold ? UIFontWeightHeavy : weight];
        case SGModeNightWatch:
        case SGModePeriapsis:
            return [UIFont monospacedDigitSystemFontOfSize:fallback.pointSize weight:weight];
        case SGModeOctoberFlight:
        case SGModeJellyfishJam:
        case SGModeBubbles: {
            UIFontDescriptor *rounded = [fallback.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
            return rounded ? [UIFont fontWithDescriptor:rounded size:fallback.pointSize] : fallback;
        }
        default: return fallback;
    }
    return [UIFont fontWithName:name size:fallback.pointSize] ?: fallback;
}

static inline UIFont *SGRModeLabelFont(UIFont *fallback, UIFontWeight weight) {
    return SGRModeLabelFontFor(SGCurrentVisualMode(), fallback, weight);
}

static inline UIColor *SGRModePlayInk(SGVisualMode mode) {
    const SGRCinemaFinish *finish = SGRCinemaFinishFor(mode);
    if (finish) return SGColorRGB(finish->ink);
    if (mode == SGModePixelCity) return SGColorRGB(0x17132E);
    if (mode == SGModeTokyoStereo) return SGColorRGB(0x0E1416);
    return UIColor.whiteColor;
}

static inline NSInteger SGRModePlayRGB(UIColor *color) {
    CGFloat r, g, b;
    if (![color getRed:&r green:&g blue:&b alpha:NULL]) return 0;
    return (lround(MIN(1, MAX(0, r))*255)<<16) | (lround(MIN(1, MAX(0, g))*255)<<8) | lround(MIN(1, MAX(0, b))*255);
}

// A playlist's Play label crosses highlights outside the player's central
// glyph. Both the live capsule and its preview start with the original stops
// on each contrast change, leaving room for interpolation between them.
static inline NSArray *SGRModePlaylistPlayColors(NSArray *stops, UIColor *ink, BOOL increased) {
    CGFloat y = SGLuminanceRGB(SGRModePlayRGB(ink)), ratio = increased ? 7.3 : 4.8;
    BOOL lighter = y + .05 < sqrt(1.05 * .05);
    CGFloat limit = (y + .05) * (lighter ? ratio : 1 / ratio) - .05;
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:stops.count];
    for (id stop in stops) {
        NSInteger rgb = SGRModePlayRGB([UIColor colorWithCGColor:(__bridge CGColorRef)stop]);
        NSInteger safe = SGConstrainRGB(rgb, lighter, limit);
        if (safe == rgb) [colors addObject:stop];
        else [colors addObject:CFBridgingRelease(CGColorCreateSRGB((safe >> 16) / 255.,
                    ((safe >> 8) & 255) / 255., (safe & 255) / 255., 1))];
    }
    return colors;
}

static inline void SGRModeGradientFor(SGVisualMode mode, CAGradientLayer *layer, SGRModeSurface role) {
    if (role != SGRModePlay && role != SGRModeSkip && SGModeCinema(mode)) {
        SGRCinemaBarGradient(mode, layer, role == SGRModeSelection || role == SGRModeMiniPlay);
        return;
    }
    if (role == SGRModeMiniPlay) role = SGRModePlay;
    BOOL day = mode == SGModeAeroDay, play = role == SGRModePlay;
    BOOL selected = role == SGRModeSelection;
    if (mode == SGModeNormal) {
        layer.colors = @[(id)SGColorRGB(0x333337).CGColor, (id)SGColorRGB(0x222226).CGColor];
        return;
    }
    if (SGModeFilmStyle(mode)) {
        SGRCinemaGradient(mode, layer, role == SGRModeTabs, selected, play);
        return;
    }
    if (role == SGRModeTabs) role = SGRModeBar;
    if (mode == SGModeLunaXP) {
        // A narrow specular bevel, a flat central label area and a dark lip.
        BOOL green = selected || play;
        layer.colors = @[(id)SGColorRGB(green ? 0xBBEF93 : 0x96C9FF).CGColor,
                         (id)SGColorRGB(green ? 0x429539 : 0x397DE5).CGColor,
                         (id)SGColorRGB(green ? 0x217323 : 0x1157BE).CGColor,
                         (id)SGColorRGB(green ? 0x1B651F : 0x154DB6).CGColor,
                         (id)SGColorRGB(green ? 0x34852C : 0x2567D4).CGColor,
                         (id)SGColorRGB(green ? 0x0A470F : 0x002981).CGColor];
        layer.locations = @[@0, @0.06, @0.15, @0.76, @0.93, @1];
        layer.borderColor = SGColorRGB(green ? 0x104F18 : 0x003A98).CGColor;
        layer.borderWidth = 1;
        return;
    }
    if (mode == SGModeTokyoStereo) {
        SGRTokyoStereoGradient(layer, role == SGRModeBar, selected, play);
        return;
    }
    if (mode == SGModeNightCity) {
        SGRNightCityGradient(layer, role == SGRModeBar, selected, play);
        return;
    }
    if (mode == SGModePeriapsis) {
        SGRPeriapsisGradient(layer, role == SGRModeBar, selected, play);
        return;
    }
    if (mode == SGModeDigitalRain) {
        layer.colors = @[(id)SGColorRGB(selected ? 0xBFFFD0 : play ? 0x116736 : 0x09291D).CGColor,
                         (id)SGColorRGB(selected ? 0x62FF91 : play ? 0x033C24 : 0x010906).CGColor];
        layer.startPoint = CGPointMake(0.5, 0);
        layer.endPoint = CGPointMake(0.5, 1);
        layer.borderColor = [SGColorRGB(0x62FF91) colorWithAlphaComponent:play || selected ? 0.95 : 0.5].CGColor;
        layer.borderWidth = 1;
        return;
    }
    if (mode == SGModeAurora) {
        SGRAuroraGradient(layer, role == SGRModeBar, selected, play);
        return;
    }
    if (mode == SGModeSundown) {
        SGRSundownGradient(layer, role == SGRModeBar, selected, play);
        return;
    }
    layer.borderWidth = 1;
    layer.borderColor = [UIColor colorWithWhite:1 alpha:0.64].CGColor;
    if (mode == SGModePixelCity) {
        BOOL golden = play || selected;
        layer.colors = @[(id)SGColorRGB(golden ? 0xFFF091 : 0x574376).CGColor,
                         (id)SGColorRGB(golden ? 0xFFD048 : 0x221934).CGColor,
                         (id)SGColorRGB(golden ? 0xFFBD3D : 0x221934).CGColor,
                         (id)SGColorRGB(golden ? 0xB46134 : 0x0C0819).CGColor];
        layer.locations = @[@0.05, @0.05, @0.90, @0.90];
        layer.borderColor = SGColorRGB(play || selected ? 0xFFF0AC : 0xB5C3DB).CGColor;
        layer.borderWidth = 1.5;
        return;
    }
    if (mode == SGModeBubbles) {
        // A glossy inset at the top of the capsule like an early Aqua button.
        layer.colors = @[(id)SGColorRGB(selected ? 0xFFFFFF : play ? 0xB0ECFF : 0x688BAB).CGColor,
                         (id)SGColorRGB(selected ? 0xB8F1FF : play ? 0x176392 : 0x104B76).CGColor,
                         (id)SGColorRGB(selected ? 0x72CDEE : play ? 0x063D76 : 0x08294E).CGColor,
                         (id)SGColorRGB(selected ? 0xCAFAFF : play ? 0x188CB9 : 0x135988).CGColor];
        layer.locations = @[@0, @0.36, @0.41, @1];
        layer.borderColor = SGColorRGB(selected ? 0xD6FCFF : 0x84BFD2).CGColor;
        return;
    }
    // A sharp change at the halfway point gives the glass its reflected horizon.
    NSInteger top, middle, lower, foot;
    if (play) {
        // Keep the glossy edges outside the white play/pause glyph and
        // capsule text. The four central stops all clear 4.5:1 on white.
        layer.colors = @[(id)SGColorRGB(0xA2E543).CGColor, (id)SGColorRGB(0x397D13).CGColor,
                         (id)SGColorRGB(0x307409).CGColor, (id)SGColorRGB(0x174D03).CGColor,
                         (id)SGColorRGB(0x357B08).CGColor, (id)SGColorRGB(0x8BD618).CGColor];
        layer.locations = @[@0, @0.18, @0.47, @0.50, @0.82, @1];
        return;
    } else if (selected) {
        top = 0x85CDFF; middle = 0x65B5EA; lower = 0x51A6DD; foot = 0xD3F6FF;
    } else if (day && role == SGRModeBar) {
        top = 0xFAFFFF; middle = 0xD1E8FB; lower = 0xA5CAE7; foot = 0xEFFCFF;
    } else {
        top = 0x386485; middle = 0x214761; lower = 0x082D4A; foot = 0x0C4169;
        layer.borderColor = [UIColor colorWithWhite:1 alpha:0.36].CGColor;
    }
    layer.colors = @[(id)SGColorRGB(top).CGColor, (id)SGColorRGB(middle).CGColor,
                     (id)SGColorRGB(lower).CGColor, (id)SGColorRGB(foot).CGColor];
    layer.locations = @[@0, @0.47, @0.50, @1];
}

static inline void SGRModeGradient(CAGradientLayer *layer, SGRModeSurface role) {
    SGRModeGradientFor(SGCurrentVisualMode(), layer, role);
}

// The mini player and picker share the selected tab's ink.
static inline UIColor *SGRModeMiniInk(SGVisualMode mode) {
    if (SGModeCinema(mode)) return SGColorRGB(SGCinemaBarColors(mode).ink);
    return SGRModePlayInk(mode);
}

static inline CAGradientLayer *SGRModePlateFor(SGVisualMode mode, SGRModeSurface role) {
    CAGradientLayer *plate = [CAGradientLayer layer];
    SGRModeGradientFor(mode, plate, role);
    plate.masksToBounds = YES;
    return plate;
}

static inline void SGRModeControl(UIView *host, SGRModeSurface role, CGFloat diameter) {
    if (!host || !SGCurrentVisualMode()) return;
    static char controlKey;
    CALayer *plate = objc_getAssociatedObject(host, &controlKey);
    if (!plate) {
        plate = SGRModePlateFor(SGCurrentVisualMode(), role);
        [host.layer insertSublayer:plate atIndex:0];
        objc_setAssociatedObject(host, &controlKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect bounds = host.bounds;
    CGFloat side = MIN(diameter, MIN(bounds.size.width, bounds.size.height));
    CGRect rect = CGRectMake(CGRectGetMidX(bounds) - side/2, CGRectGetMidY(bounds) - side/2, side, side);
    if (CGRectEqualToRect(plate.frame, rect)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    plate.frame = rect;
    plate.cornerRadius = SGRModeSurfaceRadius(role, side);
    [CATransaction commit];
}

// Cinema keeps the same clean sleeve from a Home shelf to the full player.
static inline CGFloat SGRCinemaCoverRadius(CGFloat side) {
    return MIN(7, side * .06);
}

static inline CGFloat SGRModeCoverRadiusFor(SGVisualMode mode, CGFloat side) {
    if (SGModeCinema(mode)) return SGRCinemaCoverRadius(side);
    switch (mode) {
        case SGModeBubbles: return MIN(18, side * .14);
        case SGModePixelCity: return 0;
        case SGModeAurora: return MIN(20, side * 0.16);
        case SGModeTokyoStereo: return MIN(5, side * 0.045);
        case SGModeSundown: return MIN(6, side * 0.045);
        case SGModeLunaXP: return MIN(5, side * 0.09);
        default: return MIN(10, side * 0.075);
    }
}

// Fit a sleeve into a curved card without clipping its two leading corners.
// At 45 degrees the inner and outer arcs touch when sqrt(2)*(R-inset-r)+r = R.
static inline CGFloat SGRMiniCoverFitRadius(CGFloat outer, CGFloat inset) {
    return ceil((M_SQRT2 * (outer - inset) - outer) / (M_SQRT2 - 1));
}

static inline CGFloat SGRModeMiniCoverRadiusFor(SGVisualMode mode, CGFloat side, CGFloat height) {
    if (side <= 0 || height <= 0) return 0;
    if (mode == SGModeNormal || mode == SGModeTokyoStereo) return SGRModeCoverRadiusFor(mode, side);
    if (mode == SGModePixelCity) return MIN(side / 2, 2);
    if (mode == SGModeAeroDay || mode == SGModeAeroNight) return MIN(8, side * .2);
    CGFloat corner = SGRModeSurfaceRadiusFor(mode, SGRModeBar, height);
    if (mode == SGModeBubbles || SGModeCinema(mode)) {
        CGFloat fit = SGRMiniCoverFitRadius(corner, MAX(0, (height - side) / 2));
        return MIN(side / 2, MAX(SGRModeCoverRadiusFor(mode, side), fit));
    }
    return corner >= height / 2 ? side / 2 : side * corner / height;
}

static inline CGFloat SGRModeCoverRadius(CGFloat side) {
    return SGRModeCoverRadiusFor(SGCurrentVisualMode(), side);
}

void SGRModeRemoveReflection(UIView *art);
void SGRModeFinishCover(UIView *art);
UIImage *SGRModeCoverTexture(SGVisualMode mode, CGFloat side);
