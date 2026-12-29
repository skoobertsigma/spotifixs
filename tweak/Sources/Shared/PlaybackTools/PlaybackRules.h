#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

// Subset sum on whole seconds. Walking backwards prevents reusing a queue
// occurrence. Keep the earliest combination in playlist order for tied sums.
static inline int SGFitQueue(const int *lengths, int count, int budget, bool *included) {
    if (!lengths || !included || count <= 0 || count > 100 || budget <= 0 || budget > 90000) return 0;
    uint8_t *from = calloc((size_t)budget + 1, 1);
    if (!from) return 0;
    from[0] = UINT8_MAX;
    int best = 0;
    for (int i = 0; i < count; i++) {
        included[i] = false;
        int length = lengths[i];
        if (length <= 0 || length > budget || best == budget) continue;
        int last = best + length < budget ? best + length : budget;
        for (int t = last; t >= length; t--) {
            if (from[t] || !from[t - length]) continue;
            from[t] = (uint8_t)(i + 1);
            if (t > best) best = t;
        }
    }
    for (int t = best; t > 0;) {
        int index = from[t] - 1;
        included[index] = true;
        t -= lengths[index];
    }
    free(from);
    return best;
}

static inline bool SGTrimRange(double duration, double intro, double outro) {
    return isfinite(duration) && isfinite(intro) && isfinite(outro) &&
        intro >= 0 && outro >= 0 && duration - intro - outro >= 1;
}

typedef enum { SGTrimHold, SGTrimSeek, SGTrimAdvance, SGTrimWait } SGTrimStep;

static inline SGTrimStep SGTrimDecision(double position, double duration, double intro, double outro,
                                     double rate, bool started, bool ended) {
    if (!SGTrimRange(duration, intro, outro) || !isfinite(position) || position < 0 ||
        position >= duration || !isfinite(rate) || rate <= 0 || ended) return SGTrimHold;
    if (!started && position + .05 < intro) return SGTrimSeek;
    if (outro <= 0) return SGTrimHold;
    return position >= duration - outro - .025 ? SGTrimAdvance : SGTrimWait;
}

static inline double SGRemaining(double duration, double position, double intro, double outro, double rate) {
    if (!(isfinite(rate) && rate > 0 && isfinite(position) && position >= 0 &&
          isfinite(duration) && duration > 0)) return NAN;
    if (!SGTrimRange(duration, intro, outro)) intro = outro = 0;
    return fmax(0, duration - outro - fmax(position, intro)) / rate;
}
