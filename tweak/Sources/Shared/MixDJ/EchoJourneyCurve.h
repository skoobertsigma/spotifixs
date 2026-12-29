#pragma once

#include <math.h>
#include <stdbool.h>

typedef enum {
    SGEchoBuild, SGEchoWindDown, SGEchoRiseAndFall
} SGEchoJourneyShape;

typedef struct {
    SGEchoJourneyShape shape;
    double duration, elapsed, last;
    bool running;
} SGEchoJourneyClock;

static inline double SGEchoJourneyElapsed(SGEchoJourneyClock c, double now) {
    double delta = c.running ? fmax(0, now - c.last) : 0;
    return fmin(c.duration, c.elapsed + delta);
}

static inline void SGEchoJourneyTick(SGEchoJourneyClock *c, double now, bool playing) {
    c->elapsed = SGEchoJourneyElapsed(*c, now);
    c->last = now;
    c->running = playing && c->elapsed < c->duration;
}

// A continuously changing absolute goal avoids pushing every successive
// pick faster than the previous one once the journey has reached its peak.
static inline double SGEchoJourneyLevel(SGEchoJourneyClock c, double now, double ahead) {
    if (!(c.duration > 0)) return NAN;
    double elapsed = SGEchoJourneyElapsed(c, now);
    if (elapsed >= c.duration) return NAN;
    double fraction = fmin(1, (elapsed + fmax(0, ahead)) / c.duration);
    if (c.shape == SGEchoWindDown) return 1 - fraction;
    if (c.shape == SGEchoRiseAndFall) return 1 - fabs(2 * fraction - 1);
    return fraction;
}

// Loudness and tempo are the two energy signals the existing Echo analysis
// provides. Leave unknown candidates neutral and retain the DJ's blend tiers.
static inline double SGEchoJourneyFit(double goal, double tempo, double loudness) {
    if (!isfinite(goal) || !isfinite(tempo) || tempo < 30) return 0;
    double pace = fmin(1, fmax(0, (tempo - 72) / 72));
    double energy = isfinite(loudness)
        ? 0.55 * pace + 0.45 * fmin(1, fmax(0, (loudness + 16) / 12)) : pace;
    return 1.0 - 3.5 * fabs(energy - goal);
}
