#pragma once

#include "Shared/MixDJ/MixDJChoice.h"
#include <stddef.h>

// The DJs' half/double-tempo and Camelot rules, with loudness as the energy proxy.
// No key is 0 on the wheel. No loudness is NaN. A missing tempo pins the song.
typedef struct {
    double bpm, loudness;
    int wheel;
    bool minor;
} SGMixFitSound;

static inline bool SGMixFitKnown(SGMixFitSound s) {
    return isfinite(s.bpm) && s.bpm > 30;
}

static inline int SGMixFitSteps(SGMixFitSound a, SGMixFitSound b) {
    if (!a.wheel || !b.wheel) return -1;
    int gap = a.wheel > b.wheel ? a.wheel - b.wheel : b.wheel - a.wheel;
    return (gap > 6 ? 12 - gap : gap) + (a.minor != b.minor);
}

// Lower is smoother. An unknown key or loudness is a neutral estimate rather
// than a perfect match. Missing tempo means the match cannot be assessed.
static inline double SGMixFitCost(SGMixFitSound a, SGMixFitSound b) {
    if (!SGMixFitKnown(a) || !SGMixFitKnown(b)) return NAN;
    int steps = SGMixFitSteps(a, b);
    double tempo = fabs(SGMixDJTempoShift(a.bpm, b.bpm));
    double energy = fabs(a.loudness - b.loudness);
    return tempo / 0.05 + (steps < 0 ? 1.5 : 0.65 * steps) +
           (isfinite(energy) ? fmin(energy, 12) / 4 : 0.75);
}

typedef struct {
    SGMixFitSound sound;
    size_t group;       // contiguous hand-queued, album/playlist or autoplay block
    size_t source;      // occurrence index, never inferred from a possibly repeated URI
    bool selected;
} SGMixFitSlot;

enum { SGMixFitLimit = 30 };

static inline double SGMixFitEdge(const SGMixFitSlot *slots, size_t n, size_t at) {
    if (!at || at >= n) return 0;
    double cost = SGMixFitCost(slots[at - 1].sound, slots[at].sound);
    return isfinite(cost) ? cost : 0;
}

static inline double SGMixFitEdges(const SGMixFitSlot *slots, size_t n, size_t a, size_t b) {
    return SGMixFitEdge(slots, n, a) + SGMixFitEdge(slots, n, a + 1)
        + (b == a + 1 ? 0 : SGMixFitEdge(slots, n, b)) + SGMixFitEdge(slots, n, b + 1);
}

static inline void SGMixFitSwap(SGMixFitSlot *a, SGMixFitSlot *b) {
    SGMixFitSlot t = *a;
    *a = *b;
    *b = t;
}

// Include Now Playing as a fixed first slot. Evaluating only edges touching
// each swap keeps the search bounded even if the queue itself is very long.
static inline bool SGMixFitArrange(SGMixFitSlot *slots, size_t n) {
    size_t candidates[SGMixFitLimit], count = 0;
    for (size_t i = 0; i < n; i++) {
        if (!slots[i].selected || !SGMixFitKnown(slots[i].sound)) continue;
        if (count == SGMixFitLimit) return false;
        candidates[count++] = i;
    }
    for (size_t pass = 0; pass < count * 2; pass++) {
        double gain = 1e-6;
        size_t left = 0, right = 0;
        for (size_t i = 0; i < count; i++) {
            for (size_t j = i + 1; j < count; j++) {
                size_t a = candidates[i], b = candidates[j];
                if (slots[a].group != slots[b].group) continue;
                double before = SGMixFitEdges(slots, n, a, b);
                SGMixFitSwap(slots + a, slots + b);
                double improvement = before - SGMixFitEdges(slots, n, a, b);
                SGMixFitSwap(slots + a, slots + b);
                if (improvement > gain) {
                    gain = improvement;
                    left = a;
                    right = b;
                }
            }
        }
        if (left == right) break;
        SGMixFitSwap(slots + left, slots + right);
    }
    return count >= 2;
}
