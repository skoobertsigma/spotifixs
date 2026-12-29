#pragma once
#include <math.h>
#include <stdbool.h>

enum { SGPresetLimit = 20, SGPresetUpcomingLimit = 100, SGPresetNameLimit = 80 };

static inline bool SGPresetPositionValid(double seconds, double duration) {
    return isfinite(seconds) && seconds >= 0 && isfinite(duration) && seconds < duration;
}

typedef enum { SGPresetWait, SGPresetSeek, SGPresetConfirmed, SGPresetStop } SGPresetStep;

// Never seek the previous occurrence of the same track. Wait for the fresh
// occurrence to load, seek once and verify Spotify's clock and reported order.
static inline SGPresetStep SGPresetDecide(bool target, bool previous, bool busy, bool sought,
                                         bool ordered, double seconds, double duration, double position,
                                         bool *atPosition) {
    if (!isfinite(seconds) || seconds < 0) return SGPresetStop;
    if (!target) return previous && !sought ? SGPresetWait : SGPresetStop;
    if (busy || !isfinite(duration) || duration <= 0) return SGPresetWait;
    if (!SGPresetPositionValid(seconds, duration)) return SGPresetStop;
    if (!sought) return SGPresetSeek;
    // A carried queue can take longer to settle than the seek tolerance.
    if (isfinite(position) && position >= 0 && fabs(position - seconds) < 1.5) *atPosition = true;
    return ordered && *atPosition ? SGPresetConfirmed : SGPresetWait;
}
