#pragma once
#include <math.h>

enum { SGAdaptNone, SGAdaptEnergy, SGAdaptTempo, SGAdaptArt };

static inline int SGAdaptiveSound(int kind, double bpm, double loudness) {
    if (!isfinite(bpm) || bpm <= 30 || bpm > 320) return -1;
    if (kind == SGAdaptEnergy && isfinite(loudness))
        bpm = bpm * .55 + fmin(165, fmax(55, 160 + 5 * loudness)) * .45;
    return bpm < 95 ? 0 : bpm < 123 ? 1 : 2;
}

// Neutral covers use brightness. Warm and cool artwork use red-blue balance.
static inline int SGAdaptiveArt(int r, int g, int b) {
    if (r > b + 15) return 2;
    if (b > r + 15) return 0;
    return (r + 2*g + b) < 320 ? 0 : 1;
}
