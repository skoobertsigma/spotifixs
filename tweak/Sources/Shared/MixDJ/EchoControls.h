#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <math.h>

typedef enum {
    SGEchoPresenter, SGEchoCurator, SGEchoEnergetic, SGEchoMinimal
} SGEchoHost;

static inline SGEchoHost SGEchoHostFor(int index) {
    return index >= SGEchoPresenter && index <= SGEchoMinimal ? (SGEchoHost)index : SGEchoPresenter;
}

// Early announcements always use the iPhone. Reusable voice service clips
// cannot contain a song title or the artist's name.
static inline bool SGEchoNamesSong(bool before, bool service) {
    return before || !service;
}

enum { SGEchoArtistLimit = 10 };

static inline size_t SGEchoRotationSize(long value) {
    return (value >= 1 && value <= 3) || value == 5 || value == SGEchoArtistLimit ? (size_t)value : 0;
}

// The most recent pick is at index zero. A missing artist never matches.
static inline bool SGEchoRotationAllowed(size_t gap, size_t index) {
    return index >= gap;
}

// Both axes are centred preferences. Unsupported analysis never gives a
// boost or penalty and both default positions leave existing scores intact.
static inline double SGEchoMoodBias(int energy, int intensity, double bpm, double loudness) {
    double speed = isfinite(bpm) && bpm > 30 ? fmax(-1, fmin(1, (bpm - 108) / 36)) : 0;
    double power = isfinite(loudness) ? fmax(-1, fmin(1, (loudness + 10) / 6)) : 0;
    return (energy - 50) * 0.05 * speed + (intensity - 50) * 0.05 * power;
}
