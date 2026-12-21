#pragma once
#import "Redesigned/Kit/SGRFocus.h"

// Keep the live controls, landscape player and settings preview in sync.
static inline NSString *SGRTransportPlaySymbol(BOOL paused) {
    return paused ? @"play.fill" : @"pause.fill";
}

static inline NSString *SGRTransportSkipSymbol(BOOL forward) {
    return forward ? @"forward.fill" : @"backward.fill";
}
