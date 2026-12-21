#pragma once
#import <Foundation/Foundation.h>
#import "Core/SGUIMode.h"
#import "SGRLayout.h"

// All screens use the launch choice, even those first visited after editing the setting.
// Capture it alongside the hooks, before any layout passes or settings edits.
static BOOL sgr_focusAtLaunch, sgr_galleryAtLaunch;
__attribute__((constructor)) static void sgr_captureFocusLayout(void) {
    if (!SGRedesignedUI()) return;
    NSInteger layout = [NSUserDefaults.standardUserDefaults integerForKey:SGRKeyHomeLayout];
    sgr_focusAtLaunch = SGRLayoutWithFilters(layout);
    sgr_galleryAtLaunch = layout == SGRLayoutGallery;
}

// Gallery shares Focus navigation, filters and playback defaults.
static inline BOOL SGRGallery(void) { return sgr_galleryAtLaunch; }
static inline BOOL SGRFocus(void) { return sgr_focusAtLaunch; }
