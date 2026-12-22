// Echo Stage's stereo renderer. One owner (the admitted music output). No allocation,
// Objective-C messages or locks on this path. Delay times are in seconds or samples.
#pragma once
#include "EchoStageScene.h"
#include <string.h>

typedef struct {
    // The voice renderer also reads room. Music has its own return level,
    // pre-delay and nominal midband decay in seconds.
    float bass, lead, width, room, send, delay, decay;
} SGEchoVenue;

static inline SGEchoVenue SGEchoSpace(int venue) {
    switch (venue) {
        case SGEchoClub:     return (SGEchoVenue){1.20f, 1.00f, 1.06f, .18f,  .30f, .016f,  .91f};
        case SGEchoFestival: return (SGEchoVenue){1.07f, 1.01f, 1.34f, .26f,  .27f, .042f, 1.75f};
        case SGEchoStudio:   return (SGEchoVenue){1.00f, 1.00f, 1.09f, .035f, .09f, .009f,  .32f};
        case SGEchoFrontRow: return (SGEchoVenue){ .96f, 1.19f, 1.19f, .12f,  .21f, .023f,  .61f};
        default:             return (SGEchoVenue){1, 1, 1, 0, 0, 0, 0};
    }
}

typedef struct {
    float level[SGEchoBands], pan[SGEchoBands], width[SGEchoBands], room, wet, feedback;
} SGEchoGains;

// A source fader applies before both the dry and spatial mixes. Head motion
// can retarget the pan ramp without restarting a fade to zero.
typedef struct {
    float value, target, step;
    unsigned remaining;
} SGEchoFader;

static inline float SGEchoAdvanceFader(SGEchoFader *f) {
    if (f->remaining) f->value = --f->remaining ? f->value + f->step : f->target;
    return f->value;
}

// One return for the entire stereo mix. Even at 192 kHz the room runs at
// most 24 kHz, so 1024 samples cover the longest pre-delay (42 ms).
enum { SGEchoRing = 1024, SGEchoScatter = 256, SGEchoEar = 128 };
typedef struct {
    unsigned stride, lag, previousLag, fade, tailLag[4], scatterLag[2];
    float scale, lowRate, dampRate;
    struct {
        unsigned cursor, filled, count;
        float inputL, inputR, sumL, sumR, lowL, lowR, damp[4];
        float left, right, stepL, stepR;
    } state;
    float lines[6][SGEchoRing];
    float scatter[2][SGEchoScatter];
} SGEchoReverb;

typedef struct {
    float closeGain, farGain, width, fraction;
    unsigned lag;
} SGEchoPlacement;

typedef struct {
    unsigned generation, cursor, filled;
    double rate;
    float bassRate, midRate, attackRate, decayRate, release;
    float low, body, sideLow, sideBody, quick, slow, gain;
    SGEchoScene scene;
    float turn;
    SGEchoGains current, target;
    unsigned ramp, rampFrames, wetRamp, roomRamp;
    bool muted, metering, separated, unity;
    SGEchoFader faders[SGEchoBands];
    float meters[SGEchoBands];
    SGEchoPlacement placement[SGEchoBands];
    float ears[SGEchoBands][SGEchoEar];
    SGEchoReverb verb;
} SGEchoRoom;

static inline float SGEchoClamp(float x, float lo, float hi) {
    return fmaxf(lo, fminf(hi, x));
}

static inline SGEchoPlacement SGEchoPlacementAt(float pan, float level, float width, bool stems, float head) {
    float side = fabsf(pan), delay = side * head;
    unsigned lag = (unsigned)delay;
    return (SGEchoPlacement){level * (1 + .22f * side), level * (1 - .63f * side),
        width * level * (stems ? 1 - side : 1), delay - lag, lag};
}

// Invalidate the read heads without clearing the delay lines on the audio thread.
static inline void SGEchoClearReverb(SGEchoRoom *s) {
    s->verb.fade = 0;
    memset(&s->verb.state, 0, sizeof s->verb.state);
}

static inline void SGEchoClearRoom(SGEchoRoom *s) {
    s->filled = 0;
    SGEchoClearReverb(s);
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
        s->cursor = 0;
        SGEchoClearRoom(s);
        s->low = s->body = s->sideLow = s->sideBody = s->quick = s->slow = 0;
        s->gain = 1;
        s->bassRate = 1 - expf(-6.2831853f * 145 / rate);
        s->midRate = 1 - expf(-6.2831853f * 3100 / rate);
        s->attackRate = 1 - expf(-1.f / (.002f * rate));
        s->decayRate = 1 - expf(-1.f / (.050f * rate));
        s->release = 1 - expf(-1.f / (.085f * rate));
        SGEchoReverb *v = &s->verb;
        v->stride = (unsigned)ceil(rate / 24000);
        v->scale = 1.f / v->stride;
        double roomRate = rate / v->stride;
        v->lowRate = 1 - expf(-6.2831853f * 150 / roomRate);
        v->dampRate = 1 - expf(-6.2831853f * 4200 / roomRate);
        v->scatterLag[0] = (unsigned)(roomRate * .00467f);
        v->scatterLag[1] = (unsigned)(roomRate * .00683f);
        static const float times[] = {.01417f, .01931f, .02563f, .03319f};
        for (int i = 0; i < 4; ++i) v->tailLag[i] = (unsigned)(roomRate * times[i]);
    }
    SGEchoVenue v = SGEchoSpace(scene.venue);
    if (reset || scene.venue != s->scene.venue) {
        SGEchoReverb *r = &s->verb;
        r->previousLag = r->lag;
        r->lag = (unsigned)(rate / r->stride * v.delay);
        r->fade = reset ? 0 : s->rampFrames / r->stride;
        // The mean delay is 23.075 ms. Each pass loses its share of 60 dB.
        s->target.feedback = v.decay > 0 ? expf(-6.907755f * .023075f / v.decay) : 0;
    }
    s->scene = scene;
    s->muted = muted;
    s->turn = turn;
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
        if (gain != 1) s->unity = false;
        SGEchoFader *fader = &s->faders[b];
        if (reset) *fader = (SGEchoFader){.value = gain, .target = gain};
        else if (gain != fader->target) {
            fader->target = gain;
            fader->remaining = s->rampFrames;
            fader->step = (gain - fader->value) / s->rampFrames;
        }
        float depth = (1.16f - .0032f * p.radius) * (1 - .003f * distance);
        s->target.level[b] = depth * level[b] * (1 - rearLoss[b] * rear);
        s->target.width[b] = v.width * (1 + (width < 0 ? 1.75f : .35f) * width);
        s->target.pan[b] = sinf(azimuth) * (b == SGEchoBass ? .38f : .83f) * (1 - .5f * width);
        s->placement[b] = SGEchoPlacementAt(s->target.pan[b], s->target.level[b], s->target.width[b],
                                             separated, (float)rate * .00056f);
    }
    // Scale the return only. A louder room must never increase feedback or
    // change the direct sound, the faders or the preset's decay time.
    float room = muted ? 0 : v.send * (1 + .005f * distance) * (SGEchoBound(scene.reverb, 0, SGEchoReverbMax) * .01f);
    if (reset || room != s->target.room) s->roomRamp = reset ? 0 : s->rampFrames;
    s->target.room = room;
    float wet = SGEchoBound(scene.amount, 0, 100) * .01f;
    if (reset || wet != s->target.wet) s->wetRamp = s->rampFrames;
    s->target.wet = wet;
    s->ramp = s->rampFrames;
    if (reset) {
        s->current = s->target;
        if (muted || !s->target.wet) s->ramp = 0;
        else s->current.wet = 0;
    }
}

static inline void SGEchoRamp(SGEchoRoom *s) {
    // A finite ramp reaches exact zero for mutes, independently of buffer size.
    float step = 1.f / s->ramp;
    if (--s->ramp == 0) {
        s->current = s->target;
        s->wetRamp = s->roomRamp = 0;
        if (s->muted) SGEchoClearRoom(s);
        else if (!s->current.room) SGEchoClearReverb(s);
        return;
    }
    for (int b = 0; b < SGEchoBands; ++b) {
        s->current.level[b] += step * (s->target.level[b] - s->current.level[b]);
        s->current.width[b] += step * (s->target.width[b] - s->current.width[b]);
        s->current.pan[b] += step * (s->target.pan[b] - s->current.pan[b]);
    }
    // Finish the fade even if head tracking keeps retargeting the pan ramp.
    if (s->roomRamp) {
        s->current.room += (s->target.room - s->current.room) / s->roomRamp;
        if (!--s->roomRamp) {
            s->current.room = s->target.room;
            if (!s->current.room) SGEchoClearReverb(s);
        }
    }
    s->current.feedback += step * (s->target.feedback - s->current.feedback);
    if (s->wetRamp) {
        // Changing head angle must not keep the dry bypass out of reach.
        s->current.wet += (s->target.wet - s->current.wet) / s->wetRamp;
        if (!--s->wetRamp) s->current.wet = s->target.wet;
    }
}

static inline float SGEchoTap(const SGEchoReverb *v, unsigned line, unsigned lag) {
    return lag <= v->state.filled ? v->lines[line][(v->state.cursor - lag) & (SGEchoRing - 1)] : 0;
}

// Short, unequal all-pass diffusers spread a transient across many paths
// before the first round trip, without an extra set of echoes on the dry song.
static inline float SGEchoDiffuse(SGEchoReverb *v, unsigned ear, float x) {
    unsigned lag = v->scatterLag[ear], at = v->state.cursor;
    float delayed = lag <= v->state.filled ? v->scatter[ear][(at - lag) & (SGEchoScatter - 1)] : 0;
    float y = delayed - .6f * x;
    v->scatter[ear][at & (SGEchoScatter - 1)] = x + .6f * y;
    return y;
}

static inline void SGEchoReverberate(SGEchoRoom *s, float left, float right) {
    SGEchoReverb *v = &s->verb;
    // Roll off treble and average before decimation, then interpolate the return.
    // Leave the full-band, direct sound and ear delays at the device rate.
    v->state.inputL += s->midRate * (left - v->state.inputL);
    v->state.inputR += s->midRate * (right - v->state.inputR);
    v->state.sumL += v->state.inputL;
    v->state.sumR += v->state.inputR;
    if (++v->state.count == v->stride) {
        v->state.count = 0;
        float l = v->state.sumL * v->scale, r = v->state.sumR * v->scale;
        v->state.sumL = v->state.sumR = 0;
        // Keep the kick and sub-bass out of the long return.
        v->state.lowL += v->lowRate * (l - v->state.lowL);
        v->state.lowR += v->lowRate * (r - v->state.lowR);
        unsigned at = v->state.cursor & (SGEchoRing - 1);
        v->lines[0][at] = l - v->state.lowL;
        v->lines[1][at] = r - v->state.lowR;
        float earlyL = SGEchoTap(v, 0, v->lag), earlyR = SGEchoTap(v, 1, v->lag);
        if (v->fade) {
            float blend = (float)v->fade-- / (s->rampFrames / v->stride);
            earlyL += blend * (SGEchoTap(v, 0, v->previousLag) - earlyL);
            earlyR += blend * (SGEchoTap(v, 1, v->previousLag) - earlyR);
        }
        earlyL = SGEchoDiffuse(v, 0, earlyL);
        earlyR = SGEchoDiffuse(v, 1, earlyR);
        // Four unequal delays scatter into each other. The normalized Hadamard
        // matrix conserves energy, the gain is strictly below unity, and a
        // low-pass on every trip makes the high frequencies die away first.
        float *z = v->state.damp;
        for (int i = 0; i < 4; ++i)
            z[i] += v->dampRate * (SGEchoTap(v, 2 + i, v->tailLag[i]) - z[i]);
        float sum = z[0] + z[1], diff = z[0] - z[1];
        float pair = z[2] + z[3], side = z[2] - z[3];
        float k = .5f * s->current.feedback;
        v->lines[2][at] = .5f * earlyL + k * (sum + pair);
        v->lines[3][at] = .5f * earlyR + k * (diff + side);
        v->lines[4][at] = -.5f * earlyR + k * (sum - pair);
        v->lines[5][at] = .5f * earlyL + k * (diff - side);
        // Keep the first arrivals on their original side. Only subsequent
        // scattering crosses the stereo image.
        float a = .32f * earlyL + .48f * (z[0] - z[3]);
        float b = .32f * earlyR + .48f * (z[1] + z[2]);
        v->state.stepL = (a - v->state.left) * v->scale;
        v->state.stepR = (b - v->state.right) * v->scale;
        ++v->state.cursor;
        if (v->state.filled < SGEchoRing) ++v->state.filled;
    }
    v->state.left += v->state.stepL;
    v->state.right += v->state.stepR;
}

static inline void SGEchoLimit(SGEchoRoom *s, float *left, float *right) {
    float peak = fmaxf(fabsf(*left), fabsf(*right));
    float limit = peak > .98f ? .98f / peak : 1;
    s->gain = fminf(limit, s->gain + (1 - s->gain) * s->release);
    *left *= s->gain;
    *right *= s->gain;
}

static inline void SGEchoPlaceSource(SGEchoRoom *s, int b, float center, float side, float gain, float head, bool stems,
                                     float *left, float *right) {
    float pan = s->current.pan[b];
    SGEchoPlacement p = s->ramp ? SGEchoPlacementAt(pan, s->current.level[b], s->current.width[b],
                                                    stems, head) : s->placement[b];
    float edge = side * p.width * gain;
    if (!stems && s->metering)
        s->meters[b] = fmaxf(s->meters[b], fabsf(center * s->current.level[b] * gain) + fabsf(edge));
    unsigned d = p.lag;
    float *line = s->ears[b];
    line[s->cursor & (SGEchoEar - 1)] = center;
    float near = center * p.closeGain * gain, far = 0;
    if (s->filled > d) {
        float a = line[(s->cursor - d) & (SGEchoEar - 1)];
        float z = line[(s->cursor - d - 1) & (SGEchoEar - 1)];
        far = (a + (z - a) * p.fraction) * p.farGain * gain;
    }
    *left += (pan > 0 ? far : near) + edge;
    *right += (pan > 0 ? near : far) - edge;
}

static inline void SGEchoRoomMix(SGEchoRoom *s, float x, float y, float left, float right,
                                 float *outL, float *outR) {
    if (s->current.room > 0) SGEchoReverberate(s, left, right);
    ++s->cursor;
    if (s->filled < SGEchoEar) ++s->filled;
    left = x + s->current.wet * (left + s->current.room * s->verb.state.left - x);
    right = y + s->current.wet * (right + s->current.room * s->verb.state.right - y);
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

static inline void SGEchoMeterStem(SGEchoRoom *s, int b, float l, float r, float gain) {
    float peak = fmaxf(fabsf(l), fabsf(r)) * gain;
    if (peak > s->meters[b]) s->meters[b] = fminf(peak, 1);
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
        if (s->filled) SGEchoClearRoom(s);
        s->gain = 1;
        *outL = *outR = 0;
        return;
    }
    bool steady = !s->ramp;
    if (!steady) SGEchoRamp(s);
    if (!isfinite(bassL) || !isfinite(bassR)) bassL = bassR = 0;
    if (!isfinite(drumsL) || !isfinite(drumsR)) drumsL = drumsR = 0;
    if (!isfinite(vocalL) || !isfinite(vocalR)) vocalL = vocalR = 0;
    float l[] = {bassL, drumsL, vocalL, inputL - (bassL + drumsL + vocalL)};
    float r[] = {bassR, drumsR, vocalR, inputR - (bassR + drumsR + vocalR)};
    float dryL = 0, dryR = 0, wetL = 0, wetR = 0;
    // With all four sources at unity, skip residual recombination and faders.
    if (steady && s->unity && s->current.wet > 0) {
        if (s->metering) for (int b = 0; b < SGEchoBands; ++b) SGEchoMeterStem(s, b, l[b], r[b], 1);
        for (int b = 0; b < SGEchoBands; ++b)
            SGEchoPlaceSource(s, b, .5f * (l[b] + r[b]), .5f * (l[b] - r[b]), 1,
                              (float)s->rate * .00056f, true, &wetL, &wetR);
        SGEchoRoomMix(s, inputL, inputR, wetL, wetR, outL, outR);
        return;
    }
    bool unity = true;
    for (int b = 0; b < SGEchoBands; ++b) {
        float gain = SGEchoAdvanceFader(&s->faders[b]);
        if (gain != 1) unity = false;
        dryL += l[b] * gain;
        dryR += r[b] * gain;
        if (s->metering) SGEchoMeterStem(s, b, l[b], r[b], gain);
        if (s->current.wet > 0) {
            // Narrow a stereo source as it approaches one ear, so even a
            // recording hard-panned to the opposite side follows the map.
            float mid = .5f * (l[b] + r[b]);
            float side = .5f * (l[b] - r[b]);
            SGEchoPlaceSource(s, b, mid, side, gain, (float)s->rate * .00056f, true, &wetL, &wetR);
        }
    }
    // Exact unity bypass avoids cancellation error in the residual and avoids
    // shaving peaks from the original recording when spatialization is off.
    if (unity) { dryL = inputL; dryR = inputR; }
    if (s->current.wet > 0) {
        SGEchoRoomMix(s, dryL, dryR, wetL, wetR, outL, outR);
    } else {
        if (s->filled) SGEchoClearRoom(s);
        if (unity) s->gain = 1;
        else SGEchoLimit(s, &dryL, &dryR);
        *outL = dryL;
        *outR = dryR;
    }
}

static inline bool SGEchoRenderScene(SGEchoRoom *s, SGEchoScene scene, float turn, unsigned generation,
                                     float *l, float *r, uint32_t frames, double rate) {
    if (!s || !frames || !l || !r || l == r || !(rate >= 8000 && rate <= 192000)) return false;
    if (scene.venue < SGEchoClub || scene.venue > SGEchoFrontRow || !SGEchoNeedsMix(scene)) {
        s->rate = 0; // A same-generation re-enable must not replay frozen room audio.
        return false;
    }
    SGEchoPrepareScene(s, scene, isfinite(turn) ? turn : 0, generation, rate, false);
    memset(s->meters, 0, sizeof s->meters);
    if (s->muted && !s->ramp) {
        // Skip band analysis and delay lines, and discard the old room tail.
        SGEchoClearRoom(s);
        s->low = s->body = s->sideLow = s->sideBody = s->quick = s->slow = 0;
        s->gain = 1;
        memset(l, 0, frames * sizeof *l);
        memset(r, 0, frames * sizeof *r);
        return true;
    }
    // A pan or room change can keep the spatial ramp busy for many buffers.
    // At unity only the last steps of an actual volume edit need the dry sum.
    bool flat = s->unity;
    if (flat && s->ramp)
        for (int b = 0; b < SGEchoBands; ++b) if (s->faders[b].remaining) flat = false;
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
        if (flat) {
            // Unedited faders sum exactly to the original recording.
            for (int b = 0; b < SGEchoBands; ++b)
                SGEchoPlaceSource(s, b, band[b], stereo[b], 1, head, false, &left, &right);
            SGEchoRoomMix(s, x, y, left, right, &l[i], &r[i]);
            continue;
        }
        // Use the same level on both sides of the spatial blend. Reusing
        // the untouched input here would restore muted bands below 100%.
        float mid = 0, sides = 0;
        for (int b = 0; b < SGEchoBands; ++b) {
            float gain = SGEchoAdvanceFader(&s->faders[b]);
            mid += band[b] * gain;
            sides += stereo[b] * gain;
            if (s->current.wet > 0)
                SGEchoPlaceSource(s, b, band[b], stereo[b], gain, head, false, &left, &right);
            else if (s->metering)
                s->meters[b] = fmaxf(s->meters[b], (fabsf(band[b]) + fabsf(stereo[b])) * gain);
        }
        x = mid + sides;
        y = mid - sides;
        if (s->current.wet > 0) SGEchoRoomMix(s, x, y, left, right, &l[i], &r[i]);
        else {
            if (s->filled) SGEchoClearRoom(s);
            SGEchoLimit(s, &x, &y);
            l[i] = x;
            r[i] = y;
        }
    }
    if (s->metering) for (int b = 0; b < SGEchoBands; ++b) s->meters[b] = fminf(1, s->meters[b]);
    return true;
}
