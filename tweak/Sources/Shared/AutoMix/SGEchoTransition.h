// A gesture on the outgoing deck. The incoming song, beat grid and handoff time
// stay exactly where AutoMix put them. Also built by harness/echo-stage.
#pragma once
#include "SGAutoMixPlan.h"
#include <math.h>

enum { SGEchoAuto, SGEchoLoop, SGEchoSpin, SGEchoBrake, SGEchoSweep, SGEchoClean };
enum { SGEchoHistory = 65536 };

static inline int SGEchoChooseMove(const SGAutoMixPlan *p, int choice, bool lively) {
    uint32_t beat = p->barFrames / 4;
    if (!p->beatmatched || p->fallback || p->cut || p->effect || beat < 512 ||
        beat > SGEchoHistory || p->introFrames < 2 * beat ||
        choice < SGEchoAuto || choice >= SGEchoClean) return SGEchoClean;
    if (choice != SGEchoAuto) return choice;
    if (!(p->bpmA > 0 && p->bpmB > 0) || !isfinite(p->bpmB) || !isfinite(p->bpmA)) return SGEchoClean;
    if (p->bpmB < .965 * p->bpmA && p->bpmA >= 100) return SGEchoBrake;
    if (p->drop && p->bpmB >= (lively ? 112 : 132)) return SGEchoSpin;
    if (p->bpmB >= (lively ? 96 : 118) && p->bpmB >= .99 * p->bpmA) return SGEchoLoop;
    return SGEchoSweep;
}

typedef struct {
    float buffer[2][SGEchoHistory];
    uint32_t cue, beat;
    int move;
} SGEchoDeck;

static inline void SGEchoDeckStart(SGEchoDeck *d, const SGAutoMixPlan *p) {
    d->cue = p->introFrames;
    d->beat = p->barFrames / 4;
    d->move = p->echoMove ? SGEchoChooseMove(p, p->echoMove, false) : SGEchoClean;
}

static inline float SGEchoEase(float x) {
    if (x >= 1) return 1;
    if (x <= 0) return 0;
    return x * x * (3 - 2 * x);
}

static inline void SGEchoDeckFrame(SGEchoDeck *d, uint64_t frame, float *l, float *r) {
    if (d->move == SGEchoClean || frame >= d->cue || frame + 2 * d->beat < d->cue) return;
    // Fully overwrite one beat before any read, including after a flush.
    uint32_t i = (uint32_t)(frame + 2 * d->beat - d->cue);
    if (i < d->beat) {
        d->buffer[0][i] = *l;
        d->buffer[1][i] = *r;
        return;
    }
    i -= d->beat;
    float t = (float)i / d->beat;
    float amount = SGEchoEase(20 * t) * SGEchoEase(20 * (1 - t));
    if (d->move == SGEchoSweep) {
        float pan = .58f * amount * (2 * t - 1);
        *l *= 1 - pan;
        *r *= 1 + pan;
        return;
    }
    float read;
    if (d->move == SGEchoLoop) {
        // Repeat the last half-beat, fading to the original across the seam.
        float cycle = 2 * t - floorf(2 * t);
        amount *= .82f * SGEchoEase(26 * cycle) * SGEchoEase(26 * (1 - cycle));
        read = (.5f + .5f * cycle) * (d->beat - 1);
    } else if (d->move == SGEchoSpin) {
        read = (1 - t * (.35f + .65f * t)) * (d->beat - 1);
        amount *= .85f;
    } else {
        // A continuously slowing read head travels half a beat in one beat.
        read = (.5f + t * (1 - .5f * t)) * (d->beat - 1);
        amount *= .9f;
    }
    uint32_t a = (uint32_t)read, b = a + 1 < d->beat ? a + 1 : a;
    for (int c = 0; c < 2; c++) {
        float *lane = c ? r : l;
        float sample = d->buffer[c][a] + (read - a) * (d->buffer[c][b] - d->buffer[c][a]);
        *lane += amount * (sample - *lane);
    }
}
