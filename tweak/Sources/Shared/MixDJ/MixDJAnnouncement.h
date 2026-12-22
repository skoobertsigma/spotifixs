#pragma once
#include <math.h>

// Allow a half-second music dip, speech startup and a breath before the mix.
// A negative result means the title would run into the transition.
static inline double SGMixDJAnnouncementDelay(double remaining, double length) {
    if (!isfinite(remaining) || !isfinite(length) || length <= 0 || length > 6.5 || remaining > 86400) return -1;
    double wait = remaining - length - 2.0;
    return wait < -0.5 ? -1 : fmax(0, wait);
}

static inline float SGMixDJGainForLevel(long percent) {
    return percent <= 0 ? 0 : percent >= 100 ? 1 : (float)percent / 100.f;
}
