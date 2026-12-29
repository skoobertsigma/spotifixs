#pragma once
#include "Shared/MixOrder/MixFit.h"

typedef enum {
    SGMixUnknown, SGMixSmooth, SGMixModerate, SGMixWide
} SGMixGrade;

// The same cost as smart queue ordering. Don't overstate a match when only
// the tempo is known or the difference exceeds the engine's stretch range.
static inline SGMixGrade SGMixCompatibilityGrade(SGMixFitSound a, SGMixFitSound b) {
    double cost = SGMixFitCost(a, b);
    if (!isfinite(cost)) return SGMixUnknown;
    double gap = fabs(SGMixDJTempoShift(a.bpm, b.bpm));
    if (gap > 0.16 || cost > 4.5) return SGMixWide;
    if (cost <= 2.1 && gap <= 0.08 && SGMixFitSteps(a, b) >= 0) return SGMixSmooth;
    return SGMixModerate;
}
