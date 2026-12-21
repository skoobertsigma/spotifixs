#pragma once
#import "Redesigned/Kit/SGRFocus.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"

// The shared resolver preserves saved Card choices and migrates older cover settings.
static inline BOOL SGRPlaylistFullCover(void) {
    return SGRPageFullCover(SGRKeyPlaylistFullCover);
}
