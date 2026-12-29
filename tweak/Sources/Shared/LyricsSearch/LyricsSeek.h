#pragma once
#include <stdint.h>

// The player's effective delay already includes the current track's offset.
// Keep the global/output delay, substituting the target song's own correction.
static inline double SGSearchSeekSeconds(int64_t start, int64_t effective, int64_t current, int64_t target) {
    if (start < 0) return 0; // plain text, play from the beginning
    double ms = (double)start + effective - current + target;
    return ms > 0 ? ms / 1000.0 : 0;
}
