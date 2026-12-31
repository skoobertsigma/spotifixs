// The launch screen, Settings and both players share the user's Motion choice.
#import <UIKit/UIKit.h>
#import "SGPowerMode.h"

#define SGRKeyMotionMode @"spotifyglass.redesign.motionMode"

typedef NS_ENUM(NSInteger, SGRMotionMode) {
    SGRMotionStandard, SGRMotionSnappy, SGRMotionReduced,
};

static inline SGRMotionMode SGRMotionPreference(void) {
    NSInteger value = SGInt(SGRKeyMotionMode, SGRMotionStandard);
    return value >= SGRMotionStandard && value <= SGRMotionReduced ? (SGRMotionMode)value : SGRMotionStandard;
}

static inline SGRMotionMode SGRResolveMotion(SGRMotionMode preference, BOOL accessibility, BOOL held) {
    return accessibility || held ? SGRMotionReduced : preference;
}

static inline BOOL SGRMotionHeldFor(BOOL lowPower, NSProcessInfoThermalState thermal) {
    return lowPower || thermal >= NSProcessInfoThermalStateSerious;
}

static inline BOOL SGRMotionHeldForPowerOrHeat(void) {
    NSProcessInfo *info = NSProcessInfo.processInfo;
    return SGRMotionHeldFor(info.lowPowerModeEnabled, info.thermalState);
}

static inline SGRMotionMode SGEffectiveMotion(void) {
    return SGRResolveMotion(SGRMotionPreference(), UIAccessibilityIsReduceMotionEnabled(),
                            SGRMotionHeldForPowerOrHeat() || SGOptimizedModeActive());
}
