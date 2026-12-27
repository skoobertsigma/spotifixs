#pragma once
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"

// One static silhouette. The slider continues to own progress, scrubbing and RTL.
static inline CGFloat SGRModeRailHeight(SGVisualMode mode) {
    if (SGModeFilmStyle(mode)) return 9;
    switch (mode) {
        case SGModeAeroDay:
        case SGModeAeroNight: return 7;
        case SGModeBubbles: return 14;
        case SGModeAurora:
        case SGModePixelCity:
        case SGModeLunaXP: return 10;
        case SGModeDigitalRain:
        case SGModePeriapsis: return 9;
        case SGModeNightCity: return 8;
        case SGModeSundown: return 8;
        case SGModeTokyoStereo: return 11;
        default: return 0;
    }
}

CAShapeLayer *SGRModeRailMask(SGVisualMode mode, CGSize size);
UIImage *SGRModeSliderThumb(SGVisualMode mode);

// Use the player accent even on light pages such as Luna and Aero Day.
static inline UIColor *SGRModeRailInk(SGVisualMode mode) {
    if (SGModeFilmStyle(mode)) return SGColorRGB(SGModeCinema(mode)->accent);
    switch (mode) {
        case SGModeAeroDay:
        case SGModeAeroNight: return SGColorRGB(0x75DAFF);
        case SGModePixelCity: return SGColorRGB(0xFFD048);
        case SGModeBubbles: return SGColorRGB(0x8DEEDC);
        case SGModeNightCity: return SGColorRGB(0xFFA3DF);
        case SGModeTokyoStereo: return SGColorRGB(0x70F7CB);
        case SGModePeriapsis: return SGColorRGB(0xEADBC5);
        case SGModeDigitalRain: return SGColorRGB(0x62FF91);
        case SGModeAurora: return SGColorRGB(0x79F1D2);
        case SGModeSundown: return SGColorRGB(0xFFB65B);
        case SGModeLunaXP: return SGColorRGB(0x94E657);
        default: return UIColor.whiteColor;
    }
}

// The amber cue rides on the existing progress fill. It never observes
// playback or fires its own timer. Use the same cue at all three sizes.
static inline void SGRTokyoStereoPlaceCue(CALayer *fill, BOOL rtl) {
    CALayer *cue = fill.sublayers.firstObject;
    if (!cue) {
        cue = [CALayer layer];
        cue.backgroundColor = SGColorRGB(0xFF923F).CGColor;
        [fill addSublayer:cue];
    }
    CGFloat width = CGRectGetWidth(fill.bounds), tip = MIN(12, width);
    CGRect frame = CGRectMake(rtl ? 0 : width - tip, 0, tip, CGRectGetHeight(fill.bounds));
    if (!CGRectEqualToRect(cue.frame, frame)) cue.frame = frame;
}

// The picker and the landscape slider each own one of these. Only the filled
// rectangle advances. The path belongs to the entire track and stays still.
static inline CALayer *SGRModeMakeRail(SGVisualMode mode) {
    CALayer *track = [CALayer layer], *fill = [CALayer layer];
    track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.28].CGColor;
    track.masksToBounds = YES;
    fill.backgroundColor = SGRModeRailInk(mode).CGColor;
    [track addSublayer:fill];
    return track;
}

static inline void SGRModePlaceRail(CALayer *rail, SGVisualMode mode, CGRect bounds, CGFloat share, BOOL rtl) {
    if (!rail) return;
    CGFloat h = SGRModeRailHeight(mode), height = h ?: 4;
    CGFloat width = CGRectGetWidth(bounds);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    rail.hidden = width < 4;
    if (!rail.hidden) {
        CGRect frame = CGRectMake(bounds.origin.x, CGRectGetMidY(bounds) - height / 2, width, height);
        if (!CGRectEqualToRect(rail.frame, frame)) rail.frame = frame;
        if (h && (!rail.mask || !CGSizeEqualToSize(rail.mask.bounds.size, frame.size)))
            rail.mask = SGRModeRailMask(mode, frame.size);
        if (!h) rail.cornerRadius = height / 2;
        CGFloat played = width * (isfinite(share) ? MAX(0, MIN(1, share)) : 0);
        CGRect fill = CGRectMake(rtl ? width - played : 0, 0, played, height);
        if (!CGRectEqualToRect(rail.sublayers.firstObject.frame, fill))
            rail.sublayers.firstObject.frame = fill;
        if (mode == SGModeTokyoStereo) SGRTokyoStereoPlaceCue(rail.sublayers.firstObject, rtl);
    }
    [CATransaction commit];
}
