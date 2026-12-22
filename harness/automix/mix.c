// harness/automix/mix.c: AutoMix's engine, analysis and plan run end to end off the phone.
//
// Two synthetic songs stand in for Spotify's: A at 81.4 BPM, B at 86.5 BPM with eight bars of intro (no kick, no bass)
// and then a drop. Each has a click on every beat at its own pitch (A 3 kHz, B 5 kHz), so the output says where each
// song's beats landed. "Spotify" plays A then B gapless through a pull like Shared/Player's, 1024 frames a render; the
// driver's part (gather, boundary, analysis, plan) is done here the way Shared/AutoMix/AutoMixEngine.x does it.
//
//   mix [out.wav] [A.wav B.wav]     with two WAVs, those play instead of the synthetic songs
//
// Environment: TRANSITION, LEFT (seconds of A left at the start), UNDERRUN, A_SUPPLY, A_CHUNK, OUTRO (beats of A's
// outro), A_BPM, B_BPM; MAPS=1 mixes from Spotify-like maps of both songs, mid-song to mid-song as AutoMixEngine.x does
// (A left at its exit by a skip, B seeked to a bar before its entry), with MAP_SKEW ms between the maps and the sound
// and A_ZERO_ERR ms of error in the player's clock. With MAPS the chooser picks the cues and the preset as AutoMixEngine.x
// does (SGAutoMixChoose); PRESET (SGAutoMixPreset's number) and BARS set them instead, A_KEY and B_KEY (key,mode) give
// the maps a key, A_TEMPO_CONF a tempo confidence.
#undef NDEBUG
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "Shared/AutoMix/SGAutoMixAnalysis.h"
#include "Shared/AutoMix/SGAutoMixEngine.h"
#include "Shared/AutoMix/SGAutoMixPlan.h"
#include "Shared/AutoMix/SGEchoTransition.h"

#define NO_MAIN
#include "analyze.c"

static const double kRate = 44100;
static uint64_t sg_clock;
uint64_t SGAutoMixHarnessNow(void) { return sg_clock; }

typedef struct { float *l, *r; uint32_t frames; } Song;

static void tone(Song *s, double at, double hz, double seconds, double gain, double decay) {
    uint32_t from = (uint32_t)(at * kRate), n = (uint32_t)(seconds * kRate);
    for (uint32_t i = 0; i < n && from + i < s->frames; i++) {
        double t = i / kRate, v = gain * sin(2 * M_PI * hz * t) * exp(-t * decay);
        s->l[from + i] += (float)v; s->r[from + i] += (float)v;
    }
}

static Song synth(double bpm, double seconds, double firstBeat, int introBeats, double click, double kickHz, int outroBeats) {
    Song s = {calloc(seconds * kRate, sizeof(float)), calloc(seconds * kRate, sizeof(float)), (uint32_t)(seconds * kRate)};
    double beat = 60 / bpm;
    for (int k = 0; firstBeat + k * beat < seconds; k++) {
        double t = firstBeat + k * beat;
        tone(&s, t, click, 0.012, 0.25, 200);                               // the marker
        tone(&s, t + beat / 2, 7000, 0.01, 0.06, 300);                       // an off-beat hat
        int beatsLeft = (int)((seconds - t) / beat);
        if (k >= introBeats && beatsLeft >= outroBeats) {
            if (k % 2 == 0) tone(&s, t, kickHz, 0.3, 0.7, 12);               // kick on one and three
            tone(&s, t, kickHz * 0.8, beat * 0.9, 0.25, 2);                  // bass
            if (k % 2 == 1) tone(&s, t, 1800, 0.08, 0.25, 40);               // snare-ish on two and four
        } else if (k % 2 == 1) tone(&s, t, 1800, 0.08, 0.12, 40);
    }
    for (uint32_t i = 0; i < s.frames; i++) {                               // a pad under it all
        double t = i / kRate, v = 0.04 * (sin(2 * M_PI * 220 * t) + sin(2 * M_PI * 277 * t) + sin(2 * M_PI * 330 * t));
        s.l[i] += (float)v; s.r[i] += (float)v;
    }
    return s;
}

static Song load(const char *path) {
    uint32_t frames; double rate;
    float *mono = readWav(path, &frames, &rate);
    Song s = {mono, malloc(sizeof(float) * frames), frames};
    memcpy(s.r, mono, sizeof(float) * frames);
    return s;
}

// Spotify's maps of the synthetic songs (MAPS=1): bars every four beats from the first, sections where the songs
// change (A's outro, B's drop), each map's times MAP_SKEW ms off the sound, as Spotify's analysis and what plays are.
// Its segments are read off the song itself, one per beat and off-beat (the hits), as Spotify's analysis makes them.
typedef struct {
    double beat[1024], bar[256], start[4], loud[4], segStart[2048], segLoud[2048], segPeak[2048], segPeakAt[2048];
    SGAutoMixSongMap map;
} SongMap;
static double loudnessAt(const float *x, uint32_t frames, double t) {
    uint32_t from = (uint32_t)fmax(0, t * kRate), n = (uint32_t)(0.01 * kRate);
    double sum = 0;
    for (uint32_t i = from; i < from + n && i < frames; i++) sum += (double)x[i] * x[i];
    return fmax(-60, 10 * log10(sum / n + 1e-12));
}
static void makeMap(SongMap *m, const float *x, double bpm, double seconds, double firstBeat, double changeAt, double before, double after, double skew) {
    double beat = 60 / bpm;
    int beats = 0, bars = 0, segments = 0;
    for (double t = firstBeat; t < seconds && beats < 1024; t += beat, beats++) {
        m->beat[beats] = t + skew;
        if (beats % 4 == 0 && bars < 256) m->bar[bars++] = t + skew;
        for (int half = 0; half < 2 && segments < 2048; half++) {
            double s0 = t + half * beat / 2, s1 = fmin(seconds, s0 + beat / 2), peak = -60, peakAt = 0;
            for (double u = s0; u < s1; u += 0.01) {
                double v = loudnessAt(x, (uint32_t)(seconds * kRate), u);
                if (v > peak) { peak = v; peakAt = u - s0; }
            }
            m->segStart[segments] = s0 + skew;
            m->segLoud[segments] = loudnessAt(x, (uint32_t)(seconds * kRate), s0);
            m->segPeak[segments] = peak;
            m->segPeakAt[segments++] = peakAt;
        }
    }
    int sections = 0;
    m->start[sections] = 0; m->loud[sections++] = before;
    if (changeAt > 0) { m->start[sections] = changeAt + skew; m->loud[sections++] = after; }
    m->map = (SGAutoMixSongMap){bpm, seconds, beats, bars, sections, segments, m->beat, m->bar, m->start, m->loud,
                                m->segStart, m->segLoud, m->segPeak, m->segPeakAt, -1, -1, -1, before, -1, -1, -1, NULL};
}

// Spotify: A then B, gapless. With UNDERRUN set, B's decoder keeps only 3x ahead of real time (from 3 s in hand at
// its start): pulled past that, the mixer hands over silence it does not mark, and B's song does not move on, as the
// device did.
static Song A, B;
static uint64_t sg_spotify, sg_bStartedAt, sg_bTimeline;
static bool sg_underrun;
// A_SUPPLY: Spotify decodes the playing song only this many times faster than real time (from 2 s in hand), and past
// it hands over silence it does not mark, as the device did every 8.6 s at a 1.33x gather.
static double sg_aSupply;
// A_CHUNK: Spotify has the playing song in chunks of this many seconds; pulled to the end of one, the next arrives
// 0.8 s (of output) later, and until then it hands over unmarked silence, the device's 0.8 s every 8.6 s.
static double sg_aChunk, sg_aReady;
static uint64_t sg_aNextAt;
static uint64_t sg_aStartedAt, sg_aTimeline, sg_aOffset;
// MAPS: AutoMix skips out of A at sg_aEnd and seeks B to sg_bSeek frames; the seek lands at sg_seekLands (clock).
static uint64_t sg_aEnd, sg_bSeek, sg_seekLands, sg_bBase;
static bool sg_seekPending;
static OSStatus spotify(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding) {
    float *l = data->mBuffers[0].mData, *r = ((AudioBuffer *)&data->mBuffers[1])->mData;
    for (UInt32 i = 0; i < frames; i++, sg_spotify++) {
        uint64_t p = sg_spotify;
        if (sg_aChunk > 0 && p < sg_aEnd) {
            if (sg_aReady == 0) sg_aReady = sg_aChunk * kRate;
            if (sg_aTimeline >= sg_aReady) {
                if (!sg_aNextAt) sg_aNextAt = sg_clock + (uint64_t)(0.8 * kRate);
                if (sg_clock >= sg_aNextAt) { sg_aReady += sg_aChunk * kRate; sg_aNextAt = 0; }
            }
            if (sg_aTimeline >= sg_aReady) { l[i] = r[i] = 0; sg_spotify--; continue; }
            p = sg_aOffset + sg_aTimeline++;
            sg_spotify = p;
        } else if (sg_aSupply > 0 && p < sg_aEnd) {
            if (!sg_aStartedAt) sg_aStartedAt = sg_clock + 1;
            double ready = 2 * kRate + sg_aSupply * (sg_clock + 1 - sg_aStartedAt);
            if (sg_aTimeline >= ready) { l[i] = r[i] = 0; sg_spotify--; continue; }
            p = sg_aOffset + sg_aTimeline++;
            sg_spotify = p;
        }
        if (sg_seekPending && p >= sg_aEnd && sg_clock >= sg_seekLands) {
            // The seek: Spotify's decoder starts again at the seek's frame, from the 3 s it has in hand.
            sg_seekPending = false;
            sg_bBase = sg_bSeek;
            sg_bTimeline = 0;
            sg_bStartedAt = 0;
            p = sg_spotify = sg_aEnd + sg_bSeek;
        }
        if (sg_underrun && p >= sg_aEnd) {
            if (!sg_bStartedAt) sg_bStartedAt = sg_clock + 1;
            double ready = 3 * kRate + 1.25 * (sg_clock + 1 - sg_bStartedAt);
            if (sg_bTimeline >= ready) { l[i] = r[i] = 0; sg_spotify--; continue; }
            p = sg_aEnd + sg_bBase + sg_bTimeline++;
            sg_spotify = p;
        }
        if (p < sg_aEnd) { l[i] = A.l[p]; r[i] = A.r[p]; }
        else if (p - sg_aEnd < B.frames) { l[i] = B.l[p - sg_aEnd]; r[i] = B.r[p - sg_aEnd]; }
        else l[i] = r[i] = 0;
    }
    if (sounding) *sounding = frames;
    return noErr;
}

static void writeWav(const char *path, const float *l, const float *r, uint32_t frames) {
    FILE *f = fopen(path, "wb");
    uint32_t bytes = frames * 4, rate = (uint32_t)kRate, byteRate = rate * 4, size = 36 + bytes, fmt = 16;
    uint16_t pcm = 1, channels = 2, align = 4, bits = 16;
    fwrite("RIFF", 1, 4, f); fwrite(&size, 4, 1, f); fwrite("WAVEfmt ", 1, 8, f); fwrite(&fmt, 4, 1, f);
    fwrite(&pcm, 2, 1, f); fwrite(&channels, 2, 1, f); fwrite(&rate, 4, 1, f); fwrite(&byteRate, 4, 1, f);
    fwrite(&align, 2, 1, f); fwrite(&bits, 2, 1, f); fwrite("data", 1, 4, f); fwrite(&bytes, 4, 1, f);
    for (uint32_t i = 0; i < frames; i++) {
        int16_t s[2] = {(int16_t)fmax(-32768, fmin(32767, l[i] * 32767)), (int16_t)fmax(-32768, fmin(32767, r[i] * 32767))};
        fwrite(s, 2, 2, f);
    }
    fclose(f);
}

// Onsets of a band (a two-pole resonator around `hz`), at most one per 150 ms.
// `rr` sets the resonator's width: 0.995 is about 75 Hz either way; a glide moves each marker over a range (the stub
// resamples, so its pitch moves with its rate), 0.98 takes about 300.
static int onsets(const float *x, uint32_t n, double hz, double rr, double *times, int most) {
    double w = 2 * M_PI * hz / kRate, a1 = -2 * rr * cos(w), a2 = rr * rr, y1 = 0, y2 = 0, env = 0, last = -1;
    double *e = malloc(sizeof(double) * n), peak = 0;
    for (uint32_t i = 0; i < n; i++) {
        double y = x[i] - a1 * y1 - a2 * y2; y2 = y1; y1 = y;
        env = fmax(fabs(y), env * 0.999); e[i] = env; if (env > peak) peak = env;
    }
    int count = 0;
    for (uint32_t i = 1; i < n && count < most; i++) {
        if (e[i] > 0.3 * peak && e[i - 1] <= 0.3 * peak && i / kRate - last > 0.15) { times[count++] = i / kRate; last = i / kRate; }
    }
    free(e);
    return count;
}

// Onsets of a marker whose pitch moves between `lo` and `hi` Hz: narrow resonators (75 Hz either way) at most 60 Hz
// apart, their loudest envelope at each sample taken against one threshold.
static int onsetsAcross(const float *x, uint32_t n, double lo, double hi, double *times, int most) {
    if (lo > hi) { double t = lo; lo = hi; hi = t; }
    int bank = (int)ceil((hi - lo) / 60) + 1;
    double *e = calloc(n, sizeof(double)), peak = 0, last = -1;
    for (int k = 0; k < bank; k++) {
        double hz = bank > 1 ? lo + (hi - lo) * k / (bank - 1) : lo;
        double w = 2 * M_PI * hz / kRate, rr = 0.995, a1 = -2 * rr * cos(w), a2 = rr * rr, y1 = 0, y2 = 0, env = 0;
        for (uint32_t i = 0; i < n; i++) {
            double y = x[i] - a1 * y1 - a2 * y2; y2 = y1; y1 = y;
            env = fmax(fabs(y), env * 0.999);
            if (env > e[i]) e[i] = env;
            if (env > peak) peak = env;
        }
    }
    int count = 0;
    for (uint32_t i = 1; i < n && count < most; i++) {
        if (e[i] > 0.3 * peak && e[i - 1] <= 0.3 * peak && i / kRate - last > 0.15) { times[count++] = i / kRate; last = i / kRate; }
    }
    free(e);
    return count;
}

static double aBpm = 81.4, bBpm = 86.5;
static SongMap aMap, bMap;

// ECHO_MOVE 0 lets Echo choose, 1..4 force a gesture on eligible blends.
static void submit(SGAutoMixPlan *plan) {
    const char *move = getenv("ECHO_MOVE");
    if (move) {
        int selected = SGEchoChooseMove(plan, atoi(move), true);
        plan->echoMove = selected == SGEchoClean ? 0 : selected;
        printf("Echo move %d\n", plan->echoMove);
    }
    SGAutoMixEngineSubmitPlan(plan);
}

// Late seek, then a different DJ pick. Synthetic maps with the observed cue,
// tempos, durations, pull position and lead. No network or audio files needed.
static void checkLatePick(void) {
    double oldBars[30], newBars[16], start[] = {0, 5.87}, loud[] = {-11, -8};
    for (int i = 0; i < 30; ++i) oldBars[i] = 336.73 + (i - 6) * 240 / 122.423;
    for (int i = 0; i < 16; ++i) newBars[i] = 5.87 + (i - 3) * 240 / 123.011;
    SGAutoMixSongMap a = {.tempo = 122.423, .duration = 381.133, .bars = 30, .bar = oldBars,
        .tempoConfidence = 1, .loudness = -8, .startOfFadeOut = 336.73};
    SGAutoMixSongMap b = {.tempo = 123.011, .duration = 250.337, .bars = 16, .bar = newBars,
        .tempoConfidence = 1, .sections = 2, .sectionStart = start, .sectionLoudness = loud};
    SGAutoMixChoiceInput in = {-1, 5.87, 311.7, 12, 21, -1, true, true, a.duration - 1.5, 3};
    SGAutoMixChoice first, chosen;
    assert(SGAutoMixChoose(&a, &b, &in, &first) && first.bars == 6 && first.preset == SGAutoMixPresetBlend);
    assert(fabs(first.exit - 336.73) < .01);
    in.exit = first.exit;
    assert(SGAutoMixChooseHeld(&a, &b, in, 2.9, true, &chosen) && !chosen.beatmatch);
    assert(!SGAutoMixFitGather(&a, &b, in, 301.7, .05, 17.2, 1./3, &first)); // saved exit
    in.exit = -1;
    assert(!SGAutoMixFitGather(&a, &b, in, 301.7, .05, 10.8, 1./3, &first)); // too little ring
    assert(!SGAutoMixFitGather(&a, &b, in, 301.7, 14, 24, 1./3, &first)); // already fits
    assert(SGAutoMixFitGather(&a, &b, in, 301.7, .05, 17.2, 1./3, &first));
    double tail = SGAutoMixTailPast(first.after, 240 / a.tempo, 3);
    double skip = first.exit + tail, held = fmin(17.2, .05 + (skip - 301.7) / 4);
    assert(skip <= in.latestEnd && first.exit > 336.73);
    in.exit = first.exit;
    in.longestAfter = (tail - 1) / 1.17;
    in.entry = -1;
    in.hint = (SGAutoMixHint){true, SGAutoMixPresetBlend, 16, 5.87};
    assert(SGAutoMixChooseHeld(&a, &b, in, held - tail, true, &chosen) && chosen.bars == 6);
    double rate = 48000;
    uint64_t boundary = llround(skip * rate);
    SGAutoMixPlanInput plan = {llround((skip - held + 1.75 + .85) * rate), 0, boundary, boundary,
                                boundary + 6 * rate, rate, chosen.before, true, true, false, chosen.preset, chosen.after};
    SGAutoMixPlan result;
    assert(SGAutoMixMakeMapPlan(&plan, &a, 0, chosen.exit, &b, boundary, chosen.entry, &result));
    assert(result.beatmatched && !result.fallback && result.preset == SGAutoMixPresetBlend);
    assert(result.introBeats == 12 && fabs((result.introFrames + result.outroFrames) / rate - 11.72) < .05);
    b.tempo = 93.209;
    assert(SGAutoMixChooseHeld(&a, &b, in, 12, true, &chosen) && !chosen.beatmatch);
}

int main(int argc, char **argv) {
    checkLatePick();
    const char *outPath = argc > 1 ? argv[1] : "mix.wav";
    bool synthetic = argc < 4;
    if (synthetic) {
        aBpm = getenv("A_BPM") ? atof(getenv("A_BPM")) : 81.4;
        bBpm = getenv("B_BPM") ? atof(getenv("B_BPM")) : 86.5;
        A = synth(aBpm, 120, 0.20, 0, 3000, 55, getenv("OUTRO") ? atoi(getenv("OUTRO")) : 0);
        B = synth(bBpm, 60, 0.30, (int)(32 * bBpm / 86.5), 5000, 65, 0);
        // NOB: B 60 dB down (its beats still there to read), so what A leaves after the cue can be heard alone.
        if (getenv("NOB")) for (uint32_t i = 0; i < B.frames; i++) { B.l[i] *= 0.001f; B.r[i] *= 0.001f; }
    } else {
        A = load(argv[2]);
        B = load(argv[3]);
    }
    SGAutoMixEngineSetUp();
    SGAutoMixEngineSetFormat(kRate, true);
    SGAutoMixEngineMakeStretch(kRate);

    const UInt32 frames = 1024;
    // TRANSITION: the Transition length; LEFT: seconds of A left when playback starts (a seek near the end).
    // PREVIEW: the editor's Play Transition (SGAutoMixPreview): A starts where the quick gather (4x) has just the time
    // to hold the shorter lead by A's exit, and gathers at that pace.
    const bool preview = getenv("PREVIEW") != NULL;
    const double ratio = preview ? 3 : 1.0 / 3, outro = 3, lookAheadSeconds = 30;
    const double transition = getenv("TRANSITION") ? atof(getenv("TRANSITION")) : 12;
    const double startLeft = getenv("LEFT") ? atof(getenv("LEFT")) : A.frames / kRate;
    uint64_t offset = A.frames - (uint64_t)(startLeft * kRate);
    sg_spotify = offset;
    sg_underrun = getenv("UNDERRUN") != NULL;
    sg_aSupply = getenv("A_SUPPLY") ? atof(getenv("A_SUPPLY")) : 0;
    sg_aChunk = getenv("A_CHUNK") ? atof(getenv("A_CHUNK")) : 0;
    sg_aOffset = offset;
    sg_aEnd = A.frames;
    // MAPS: Spotify's maps of both songs; AutoMix leaves A at its exit (a skip once A's decoder is past it and the fade)
    // and seeks B to a bar before its entry. Each map is MAP_SKEW ms off the sound, and Spotify's clock A_ZERO_ERR ms.
    const bool maps = getenv("MAPS") != NULL;
    const bool glide = getenv("NOGLIDE") == NULL;   // both songs' tempos move to meet (SGAutoMixPlan's glide)
    // VOLUME, EQ, EFFECT: how the transition was set to sound (SGAutoMixPlan.h's styles, by number; 0 AutoMix's own).
    const int volume = getenv("VOLUME") ? atoi(getenv("VOLUME")) : 0, eq = getenv("EQ") ? atoi(getenv("EQ")) : 0,
              effect = getenv("EFFECT") ? atoi(getenv("EFFECT")) : 0;
    int64_t mixAt = -1;   // the output frame the mix started at
    const double skewMs = getenv("MAP_SKEW") ? atof(getenv("MAP_SKEW")) : 30;
    double exit = 0, entry = 0, seekPoint = 0;
    SGAutoMixChoice choice = {0};
    if (maps) {
        int outroBeats = getenv("OUTRO") ? atoi(getenv("OUTRO")) : 0;
        double aSeconds = A.frames / kRate, aBeat = 60 / aBpm, bBeat = 60 / bBpm;
        double outroAt = outroBeats ? 0.20 + aBeat * floor((aSeconds - 0.20 - outroBeats * aBeat) / aBeat) : 0;
        makeMap(&aMap, A.l, aBpm, aSeconds, 0.20, outroAt, -4, -12, skewMs / 1000);
        makeMap(&bMap, B.l, bBpm, B.frames / kRate, 0.30, 0.30 + (int)(32 * bBpm / 86.5) * bBeat, -10, -4, skewMs / 1000);
        exit = SGAutoMixExitTime(&aMap.map, outro);
        entry = SGAutoMixEntryTime(&bMap.map);
        // EXIT and ENTRY: a transition the listener set by hand (SGAutoMixPairs.h), each taken to its song's nearest bar
        // as the editor does.
        for (int which = 0; which < 2; which++) {
            const char *set = getenv(which ? "ENTRY" : "EXIT");
            const SGAutoMixSongMap *m = which ? &bMap.map : &aMap.map;
            if (!set) continue;
            double want = atof(set), best = want, gap = 1e9;
            for (int i = 0; i < m->bars; i++) if (fabs(m->bar[i] - want) < gap) { gap = fabs(m->bar[i] - want); best = m->bar[i]; }
            if (which) entry = best; else exit = best;
        }
        // AutoMixEngine.x's songEnd and beginFromMaps: the chooser's cues, preset and length (the listener's cues kept).
        for (int which = 0; which < 2; which++) {
            const char *key = getenv(which ? "B_KEY" : "A_KEY");
            SGAutoMixSongMap *m = which ? &bMap.map : &aMap.map;
            if (key) { m->key = atof(key); m->mode = strchr(key, ',') ? atof(strchr(key, ',') + 1) : 1; m->keyConfidence = 0.8; }
        }
        if (getenv("A_TEMPO_CONF")) aMap.map.tempoConfidence = atof(getenv("A_TEMPO_CONF"));
        SGAutoMixChoiceInput ci = {getenv("EXIT") ? exit : -1, getenv("ENTRY") ? entry : -1, 0, transition, 22, -1, true, glide};
        if (SGAutoMixChoose(&aMap.map, &bMap.map, &ci, &choice)) {
            exit = choice.exit;
            entry = choice.entry;
        }
        if (getenv("PRESET")) {
            int bars = getenv("BARS") ? atoi(getenv("BARS")) : 8;
            choice.preset = atoi(getenv("PRESET"));
            choice.beatmatch = choice.preset != SGAutoMixPresetFallback;
            choice.bars = choice.beatmatch ? bars : 0;
            choice.before = choice.preset == SGAutoMixPresetRise ? fmin(transition, bars * bBeat * 4)
                          : choice.beatmatch ? bars / 2 * bBeat * 4 : kSGAutoMixFallbackSeconds / 2;
            choice.after = choice.preset == SGAutoMixPresetRise ? 0 : choice.beatmatch ? bars / 2 * bBeat * 4 : kSGAutoMixFallbackSeconds / 2;
            choice.why = "set by PRESET";
        }
        printf("chooser: %s, %d bars (%.1f s + %.1f s), score %.2f (cue %.2f, key %.2f %s>%s, energy %.2f, tempo %.2f, grid %.2f), "
               "gap %.1f%%: %s\n", SGAutoMixPresetName(choice.preset), choice.bars, choice.before, choice.after, choice.score,
               choice.cueScore, choice.keyScore, choice.keyA, choice.keyB, choice.energyScore, choice.tempoScore, choice.gridScore,
               choice.gap * 100, choice.why);
        double end = exit + fmax(outro, fmax(4 * aBeat, choice.after * 1.17)) + 1;
        if (end < aSeconds - 1.5) sg_aEnd = (uint64_t)(end * kRate);
        printf("maps: exit %.2f s of A (of %.1f; skipped out at %.2f s), entry %.2f s of B\n", exit, aSeconds, sg_aEnd / kRate, entry);
    }
    const double aZeroErr = (getenv("A_ZERO_ERR") ? atof(getenv("A_ZERO_ERR")) : 40) / 1000;
    int64_t landing = -1;
    uint64_t seekAsked = 0;
    // AutoMixEngine.x's wantedLead and gather: the transition, the outro and 6 s, within half the ring, within what the
    // time left allows.
    const double room = SGAutoMixEngineCapacity() / kRate / 2;
    const double wanted = fmin(fmin(transition + outro + 6 + (preview ? 2 : 12), 30), room);
    if (preview && maps) {
        // SGAutoMixPreview's seek: the window before the skip out, and 6 s over.
        double start = fmax(0, sg_aEnd / kRate - wanted * (1 + ratio) / ratio - 6);
        offset = (uint64_t)(start * kRate);
        sg_spotify = offset;
        sg_aOffset = offset;
        printf("preview: A from %.2f s, %.1f s before its exit\n", start, exit - start);
    }
    uint32_t total = A.frames + B.frames - (uint32_t)offset;
    float *outL = calloc(total, sizeof(float)), *outR = calloc(total, sizeof(float));
    uint32_t written = 0;
    bool gathered = false, bounded = false, planned = false;
    SGAutoMixBeats a, b;
    SGAutoMixPlan plan = {0};
    uint64_t aAnalyzed = 0, aTo = 0;
    while (written + frames <= total) {
        // The driver: gather when the time left (by the clock that plays) reaches the window.
        int64_t old, fresh; uint64_t host;
        SGAutoMixEngineAudible(&old, &fresh, &host);
        double left = (sg_aEnd - offset - (double)old) / kRate;
        if (!gathered && left <= wanted * (1 + ratio) / ratio) {
            double lead = fmin(wanted, fmax(0, left - 1) * ratio / (1 + ratio));
            SGAutoMixEngineGather(ratio, lead);
            gathered = true;
            printf("gather at %.2f s of output, %.1f s of A left\n", written / kRate, left);
        }
        // Spotify reports B once its first frames are pulled.
        if (gathered && !bounded && sg_spotify > sg_aEnd + 2205) {
            int64_t boundary = SGAutoMixEnginePulled() - (int64_t)(sg_spotify - sg_aEnd);
            if (boundary > 0 && SGAutoMixEngineCopyMono(boundary - 1, 1, NULL)) {
                fprintf(stderr, "analysis copied to a missing buffer\n");
                return 1;
            }
            SGAutoMixEngineBoundary(boundary, 3, lookAheadSeconds);
            bounded = true;
            printf("boundary at %.2f s of output, %.1f s of A held\n", written / kRate, SGAutoMixEngineLeadSeconds());
            if (maps) {
                // AutoMixEngine.x's seekPoint(): as much intro as the Transition length and the time to the exit leave,
                // a bar when it will be a cut.
                double untilExit = (-(double)offset + aZeroErr * kRate + exit * kRate - old) / kRate, bar = 4 * 60 / bBpm;
                double intro = volume != SGAutoMixVolumeCut && choice.beatmatch ? fmin(choice.before, untilExit - 6)
                             : volume != SGAutoMixVolumeCut ? fmax(bar, kSGAutoMixFallbackSeconds / 2 + 0.5) : bar;
                seekPoint = SGAutoMixEntrySeek(&bMap.map, entry, fmax(intro, bar));
                printf("seek B to %.2f s (%.1f s to A's exit)\n", seekPoint, untilExit);
            }
            if (maps && seekPoint > 0) {
                // AutoMixEngine.x: the lookahead stops, B is seeked, and once the player says so it goes on.
                SGAutoMixEngineSetLookaheadPaused(true);
                sg_bSeek = (uint64_t)(seekPoint * kRate);
                sg_seekPending = true;
                sg_seekLands = sg_clock + (uint64_t)(0.3 * kRate);
                seekAsked = sg_clock;
            } else landing = boundary;
        }
        if (maps && bounded && landing < 0 && sg_clock >= seekAsked + (uint64_t)(0.45 * kRate)) {
            landing = SGAutoMixEnginePulled();
            SGAutoMixEngineSetLookaheadPaused(false);
            printf("seek in at %.2f s of output\n", written / kRate);
        }
        // From the maps: plan once 6 s of B is read past its landing, or when the mix is 2 s off.
        if (maps && landing >= 0 && !planned && SGAutoMixEnginePhase() == SGAutoMixLookahead) {
            int64_t boundary = SGAutoMixEngineBoundaryIndex(), pulled = SGAutoMixEnginePulled();
            double read = (pulled - landing) / kRate;
            double aZeroGuess = -(double)offset + aZeroErr * kRate;
            double mixIn = (aZeroGuess + (exit - fmin(entry - seekPoint, transition) * 1.1) * kRate - old) / kRate;
            if (read >= 6 || (mixIn < 2 && read >= 4) || mixIn < 0.75) {
                uint64_t from = old > boundary - (int64_t)(50 * kRate) ? (uint64_t)old : (uint64_t)(boundary - 50 * kRate);
                uint32_t na = (uint32_t)(boundary - from), nb = (uint32_t)(pulled - landing);
                float *ma = malloc(sizeof(float) * na), *mb = malloc(sizeof(float) * nb);
                SGAutoMixEngineCopyMono(from, na, ma);
                SGAutoMixEngineCopyMono((uint64_t)landing, nb, mb);
                SGAutoMixPlanInput in = {(uint64_t)old + (uint64_t)(0.35 * kRate), from, (uint64_t)boundary, (uint64_t)landing,
                                         (uint64_t)pulled, kRate, choice.beatmatch ? choice.before : transition, true, glide,
                                         volume == SGAutoMixVolumeCut, choice.preset, choice.after};
                SGAutoMixPinning pinned;
                double bZeroGuess = landing - seekPoint * kRate;
                if (SGAutoMixPlanFromMaps(&in, ma, &aMap.map, aZeroGuess, exit, mb, &bMap.map, bZeroGuess, entry, &plan, &pinned)) {
                    SGAutoMixPlanStyle(&plan, volume, eq, effect);
                    submit(&plan);
                    planned = true;
                    printf("plan from the maps at %.2f s of output (%.1f s of B read, %.1f s of A held): %s\n", written / kRate, read,
                           (boundary - old) / kRate, plan.how);
                    printf("   A's zero moved %.1f ms by loudness (%.2f), %.1f ms to the hits; B's %.1f ms (%.2f), %.1f ms; "
                           "left off by %.1f / %.1f ms\n", pinned.aShift, pinned.aScore, pinned.aGrid, pinned.bShift, pinned.bScore,
                           pinned.bGrid, (pinned.aZero + (double)offset) / kRate * 1000 + skewMs,
                           (pinned.bZero - (landing - seekPoint * kRate)) / kRate * 1000 + skewMs);
                    printf("   cut %d, rate %.4f, intro %d beats, cue %.2f s into B, drop %d, starts in %.2f s, %.1f s of A's end left out\n",
                           plan.cut, plan.aRate, plan.introBeats, plan.cueSeconds, plan.drop, (plan.aStart - (double)old) / kRate,
                           plan.outroSkipped);
                    printf("   preset %s, split %d, fallback %d, %.2f s before the cue and %.2f s after, step %.0f ms\n",
                           SGAutoMixPresetName(plan.preset), plan.split, plan.fallback, plan.introFrames / kRate,
                           plan.outroFrames / kRate, plan.stepFrames / kRate * 1000);
                    if (plan.sound) printf("   sound: %s (effect %d)\n", plan.sound, plan.effect);
                } else if (mixIn < 2) {
                    printf("maps: no plan fits\n");
                    planned = true;
                }
                free(ma); free(mb);
            }
        }
        // The analysis and the plan, once enough of B is in or A's held end is running out.
        if (!maps && bounded && !planned && SGAutoMixEnginePhase() == SGAutoMixLookahead) {
            int64_t boundary = SGAutoMixEngineBoundaryIndex(), pulled = SGAutoMixEnginePulled();
            double ahead = (pulled - boundary) / kRate, aLeft = (boundary - old) / kRate;
            double heldAtBoundary = (boundary - old) / kRate; (void)heldAtBoundary;
            static double deadline = -1;
            if (deadline < 0) {
                deadline = fmin(outro + 5 + transition / 2, fmax(outro + 5, aLeft * 0.6));
                // AutoMixEngine.x's findOutro: the old song's outro, read at the boundary, brings the plan before it.
                uint64_t from = old > boundary - (int64_t)(50 * kRate) ? (uint64_t)old : (uint64_t)(boundary - 50 * kRate);
                uint32_t n = (uint32_t)(boundary - from);
                float *m = malloc(sizeof(float) * n);
                SGAutoMixBeats ab;
                if (SGAutoMixEngineCopyMono(from, n, m) && SGAutoMixAnalyze(m, n, kRate, 0, &ab)) {
                    double outroAt = SGAutoMixOutroStart(&ab, from);
                    if (outroAt > 0) {
                        deadline = fmax(deadline, fmin((boundary - outroAt) / kRate + fmin(transition / 2, 8) + 1.5, aLeft - 6));
                        printf("outro starts %.1f s before A's end; plan by %.1f s held\n", (boundary - outroAt) / kRate, deadline);
                    }
                }
                free(m);
            }
            if (ahead >= lookAheadSeconds - 0.5 || aLeft < deadline) {   // AutoMixEngine.x's kOutro + kDeadline
                printf("planning: %.1f s of B read, %.1f s of A held\n", ahead, aLeft);
                aAnalyzed = old > boundary - (int64_t)(50 * kRate) ? (uint64_t)old : (uint64_t)(boundary - 50 * kRate);
                uint32_t na = (uint32_t)(boundary - aAnalyzed), nb = (uint32_t)(pulled - boundary);
                float *ma = malloc(sizeof(float) * na), *mb = malloc(sizeof(float) * nb);
                SGAutoMixEngineCopyMono(aAnalyzed, na, ma);
                SGAutoMixEngineCopyMono(boundary, nb, mb);
                SGAutoMixAnalyze(ma, na, kRate, 0, &a);
                SGAutoMixAnalyze(mb, nb, kRate, a.bpm, &b);
                aTo = aAnalyzed + SGAutoMixSoundEnd(ma, na, (uint32_t)(0.15 * kRate));
                SGAutoMixPlanInput in = {(uint64_t)old + (uint64_t)(0.35 * kRate), aAnalyzed, aTo, (uint64_t)boundary, 0, kRate, transition, true};
                SGAutoMixMakePlan(&in, &a, &b, &plan);
                SGAutoMixPlanStyle(&plan, volume, eq, effect);
                submit(&plan);
                planned = true;
                printf("plan at %.2f s of output (B %.1f s ahead, A %.1f s held): A %.2f BPM (%.2f), B %.2f BPM (%.2f), %s\n",
                       written / kRate, ahead, aLeft, a.bpm, a.confidence, b.bpm, b.confidence, plan.how);
                printf("   cut %d, rate %.4f, intro %d beats, cue %.2f s into B, %.2f s of B skipped, drop %d, starts in %.2f s\n",
                       plan.cut, plan.aRate, plan.introBeats, plan.cueSeconds, plan.skipSeconds, plan.drop, (plan.aStart - (double)old) / kRate);
                printf("   %.1f s of A's end left out; preset %s, split %d, fallback %d, %.2f s before the cue and %.2f s after\n",
                       plan.outroSkipped, SGAutoMixPresetName(plan.preset), plan.split, plan.fallback, plan.introFrames / kRate,
                       plan.outroFrames / kRate);
                if (plan.sound) printf("   sound: %s (effect %d)\n", plan.sound, plan.effect);
                free(ma); free(mb);
            }
        }
        float l[frames], r[frames];
        struct { AudioBufferList list; AudioBuffer second; } io = {{2, {{1, frames * 4, l}}}, {1, frames * 4, r}};
        SGAutoMixEngineStage(frames, &io.list, NULL, spotify, NULL);
        if (mixAt < 0 && SGAutoMixEnginePhase() == SGAutoMixMixing) mixAt = written;
        memcpy(outL + written, l, sizeof l); memcpy(outR + written, r, sizeof r);
        written += frames;
        sg_clock += frames;
    }
    writeWav(outPath, outL, outR, written);
    // Runs of digital silence in what played (gaps a listener hears as the sound dropping out).
    {
        uint32_t run = 0, gaps = 0, longest = 0;
        for (uint32_t i = 0; i < written; i++) {
            if (outL[i] == 0 && outR[i] == 0) run++;
            else { if (run > kRate / 50) { gaps++; if (run > longest) longest = run; } run = 0; }
        }
        printf("silent gaps over 20 ms: %u, longest %.0f ms\n", gaps, 1000.0 * longest / kRate);
    }
    SGAutoMixEngineStats stats = SGAutoMixEngineReadStats();
    float peak = 0;
    for (uint32_t i = 0; i < written; i++) peak = fmaxf(peak, fmaxf(fabsf(outL[i]), fabsf(outR[i])));
    printf("mixes %llu, refused %llu, starved renders %llu, output %.1f s, peak %.3f, limiter over 1 dB %.2f s\n",
           (unsigned long long)stats.mixes, (unsigned long long)stats.refused, (unsigned long long)stats.starved,
           written / kRate, peak, stats.limitedFrames / kRate);
    if (!synthetic) return 0;
    // How A's marker band (its 3 kHz clicks, moved by its rate) carries on past the cue: an effect's tail rings there.
    if (mixAt >= 0) {
        double f = 3000 * plan.aRate, w = 2 * M_PI * f / kRate, r = 0.998, y1 = 0, y2 = 0;
        double cue = mixAt + (double)plan.introFrames, sum = 0;
        long from = (long)(cue - kRate), window = (long)(kRate / 2), k = 0;
        printf("A's band from 1 s before the cue, dB each 0.5 s:");
        for (long i = from > 0 ? from - (long)kRate : 0; i < (long)written && k < 18; i++) {
            double y = outL[i] + 2 * r * cos(w) * y1 - r * r * y2;
            y2 = y1; y1 = y;
            if (i < from) continue;
            sum += y * y;
            if ((i - from + 1) % window == 0) { printf(" %.0f", 10 * log10(sum / window + 1e-12)); sum = 0; k++; }
        }
        printf("\n");
    }

    // Where each song's markers landed, and how far each of B's is from the nearest of A's while both play.
    double ta[400], tb[400];
    // A glide moves A's marker from 3000 to 3000 s Hz and B's from 5000 / s to 5000: listened for across each range
    // by a bank of narrow resonators (one wide one let each song's marker through to the other's count).
    int na = plan.glide ? onsetsAcross(outL, written, 3000, 3000 * plan.aRate, ta, 400)
                        : onsets(outL, written, 3000 * plan.aRate, 0.995, ta, 400);
    int nb = plan.glide ? onsetsAcross(outL, written, 5000 / plan.aRate, 5000, tb, 400) : onsets(outL, written, 5000, 0.995, tb, 400);
    if (plan.glide) printf("glide: old song 1 -> %.4fx, new song %.4fx -> 1 over %.1f s\n", plan.aRate, 1 / plan.aRate, plan.introFrames / kRate);
    double worst = 0, sum = 0; int paired = 0;
    double lastA = na ? ta[na - 1] : 0;
    for (int j = 0; j < nb; j++) {
        if (tb[j] > lastA) break;
        double best = 1e9;
        for (int i = 0; i < na; i++) best = fabs(tb[j] - ta[i]) < fabs(best) ? tb[j] - ta[i] : best;
        if (fabs(best) < 0.2) { worst = fmax(worst, fabs(best)); sum += fabs(best); paired++; }
    }
    printf("A's last beat at %.2f s; B's first at %.2f s; %d of B's beats over A's, %.1f ms apart on average, %.1f ms at worst\n",
           lastA, nb ? tb[0] : 0, paired, paired ? 1000 * sum / paired : 0, 1000 * worst);
    return 0;
}
