#pragma once
#include <stdbool.h>
#include <math.h>

// One replacement per occurrence. Even if Spotify relinks an unavailable
// recording to its source with a fresh UID, bound the number of attempts.
typedef struct {
    double last, window;
    unsigned attempts;
} SGVersionBudget;

static inline bool SGVersionAllow(SGVersionBudget *budget, double now, double position,
                                  bool playing, bool local, bool attempted) {
    if (attempted || !playing || !local || !isfinite(position) || position < 0 || position > 3.0) return false;
    if (budget->attempts && now - budget->last < 8.0) return false;
    if (!budget->attempts || now - budget->window >= 60.0) {
        budget->window = now;
        budget->attempts = 0;
    }
    if (budget->attempts >= 3) return false;
    budget->last = now;
    budget->attempts++;
    return true;
}

static inline bool SGVersionCanPair(bool same, bool targetIsSource, bool sourceIsTarget) {
    return !same && !targetIsSource && !sourceIsTarget;
}

static inline bool SGVersionCanSkip(bool samePlayback, bool nextMatches, bool playing,
                                    bool stillAllowed, double elapsed) {
    return samePlayback && nextMatches && playing && stillAllowed && elapsed >= 0 && elapsed < 4.0;
}
