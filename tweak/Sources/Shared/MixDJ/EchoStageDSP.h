// Echo Stage's stereo renderer. One owner (the admitted music output). No allocation,
// Objective-C messages or locks on this path. Distances here are in seconds or samples.
#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

enum { SGEchoOff, SGEchoClub, SGEchoFestival, SGEchoStudio, SGEchoFrontRow };
enum { SGEchoBass, SGEchoAttack, SGEchoLead, SGEchoAir, SGEchoBands };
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
    int venue;
    float amount;                       // 0..1
    float pan[SGEchoBands];              // -1..1, left to right
    float turn;                         // radians, positive towards the listener's right
    unsigned generation;                // discontinuity, e.g. a route change or seek
} SGEchoMix;

enum { SGEchoRing = 16384, SGEchoEar = 128 };
typedef struct {
    unsigned generation, cursor, filled;
    double rate;
    float low, body, quick, slow, gain, wet;
    float levels[SGEchoBands], positions[SGEchoBands], width, room;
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

static inline bool SGEchoRender(SGEchoRoom *s, SGEchoMix cfg, float *l, float *r, uint32_t frames, double rate) {
    if (!frames || !l || !r || l == r || !(rate >= 8000 && rate <= 192000) ||
        cfg.venue < SGEchoClub || cfg.venue > SGEchoFrontRow) return false;
    if (rate != s->rate || cfg.generation != s->generation) {
        s->rate = rate;
        s->generation = cfg.generation;
        s->cursor = s->filled = 0;
        s->low = s->body = s->quick = s->slow = s->wet = 0;
        s->reflections[0] = s->reflections[1] = 0;
        s->gain = s->width = 1;
        s->room = 0;
        for (int b = 0; b < SGEchoBands; ++b) { s->levels[b] = 1; s->positions[b] = 0; }
    }
    SGEchoVenue v = SGEchoSpace(cfg.venue);
    float amount = SGEchoClamp(cfg.amount, 0, 1);
    float slew = 1 - expf(-1.f / (.018f * rate)), release = 1 - expf(-1.f / (.085f * rate));
    float bass = 1 - expf(-2 * 3.14159265f * 145 / rate);
    float mid = 1 - expf(-2 * 3.14159265f * 3100 / rate);
    float fast = 1 - expf(-1.f / (.002f * rate)), slow = 1 - expf(-1.f / (.050f * rate));
    float pos[SGEchoBands], level[] = { v.bass, 1, v.lead, 1 };
    for (int b = 0; b < SGEchoBands; b++) {
        float azimuth = SGEchoClamp(cfg.pan[b], -1, 1) * 1.24f - cfg.turn;
        pos[b] = sinf(azimuth) * (b == SGEchoBass ? .38f : .83f);
    }
    unsigned lag = (unsigned)(rate * v.delay);
    float head = (float)rate * .00056f;
    for (uint32_t i = 0; i < frames; ++i) {
        float x = l[i], y = r[i];
        if (!isfinite(x) || !isfinite(y)) x = y = 0;
        float center = .5f * (x + y), side = .5f * (x - y);
        s->low += bass * (center - s->low);
        s->body += mid * (center - s->body);
        // Complementary bands and a fast/slow envelope pair isolate attacks.
        // This works on any stereo mix and requires no stem model or look-ahead.
        float high = center - s->body, core = s->body - s->low;
        float energy = fabsf(high) + .35f * fabsf(core);
        s->quick += fast * (energy - s->quick);
        s->slow += slow * (energy - s->slow);
        float hit = SGEchoClamp((s->quick - s->slow) / (.002f + s->quick), 0, .88f);
        float band[] = {s->low, (core + high) * hit, core * (1 - hit), high * (1 - hit)};
        s->width += slew * (v.width - s->width);
        float left = side * s->width, right = -left;
        for (int b = 0; b < SGEchoBands; ++b) {
            s->levels[b] += slew * (level[b] - s->levels[b]);
            s->positions[b] += slew * (pos[b] - s->positions[b]);
            float pan = s->positions[b], source = band[b] * s->levels[b];
            float delay = fabsf(pan) * head;
            unsigned d = (unsigned)delay;
            float *line = s->ears[b];
            line[s->cursor & (SGEchoEar - 1)] = source;
            float near = source * (1 + .22f * fabsf(pan)), far = 0;
            if (s->filled > d) {
                float a = line[(s->cursor - d) & (SGEchoEar - 1)];
                float z = line[(s->cursor - d - 1) & (SGEchoEar - 1)];
                far = (a + (z - a) * (delay - d)) * (1 - .63f * fabsf(pan));
            }
            left += pan > 0 ? far : near;
            right += pan > 0 ? near : far;
        }
        // Crossed early reflections with a damped, bounded room return.
        float a = .66f * SGEchoTap(s, 1, lag) + .34f * SGEchoTap(s, 0, lag * 17 / 10);
        float b = .66f * SGEchoTap(s, 0, lag * 11 / 10) + .34f * SGEchoTap(s, 1, lag * 19 / 10);
        s->reflections[0] += mid * (a - s->reflections[0]);
        s->reflections[1] += mid * (b - s->reflections[1]);
        unsigned at = s->cursor++ & (SGEchoRing - 1);
        if (s->filled < SGEchoRing) s->filled++;
        s->taps[0][at] = left + .38f * s->reflections[0];
        s->taps[1][at] = right + .38f * s->reflections[1];
        s->room += slew * (v.room - s->room);
        s->wet += slew * (amount - s->wet);
        left = x + s->wet * (left + s->room * s->reflections[0] - x);
        right = y + s->wet * (right + s->room * s->reflections[1] - y);
        float peak = fmaxf(fabsf(left), fabsf(right));
        float limit = peak > .98f ? .98f / peak : 1;
        s->gain = fminf(limit, s->gain + (1 - s->gain) * release);
        l[i] = left * s->gain;
        r[i] = right * s->gain;
    }
    return true;
}
