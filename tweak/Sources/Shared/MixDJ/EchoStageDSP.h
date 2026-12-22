// Echo Stage's stereo renderer. One owner (the admitted music output). No allocation,
// Objective-C messages or locks on this path. Delay times are in seconds or samples.
#pragma once
#include "EchoStageScene.h"
#include <string.h>

typedef struct {
    float bass, lead, width, room, delay;
} SGEchoVenue;

static inline SGEchoVenue SGEchoSpace(int venue) {
    switch (venue) {
        case SGEchoClub:     return (SGEchoVenue){1.20f, 1.00f, 1.06f, .18f, .016f};
        case SGEchoFestival: return (SGEchoVenue){1.07f, 1.01f, 1.34f, .26f, .042f};
        case SGEchoStudio:   return (SGEchoVenue){1.00f, 1.00f, 1.09f, .035f, .009f};
        case SGEchoFrontRow: return (SGEchoVenue){ .96f, 1.19f, 1.19f, .12f, .023f};
        default:             return (SGEchoVenue){1, 1, 1, 0, 0};
    }
}

typedef struct {
    float level[SGEchoBands], pan[SGEchoBands], width[SGEchoBands], room, wet;
} SGEchoGains;

// A source fader applies before both the dry and spatial mixes. Head motion
// can retarget the pan ramp without restarting a fade to zero.
typedef struct {
    float value, target, step;
    unsigned remaining;
} SGEchoStemFader;

enum { SGEchoRing = 16384, SGEchoEar = 128 };
typedef struct {
    unsigned generation, cursor, filled;
    double rate;
    float bassRate, midRate, attackRate, decayRate, release;
    float low, body, sideLow, sideBody, quick, slow, gain;
    SGEchoScene scene;
    float turn;
    SGEchoGains current, target;
    unsigned ramp, rampFrames, wetRamp, lag, previousLag, fade;
    bool muted, metering, separated, unity;
    SGEchoStemFader faders[SGEchoBands];
    float meters[SGEchoBands];
    float taps[2][SGEchoRing], ears[SGEchoBands][SGEchoEar];
    float reflections[2];
} SGEchoRoom;

static inline float SGEchoClamp(float x, float lo, float hi) {
    return fmaxf(lo, fminf(hi, x));
}

// The read heads only visit samples written since the last reset. A route change
// does not need to clear large delay lines on the audio thread.
static inline float SGEchoTap(const SGEchoRoom *s, unsigned ear, unsigned lag) {
    return lag <= s->filled ? s->taps[ear][(s->cursor - lag) & (SGEchoRing - 1)] : 0;
}

// Only the controls and head motion need geometry. At steady state the sample
// loop has no trigonometry, filter design or gain interpolation to do.
static inline void SGEchoPrepareScene(SGEchoRoom *s, SGEchoScene scene, float turn, unsigned generation,
                                      double rate, bool separated) {
    bool reset = rate != s->rate || generation != s->generation || separated != s->separated;
    if (!reset && s->turn == turn && !memcmp(&s->scene, &scene, sizeof scene)) return;
    bool muted = !SGEchoHasLevels(scene);
    // A stream of motion updates must not keep restarting a fade to silence.
    if (!reset && muted && s->muted && scene.amount == s->scene.amount) return;
    if (reset) {
        s->separated = separated;
        s->rate = rate;
        s->rampFrames = (unsigned)(.018 * rate);
        s->generation = generation;
        s->cursor = s->filled = s->fade = 0;
        s->low = s->body = s->sideLow = s->sideBody = s->quick = s->slow = 0;
        s->reflections[0] = s->reflections[1] = 0;
        s->gain = 1;
        s->bassRate = 1 - expf(-6.2831853f * 145 / rate);
        s->midRate = 1 - expf(-6.2831853f * 3100 / rate);
        s->attackRate = 1 - expf(-1.f / (.002f * rate));
        s->decayRate = 1 - expf(-1.f / (.050f * rate));
        s->release = 1 - expf(-1.f / (.085f * rate));
    }
    s->scene = scene;
    s->muted = muted;
    s->turn = turn;
    SGEchoVenue v = SGEchoSpace(scene.venue);
    s->unity = true;
    float level[] = {v.bass, 1, v.lead, 1};
    const float rearLoss[] = {.06f, .21f, .26f, .44f};
    int distance = SGEchoBound(scene.distance, 0, 100);
    for (int b = 0; b < SGEchoBands; b++) {
        SGEchoPoint p = scene.point[b];
        p.radius = SGEchoBound(p.radius, 0, 100);
        float azimuth = SGEchoBearing(p, distance) - turn;
        // Rear sources lose more treble. Wider arcs keep more of the stereo
        // image and reduce the timing difference between the ears.
        float rear = .5f * (1 - cosf(azimuth));
        float width = (SGEchoBound(p.spread, 0, 180) - 40) / 140.f;
        float gain = SGEchoBound(p.level, 0, 100) * .01f;
        if (separated) {
            if (gain != 1) s->unity = false;
            SGEchoStemFader *fader = &s->faders[b];
            if (reset) *fader = (SGEchoStemFader){.value = gain, .target = gain};
            else if (gain != fader->target) {
                fader->target = gain;
                fader->remaining = s->rampFrames;
                fader->step = (gain - fader->value) / s->rampFrames;
            }
            gain = 1;
        }
        float depth = (1.16f - .0032f * p.radius) * (1 - .003f * distance);
        s->target.level[b] = gain * depth * level[b] * (1 - rearLoss[b] * rear);
        s->target.width[b] = v.width * (1 + (width < 0 ? 1.75f : .35f) * width);
        s->target.pan[b] = sinf(azimuth) * (b == SGEchoBass ? .38f : .83f) * (1 - .5f * width);
    }
    s->target.room = muted ? 0 : v.room * (1 + .005f * distance);
    float wet = SGEchoBound(scene.amount, 0, 100) * .01f;
    if (reset || wet != s->target.wet) s->wetRamp = s->rampFrames;
    s->target.wet = wet;
    s->ramp = s->rampFrames;
    if (reset) {
        s->current = s->target;
        if (muted || !s->target.wet) s->ramp = 0;
        else s->current.wet = 0;
    }
    unsigned lag = (unsigned)(rate * v.delay);
    if (!reset && lag != s->lag) {
        s->previousLag = s->lag;
        s->fade = s->ramp;
    }
    s->lag = lag;
}

static inline void SGEchoRamp(SGEchoRoom *s) {
    // A finite ramp reaches exact zero for mutes, independently of buffer size.
    float step = 1.f / s->ramp;
    if (--s->ramp == 0) { s->current = s->target; s->wetRamp = 0; return; }
    for (int b = 0; b < SGEchoBands; ++b) {
        s->current.level[b] += step * (s->target.level[b] - s->current.level[b]);
        s->current.width[b] += step * (s->target.width[b] - s->current.width[b]);
        s->current.pan[b] += step * (s->target.pan[b] - s->current.pan[b]);
    }
    s->current.room += step * (s->target.room - s->current.room);
    if (!s->separated) s->current.wet += step * (s->target.wet - s->current.wet);
    else if (s->wetRamp) {
        // Changing head angle must not keep the dry bypass out of reach.
        s->current.wet += (s->target.wet - s->current.wet) / s->wetRamp;
        if (!--s->wetRamp) s->current.wet = s->target.wet;
    }
}

static inline void SGEchoReflections(const SGEchoRoom *s, unsigned lag, float *a, float *b) {
    *a = .66f * SGEchoTap(s, 1, lag) + .34f * SGEchoTap(s, 0, lag * 17 / 10);
    *b = .66f * SGEchoTap(s, 0, lag * 11 / 10) + .34f * SGEchoTap(s, 1, lag * 19 / 10);
}

static inline void SGEchoLimit(SGEchoRoom *s, float *left, float *right) {
    float peak = fmaxf(fabsf(*left), fabsf(*right));
    float limit = peak > .98f ? .98f / peak : 1;
    s->gain = fminf(limit, s->gain + (1 - s->gain) * s->release);
    *left *= s->gain;
    *right *= s->gain;
}

static inline void SGEchoPlaceSource(SGEchoRoom *s, int b, float center, float side, float level, float head,
                                     float *left, float *right) {
    float pan = s->current.pan[b], source = center * level;
    float edge = side * level * s->current.width[b];
    if (!s->separated && s->metering) s->meters[b] = fmaxf(s->meters[b], fabsf(source) + fabsf(edge));
    float delay = fabsf(pan) * head;
    unsigned d = (unsigned)delay;
    float *line = s->ears[b];
    line[s->cursor & (SGEchoEar - 1)] = center;
    float near = source * (1 + .22f * fabsf(pan)), far = 0;
    if (s->filled > d) {
        float a = line[(s->cursor - d) & (SGEchoEar - 1)];
        float z = line[(s->cursor - d - 1) & (SGEchoEar - 1)];
        far = (a + (z - a) * (delay - d)) * level * (1 - .63f * fabsf(pan));
    }
    *left += (pan > 0 ? far : near) + edge;
    *right += (pan > 0 ? near : far) - edge;
}

static inline void SGEchoRoomMix(SGEchoRoom *s, float x, float y, float left, float right,
                                 float *outL, float *outR) {
    // Crossed early reflections with a damped, bounded room return.
    float a, b;
    SGEchoReflections(s, s->lag, &a, &b);
    if (s->fade) {
        float c, d;
        SGEchoReflections(s, s->previousLag, &c, &d);
        float blend = (float)s->fade-- / s->rampFrames;
        a += blend * (c - a);
        b += blend * (d - b);
    }
    s->reflections[0] += s->midRate * (a - s->reflections[0]);
    s->reflections[1] += s->midRate * (b - s->reflections[1]);
    unsigned at = s->cursor++ & (SGEchoRing - 1);
    if (s->filled < SGEchoRing) s->filled++;
    s->taps[0][at] = left + .38f * s->reflections[0];
    s->taps[1][at] = right + .38f * s->reflections[1];
    left = x + s->current.wet * (left + s->current.room * s->reflections[0] - x);
    right = y + s->current.wet * (right + s->current.room * s->reflections[1] - y);
    SGEchoLimit(s, &left, &right);
    *outL = left;
    *outR = right;
}

// Begin once per buffer of time-aligned stereo sources. A discontinuity or
// switch to/from the frequency estimator invalidates the old delay lines.
static inline void SGEchoStemBegin(SGEchoRoom *s, SGEchoScene scene, float turn, unsigned generation, double rate) {
    memset(s->meters, 0, sizeof s->meters);
    if (!(rate >= 8000 && rate <= 192000)) { s->rate = 0; return; }
    if (scene.venue < SGEchoClub || scene.venue > SGEchoFrontRow) {
        scene.venue = SGEchoStudio;
        scene.amount = 0;
    }
    SGEchoPrepareScene(s, scene, isfinite(turn) ? turn : 0, generation, rate, true);
}

// Other is the residual of the original stereo frame. Both sides of the
// spatial blend use the same faders, even at zero Music effect.
static inline void SGEchoStemFrame(SGEchoRoom *s, float inputL, float inputR, float bassL, float bassR,
                                   float drumsL, float drumsR, float vocalL, float vocalR, float *outL, float *outR) {
    if (!isfinite(inputL) || !isfinite(inputR)) inputL = inputR = 0;
    if (!s->rate || (!s->ramp && !s->metering && s->unity && !s->current.wet)) {
        *outL = inputL;
        *outR = inputR;
        return;
    }
    if (s->muted && !s->ramp) {
        s->filled = 0;
        s->reflections[0] = s->reflections[1] = 0;
        s->gain = 1;
        *outL = *outR = 0;
        return;
    }
    if (s->ramp) SGEchoRamp(s);
    if (!isfinite(bassL) || !isfinite(bassR)) bassL = bassR = 0;
    if (!isfinite(drumsL) || !isfinite(drumsR)) drumsL = drumsR = 0;
    if (!isfinite(vocalL) || !isfinite(vocalR)) vocalL = vocalR = 0;
    float l[] = {bassL, drumsL, vocalL, inputL - (bassL + drumsL + vocalL)};
    float r[] = {bassR, drumsR, vocalR, inputR - (bassR + drumsR + vocalR)};
    float dryL = 0, dryR = 0, wetL = 0, wetR = 0;
    bool unity = true;
    for (int b = 0; b < SGEchoBands; ++b) {
        SGEchoStemFader *f = &s->faders[b];
        if (f->remaining) f->value = --f->remaining ? f->value + f->step : f->target;
        float gain = f->value;
        if (gain != 1) unity = false;
        dryL += l[b] * gain;
        dryR += r[b] * gain;
        if (s->metering) {
            float peak = fmaxf(fabsf(l[b]), fabsf(r[b])) * gain;
            if (peak > s->meters[b]) s->meters[b] = fminf(peak, 1);
        }
        if (s->current.wet > 0) {
            // Narrow a stereo source as it approaches one ear, so even a
            // recording hard-panned to the opposite side follows the map.
            float mid = .5f * (l[b] + r[b]);
            float side = .5f * (l[b] - r[b]) * (1 - fabsf(s->current.pan[b]));
            SGEchoPlaceSource(s, b, mid, side, gain * s->current.level[b], (float)s->rate * .00056f, &wetL, &wetR);
        }
    }
    // Exact unity bypass avoids cancellation error in the residual and avoids
    // shaving peaks from the original recording when spatialization is off.
    if (unity) { dryL = inputL; dryR = inputR; }
    if (s->current.wet > 0) {
        SGEchoRoomMix(s, dryL, dryR, wetL, wetR, outL, outR);
    } else {
        s->filled = 0;
        s->reflections[0] = s->reflections[1] = 0;
        if (unity) s->gain = 1;
        else SGEchoLimit(s, &dryL, &dryR);
        *outL = dryL;
        *outR = dryR;
    }
}

static inline bool SGEchoRenderScene(SGEchoRoom *s, SGEchoScene scene, float turn, unsigned generation,
                                     float *l, float *r, uint32_t frames, double rate) {
    if (!s || !frames || !l || !r || l == r || !(rate >= 8000 && rate <= 192000) ||
        scene.venue < SGEchoClub || scene.venue > SGEchoFrontRow || scene.amount <= 0) return false;
    SGEchoPrepareScene(s, scene, isfinite(turn) ? turn : 0, generation, rate, false);
    memset(s->meters, 0, sizeof s->meters);
    if (s->muted && !s->ramp) {
        // Only the original signal can be audible with every fader down.
        // Skip band analysis and delay lines, and discard the old room tail.
        s->filled = 0;
        s->low = s->body = s->sideLow = s->sideBody = s->quick = s->slow = 0;
        s->reflections[0] = s->reflections[1] = 0;
        float dry = 1 - s->current.wet;
        if (!dry) {
            s->gain = 1;
            memset(l, 0, frames * sizeof *l);
            memset(r, 0, frames * sizeof *r);
        } else for (uint32_t i = 0; i < frames; ++i) {
            if (!isfinite(l[i]) || !isfinite(r[i])) l[i] = r[i] = 0;
            l[i] *= dry;
            r[i] *= dry;
            SGEchoLimit(s, &l[i], &r[i]);
        }
        return true;
    }
    float head = (float)rate * .00056f;
    for (uint32_t i = 0; i < frames; ++i) {
        if (s->ramp) SGEchoRamp(s);
        float x = l[i], y = r[i];
        if (!isfinite(x) || !isfinite(y)) x = y = 0;
        float center = .5f * (x + y), side = .5f * (x - y);
        s->low += s->bassRate * (center - s->low);
        s->body += s->midRate * (center - s->body);
        s->sideLow += s->bassRate * (side - s->sideLow);
        s->sideBody += s->midRate * (side - s->sideBody);
        // Split both mid and side so even hard-panned material follows the
        // faders. A shared transient detector keeps the stereo image stable.
        float high = center - s->body, core = s->body - s->low;
        float sideHigh = side - s->sideBody, sideCore = s->sideBody - s->sideLow;
        float energy = fabsf(high) + fabsf(sideHigh) + .35f * (fabsf(core) + fabsf(sideCore));
        s->quick += s->attackRate * (energy - s->quick);
        s->slow += s->decayRate * (energy - s->slow);
        float hit = SGEchoClamp((s->quick - s->slow) / (.002f + s->quick), 0, .88f);
        float band[] = {s->low, (core + high) * hit, core * (1 - hit), high * (1 - hit)};
        float stereo[] = {s->sideLow, (sideCore + sideHigh) * hit, sideCore * (1 - hit), sideHigh * (1 - hit)};
        float left = 0, right = 0;
        for (int b = 0; b < SGEchoBands; ++b)
            SGEchoPlaceSource(s, b, band[b], stereo[b], s->current.level[b], head, &left, &right);
        SGEchoRoomMix(s, x, y, left, right, &l[i], &r[i]);
    }
    if (s->metering) for (int b = 0; b < SGEchoBands; ++b) s->meters[b] = fminf(1, s->meters[b]);
    return true;
}
