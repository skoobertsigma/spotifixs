#pragma once

#include "Shared/MixOrder/MixFit.h"

enum { SGEchoBridgeMax = 12, SGEchoBridgePool = 36 };

// 0 and 1 are the anchors. Reward even progress between them, with special
// weight on adjacent transitions and the last step into the target.
static inline size_t SGEchoBridgeChoose(const SGMixFitSound *pool, size_t n, size_t steps, size_t *out) {
    if (n < 3 || n > SGEchoBridgePool || !steps || steps > SGEchoBridgeMax ||
        !SGMixFitKnown(pool[0]) || !SGMixFitKnown(pool[1])) return 0;
    size_t usable = 0;
    for (size_t i = 2; i < n; i++) if (SGMixFitKnown(pool[i])) usable++;
    if (steps > usable) steps = usable;
    bool used[SGEchoBridgePool] = {false};
    size_t previous = 0;
    for (size_t i = 0; i < steps; i++) {
        double progress = (i + 1.) / (steps + 1.);
        double best = INFINITY;
        size_t index = n;
        for (size_t j = 2; j < n; j++) {
            if (used[j] || !SGMixFitKnown(pool[j])) continue;
            double from = SGMixFitCost(pool[0], pool[j]), to = SGMixFitCost(pool[j], pool[1]);
            double fit = SGMixFitCost(pool[previous], pool[j]) + (i + 1 == steps ? to : 0.15 * to);
            fit += 0.95 * fabs((1. - progress) * from - progress * to) + 0.25 * (from + to);
            if (fit < best) { best = fit; index = j; }
        }
        if (index == n) return 0;
        out[i] = previous = index;
        used[index] = true;
    }
    // A greedy start can make the last transition abrupt. Compare every
    // unused substitution with both neighbours, keeping the anchors pinned.
    for (size_t round = 0; round < 2; round++) {
        for (size_t i = 0; i < steps; i++) {
            SGMixFitSound a = pool[i ? out[i-1] : 0], b = pool[i + 1 < steps ? out[i+1] : 1];
            size_t index = out[i];
            double best = INFINITY;
            for (size_t j = 2; j < n; j++) {
                if ((used[j] && j != out[i]) || !SGMixFitKnown(pool[j])) continue;
                double left = SGMixFitCost(a, pool[j]), right = SGMixFitCost(pool[j], b);
                double fit = left * left + right * right;
                if (fit < best) { best = fit; index = j; }
            }
            used[out[i]] = false;
            used[index] = true;
            out[i] = index;
        }
    }
    return steps;
}

static inline double SGEchoSongSeconds(double duration) {
    return isfinite(duration) && duration > 0 ? duration : 180.;
}

// Compare full routes at every length. Both requested anchors count toward
// the target, even if the first one is already playing. No songs are cut.
static inline size_t SGEchoBridgeTimed(const SGMixFitSound *pool, const double *seconds,
                                       size_t n, double target, size_t *out) {
    if (n < 3 || n > SGEchoBridgePool || !isfinite(target) || target <= 0) return 0;
    double best = INFINITY;
    size_t chosen = 0;
    for (size_t length = 1; length <= SGEchoBridgeMax && length + 2 <= n; length++) {
        size_t test[SGEchoBridgeMax];
        if (SGEchoBridgeChoose(pool, n, length, test) != length) break;
        double total = SGEchoSongSeconds(seconds[0]) + SGEchoSongSeconds(seconds[1]);
        for (size_t i = 0; i < length; i++) total += SGEchoSongSeconds(seconds[test[i]]);
        double difference = fabs(target - total);
        if (difference < best) {
            best = difference;
            chosen = length;
            for (size_t i = 0; i < length; i++) out[i] = test[i];
        }
    }
    return chosen;
}
