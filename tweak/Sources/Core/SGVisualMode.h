#pragma once
#import <UIKit/UIKit.h>
#import "SGLocalize.h"

#define SGKeyVisualMode @"spotifyglass.redesign.visualMode"
#define SGKeyModePlayerBackground @"spotifyglass.redesign.visualMode.playerBackground"
typedef NS_ENUM(NSInteger, SGVisualMode) {
    SGModeNormal, SGModeAeroDay, SGModeAeroNight, SGModePixelCity, SGModeBubbles,
};

SGVisualMode SGCurrentVisualMode(void);
static inline BOOL SGAeroMode(void) {
    SGVisualMode mode = SGCurrentVisualMode();
    return mode == SGModeAeroDay || mode == SGModeAeroNight;
}

// Use UIKit's shared image cache for the page, sticky header and player.
// Only the active mode loads an asset. Missing resources leave the palette in place.
static inline UIImage *SGModeWallpaper(void) {
    NSString *name;
    switch (SGCurrentVisualMode()) {
        case SGModeAeroDay: name = @"Modes/AeroDay.jpg"; break;
        case SGModeAeroNight: name = @"Modes/AeroNight.jpg"; break;
        case SGModePixelCity: name = @"Modes/PixelCity.jpg"; break;
        case SGModeBubbles: name = @"Modes/Bubbles.jpg"; break;
        default: return nil;
    }
    static NSBundle *bundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ bundle = SGResourceBundle(); });
    return bundle ? [UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil] : nil;
}
