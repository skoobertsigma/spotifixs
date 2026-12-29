#pragma once
#include <stdbool.h>

// Preserve the existing score at 50%. This adjustment only ranks eligible
// candidates and does not promote a song across the tempo/key tiers.
static inline double SGEchoDiscoveryBias(long level, bool hasHistory, bool heard, bool familiarArtist, double memory) {
    if (level == 50 || level < 0 || level > 100 || (!hasHistory && memory == 0)) return 0;
    // An unheard track by a favourite artist sits between the two extremes.
    double novelty = heard || memory != 0 ? -1.0 : familiarArtist ? 0.25 : 1.0;
    double change = 2.5 * novelty * (level - 50) / 50.0;
    // Leaning familiar should never reward an earlier dislike or quick skip.
    return memory < 0 && change > 0 ? 0 : change;
}
