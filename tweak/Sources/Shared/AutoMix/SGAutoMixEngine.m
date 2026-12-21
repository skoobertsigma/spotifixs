// The engine of AutoMix (SGAutoMixEngine.h): the ring, the lead, the lookahead and the mix. Plain C on the render
// thread; the requests from other threads are atomics it reads at the top of each render. No Apple framework but
// AudioToolbox's types and the time-stretch unit, so harness/automix builds it against stand-ins of both.
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#if __APPLE__
#include <mach/mach_time.h>
#define SG_NOW() mach_absolute_time()
static double ticksPerSecond(void) {
    static double tps;
    if (!tps) {
        mach_timebase_info_data_t base;
        mach_timebase_info(&base);
        tps = 1e9 * base.denom / base.numer;
    }
    return tps;
}
#else
// harness/automix: its clock counts output frames.
uint64_t SGAutoMixHarnessNow(void);
#define SG_NOW() SGAutoMixHarnessNow()
static double ticksPerSecond(void) { return 44100; }
#endif
#include "Shared/Player/SGTimePitch.h"
#include "SGAutoMixEngine.h"
#include "SGEchoTransition.h"

static SGEchoDeck sg_echoDeck;

enum {
    kChannels = 2,
    kCapacity = 1 << 22,           // frames: 95 s at 44.1 kHz, 87 s at 48 kHz (32 MB): half for each song
    kMask = kCapacity - 1,
    kMaxPull = 8192,               // the most frames handed to the mixer in one pull
    kStep = 256,                   // frames between filter, gain and rate updates in a mix
    kHandover = 2048,              // frames over which a glide's new song goes from its unit to the ring (43 ms)
    kEnter = 1024,                 // frames over which the old song goes from the ring to its unit as a mix starts
    kSlack = 4 * kMaxPull,         // ring kept free past what is held, for one render's pulls
};

typedef enum { kPass, kAhead, kLookahead, kMix } Mode;

static const double kCeiling = 0.99;   // the most a frame of a mix may be (full scale is 1)

static float *sg_ring[kChannels];
static atomic_bool sg_ready;

#pragma mark - requests and what is published (any thread)

static _Atomic uint64_t sg_flushSeq, sg_gatherSeq, sg_boundarySeq, sg_planSeq, sg_formatSeq;
static _Atomic uint64_t sg_ratioBits, sg_leadBits, sg_rateBits, sg_aheadRatioBits, sg_aheadBits;
static _Atomic int64_t sg_boundaryRequest;
static SGAutoMixPlan sg_planRequest;   // written before sg_planSeq is released, read after it is acquired
static atomic_bool sg_hold, sg_takes, sg_aheadPaused;
static _Atomic(SGTimePitch *) sg_unit, sg_unitB;   // the old song's time-stretch unit and the new one's (a glide)

static _Atomic int64_t sg_pubWrite, sg_pubOld, sg_pubFresh, sg_pubBoundary;
static _Atomic uint64_t sg_pubLead, sg_pubHost, sg_pubProgressBits;
static _Atomic int sg_pubPhase;
static _Atomic uint64_t sg_mixes, sg_refused, sg_starved, sg_backoffs, sg_short, sg_silentRenders, sg_heldRenders, sg_dropped;
static _Atomic uint64_t sg_limited, sg_slowestBits;   // mix frames held down over 1 dB; the slowest mix render (of its time)
static atomic_bool sg_lastBeatmatched;
// A slow or metered network (SGAutoMixEngineSetGentle), and the transition's guard: open, committed (the driver has
// skipped or seeked, which cannot be undone), or the reason the blend was given up (SGAutoMixGiveUp, 2 and up). One
// atomic, so the driver's commit and the render thread's give-up cannot both win.
static atomic_bool sg_gentle;
enum { kOpen = 0, kCommitted = 1 };
static _Atomic int sg_guard;

static inline uint64_t bitsOf(double value) { uint64_t bits; memcpy(&bits, &value, sizeof bits); return bits; }
static inline double valueOf(uint64_t bits) { double value; memcpy(&value, &bits, sizeof value); return value; }

#pragma mark - filters, RBJ's

typedef struct { double b0, b1, b2, a1, a2; } Coefficients;
typedef struct { double z1, z2; } Memory;

static Coefficients highPass(double rate, double corner) {
    double w = 2 * M_PI * corner / rate, c = cos(w), alpha = sin(w) / (2 * M_SQRT1_2), a0 = 1 + alpha;
    return (Coefficients){(1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0};
}

// A low-pass at `corner` Hz, its resonance `q` (Spotify's sweeps go from 0.71 up to 2.5 and back).
static Coefficients lowPass(double rate, double corner, double q) {
    double w = 2 * M_PI * fmin(corner, 0.45 * rate) / rate, c = cos(w), alpha = sin(w) / (2 * fmax(q, 0.5)), a0 = 1 + alpha;
    return (Coefficients){(1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0};
}

// A bell at `center` Hz, `db` deep (negative cuts), RBJ's peaking EQ.
static Coefficients bell(double rate, double center, double q, double db) {
    double A = pow(10, db / 40), w = 2 * M_PI * center / rate, c = cos(w), alpha = sin(w) / (2 * q), a0 = 1 + alpha / A;
    return (Coefficients){(1 + alpha * A) / a0, -2 * c / a0, (1 - alpha * A) / a0, -2 * c / a0, (1 - alpha / A) / a0};
}

// A shelf at `corner` Hz, `db` (negative cuts) below it (`low`) or above it, RBJ's with a slope of 1.
static Coefficients shelf(double rate, double corner, double db, bool low) {
    double A = pow(10, db / 40), w = 2 * M_PI * corner / rate, c = cos(w), alpha = sin(w) / 2 * M_SQRT2, r = 2 * sqrt(A) * alpha;
    double b0, b1, b2, a0, a1, a2;
    if (low) {
        b0 = A * ((A + 1) - (A - 1) * c + r); b1 = 2 * A * ((A - 1) - (A + 1) * c); b2 = A * ((A + 1) - (A - 1) * c - r);
        a0 = (A + 1) + (A - 1) * c + r; a1 = -2 * ((A - 1) + (A + 1) * c); a2 = (A + 1) + (A - 1) * c - r;
    } else {
        b0 = A * ((A + 1) + (A - 1) * c + r); b1 = -2 * A * ((A - 1) + (A + 1) * c); b2 = A * ((A + 1) + (A - 1) * c - r);
        a0 = (A + 1) - (A - 1) * c + r; a1 = 2 * ((A - 1) - (A + 1) * c); a2 = (A + 1) - (A - 1) * c - r;
    }
    return (Coefficients){b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0};
}

static void filter(const Coefficients *q, Memory *m, float *x, UInt32 n) {
    for (UInt32 i = 0; i < n; i++) {
        double y = q->b0 * x[i] + m->z1;
        m->z1 = q->b1 * x[i] - q->a1 * y + m->z2;
        m->z2 = q->b2 * x[i] - q->a2 * y;
        x[i] = (float)y;
    }
}

// A deck's filters: a high-pass, a low-pass, and Spotify's three bands, a low shelf under 200 Hz, a bell over the mids
// and a high shelf over 2.5 kHz (the bundle names the bands, not where they split: a DJ mixer's, a guess).
typedef enum { kHighPass, kLowPass, kBass, kMids, kHighs, kStages } StageKind;
typedef struct { Coefficients q; Memory m[2]; double p1, p2; bool on; } Stage;

#pragma mark - the render thread's own

static struct {
    Mode mode;
    uint64_t write, read;                  // pulled frames in the ring, and the next one to play
    uint64_t flushSeen, gatherSeen, boundarySeen, planSeen, formatSeen;
    double rate;
    bool gathering, draining;
    double ratio, carry;
    uint64_t leadCap;
    // From the boundary: the new song's first frame, and how far ahead of it to pull.
    uint64_t boundary, aheadCap;
    double aheadRatio, aheadCarry;
    bool planned;
    SGAutoMixPlan plan;
    // The mix: output frames done, the old song's deck (input frames read) and the new one's.
    uint64_t done, deck, fresh;
    uint32_t latency;
    SGTimePitch *unit;
    // A glide's new song: through its own unit, read from the ring at bCursor; bPos is where it plays (its unit's
    // input frame for the output frame next made: the rates set times the frames made at them), bLatency the frames
    // primed, setBRate the rate last set. From the cue, `handed` frames of it have come from the ring at R.fresh,
    // crossfaded over kHandover, and then the unit is let go.
    SGTimePitch *bUnit;
    uint64_t bCursor;
    uint32_t bLatency, handed;
    double bPos, setBRate;
    Stage aStages[kStages], bStages[kStages];
    float a[kChannels][kStep], b[kChannels][kStep];
    float scratch[kChannels][kSGTimePitchMaxFrames];
    // The render's start, the time it may spend pulling ahead, and until when it pulls nothing ahead.
    uint64_t renderStart, budget, quietUntil;
    double setRate;                        // the rate last set on the time-stretch unit
    double busGain, release;               // the mix's limiter: its gain now, and how fast it goes back to 1 a frame
    // An effect's: the frames its tail rings past the old song's end, and the echo's delay, write position and the
    // filters in its loop.
    uint64_t tail;
    uint32_t echoDelay, echoAt;
    double echoLow[kChannels], echoHigh[kChannels], echoDamp, echoCut, echoFeedback;
    // This transition's trouble: pulls Spotify answered short or slowly, and renders the ring ran out on. Counted from
    // the gather and again from the boundary. `gaveUp`: its blend was given up; `capped`: gentle, the read-ahead was
    // stopped at what Spotify had ready.
    uint32_t trShort, trSlow, trStarved;
    bool gaveUp, capped;
    // Short pulls since recentSince (host time), for the guard's "again and again".
    uint32_t recentShort;
    uint64_t recentSince;
} R;

#pragma mark - the effects (render thread)

// Echo Out's delay line: a power of two, over 2.7 s at 48 kHz (a beat down to 22 BPM).
enum { kEchoFrames = 1 << 17, kCombs = 8, kPasses = 4 };
static float sg_echo[kChannels][kEchoFrames];

// Reverb Wash: Jezar's Freeverb, its comb and all-pass lengths at 44.1 kHz, the right channel's 23 frames longer.
static const int kCombTuning[kCombs] = {1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617};
static const int kPassTuning[kPasses] = {556, 441, 341, 225};
typedef struct { float buffer[4096]; int length, at; float store; } Comb;
typedef struct { float buffer[2048]; int length, at; } Pass;
static Comb sg_combs[kChannels][kCombs];
static Pass sg_passes[kChannels][kPasses];

static void startEffect(const SGAutoMixPlan *p) {
    R.tail = 0;
    if (p->effect == SGAutoMixEffectEcho) {
        // A beat of the new song (both are at its tempo from the cue), so each repeat lands on one of its beats. A cut's
        // tempos differ: a beat of the old song, so its last beat comes back on the downbeat, where its next would have
        // been, and the repeats after it, which drift off the new song's beats, die sooner (half each time, 3 s).
        double beat = p->cut && p->aBeatFrames ? p->aBeatFrames : p->barFrames > 0 ? p->barFrames / 4.0 : 0.5 * R.rate;
        R.echoDelay = (uint32_t)fmin(kEchoFrames - 1, fmax(64, round(beat)));
        R.echoAt = 0;
        memset(sg_echo, 0, sizeof sg_echo);
        memset(R.echoLow, 0, sizeof R.echoLow);
        memset(R.echoHigh, 0, sizeof R.echoHigh);
        R.echoDamp = 1 - exp(-2 * M_PI * 3500 / R.rate);
        R.echoCut = 1 - exp(-2 * M_PI * 150 / R.rate);
        R.echoFeedback = p->cut ? 0.5 : 0.6;
        R.tail = (uint64_t)((p->cut ? 3 : 4.5) * R.rate);
    } else if (p->effect == SGAutoMixEffectReverb) {
        double scale = R.rate / 44100;
        for (int c = 0; c < kChannels; c++) {
            for (int k = 0; k < kCombs; k++) {
                Comb *comb = &sg_combs[c][k];
                memset(comb->buffer, 0, sizeof comb->buffer);
                comb->length = (int)fmin(4096, fmax(1, lround((kCombTuning[k] + 23 * c) * scale)));
                comb->at = 0;
                comb->store = 0;
            }
            for (int k = 0; k < kPasses; k++) {
                Pass *pass = &sg_passes[c][k];
                memset(pass->buffer, 0, sizeof pass->buffer);
                pass->length = (int)fmin(2048, fmax(1, lround((kPassTuning[k] + 23 * c) * scale)));
                pass->at = 0;
            }
        }
        R.tail = (uint64_t)(5 * R.rate);
    }
}

// One frame through the echo: what comes back a beat later, each repeat on the other side, darker and thinner.
static void echo(double inL, double inR, double *outL, double *outR) {
    uint32_t mask = kEchoFrames - 1, at = R.echoAt & mask, from = (R.echoAt - R.echoDelay) & mask;
    double back[kChannels] = {sg_echo[0][from], sg_echo[1][from]}, fed[kChannels] = {back[1], back[0]};
    for (int c = 0; c < kChannels; c++) {
        R.echoLow[c] += R.echoDamp * (fed[c] - R.echoLow[c]);
        R.echoHigh[c] += R.echoCut * (R.echoLow[c] - R.echoHigh[c]);
        fed[c] = R.echoLow[c] - R.echoHigh[c];
    }
    sg_echo[0][at] = (float)(inL + R.echoFeedback * fed[0]);
    sg_echo[1][at] = (float)(inR + R.echoFeedback * fed[1]);
    R.echoAt++;
    *outL = back[0];
    *outR = back[1];
}

static double combStep(Comb *comb, double in) {
    double out = comb->buffer[comb->at];
    comb->store = (float)(out * 0.75 + comb->store * 0.25);
    if (fabsf(comb->store) < 1e-20f) comb->store = 0;
    comb->buffer[comb->at] = (float)(in + comb->store * 0.95);
    if (++comb->at >= comb->length) comb->at = 0;
    return out;
}

static double passStep(Pass *pass, double in) {
    double held = pass->buffer[pass->at];
    pass->buffer[pass->at] = (float)(in + held * 0.5);
    if (++pass->at >= pass->length) pass->at = 0;
    return held - in;
}

// One frame through the reverb: a large room (a 4 s tail), damped a little.
static void reverb(double inL, double inR, double *outL, double *outR) {
    double in = (inL + inR) * 0.015, out[kChannels] = {0, 0};
    for (int c = 0; c < kChannels; c++) {
        for (int k = 0; k < kCombs; k++) out[c] += combStep(&sg_combs[c][k], in);
        for (int k = 0; k < kPasses; k++) out[c] = passStep(&sg_passes[c][k], out[c]);
    }
    // At Freeverb's own wet level its tail stood 15 dB over the dry song (harness/automix, NOB=1).
    *outL = 0.8 * out[0];
    *outR = 0.8 * out[1];
}

// The mix's length in output frames: the intro, the old song's outro (a preset's second half) and an effect's tail.
static uint64_t mixTotal(const SGAutoMixPlan *p) {
    return (uint64_t)p->introFrames + (p->beatmatched || p->cut || p->preset ? p->outroFrames : 0) + R.tail;
}

static inline float *slot(int channel, uint64_t index) {
    return &sg_ring[channel][index & kMask];
}

static void silence(AudioBufferList *data, UInt32 from, UInt32 to) {
    for (UInt32 b = 0; b < data->mNumberBuffers; b++) {
        if (data->mBuffers[b].mData && to > from) memset((float *)data->mBuffers[b].mData + from, 0, (to - from) * sizeof(float));
    }
}

static bool fits(const AudioBufferList *data, UInt32 frames) {
    if (data->mNumberBuffers != kChannels || frames > kMaxPull) return false;
    for (UInt32 b = 0; b < kChannels; b++) {
        const AudioBuffer *buffer = &data->mBuffers[b];
        if (!buffer->mData || buffer->mNumberChannels != 1 || buffer->mDataByteSize < frames * sizeof(float)) return false;
    }
    return true;
}

static SGAutoMixPhase phase(void) {
    switch (R.mode) {
        case kPass: return SGAutoMixIdle;
        case kAhead: return R.gathering ? SGAutoMixGathering : SGAutoMixHolding;
        case kLookahead: return SGAutoMixLookahead;
        case kMix: return SGAutoMixMixing;
    }
    return SGAutoMixIdle;
}

static void publish(void) {
    int64_t old = (int64_t)R.read, fresh = (int64_t)R.read;
    if (R.mode == kLookahead) fresh = (int64_t)R.boundary;
    if (R.mode == kMix) {
        old = (int64_t)R.deck - R.latency;
        fresh = R.bUnit && !R.handed ? (int64_t)llround(R.bPos) : (int64_t)R.fresh;
    }
    atomic_store_explicit(&sg_pubOld, old, memory_order_relaxed);
    atomic_store_explicit(&sg_pubFresh, fresh, memory_order_relaxed);
    atomic_store_explicit(&sg_pubBoundary, (int64_t)R.boundary, memory_order_relaxed);
    atomic_store_explicit(&sg_pubLead, R.mode == kPass ? 0 : R.write - R.read, memory_order_relaxed);
    // A driver that observes lookahead may now use this boundary and its audible positions.
    atomic_store_explicit(&sg_pubPhase, phase(), memory_order_release);
    double progress = -1;
    if (R.mode == kMix) {
        uint64_t total = mixTotal(&R.plan);
        progress = total ? fmin(1, (double)R.done / total) : 1;
    }
    atomic_store_explicit(&sg_pubProgressBits, bitsOf(progress), memory_order_relaxed);
    atomic_store_explicit(&sg_pubHost, SG_NOW(), memory_order_relaxed);
    atomic_store_explicit(&sg_pubWrite, (int64_t)R.write, memory_order_release);
}

static void toPass(void) {
    R.mode = kPass;
    R.read = R.write;
    R.gathering = R.draining = R.planned = false;
    R.carry = R.aheadCarry = 0;
}

// Whether every frame of the piece just pulled into the ring at `offset` is exactly zero on both channels.
static bool digitalSilence(uint32_t offset, UInt32 count) {
    for (UInt32 i = 0; i < count; i++) {
        if (sg_ring[0][offset + i] != 0 || sg_ring[1][offset + i] != 0) return false;
    }
    return true;
}

// Up to `count` frames from the mixer into the ring. Stops early when Spotify has none of its sound yet (the pull's
// `sounding`). Returns how many went in.
//
// `ahead`: frames pulled before they are needed to play (the gather's extra, the lookahead). Spotify's mixer, pulled
// faster than its decoder or the network keeps up with, hands over silence without marking it: kept, that silence
// played as gaps in the next song (device, 2026-12-03: half a second at the boundary, then the sound dropped out) and
// put its clock off by them, since Spotify's song had not moved on. So ahead the pull goes in small pieces, and a piece
// that is all digital silence is not kept and ends the pull: Spotify is not ready, and the next render tries again.
//
// And a pull ahead makes Spotify decode on this, the render thread, which for a song not downloaded yet can wait
// (device, 2026-12-03: the sound stopped for 0.8 s twice while the next song was pulled 6x). So pulling ahead stops
// once the render has spent a quarter of its own length, and a piece that took over 6 ms puts pulling ahead off for
// half a second: Spotify is fetching, and will have more by then.
// The guard (below): a gather Spotify answers short this many times within this many seconds is given up.
static const double kShortWindow = 20;
enum { kShortsTooMany = 3 };

static UInt32 pullInto(UInt32 count, SGAutoMixPull pull, void *context, OSStatus *status, bool ahead) {
    UInt32 got = 0, silentPieces = 0;
    if (ahead && SG_NOW() < R.quietUntil) return 0;
    while (got < count && *status == noErr) {
        uint64_t pieceStart = SG_NOW();
        if (ahead && pieceStart - R.renderStart > R.budget) break;
        uint32_t offset = (uint32_t)(R.write & kMask);
        UInt32 piece = count - got;
        if (piece > kCapacity - offset) piece = kCapacity - offset;
        if (piece > kMaxPull) piece = kMaxPull;
        if (ahead && piece > 1024) piece = 1024;
        struct { AudioBufferList list; AudioBuffer second; } buffers = {
            {2, {{1, piece * (UInt32)sizeof(float), &sg_ring[0][offset]}}},
            {1, piece * (UInt32)sizeof(float), &sg_ring[1][offset]},
        };
        UInt32 sounding = piece;
        OSStatus result = pull(context, piece, &buffers.list, &sounding);
        if (result != noErr) {
            *status = result;
            break;
        }
        if (sounding > piece) sounding = piece;
        if (ahead && SG_NOW() - pieceStart > 0.006 * ticksPerSecond()) {
            R.quietUntil = SG_NOW() + (uint64_t)(0.5 * ticksPerSecond());
            atomic_fetch_add_explicit(&sg_backoffs, 1, memory_order_relaxed);
            R.trSlow++;
            if (digitalSilence(offset, sounding)) break;
            R.write += sounding;
            got += sounding;
            break;
        }
        if (ahead && sounding && digitalSilence(offset, sounding)) {
            // Dropped, and the pull goes on (within the render's budget, and at most about a second of it): a song that
            // starts on digital silence, as most do, has to be read through it. Waiting a quarter second after each
            // piece crept through it 21 ms at a time, and the lookahead read nothing of the next song in 4 s (device).
            atomic_fetch_add_explicit(&sg_dropped, sounding, memory_order_relaxed);
            if (++silentPieces >= 48) break;
            continue;
        }
        // Spotify's silence can also come after some of its sound in the same piece: only the sound is kept, and
        // pulling ahead waits until Spotify has more (kept, the silence shifted the song's beats, harness/automix).
        if (ahead && sounding > 64) {
            UInt32 end = sounding;
            while (end > 0 && sg_ring[0][offset + end - 1] == 0 && sg_ring[1][offset + end - 1] == 0) end--;
            if (sounding - end >= 64) {
                atomic_fetch_add_explicit(&sg_dropped, sounding - end, memory_order_relaxed);
                R.write += end;
                got += end;
                if (++silentPieces >= 48) break;
                continue;
            }
        }
        R.write += sounding;
        got += sounding;
        if (sounding < piece) {
            // Spotify had less of its sound decoded than asked for: its buffer is running dry. Pulled on ahead, it
            // stalls to fill it again, which is heard as the song pausing (device, 2026-12-03, a 2x gather), so
            // pulling ahead waits a second.
            atomic_fetch_add_explicit(&sg_short, 1, memory_order_relaxed);
            R.trShort++;
            if (pieceStart - R.recentSince > (uint64_t)(kShortWindow * ticksPerSecond())) {
                R.recentSince = pieceStart;
                R.recentShort = 0;
            }
            R.recentShort++;
            if (ahead) R.quietUntil = SG_NOW() + (uint64_t)ticksPerSecond();
            break;
        }
    }
    return got;
}

// `count` frames of the ring from R.read into the output at `at`, pulling first what is not in yet.
static UInt32 playHeld(AudioBufferList *data, UInt32 at, UInt32 count, SGAutoMixPull pull, void *context, OSStatus *status) {
    if (R.write < R.read + count) pullInto((UInt32)(R.read + count - R.write), pull, context, status, false);
    uint64_t held = R.write - R.read;
    UInt32 n = held < count ? (UInt32)held : count;
    for (int c = 0; c < kChannels; c++) {
        float *out = (float *)data->mBuffers[c].mData + at;
        for (UInt32 i = 0; i < n; i++) out[i] = *slot(c, R.read + i);
    }
    R.read += n;
    if (n < count) {
        silence(data, at + n, at + count);
        atomic_fetch_add_explicit(&sg_starved, 1, memory_order_relaxed);
        R.trStarved++;
    }
    return n;
}

#pragma mark - the mix

// The old song's deck reads the ring from R.deck; past the boundary (the new song's frames) it reads silence.
static OSStatus deckSource(void *context, UInt32 frames, AudioBufferList *data) {
    for (UInt32 c = 0; c < data->mNumberBuffers && c < kChannels; c++) {
        float *out = data->mBuffers[c].mData;
        if (!out) continue;
        for (UInt32 i = 0; i < frames; i++) {
            uint64_t index = R.deck + i;
            out[i] = index < R.boundary && index + kCapacity > R.write ? *slot((int)c, index) : 0;
        }
        data->mBuffers[c].mDataByteSize = frames * sizeof(float);
    }
    R.deck += frames;
    return noErr;
}

static void renderDeck(UInt32 frames, float *const lanes[kChannels]) {
    struct { AudioBufferList list; AudioBuffer second; } buffers = {
        {2, {{1, frames * (UInt32)sizeof(float), lanes[0]}}}, {1, frames * (UInt32)sizeof(float), lanes[1]},
    };
    if (R.unit && SGTimePitchRender(R.unit, frames, &buffers.list) == noErr) return;
    if (R.unit) {
        for (int c = 0; c < kChannels; c++) memset(lanes[c], 0, frames * sizeof(float));
        return;
    }
    deckSource(NULL, frames, &buffers.list);
}

// A glide's new song, for its unit: the ring from R.bCursor; silence past what Spotify has handed over.
static OSStatus freshSource(void *context, UInt32 frames, AudioBufferList *data) {
    bool short_ = false;
    for (UInt32 c = 0; c < data->mNumberBuffers && c < kChannels; c++) {
        float *out = data->mBuffers[c].mData;
        if (!out) continue;
        for (UInt32 i = 0; i < frames; i++) {
            uint64_t index = R.bCursor + i;
            bool held = index < R.write && index + kCapacity > R.write;
            if (!held) short_ = true;
            out[i] = held ? *slot((int)c, index) : 0;
        }
        data->mBuffers[c].mDataByteSize = frames * sizeof(float);
    }
    if (short_) atomic_fetch_add_explicit(&sg_starved, 1, memory_order_relaxed);
    R.bCursor += frames;
    return noErr;
}

static void renderFresh(UInt32 frames, float *const lanes[kChannels]) {
    struct { AudioBufferList list; AudioBuffer second; } buffers = {
        {2, {{1, frames * (UInt32)sizeof(float), lanes[0]}}}, {1, frames * (UInt32)sizeof(float), lanes[1]},
    };
    if (SGTimePitchRender(R.bUnit, frames, &buffers.list) != noErr) {
        for (int c = 0; c < kChannels; c++) memset(lanes[c], 0, frames * sizeof(float));
    }
}

static void startMix(void) {
    const SGAutoMixPlan *p = &R.plan;
    SGTimePitch *unit = atomic_load_explicit(&sg_unit, memory_order_acquire);
    R.unit = p->beatmatched && unit && SGTimePitchSampleRate(unit) == R.rate ? unit : NULL;
    R.latency = 0;
    R.deck = p->aStart;
    if (R.unit) {
        SGTimePitchSetFollows(R.unit, false);
        SGTimePitchSetSemitones(R.unit, 0);
        SGTimePitchSetRate(R.unit, 1);
        R.setRate = 1;
        SGTimePitchReset(R.unit);
        // Primed with the frames before the start, so its first frame out is the start's (its latency, about 93 ms).
        R.latency = (uint32_t)lround(SGTimePitchLatency(R.unit) * R.rate);
        if (R.latency > p->aStart) R.latency = (uint32_t)p->aStart;
        R.deck = p->aStart - R.latency;
        float *lanes[kChannels] = {R.scratch[0], R.scratch[1]};
        for (uint32_t left = R.latency; left > 0;) {
            UInt32 n = left < kSGTimePitchMaxFrames ? left : kSGTimePitchMaxFrames;
            renderDeck(n, lanes);
            left -= n;
        }
    }
    R.done = 0;
    R.fresh = p->bStart;
    R.bUnit = NULL;
    R.handed = 0;
    SGTimePitch *bUnit = atomic_load_explicit(&sg_unitB, memory_order_acquire);
    if (p->glide && R.unit && bUnit && SGTimePitchSampleRate(bUnit) == R.rate) {
        // Primed like the old song's, so its first frame out is bStart's.
        R.bUnit = bUnit;
        SGTimePitchSetFollows(bUnit, false);
        SGTimePitchSetSemitones(bUnit, 0);
        SGTimePitchSetRate(bUnit, 1);
        R.setBRate = 1;
        SGTimePitchReset(bUnit);
        R.bLatency = (uint32_t)lround(SGTimePitchLatency(bUnit) * R.rate);
        if (R.bLatency > p->bStart) R.bLatency = (uint32_t)p->bStart;
        R.bCursor = p->bStart - R.bLatency;
        R.bPos = (double)p->bStart;
        float *lanes[kChannels] = {R.scratch[0], R.scratch[1]};
        for (uint32_t left = R.bLatency; left > 0;) {
            UInt32 n = left < kSGTimePitchMaxFrames ? left : kSGTimePitchMaxFrames;
            renderFresh(n, lanes);
            left -= n;
        }
    }
    memset(R.aStages, 0, sizeof R.aStages);
    memset(R.bStages, 0, sizeof R.bStages);
    startEffect(p);
    SGEchoDeckStart(&sg_echoDeck, p);
    R.busGain = 1;
    R.release = 1 - exp(-1 / (0.15 * R.rate));
    R.mode = kMix;
    atomic_fetch_add_explicit(&sg_mixes, 1, memory_order_relaxed);
    atomic_store_explicit(&sg_lastBeatmatched, p->beatmatched, memory_order_relaxed);
}

static double smooth(double x) {
    x = x < 0 ? 0 : x > 1 ? 1 : x;
    return x * x * (3 - 2 * x);
}

// A sweep of a high-pass corner, log-spaced, from `from` Hz to `to` Hz as x goes 0 to 1.
static double sweep(double from, double to, double x) {
    return from * pow(to / from, smooth(x));
}

// The mix at one output frame.
typedef struct {
    double gA, gB;             // each song's gain
    double aCorner, bCorner;   // their high-pass corners, Hz (under 20: none)
    double aLow, bLow;         // their low-pass corners, Hz (0, or 16 kHz and over: none)
    double aQ, bQ;             // and those low-passes' resonance (0: 0.71)
    double aBass, aMid, aHigh; // the old song's three bands, dB (0: as it is)
    double bBass, bMid, bHigh; // the new song's
    double send, wet;          // how much of the old song goes into the effect, and how loud the effect comes back
} Shape;

#pragma mark - Spotify's curves

// Spotify's preset bundle (9.2.4, compiled into its app) draws each curve over the overlap, x from 0 to 1, as segments of
// two points (a line) or four. Four are read here as a cubic Bezier, the middle two its control points: so its "fast"
// steps are S-curves and its Cross Shape the S its name says (an inference; the bundle gives the points, not how they
// join). Values and fractions below are the bundle's, but for the high-passes, whose curves it leaves for Spotify's core
// to make at run time (marked as guesses).
static double bezier(double x, double x1, double x2, double y0, double y1, double y2, double y3) {
    x = x < 0 ? 0 : x > 1 ? 1 : x;
    double lo = 0, hi = 1, t = x;
    for (int i = 0; i < 24; i++) {
        t = (lo + hi) / 2;
        double u = 1 - t, bx = 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t;
        if (bx < x) lo = t;
        else hi = t;
    }
    double u = 1 - t;
    return u * u * u * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y3;
}

// Spotify's fast step, (0, from) (0.5, from) (0.5, to) (1, to), over output frames [start, end].
static double fastStep(double o, double start, double end, double from, double to) {
    if (o <= start) return from;
    if (o >= end) return to;
    return bezier((o - start) / (end - start), 0.5, 0.5, from, from, to, to);
}

// Low Pass Filter in: the corner opens from 120 Hz to 16 kHz over the first half, six segments evenly spaced in x (each
// with its control points a third apart, so read straight off its four values), then the filter is gone. Out is the
// same backwards over the second half.
static const double kLowPassIn[6][4] = {
    {120, 152.62, 197.50, 271.23}, {271.23, 344.96, 446.41, 613.05}, {613.05, 779.69, 1008.99, 1385.64},
    {1385.64, 1762.29, 2280.57, 3131.89}, {3131.89, 3983.22, 5154.65, 7078.86}, {7078.86, 9003.08, 11650.80, 16000},
};

static double bernstein(const double *y, double t, bool backwards) {
    double u = 1 - t, y0 = y[backwards ? 3 : 0], y1 = y[backwards ? 2 : 1], y2 = y[backwards ? 1 : 2], y3 = y[backwards ? 0 : 3];
    return u * u * u * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y3;
}

static double lowPassIn(double x) {
    if (x >= 0.5) return 0;
    double at = fmax(0, x) * 12;
    int k = (int)fmin(5, floor(at));
    return bernstein(kLowPassIn[k], at - k, false);
}

static double lowPassOut(double x) {
    if (x < 0.5) return 0;
    double at = fmin(1, x - 0.5) * 12;
    int k = (int)fmin(5, floor(at));
    return bernstein(kLowPassIn[5 - k], at - k, true);
}

// Their resonance: in, 0.71 rising to 2.5 from 5% to 45% and back by the middle; out, up by 55% and back by 95%.
static double resonanceIn(double x) {
    if (x < 0.05 || x >= 0.5) return M_SQRT1_2;
    return x < 0.45 ? 0.71 + 1.79 * (x - 0.05) / 0.4 : 2.5 - 1.79 * (x - 0.45) / 0.05;
}

static double resonanceOut(double x) {
    if (x < 0.5 || x >= 0.95) return M_SQRT1_2;
    return x < 0.55 ? 0.71 + 1.79 * (x - 0.5) / 0.05 : 2.5 - 1.79 * (x - 0.55) / 0.4;
}

// A corner swept exponentially from `from` to `to` Hz as x goes 0 to 1.
static double glideHz(double from, double to, double x) {
    return from * pow(to / from, fmin(1, fmax(0, x)));
}

// A preset's mix at output frame `o` (SGAutoMixPlan.h's SGAutoMixPreset), with what was set for the pair in place of its
// parts (SGAutoMixVolume, SGAutoMixEQ). The overlap's x runs over the intro and the outro, its middle on the cue when the
// plan is split; the basses change hands in a sixteenth of a bar ending on Rise's end or on the middle (the cue).
static Shape presetShape(const SGAutoMixPlan *p, double o) {
    Shape s = {0};
    double pre = p->introFrames, post = p->outroFrames, total = fmax(1, pre + post), bar = p->barFrames > 0 ? p->barFrames : R.rate * 2;
    double x = p->split ? (o < pre ? 0.5 * o / fmax(pre, 1) : 0.5 + 0.5 * (o - pre) / fmax(post, 1)) : o / total;
    x = fmin(1, fmax(0, x));
    double step = fmax(64, (double)p->stepFrames);
    int preset = p->preset ? p->preset : SGAutoMixPresetBlend;
    double swap = preset == SGAutoMixPresetRise ? total : p->split ? pre : total / 2;
    enum { kFull, kCross, kSlow } volume = kFull;
    enum { kBassOnly, kThreeBands, kNoEQ } eq = kBassOnly;
    enum { kNoFilter, kRiseFilters, kWaveFilters, kMeltFilters, kSweep } filters = kNoFilter;
    switch (preset) {
        case SGAutoMixPresetRise: filters = kRiseFilters; break;
        case SGAutoMixPresetBlend: eq = kThreeBands; break;
        case SGAutoMixPresetWave: filters = kWaveFilters; break;
        case SGAutoMixPresetMelt: volume = kSlow; filters = kMeltFilters; break;
        default: volume = kCross; break;   // Fade, and the fallback
    }
    // A volume set for the pair brings the EQ and filters of the preset Spotify pairs it with (Rise's, Melt's, Fade's)
    // while the EQ is left to AutoMix: a 3 band fade under an S-curve crossfade, say, sank the middle 7 dB (harness).
    if (p->volume == SGAutoMixVolumeRise) {
        if (volume != kFull) { eq = kBassOnly; filters = kRiseFilters; }
        volume = kFull;
    } else if (p->volume == SGAutoMixVolumeFade) {
        volume = kSlow;
        eq = kBassOnly;
        filters = kMeltFilters;
    } else if (p->volume == SGAutoMixVolumeCrossfade || p->volume == SGAutoMixVolumeCut) {
        volume = kCross;
        eq = kBassOnly;
        filters = kNoFilter;
    }
    if (p->eq == SGAutoMixEQBassSwap) { eq = kBassOnly; filters = kNoFilter; }
    else if (p->eq == SGAutoMixEQFilter) { eq = kBassOnly; filters = kSweep; }
    else if (p->eq == SGAutoMixEQFull) { eq = kNoEQ; filters = kNoFilter; }

    switch (filters) {
        case kRiseFilters:
            // Low Pass Filter in on the new song; on the old one a High Pass Filter whose curve the bundle leaves out:
            // a guess, its corner rising from 20 to 300 Hz over the second half, thinning its bass toward the swap.
            s.bLow = lowPassIn(x);
            s.bQ = resonanceIn(x);
            s.aCorner = x > 0.5 ? glideHz(20, 300, (x - 0.5) / 0.5) : 0;
            break;
        case kWaveFilters:
            s.bLow = lowPassIn(x);
            s.bQ = resonanceIn(x);
            s.aLow = lowPassOut(x);
            s.aQ = resonanceOut(x);
            break;
        case kMeltFilters:
            // High Pass Filter in and out, the bundle's curves left out: guesses, the new song's corner falling from 1 kHz
            // to 20 Hz over the first half, the old one's rising from 20 Hz to 1 kHz over the second.
            s.bCorner = x < 0.5 ? glideHz(1000, 20, x / 0.5) : 0;
            s.aCorner = x > 0.5 ? glideHz(20, 1000, (x - 0.5) / 0.5) : 0;
            break;
        case kSweep:
            // Filter Sweep set for the pair: the old song thinned by a high-pass rising to 1.5 kHz over the whole overlap,
            // the new one opened by Spotify's low-pass.
            s.bLow = lowPassIn(x);
            s.bQ = resonanceIn(x);
            s.aCorner = glideHz(18, 1500, x);
            break;
        case kNoFilter:
            break;
    }
    // Beat-matched without a glide, the old song's tempo moves to the new one's over the ramp (a bar at most), and heard
    // meanwhile the new song's drums would flam against it: it comes in once the ramp is done, over half a bar.
    double ramp = p->beatmatched && !p->glide ? fmin(p->rampFrames, pre / 2) : 0;
    bool eased = filters != kNoFilter || eq == kThreeBands;
    switch (volume) {
        case kFull:
            // Fast at End and Fast at Start: both full, the old song gone in the overlap's last sixteenth of a bar. The new
            // one is there at once (over a sixty-fourth of a bar) only under a filter or the 3 band fade that ease it in;
            // with neither it rises over the first half (Slow).
            s.gA = fastStep(o, total - step, total, 1, 0);
            s.gB = eased ? fastStep(o, ramp, ramp + step / 4, 0, 1) : fmin(1, x / 0.5);
            break;
        case kCross:
            s.gA = bezier(x, 0.6, 0.6, 1, 1, 0, 0);
            s.gB = bezier(x, 0.4, 0.4, 0, 0, 1, 1);
            break;
        case kSlow:
            s.gA = x < 0.5 ? 1 : 1 - (x - 0.5) / 0.5;
            s.gB = fmin(1, x / 0.5);
            break;
    }
    if (ramp > 0 && !(volume == kFull && eased)) s.gB *= sin(fmin(1, fmax(0, (o - ramp) / (bar / 2))) * M_PI_2);
    if (eq != kNoEQ) {
        // Bass Fast: 0 to -20 dB on the old song and -20 to 0 on the new, together.
        s.aBass = fastStep(o, swap - step, swap, 0, -20);
        s.bBass = fastStep(o, swap - step, swap, -20, 0);
    }
    if (eq == kThreeBands) {
        // 3 band fade: the mids cross (0 and -12 dB) as an S over the whole overlap, the highs over the first half.
        s.aMid = bezier(x, 0.5, 0.5, 0, 0, -12, -12);
        s.bMid = bezier(x, 0.5, 0.5, -12, -12, 0, 0);
        s.aHigh = x < 0.5 ? bezier(2 * x, 0.5, 0.5, 0, 0, -12, -12) : -12;
        s.bHigh = x < 0.5 ? bezier(2 * x, 0.5, 0.5, -12, -12, 0, 0) : 0;
    }
    if (p->effect != SGAutoMixEffectNone) {
        // An effect set for the pair: the old song goes into it over its last bar, and it rings on past the overlap.
        double from = fmax(0, total - bar), closing = fmin(1.5 * R.rate, (double)R.tail), whole = (double)mixTotal(p);
        s.send = smooth((o - from) / fmax(1, total - from));
        s.wet = closing > 0 ? 1 - smooth((o - (whole - closing)) / closing) : 1;
    }
    return s;
}

// The mix at output frame `o`, by the plan and how it was set to sound (SGAutoMixPlan.h's styles; 0: the preset's).
static Shape schedule(const SGAutoMixPlan *p, double o) {
    if (!p->cut) return presetShape(p, o);
    Shape s = {0};
    double intro = p->introFrames, outro = p->outroFrames, bar = p->barFrames > 0 ? p->barFrames : 1, beat = bar / 4;
    bool effect = p->effect != SGAutoMixEffectNone;
    // With an effect the old song's dry sound goes over a beat after the cue, and the effect rings on through the tail.
    double fade = outro > 0 ? (effect ? fmin(outro, beat) : outro) : 1;
    if (effect) {
        double total = (double)mixTotal(p), closing = fmin(1.5 * R.rate, (double)R.tail);
        // A cut's intro is the old song's last beat: all of it goes in (opened over 20 ms, so the echo's first repeat
        // starts on its hit, not halfway into it).
        s.send = smooth(o / fmax(1, fmin(intro, 0.02 * R.rate)));
        s.wet = closing > 0 ? 1 - smooth((o - (total - closing)) / closing) : 1;
    }
    // A cut, only when set for the pair: over the beat before the downbeat the old song's bass is swept out; on it the new
    // song comes in whole and the old song's tail goes, thinning as it does (400 Hz to 1.2 kHz) so its drums do not knock
    // against the new ones. Eased (a cut set with another volume, SGAutoMixPlanStyle; none is planned now), the old
    // song's dry sound is gone by the downbeat, its effect taking its place there, and the new song rises from silence on
    // the downbeat over half a bar (0.5 to 1.2 s), its bass swept in under a high-pass as it does (with Filter Sweep, its
    // top opened by a low-pass).
    if (p->eq != SGAutoMixEQFull) {
        s.aCorner = o < intro ? sweep(18, 400, o / (intro > 0 ? intro : 1)) : sweep(400, 1200, (o - intro) / fade);
    }
    if (!p->eased) {
        s.gA = o < intro ? 1 : cos(fmin(1, (o - intro) / fade) * M_PI_2);
        s.gB = o < intro ? 0 : 1;
        return s;
    }
    double go = fmax(1, fmin(0.08 * R.rate, intro / 8));
    s.gA = cos(fmin(1, fmax(0, o - (intro - go)) / go) * M_PI_2);
    // Within the mix, which an effect's tail makes seconds long: past its end the new song plays on at 1.
    double room = (double)mixTotal(p) - intro;
    double rise = fmax(1, fmin(fmin(fmax(bar / 2, 0.5 * R.rate), 1.2 * R.rate), room));
    double x = o < intro ? 0 : fmin(1, (o - intro) / rise);
    s.gB = sin(x * M_PI_2);
    if (p->eq == SGAutoMixEQFilter) s.bLow = x < 1 ? sweep(350, 18000, x) : 0;
    else if (p->eq != SGAutoMixEQFull) s.bCorner = sweep(220, 18, x);
    return s;
}

// How much of a song is heard, roughly: its gain and what its bands and filters let through (the bass taken as half a
// song's power, the mids 35% and the highs 15%), for the bus trim.
static double presence(double gain, double bass, double mid, double high, double highPass, double lowPass) {
    double l = pow(10, bass / 20), m = pow(10, mid / 20), h = pow(10, high / 20);
    if (lowPass > 0 && lowPass < 16000) {
        l *= fmin(1, lowPass / 200);
        m *= fmin(1, fmax(0, log(lowPass / 200) / log(12.5)));
        h *= fmin(1, fmax(0, log(lowPass / 2500) / log(6.4)));
    }
    if (highPass >= 20) {
        l *= fmin(1, fmax(0, 1 - log(highPass / 40) / log(5)));
        m *= fmin(1, fmax(0, 1 - log(highPass / 250) / log(10)));
    }
    return gain * sqrt(0.5 * l * l + 0.35 * m * m + 0.15 * h * h);
}

// Two songs at once are louder than either: the sum is brought down by its power (each song's presence squared,
// summed), three quarters of the way. A cut's gains are taken as they are.
static double busTrim(const SGAutoMixPlan *p, const Shape *s) {
    double a = p->cut ? s->gA : presence(s->gA, s->aBass, s->aMid, s->aHigh, s->aCorner, s->aLow);
    double b = p->cut ? s->gB : presence(s->gB, s->bBass, s->bMid, s->bHigh, s->bCorner, s->bLow);
    return pow(fmax(1, a * a + b * b), -0.375);
}

// One of a deck's filters over `n` frames: made again when what it is set to moves, its memory cleared while it is off
// (each comes on near where it does nothing: a corner at 20 Hz or 16 kHz, a band at 0 dB).
static void runStage(Stage *stage, StageKind kind, double p1, double p2, float *const lanes[kChannels], UInt32 n) {
    bool on = kind == kHighPass ? p1 >= 20 : kind == kLowPass ? p1 > 0 && p1 < 16000 : fabs(p1) > 0.05;
    if (!on) {
        if (stage->on) memset(stage, 0, sizeof *stage);
        return;
    }
    double tolerance = kind == kHighPass || kind == kLowPass ? 0.5 : 0.02;
    if (!stage->on || fabs(p1 - stage->p1) > tolerance || fabs(p2 - stage->p2) > 0.005) {
        switch (kind) {
            case kHighPass: stage->q = highPass(R.rate, p1); break;
            case kLowPass: stage->q = lowPass(R.rate, p1, p2 > 0 ? p2 : M_SQRT1_2); break;
            case kBass: stage->q = shelf(R.rate, 200, p1, true); break;
            case kMids: stage->q = bell(R.rate, 700, 0.55, p1); break;
            default: stage->q = shelf(R.rate, 2500, p1, false); break;
        }
        stage->p1 = p1;
        stage->p2 = p2;
        if (!stage->on && kind != kHighPass && n) {
            // Switched on mid-song: the memory as if the first sample had been held, so the filter starts where the sound
            // is. Empty, a low-pass near 16 kHz starts at about half the signal for a sample, a click on every Wave.
            // Not the high-pass, which settles at 0 for a held sample: switched on at 20 Hz it passes the sound as it is.
            double dc = 1 + stage->q.a1 + stage->q.a2;
            double gain = fabs(dc) > 1e-9 ? (stage->q.b0 + stage->q.b1 + stage->q.b2) / dc : 1;
            for (int c = 0; c < kChannels; c++) {
                double x = lanes[c][0], y = gain * x;
                stage->m[c].z1 = y - stage->q.b0 * x;
                stage->m[c].z2 = stage->q.b2 * x - stage->q.a2 * y;
            }
        }
        stage->on = true;
    }
    for (int c = 0; c < kChannels; c++) filter(&stage->q, &stage->m[c], lanes[c], n);
}

// `count` frames of the mix into the output at `at`; returns how many it made before the mix was over.
static UInt32 renderMix(AudioBufferList *data, UInt32 at, UInt32 count, SGAutoMixPull pull, void *context, OSStatus *status) {
    const SGAutoMixPlan *p = &R.plan;
    uint64_t total = mixTotal(p);
    // What the new song may need this render: a glide's unit reads up to 1.16x and a little ahead, and over the
    // handover both it and the ring's cursor read.
    uint64_t cursor = R.bUnit && (!R.handed || R.bCursor > R.fresh) ? R.bCursor : R.fresh;
    uint64_t needed = cursor + 2 * (uint64_t)count;
    if (R.write < needed) pullInto((UInt32)(needed - R.write), pull, context, status, false);
    UInt32 made = 0;
    while (made < count && R.done < total) {
        UInt32 n = count - made;
        if (n > kStep) n = kStep;
        if (n > total - R.done) n = (UInt32)(total - R.done);
        double middle = R.done + n / 2.0;
        if (R.unit && p->beatmatched) {
            // Set only when it moves: Apple's unit takes each set as a change, and setting it 190 times a second, the
            // same value over and over once the ramp was done, is the likeliest cause of a choppy mix (device).
            double rate = middle < p->rampFrames ? 1 + (p->aRate - 1) * middle / p->rampFrames : p->aRate;
            if (fabs(rate - R.setRate) > 0.002 || (rate == p->aRate && R.setRate != p->aRate)) {
                SGTimePitchSetRate(R.unit, (float)rate);
                R.setRate = rate;
            }
            // A glide's new song: the old one's rate over s, so their beats go by together; 1 once the ramp is done.
            if (R.bUnit && !R.handed) {
                double bRate = rate / p->aRate;
                if (fabs(bRate - R.setBRate) > 0.002 || (bRate == 1 && R.setBRate != 1)) {
                    SGTimePitchSetRate(R.bUnit, (float)bRate);
                    R.setBRate = bRate;
                }
            }
        }
        float *aLanes[kChannels] = {R.a[0], R.a[1]};
        renderDeck(n, aLanes);
        if (R.unit && R.done < kEnter) {
            // As the mix starts the old song goes from the ring to its unit over kEnter frames: the unit's sound is not the
            // ring's sample for sample (its phases are its own), and switched at once it clicked. Its rate is 1 here.
            for (int c = 0; c < kChannels; c++) {
                for (UInt32 i = 0; i < n && R.done + i < kEnter; i++) {
                    uint64_t index = p->aStart + R.done + i;
                    if (index >= R.boundary || index + kCapacity <= R.write) continue;
                    double w = (double)(R.done + i) / kEnter;
                    R.a[c][i] = (float)(*slot(c, index) * (1 - w) + R.a[c][i] * w);
                }
            }
        }
        if (R.bUnit && !R.handed && R.done >= p->introFrames && R.setBRate == 1) {
            // Past the cue at 1x: from here the new song comes from the ring, where its unit has got to.
            R.fresh = (uint64_t)llround(R.bPos);
            R.handed = 1;
        }
        float *bLanes[kChannels] = {R.b[0], R.b[1]};
        if (R.bUnit && R.handed < kHandover) {
            renderFresh(n, bLanes);
            R.bPos += R.setBRate * n;
        }
        if (!R.bUnit || R.handed) {
            // From the ring; over the handover faded in against the unit's (a few ms apart at most).
            UInt32 fromFresh = R.write > R.fresh ? (R.write - R.fresh < n ? (UInt32)(R.write - R.fresh) : n) : 0;
            for (int c = 0; c < kChannels; c++) {
                for (UInt32 i = 0; i < n; i++) {
                    float ring = i < fromFresh ? *slot(c, R.fresh + i) : 0;
                    if (R.bUnit && R.handed < kHandover) {
                        double w = fmin(1, (double)(R.handed - 1 + i) / kHandover);
                        R.b[c][i] = (float)(R.b[c][i] * (1 - w) + ring * w);
                    } else {
                        R.b[c][i] = ring;
                    }
                }
            }
            if (fromFresh < n) atomic_fetch_add_explicit(&sg_starved, 1, memory_order_relaxed);
            R.fresh += fromFresh;
            if (R.bUnit) {
                R.handed += n;
                if (R.handed >= kHandover) R.bUnit = NULL;
            }
        }
        if (sg_echoDeck.move != SGEchoClean) {
            for (UInt32 i = 0; i < n; i++)
                SGEchoDeckFrame(&sg_echoDeck, R.done + i, &R.a[0][i], &R.a[1][i]);
        }
        // The filters every 64 frames, at the middle of each; the gains at the step's start and end, and slid between them
        // frame by frame (set once a step, a fade went by in 256 frame stairs).
        for (UInt32 from = 0; from < n; from += 64) {
            UInt32 len = n - from < 64 ? n - from : 64;
            Shape mid = schedule(p, R.done + from + len / 2.0);
            float *aAt[kChannels] = {R.a[0] + from, R.a[1] + from}, *bAt[kChannels] = {R.b[0] + from, R.b[1] + from};
            runStage(&R.aStages[kBass], kBass, mid.aBass, 0, aAt, len);
            runStage(&R.aStages[kMids], kMids, mid.aMid, 0, aAt, len);
            runStage(&R.aStages[kHighs], kHighs, mid.aHigh, 0, aAt, len);
            runStage(&R.aStages[kHighPass], kHighPass, mid.aCorner, 0, aAt, len);
            runStage(&R.aStages[kLowPass], kLowPass, mid.aLow, mid.aQ, aAt, len);
            runStage(&R.bStages[kBass], kBass, mid.bBass, 0, bAt, len);
            runStage(&R.bStages[kMids], kMids, mid.bMid, 0, bAt, len);
            runStage(&R.bStages[kHighs], kHighs, mid.bHigh, 0, bAt, len);
            runStage(&R.bStages[kHighPass], kHighPass, mid.bCorner, 0, bAt, len);
            runStage(&R.bStages[kLowPass], kLowPass, mid.bLow, mid.bQ, bAt, len);
        }
        Shape s0 = schedule(p, (double)R.done), s1 = schedule(p, (double)(R.done + n));
        double trim0 = busTrim(p, &s0), trim1 = busTrim(p, &s1);
        // The sum, under a limiter that takes a peak at once and lets go over 150 ms: no frame over the ceiling, and the
        // gain moving smoothly between peaks. (It was a soft clip from 0.85 on each frame, which two loud songs at once
        // drove all through the overlap: heard as grit.)
        float *left = (float *)data->mBuffers[0].mData + at + made, *right = (float *)data->mBuffers[1].mData + at + made;
        uint64_t limited = 0;
        for (UInt32 i = 0; i < n; i++) {
            double t = (i + 0.5) / n, trim = trim0 + (trim1 - trim0) * t;
            double dryA = s0.gA + (s1.gA - s0.gA) * t, ga = trim * dryA, gb = trim * (s0.gB + (s1.gB - s0.gB) * t);
            double l = ga * R.a[0][i] + gb * R.b[0][i], r = ga * R.a[1][i] + gb * R.b[1][i];
            if (p->effect) {
                // The old song as it is heard, into the effect; what comes back over both.
                double send = dryA * (s0.send + (s1.send - s0.send) * t), wet = s0.wet + (s1.wet - s0.wet) * t, wl, wr;
                if (p->effect == SGAutoMixEffectEcho) {
                    echo(send * R.a[0][i], send * R.a[1][i], &wl, &wr);
                    // A cut's first repeat is the old song's whole last beat, on the downbeat: 3 dB under it.
                    wet *= p->cut ? 0.7 : 0.85;
                } else {
                    reverb(send * R.a[0][i], send * R.a[1][i], &wl, &wr);
                }
                l += wet * wl;
                r += wet * wr;
            }
            double peak = fmax(fabs(l), fabs(r)), most = peak > kCeiling ? kCeiling / peak : 1;
            R.busGain = fmin(most, R.busGain + (1 - R.busGain) * R.release);
            if (R.busGain < 0.891) limited++;
            left[i] = (float)(l * R.busGain);
            right[i] = (float)(r * R.busGain);
        }
        if (limited) atomic_fetch_add_explicit(&sg_limited, limited, memory_order_relaxed);
        R.done += n;
        made += n;
    }
    if (R.done >= total) {
        // The old song is over: the new one plays on from the ring, and what is held of it drains. A glide's new song
        // not yet handed over (a mix that ends at its cue) goes on from where its unit got to.
        if (R.bUnit && !R.handed) R.fresh = (uint64_t)llround(R.bPos);
        R.bUnit = NULL;
        R.mode = kAhead;
        R.read = R.fresh;
        R.gathering = false;
        R.draining = true;
    }
    return made;
}

#pragma mark - giving a blend up

// Gentle: the least of the new song read before its first short pull for the blend to go on, and the least held of the
// old one. The plan wants 6 s of the new song (AutoMixEngine.x, waitForLookahead); 12 s held leaves a few for that.
static const double kGentleRead = 6, kGentleHeld = 12;

// The blend of this transition given up: nothing more is pulled ahead and a plan not started yet is dropped. What is
// held plays out into what Spotify hands over next, gapless (the lookahead's no-plan path, then the drain), and the
// stage passes the sound on as it is once it is all played. A mix already playing finishes first.
static void giveUp(void) {
    R.gaveUp = true;
    if (R.mode == kAhead) {
        R.gathering = false;
        R.draining = true;
    } else if (R.mode == kLookahead) {
        R.aheadCap = R.write > R.boundary ? R.write - R.boundary : 0;
        R.planned = false;
    }
}

// After each render of a gather or a lookahead: whether Spotify has handed over too little for the blend to go on.
//
// On any network: a render the ring ran out on (a gap was heard: Spotify had nothing, and the engine nothing held), or
// a gather Spotify answers short again and again (each is followed by a second without pulling ahead; three in 20 s
// means the gather is what keeps its buffer dry). The lookahead's short pulls are left alone there: Spotify fetches a
// new song at about 1.25x, so pulled at 4x it runs short as a matter of course while the old song's end plays.
static void guard(void) {
    bool gather = R.mode == kAhead && R.gathering, lookahead = R.mode == kLookahead;
    if (R.gaveUp || !(gather || lookahead)) return;
    int why = SGAutoMixKept;
    bool gentle = atomic_load_explicit(&sg_gentle, memory_order_relaxed);
    if (R.trStarved) why = SGAutoMixGaveUpStarved;
    else if (gather && !gentle && R.recentShort >= kShortsTooMany) why = SGAutoMixGaveUpShort;
    // A slow pull of the new song's first frames can be its decoder starting, so the lookahead goes by short ones only.
    else if (gentle && (R.trShort || (gather && R.trSlow))) {
        // Gentle: Spotify answered a pull short (or, in the gather, slowly), so what it had ready is read. Nothing more
        // is pulled ahead: the lead (or the new song's read) stays as it is, when there is enough of it for a blend;
        // else the blend goes.
        R.trShort = R.trSlow = 0;
        if (gather && !R.capped && R.write - R.read >= (uint64_t)(kGentleHeld * R.rate)) {
            R.capped = true;
            R.leadCap = R.write - R.read;
        } else if (lookahead && !R.capped && R.write - R.boundary >= (uint64_t)(kGentleRead * R.rate)) {
            R.capped = true;
            R.aheadCap = R.write - R.boundary;
        } else {
            why = SGAutoMixGaveUpUnbuffered;
        }
    }
    if (why == SGAutoMixKept) return;
    int open = kOpen;
    if (!atomic_compare_exchange_strong(&sg_guard, &open, why)) return;
    giveUp();
}

#pragma mark - the stage

static OSStatus passOn(UInt32 frames, AudioBufferList *data, UInt32 *sounding, SGAutoMixPull pull, void *context) {
    OSStatus status = pull(context, frames, data, sounding);
    R.write += sounding ? *sounding : frames;
    R.read = R.write;
    publish();
    return status;
}

OSStatus SGAutoMixEngineStage(UInt32 frames, AudioBufferList *data, UInt32 *sounding, SGAutoMixPull pull, void *context) {
    if (!atomic_load_explicit(&sg_ready, memory_order_acquire)) return pull(context, frames, data, sounding);
    R.renderStart = SG_NOW();
    R.budget = R.rate > 0 ? (uint64_t)(0.25 * frames / R.rate * ticksPerSecond()) : 0;

    uint64_t seq = atomic_load_explicit(&sg_formatSeq, memory_order_acquire);
    if (seq != R.formatSeen) {
        R.formatSeen = seq;
        R.rate = valueOf(atomic_load(&sg_rateBits));
        toPass();
    }
    seq = atomic_load_explicit(&sg_flushSeq, memory_order_acquire);
    if (seq != R.flushSeen) {
        R.flushSeen = seq;
        toPass();
    }
    if (!atomic_load_explicit(&sg_takes, memory_order_relaxed) || R.rate <= 0 || !fits(data, frames)) {
        if (R.mode != kPass) toPass();
        return passOn(frames, data, sounding, pull, context);
    }

    seq = atomic_load_explicit(&sg_gatherSeq, memory_order_acquire);
    if (seq != R.gatherSeen) {
        R.gatherSeen = seq;
        if (R.mode == kPass || R.mode == kAhead) {
            R.gathering = true;
            R.draining = false;
            R.ratio = valueOf(atomic_load(&sg_ratioBits));
            double cap = valueOf(atomic_load(&sg_leadBits)) * R.rate, most = kCapacity / 2;
            R.leadCap = (uint64_t)(cap < most ? cap : most);
            R.trShort = R.trSlow = R.trStarved = R.recentShort = 0;
            R.gaveUp = R.capped = false;
            if (R.mode == kPass) {
                R.mode = kAhead;
                R.read = R.write;
            }
        }
    }
    seq = atomic_load_explicit(&sg_boundarySeq, memory_order_acquire);
    if (seq != R.boundarySeen) {
        R.boundarySeen = seq;
        if (R.mode == kAhead && R.gathering) {
            int64_t index = atomic_load(&sg_boundaryRequest);
            R.boundary = index < (int64_t)R.read ? R.read : index > (int64_t)R.write ? R.write : (uint64_t)index;
            R.gathering = false;
            R.planned = false;
            R.aheadRatio = valueOf(atomic_load(&sg_aheadRatioBits));
            R.aheadCap = (uint64_t)(valueOf(atomic_load(&sg_aheadBits)) * R.rate);
            R.aheadCarry = 0;
            R.mode = kLookahead;
            R.trShort = R.trSlow = R.trStarved = R.recentShort = 0;
            R.capped = false;
        }
    }
    seq = atomic_load_explicit(&sg_planSeq, memory_order_acquire);
    if (seq != R.planSeen) {
        R.planSeen = seq;
        SGAutoMixPlan plan = sg_planRequest;
        // A glide needs both units at this rate: one song moving alone would take their beats apart.
        SGTimePitch *a = atomic_load_explicit(&sg_unit, memory_order_acquire), *b = atomic_load_explicit(&sg_unitB, memory_order_acquire);
        bool units = !plan.glide || (a && b && SGTimePitchSampleRate(a) == R.rate && SGTimePitchSampleRate(b) == R.rate);
        if (R.mode == kLookahead && !R.gaveUp && units && plan.aStart >= R.read && plan.bStart >= R.boundary && plan.aStart < R.boundary) {
            R.plan = plan;
            R.planned = true;
        } else {
            atomic_fetch_add_explicit(&sg_refused, 1, memory_order_relaxed);
        }
    }

    // Given up from another thread (SGAutoMixEngineRelease).
    if (!R.gaveUp && R.mode != kPass && atomic_load_explicit(&sg_guard, memory_order_relaxed) > kCommitted) giveUp();

    if (R.mode == kPass) return passOn(frames, data, sounding, pull, context);
    if (atomic_load_explicit(&sg_hold, memory_order_relaxed)) {
        // Paused with something held: nothing plays and nothing is pulled, so it is all there on resume.
        atomic_fetch_add_explicit(&sg_heldRenders, 1, memory_order_relaxed);
        silence(data, 0, frames);
        if (sounding) *sounding = 0;
        publish();
        return noErr;
    }

    OSStatus status = noErr;
    UInt32 made = 0;
    bool mixing = R.mode == kMix;
    if (R.mode == kLookahead) {
        // The new song, pulled ahead as fast as asked, as far as asked and as the ring has room for.
        uint64_t ahead = R.write - R.boundary, room = kCapacity - kSlack - (R.write - R.read);
        double extra = frames * (1 + R.aheadRatio) + R.aheadCarry;
        uint64_t want = (uint64_t)extra;
        R.aheadCarry = extra - (double)want;
        if (ahead + want > R.aheadCap) want = R.aheadCap > ahead ? R.aheadCap - ahead : 0;
        if (want > room) want = room;
        if (want && !atomic_load_explicit(&sg_aheadPaused, memory_order_relaxed)) pullInto((UInt32)want, pull, context, &status, true);
        if (R.planned) {
            UInt32 first = R.plan.aStart > R.read ? (UInt32)fmin(frames, (double)(R.plan.aStart - R.read)) : 0;
            if (first) made += playHeld(data, 0, first, pull, context, &status);
            if (R.read == R.plan.aStart) {
                startMix();
                made += renderMix(data, made, frames - made, pull, context, &status);
            }
        } else {
            // No plan yet: the old song's end plays on; past the boundary the new song follows it, gapless.
            made += playHeld(data, 0, frames, pull, context, &status);
            if (R.read >= R.boundary) {
                R.mode = kAhead;
                R.draining = true;
            }
        }
    } else if (R.mode == kMix) {
        made += renderMix(data, 0, frames, pull, context, &status);
    }
    if (made < frames && R.mode == kAhead) {
        // Every render takes as much as it plays (1x), more while gathering, half while draining what is held.
        UInt32 want = frames - made;
        uint64_t due = want, more = 0;
        if (R.gathering) {
            uint64_t lead = R.write - R.read;
            double extra = frames * R.ratio + R.carry;
            more = (uint64_t)extra;
            R.carry = extra - (double)more;
            if (lead >= R.leadCap) more = 0;
            else if (lead + more > R.leadCap) more = R.leadCap - lead;
        } else if (R.draining && R.write - R.read > want) {
            due = (want + 1) / 2;
        }
        // With two renders' worth held, Spotify's sound is screened like a pull ahead: when it runs dry it hands over
        // silence it does not mark, which kept, played as a stop. Device, 2026-12-03: 0.8 s of it every 8.6 s, each time
        // the gather got ahead of the chunk Spotify was fetching. What is held plays meanwhile, and Spotify catches up.
        bool held = R.write - R.read >= 2 * (uint64_t)want;
        if (status == noErr && due) pullInto((UInt32)due, pull, context, &status, held);
        if (status == noErr && more) pullInto((UInt32)more, pull, context, &status, true);
        made += playHeld(data, made, want, pull, context, &status);
        if (!R.gathering && R.write == R.read) toPass();
    }
    if (made < frames) silence(data, made, frames);
    guard();
    if (mixing || R.mode == kMix) {
        // How long the render took, of the time it plays for: at 1 or over, the output ran dry and the mix stuttered.
        double share = (double)(SG_NOW() - R.renderStart) / (frames / R.rate * ticksPerSecond());
        if (share > valueOf(atomic_load_explicit(&sg_slowestBits, memory_order_relaxed))) {
            atomic_store_explicit(&sg_slowestBits, bitsOf(share), memory_order_relaxed);
        }
    }
    // A render the engine made silent while it holds something is a stop the listener hears: counted, for the log.
    if (R.mode != kPass) {
        float peak = 0;
        const float *left = data->mBuffers[0].mData;
        for (UInt32 i = 0; i < frames; i += 8) peak = fmaxf(peak, fabsf(left[i]));
        if (peak < 1e-4f) atomic_fetch_add_explicit(&sg_silentRenders, 1, memory_order_relaxed);
    }
    if (sounding) *sounding = made;
    publish();
    return status;
}

#pragma mark - other threads

bool SGAutoMixEngineSetUp(void) {
    if (atomic_load(&sg_ready)) return true;
    for (int c = 0; c < kChannels; c++) {
        if (!sg_ring[c]) sg_ring[c] = calloc(kCapacity, sizeof(float));
        if (!sg_ring[c]) return false;
    }
    atomic_store_explicit(&sg_ready, true, memory_order_release);
    return true;
}

bool SGAutoMixEngineIsSetUp(void) { return atomic_load(&sg_ready); }
uint64_t SGAutoMixEngineCapacity(void) { return kCapacity - kSlack; }

static OSStatus unitSource(void *context, UInt32 frames, AudioBufferList *data) {
    return deckSource(context, frames, data);
}

static OSStatus unitBSource(void *context, UInt32 frames, AudioBufferList *data) {
    return freshSource(context, frames, data);
}

void SGAutoMixEngineMakeStretch(double sampleRate) {
    if (sampleRate <= 0) return;
    SGTimePitch *unit = atomic_load(&sg_unit);
    // A unit for another rate is left made (the render thread may be in it) and a new one made: rates change rarely,
    // a local file at 48 kHz among streams at 44.1, say.
    if (!unit || SGTimePitchSampleRate(unit) != sampleRate) {
        SGTimePitch *made = SGTimePitchCreate(sampleRate, kChannels, unitSource, NULL);
        if (made) atomic_store_explicit(&sg_unit, made, memory_order_release);
    }
    SGTimePitch *unitB = atomic_load(&sg_unitB);
    if (!unitB || SGTimePitchSampleRate(unitB) != sampleRate) {
        SGTimePitch *made = SGTimePitchCreate(sampleRate, kChannels, unitBSource, NULL);
        if (made) atomic_store_explicit(&sg_unitB, made, memory_order_release);
    }
}

void SGAutoMixEngineSetFormat(double sampleRate, bool takes) {
    atomic_store(&sg_rateBits, bitsOf(takes ? sampleRate : 0));
    atomic_store(&sg_takes, takes && sampleRate > 0);
    atomic_fetch_add_explicit(&sg_formatSeq, 1, memory_order_release);
}

double SGAutoMixEngineRate(void) {
    return atomic_load(&sg_takes) ? valueOf(atomic_load(&sg_rateBits)) : 0;
}

bool SGAutoMixEngineCanStretch(void) {
    SGTimePitch *unit = atomic_load(&sg_unit);
    return unit && SGTimePitchSampleRate(unit) == SGAutoMixEngineRate();
}

bool SGAutoMixEngineCanGlide(void) {
    SGTimePitch *unit = atomic_load(&sg_unitB);
    return SGAutoMixEngineCanStretch() && unit && SGTimePitchSampleRate(unit) == SGAutoMixEngineRate();
}

void SGAutoMixEngineGather(double ratio, double leadSeconds) {
    atomic_store(&sg_guard, kOpen);
    atomic_store(&sg_ratioBits, bitsOf(ratio));
    atomic_store(&sg_leadBits, bitsOf(leadSeconds));
    atomic_fetch_add_explicit(&sg_gatherSeq, 1, memory_order_release);
}

void SGAutoMixEngineBoundary(int64_t index, double ratio, double aheadSeconds) {
    atomic_store(&sg_boundaryRequest, index < 0 ? 0 : index);
    atomic_store(&sg_aheadRatioBits, bitsOf(ratio));
    atomic_store(&sg_aheadBits, bitsOf(aheadSeconds));
    atomic_fetch_add_explicit(&sg_boundarySeq, 1, memory_order_release);
}

void SGAutoMixEngineSubmitPlan(const SGAutoMixPlan *plan) {
    sg_planRequest = *plan;
    atomic_fetch_add_explicit(&sg_planSeq, 1, memory_order_release);
}

void SGAutoMixEngineFlush(void) {
    atomic_store(&sg_aheadPaused, false);
    atomic_store(&sg_guard, kOpen);
    atomic_fetch_add_explicit(&sg_flushSeq, 1, memory_order_release);
}
void SGAutoMixEngineSetHold(bool hold) { atomic_store(&sg_hold, hold); }
void SGAutoMixEngineSetGentle(bool gentle) { atomic_store(&sg_gentle, gentle); }

bool SGAutoMixEngineCommit(void) {
    int open = kOpen;
    return atomic_compare_exchange_strong(&sg_guard, &open, kCommitted) || open == kCommitted;
}

void SGAutoMixEngineGiveUp(SGAutoMixGiveUp why) {
    if (why <= kCommitted) return;
    int guard = atomic_load(&sg_guard);
    while (guard <= kCommitted && !atomic_compare_exchange_weak(&sg_guard, &guard, why)) {
    }
}

void SGAutoMixEngineRelease(void) {
    SGAutoMixEngineGiveUp(SGAutoMixGaveUpReleased);
}

SGAutoMixGiveUp SGAutoMixEngineGivenUp(void) {
    int guard = atomic_load(&sg_guard);
    return guard > kCommitted ? (SGAutoMixGiveUp)guard : SGAutoMixKept;
}
void SGAutoMixEngineSetLookaheadPaused(bool paused) { atomic_store(&sg_aheadPaused, paused); }

bool SGAutoMixEngineCopyMono(uint64_t from, uint32_t count, float *mono) {
    uint64_t write = (uint64_t)atomic_load_explicit(&sg_pubWrite, memory_order_acquire);
    if (!mono || !atomic_load(&sg_ready) || from > write || count > write - from || write - from > kCapacity - kSlack) return false;
    for (uint32_t i = 0; i < count; i++) mono[i] = 0.5f * (*slot(0, from + i) + *slot(1, from + i));
    // Written over while it was read: the render thread got more than a ring ahead.
    uint64_t now = (uint64_t)atomic_load_explicit(&sg_pubWrite, memory_order_acquire);
    return now - from <= kCapacity;
}

SGAutoMixPhase SGAutoMixEnginePhase(void) { return (SGAutoMixPhase)atomic_load(&sg_pubPhase); }
int64_t SGAutoMixEnginePulled(void) { return atomic_load_explicit(&sg_pubWrite, memory_order_acquire); }
int64_t SGAutoMixEngineBoundaryIndex(void) { return atomic_load(&sg_pubBoundary); }
double SGAutoMixEngineMixProgress(void) { return valueOf(atomic_load(&sg_pubProgressBits)); }

double SGAutoMixEngineLeadSeconds(void) {
    double rate = SGAutoMixEngineRate();
    return rate > 0 ? (double)atomic_load(&sg_pubLead) / rate : 0;
}

void SGAutoMixEngineAudible(int64_t *old, int64_t *fresh, uint64_t *host) {
    *old = atomic_load(&sg_pubOld);
    *fresh = atomic_load(&sg_pubFresh);
    *host = atomic_load(&sg_pubHost);
}

SGAutoMixEngineStats SGAutoMixEngineReadStats(void) {
    return (SGAutoMixEngineStats){atomic_load(&sg_mixes), atomic_load(&sg_refused), atomic_load(&sg_starved),
                                  atomic_load(&sg_backoffs), atomic_load(&sg_short), atomic_load(&sg_silentRenders),
                                  atomic_load(&sg_heldRenders), atomic_load(&sg_dropped), atomic_load(&sg_lastBeatmatched),
                                  atomic_load(&sg_limited), valueOf(atomic_load(&sg_slowestBits))};
}
