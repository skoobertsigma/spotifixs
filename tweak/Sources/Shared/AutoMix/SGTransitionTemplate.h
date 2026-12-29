#pragma once

#include <math.h>
#include "SGAutoMixPlan.h"

// A cue is stored in bars relative to that song's automatic marker. Never
// copy a timestamp, duration or song identifier into a reusable template.
typedef struct {
    int volume, eq, effect;
    int exitBars, entryBars;
} SGTransitionTemplate;

static inline bool SGTransitionTemplateValid(SGTransitionTemplate t) {
    return t.volume >= 0 && t.volume <= SGAutoMixVolumeCut &&
           t.eq >= 0 && t.eq <= SGAutoMixEQFull &&
           t.effect >= 0 && t.effect <= SGAutoMixEffectReverb &&
           t.exitBars >= -100000 && t.exitBars <= 100000 &&
           t.entryBars >= -100000 && t.entryBars <= 100000;
}

static inline int SGTransitionBarIndex(const SGAutoMixSongMap *map, double time) {
    if (!map || !map->bar || !isfinite(time)) return 0;
    int nearest = 0;
    double distance = INFINITY;
    for (int i = 0; i < map->bars; i++) {
        double d = fabs(map->bar[i] - time);
        if (d < distance) { distance = d; nearest = i; }
    }
    return nearest;
}

static inline double SGTransitionOffsetCue(const SGAutoMixSongMap *map, double automatic, int offset) {
    if (!map || !map->bar || map->bars <= 0 || !offset) return automatic;
    int64_t target = (int64_t)SGTransitionBarIndex(map, automatic) + offset;
    if (target < 0) target = 0;
    if (target >= map->bars) target = map->bars - 1;
    return map->bar[target];
}
