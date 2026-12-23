#pragma once
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import <objc/runtime.h>

// All decorations live on the original controls. No additional hit targets,
// observers, artwork copies or animation clocks.
typedef NS_ENUM(NSInteger, SGRModeSurface) {
    SGRModeBar, SGRModeSelection, SGRModePlay, SGRModeSkip
};

static inline void SGRModeGradient(CAGradientLayer *layer, SGRModeSurface role) {
    SGVisualMode mode = SGCurrentVisualMode();
    BOOL day = mode == SGModeAeroDay, play = role == SGRModePlay;
    BOOL selected = role == SGRModeSelection;
    layer.borderWidth = 1;
    layer.borderColor = [UIColor colorWithWhite:1 alpha:0.64].CGColor;
    if (mode == SGModePixelCity) {
        layer.backgroundColor = SGColorRGB(play || selected ? 0xFFD048 : role == SGRModeBar ? 0x141D33 : 0x293550).CGColor;
        layer.borderColor = SGColorRGB(play || selected ? 0xFFF0AC : 0xB5C3DB).CGColor;
        layer.borderWidth = 1.5;
        return;
    }
    if (mode == SGModeBubbles) {
        layer.colors = @[(id)SGColorRGB(0x345764).CGColor, (id)SGColorRGB(0x102F3D).CGColor];
        layer.borderColor = [UIColor colorWithWhite:1 alpha:0.34].CGColor;
        return;
    }
    // A sharp change at the halfway point gives the glass its reflected horizon.
    NSInteger top, middle, lower, foot;
    if (play) {
        top = 0xA2E543; middle = 0x4E9B12; lower = 0x246B03; foot = 0x8BD618;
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

static inline void SGRModeControl(UIView *host, SGRModeSurface role, CGFloat diameter) {
    if (!host || !SGCurrentVisualMode()) return;
    static char controlKey;
    CAGradientLayer *plate = objc_getAssociatedObject(host, &controlKey);
    if (!plate) {
        plate = [CAGradientLayer layer];
        SGRModeGradient(plate, role);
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
    plate.cornerRadius = SGCurrentVisualMode() == SGModePixelCity ? 4 : side/2;
    [CATransaction commit];
}

static inline CGFloat SGRModeCoverRadius(CGFloat side) {
    switch (SGCurrentVisualMode()) {
        case SGModeBubbles: return side / 2;
        case SGModePixelCity: return 0;
        default: return MIN(10, side * 0.075);
    }
}

void SGRModeRemoveReflection(UIView *art);
void SGRModeFinishCover(UIView *art);
