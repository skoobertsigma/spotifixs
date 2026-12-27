#pragma once
#import "Redesigned/Kit/SGRFocus.h"

// Keep the live controls, landscape player and settings preview in sync.
static inline NSString *SGRTransportPlaySymbol(BOOL paused) {
    return paused ? @"play.fill" : @"pause.fill";
}

static inline NSString *SGRTransportSkipSymbol(BOOL forward) {
    return forward ? @"forward.fill" : @"backward.fill";
}

// The play triangle carries more ink on its flat edge. Nudge only that
// symbol towards its tip. Pause and the two skips share the exact centre.
static inline CGFloat SGRTransportPlayOffset(BOOL paused, CGFloat diameter) {
    return paused ? diameter / 32 : 0;
}

static inline CGFloat SGRTransportPlayPoints(CGFloat diameter) {
    // Standalone symbol at 44pt in the main 64pt control and 30pt in landscape.
    return round(diameter * 0.69);
}
