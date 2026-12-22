// SGAutoMixPlan.h. Plain C.
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "SGAutoMixPlan.h"

static const double kLeastConfidence = 0.12;   // under it the analysis found no beat worth lining up
static const double kWidestStretch = 0.07;     // the old song is played at most 7% faster or slower (Apple took 81 -> 86.5): 11% was heard
                                               // as the song sped up (device, 2026-12-08, 130 -> 144 BPM)
static const double kWidestGlide = 0.16;       // both songs moving to meet (`glide`): each is at its own tempo while
                                               // it is the louder, so a wider gap is not heard the way one song held
                                               // 11% fast was
static const double kDropRise = 6;             // dB the bass rises by over a bar for a downbeat to count as a drop
static const double kSectionRise = 3;          // and for one to count as a new, fuller section
static const int kOutroBeats = 4;              // beats of the old song kept past the cue by the plan from the sound
static const double kCutLead = 0.03;           // seconds a cut's mix (set by hand) starts before the old song's last beat
static const double kOutroBass = 8, kOutroLevel = 6;   // dB a bar falls by for the song's outro to have begun

static double meanLow(const SGAutoMixBeats *b, int from, int to) {
    double sum = 0;
    int n = 0;
    for (int i = from; i < to && i < b->beats; i++) if (i >= 0) { sum += b->low[i]; n++; }
    return n ? sum / n : -120;
}

static int compareFloats(const void *a, const void *b) {
    float x = *(const float *)a, y = *(const float *)b;
    return x < y ? -1 : x > y;
}

static float median(float *values, int count) {
    qsort(values, count, sizeof(float), compareFloats);
    return count ? values[count / 2] : -120;
}

// Where the old song's outro starts, as a frame: the first downbeat from which every bar's bass is kOutroBass dB under,
// or its whole level kOutroLevel dB under, the typical bar of the first half of what was read (the drums and the bass
// have dropped out, or the song fades). 0 when the song plays on full to its end. A mix lands its cue there, so the
// outro is skipped, as a DJ (and Apple Music's AutoMix) leaves a song before it winds down.
static double outroStart(const SGAutoMixBeats *a, double firstDownbeat, double pA) {
    int bars = (a->beats - a->downbeat) / 4;
    if (bars < 6 || bars > 128) return 0;
    float low[128], level[128], sorted[128];
    for (int bar = 0; bar < bars; bar++) {
        int k = a->downbeat + 4 * bar;
        low[bar] = (float)meanLow(a, k, k + 4);
        double sum = 0;
        for (int i = k; i < k + 4; i++) sum += a->level[i];
        level[bar] = (float)(sum / 4);
    }
    int half = bars / 2;
    memcpy(sorted, low, sizeof(float) * half);
    float typicalLow = median(sorted, half);
    memcpy(sorted, level, sizeof(float) * half);
    float typicalLevel = median(sorted, half);
    for (int start = 2; start <= bars - 2; start++) {
        bool quiet = true;
        for (int bar = start; bar < bars && quiet; bar++) {
            quiet = low[bar] < typicalLow - kOutroBass || level[bar] < typicalLevel - kOutroLevel;
        }
        if (quiet) return firstDownbeat + 4 * start * pA;
    }
    return 0;
}

double SGAutoMixOutroStart(const SGAutoMixBeats *a, uint64_t analyzed) {
    if (!a || a->bpm <= 0) return 0;
    return outroStart(a, analyzed + a->firstBeat + a->downbeat * a->period, a->period);
}

// Spotify's fallback over what is left of the old song: a crossfade of kSGAutoMixFallbackSeconds (less with less of
// it) over its last seconds, the new song from its first beat, the basses handed over in the middle.
static bool blend(const SGAutoMixPlanInput *in, const SGAutoMixBeats *b, SGAutoMixPlan *out, const char *how) {
    if (in->aTo <= in->aFrom) return false;
    uint64_t length = (uint64_t)(fmin(in->longestIntro, kSGAutoMixFallbackSeconds) * in->rate);
    uint64_t left = in->aTo - in->aFrom;
    if (length > left) length = left;
    out->beatmatched = false;
    out->drop = false;
    out->aRate = 1;
    out->rampFrames = 0;
    out->aStart = in->aTo - length;
    out->bStart = in->bFrom + (b && b->bpm > 0 ? (uint64_t)b->firstBeat : 0);
    out->introFrames = (uint32_t)length;
    out->outroFrames = 0;
    out->barFrames = (uint32_t)(2 * in->rate);
    out->preset = SGAutoMixPresetFallback;
    out->fallback = true;
    out->split = false;
    out->stepFrames = (uint32_t)(length / 16);
    out->skipSeconds = (double)(out->bStart - in->bFrom) / in->rate;
    out->how = how;
    return true;
}

// The cue, where the new song's main part starts: its first downbeat at least two bars in where its bass rises by
// kDropRise over a bar (its drop); else its first downbeat a bar in where the bass rises by kSectionRise (a section
// that starts fuller, a verse after the intro); else its first downbeat two bars in. A rise is read with as few as two
// beats after the downbeat, so a drop at the edge of what was pulled still counts. -1 when no bar was read.
static int findCue(const SGAutoMixBeats *b, bool *drop) {
    *drop = false;
    for (int k = b->downbeat; k + 2 <= b->beats; k += 4) {
        if (k >= 8 && meanLow(b, k, k + 4) - meanLow(b, k - 4, k) >= kDropRise) { *drop = true; return k; }
    }
    for (int k = b->downbeat; k + 2 <= b->beats; k += 4) {
        if (k >= 4 && meanLow(b, k, k + 4) - meanLow(b, k - 4, k) >= kSectionRise) return k;
    }
    int cue = -1;
    for (int k = b->downbeat; k + 2 <= b->beats; k += 4) {
        cue = k;
        if (k >= 8) break;
    }
    return cue;
}

// Two songs with a beat each but too far apart in tempo to stretch one onto the other: Spotify's fallback, a crossfade
// of kSGAutoMixFallbackSeconds centred on a downbeat of the old song that starts a phrase (every four bars), before its
// outro, and on the new song's cue, its bass handed over there. It used to be a cut on the bar, eased in over half a
// bar at most (device, 2026-12-09: "it doesnt ease into it"); Spotify never cuts unless told to.
static bool crossfade(const SGAutoMixPlanInput *in, const SGAutoMixBeats *a, const SGAutoMixBeats *b, int cue, bool drop,
                      SGAutoMixPlan *out, const char *how) {
    if (cue < 0) return blend(in, b, out, "Spotify's fallback over the old song's end: the new song's bars were not read");
    double pA = a->period, pB = b->period, half = fmin(in->longestIntro, kSGAutoMixFallbackSeconds) / 2 * in->rate;
    double firstDown = in->aAnalyzed + a->firstBeat + a->downbeat * pA;
    double outro = outroStart(a, firstDown, pA);
    double limit = outro > 0 && outro + half <= in->aTo ? outro : in->aTo - half;
    double last = -1, phrase = -1;
    int bar = 0;
    for (double d = firstDown; d <= limit; d += 4 * pA, bar++) {
        if (d - half < in->aFrom) continue;
        last = d;
        if (bar % 4 == 0) phrase = d;
    }
    double exit = phrase > 0 ? phrase : last;
    if (exit < 0) return blend(in, b, out, "Spotify's fallback over the old song's end: too little of it left for a bar");
    // The new song's cue, with half the crossfade of it before.
    double cueFrame = in->bFrom + b->firstBeat + cue * pB;
    while (cueFrame - half < in->bFrom && cue + 4 < b->beats) { cue += 4; cueFrame += 4 * pB; }
    if (cueFrame - half < in->bFrom) return blend(in, b, out, "Spotify's fallback over the old song's end: the new song's bars were not read");
    out->beatmatched = false;
    out->cut = false;
    out->drop = drop;
    out->aRate = 1;
    out->rampFrames = 0;
    out->aStart = (uint64_t)llround(exit - half);
    out->bStart = (uint64_t)llround(cueFrame - half);
    out->introFrames = (uint32_t)llround(half);
    out->outroFrames = (uint32_t)llround(fmin(half, in->aTo - exit));
    out->barFrames = (uint32_t)llround(4 * pB);
    out->preset = SGAutoMixPresetFallback;
    out->fallback = true;
    out->split = true;
    out->stepFrames = (out->introFrames + out->outroFrames) / 16;
    out->introBeats = 0;
    out->cueSeconds = (cueFrame - in->bFrom) / in->rate;
    out->skipSeconds = (double)(out->bStart - in->bFrom) / in->rate;
    out->outroSkipped = fmax(0, (in->aTo - exit - out->outroFrames) / in->rate);
    out->how = how;
    return true;
}

bool SGAutoMixMakePlan(const SGAutoMixPlanInput *in, const SGAutoMixBeats *a, const SGAutoMixBeats *b, SGAutoMixPlan *out) {
    memset(out, 0, sizeof *out);
    out->bpmA = a ? a->bpm : 0;
    out->bpmB = b ? b->bpm : 0;
    if (!a || !b || a->bpm <= 0 || b->bpm <= 0) return blend(in, b, out, "Spotify's fallback over the old song's end: no beat in one of the songs");
    if (a->confidence < kLeastConfidence || b->confidence < kLeastConfidence) return blend(in, b, out, "Spotify's fallback over the old song's end: no clear beat");
    double pA = a->period, pB = b->period, s = pA / pB;

    bool drop = false;
    int cue = findCue(b, &drop);
    if (fabs(s - 1) > kWidestStretch) return crossfade(in, a, b, cue, drop, out, "Spotify's fallback, a crossfade on the cues: tempos too far apart to match");
    if (!in->canStretch) {
        if (fabs(s - 1) > 0.02) return crossfade(in, a, b, cue, drop, out, "Spotify's fallback, a crossfade on the cues: no time-stretch unit");
        s = 1;
    }
    if (cue < 0) return blend(in, b, out, "Spotify's fallback over the old song's end: the new song's bars were not read");

    int longest = (int)floor(in->longestIntro / (pB / in->rate) / 4) * 4;
    if (longest < 4) longest = 4;
    int intro = cue < 4 ? cue : (cue < longest ? cue / 4 * 4 : longest);

    // The old song: its cue is the downbeat its outro starts on, so the outro is left out, or without one its last
    // downbeat that leaves the fade's beats before its sound ends; as late as the intro allows.
    double firstDown = in->aAnalyzed + a->firstBeat + a->downbeat * pA;
    double outro = outroStart(a, firstDown, pA);
    double limit = outro > 0 && outro + kOutroBeats * pA < in->aTo ? outro + kOutroBeats * pA : in->aTo;
    for (; intro >= 0; intro -= 4) {
        double introOut = intro * pB;
        double ramp = fmin(4 * pB, introOut / 3);
        double before = intro > 0 ? ramp * (1 + s) / 2 + (introOut - ramp) * s : 0;
        // Downbeats past what was analyzed are the grid run on: the old song's tail is read up to its end.
        double last = -1;
        for (double d = firstDown; d + kOutroBeats * pA <= limit; d += 4 * pA) last = d;
        if (last < 0) break;
        double start = last - before;
        if (start < in->aFrom) {
            if (intro == 0) break;
            continue;
        }
        out->beatmatched = true;
        out->drop = drop;
        out->aRate = s;
        out->rampFrames = (uint32_t)ramp;
        out->aStart = (uint64_t)llround(start);
        out->bStart = in->bFrom + (uint64_t)llround(b->firstBeat + (cue - intro) * pB);
        // Spotify's Rise: the overlap ends on the cue, where the new song's bass lands and the old song is gone.
        out->introFrames = (uint32_t)llround(introOut);
        out->outroFrames = 0;
        out->barFrames = (uint32_t)llround(4 * pB);
        out->preset = SGAutoMixPresetRise;
        out->split = false;
        out->stepFrames = (uint32_t)llround(pB / 4);
        out->introBeats = intro;
        out->cueSeconds = (b->firstBeat + cue * pB) / in->rate;
        out->skipSeconds = (double)(out->bStart - in->bFrom) / in->rate;
        out->outroSkipped = fmax(0, (in->aTo - (last + kOutroBeats * pA)) / in->rate);
        out->how = drop ? "beat-matched onto the next song's drop" : "beat-matched, bass swapped on a downbeat";
        return true;
    }
    return crossfade(in, a, b, cue, drop, out, "Spotify's fallback, a crossfade on the cues: too little of the old song left to beat-match");
}

const char *SGAutoMixPresetName(int preset) {
    switch (preset) {
        case SGAutoMixPresetRise: return "Rise";
        case SGAutoMixPresetBlend: return "Blend";
        case SGAutoMixPresetWave: return "Wave";
        case SGAutoMixPresetFade: return "Fade";
        case SGAutoMixPresetMelt: return "Melt";
        case SGAutoMixPresetFallback: return "fallback crossfade";
    }
    return "none";
}

void SGAutoMixPlanStyle(SGAutoMixPlan *plan, int volume, int eq, int effect) {
    plan->volume = (uint8_t)volume;
    plan->eq = (uint8_t)eq;
    plan->effect = (uint8_t)effect;
    plan->eased = false;
    plan->sound = NULL;
    if (!plan->cut) return;
    if (volume == SGAutoMixVolumeCut) {
        plan->sound = "a hard cut, as set";
        return;
    }
    // A cut not set as one: none is planned now (Spotify's fallback crossfades instead), but one would be eased, the
    // DJ's echo out: the old song's last beat rings on over the new one, which rises in under it from its downbeat.
    plan->eased = true;
    if (effect == SGAutoMixEffectNone) {
        plan->effect = SGAutoMixEffectEcho;
        plan->sound = "eased cut: the old song's last beat echoes out, the new song rises in over half a bar";
    } else {
        plan->sound = "eased cut: the new song rises in over half a bar under the effect set";
    }
}

#pragma mark - from Spotify's maps

// The bar start nearest `t`, or `t` without bars.
static double nearestBar(const SGAutoMixSongMap *m, double t) {
    double best = t, gap = 1e9;
    for (int i = 0; i < m->bars; i++) {
        double d = fabs(m->bar[i] - t);
        if (d < gap) { gap = d; best = m->bar[i]; }
    }
    return best;
}

static double sectionEnd(const SGAutoMixSongMap *m, int i) {
    return i + 1 < m->sections ? m->sectionStart[i + 1] : m->duration;
}

static double loudest(const SGAutoMixSongMap *m) {
    double most = -100;
    for (int i = 0; i < m->sections; i++) most = fmax(most, m->sectionLoudness[i]);
    return most;
}

double SGAutoMixExitTime(const SGAutoMixSongMap *a, double fade) {
    double end = a->duration - fade;
    if (a->sections > 1) {
        double most = loudest(a);
        int last = -1;
        for (int i = 0; i < a->sections; i++) if (a->sectionLoudness[i] >= most - 3) last = i;
        if (last >= 0) {
            double over = sectionEnd(a, last);
            if (over < end - 1 && over >= a->duration / 2) end = over;
        }
    }
    double bar = nearestBar(a, end);
    return bar > a->duration - fade ? nearestBar(a, end - 2 * 60 / fmax(a->tempo, 1)) : bar;
}

double SGAutoMixEntryTime(const SGAutoMixSongMap *b) {
    if (b->sections < 2) return 0;
    double most = loudest(b);
    for (int i = 1; i < b->sections; i++) {
        if (b->sectionStart[i] >= 8 && b->sectionLoudness[i] >= most - 2 && b->sectionStart[i] < b->duration / 2) {
            return nearestBar(b, b->sectionStart[i]);
        }
    }
    return nearestBar(b, b->sectionStart[1]);
}

bool SGAutoMixEntryIsDrop(const SGAutoMixSongMap *b, double entry) {
    for (int i = 1; i < b->sections; i++) {
        if (fabs(b->sectionStart[i] - entry) < 2) return b->sectionLoudness[i] - b->sectionLoudness[i - 1] >= 4;
    }
    return false;
}

bool SGAutoMixMapsBeatMatch(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, bool canStretch, bool canGlide) {
    if (a->tempo <= 0 || b->tempo <= 0 || !canStretch) return false;
    double s = b->tempo / a->tempo;
    if (fabs(s * 2 - 1) < fabs(s - 1)) s *= 2;
    else if (fabs(s / 2 - 1) < fabs(s - 1)) s /= 2;
    return fabs(s - 1) <= (canGlide ? kWidestGlide : kWidestStretch);
}

double SGAutoMixEntrySeek(const SGAutoMixSongMap *b, double entry, double intro) {
    double target = entry - intro, best = 0;
    for (int i = 0; i < b->bars; i++) {
        if (b->bar[i] > target + 0.05) break;
        best = b->bar[i];
    }
    // A quarter second before that bar: pinning moves the new song's zero by up to a quarter beat, and a seek on the bar
    // itself then left it a few ms short of what was read (harness: 8 bars of Blend planned as 6). A whole bar more
    // would be read too late when the exit is near (harness LEFT=40: no plan).
    return best < 3 ? 0 : best - 0.25;
}

#pragma mark - the chooser, Spotify's way

// core-automix's compiled defaults in Spotify 9.2.4 (its registration code; remote config can move them).
static const double kMostBars = 16, kMostSeconds = 35, kMostShare = 0.20;   // max_auto_transition_length_bars/_seconds/_fraction
static const double kLeastScore = 0.40;                                      // auto_transition_base_score_threshold
static const double kNotBest = 0.95;                                         // auto_transition_cuepoint_non_best_factor
static const double kKneeShare = 0.15, kKneeSeconds = 90;                    // auto_transition_diminish_score_knee_*
static const double kClash[3] = {0.90, 0.80, 0.60};                          // key_compatibility_incompatible_short/medium/long
// Ours (guesses, to check on the device): Spotify gates beat-matching on its own model's downbeat confidence (0.40); the
// analysis here is the older one, whose bar confidences run lower, so only a grid it all but disowns (under 0.10 over the
// overlap), or a tempo it is under 0.10 sure of, has no steady beat. A key it is under 0.2 sure of counts as unknown.
static const double kLeastGrid = 0.10, kLeastTempoConfidence = 0.10, kLeastKeyConfidence = 0.2;
static const int kLengths[] = {16, 12, 8, 6, 4, 2};

// The section `t` is in, -1 without sections.
static int sectionAt(const SGAutoMixSongMap *m, double t) {
    int found = -1;
    for (int i = 0; i < m->sections; i++) if (m->sectionStart[i] <= t + 0.05) found = i;
    return m->sections ? (found < 0 ? 0 : found) : -1;
}

static double loudnessAt(const SGAutoMixSongMap *m, double t) {
    int i = sectionAt(m, t);
    return i >= 0 ? m->sectionLoudness[i] : m->loudness;
}

// The bars' mean confidence over [from, to), -1 when the map has none there.
static double gridOver(const SGAutoMixSongMap *m, double from, double to) {
    if (!m->barConfidence) return -1;
    double sum = 0;
    int n = 0;
    for (int i = 0; i < m->bars; i++) {
        if (m->bar[i] >= from && m->bar[i] < to && m->barConfidence[i] >= 0) { sum += m->barConfidence[i]; n++; }
    }
    return n ? sum / n : -1;
}

static double barSeconds(const SGAutoMixSongMap *m) {
    return m->bars > 1 ? (m->bar[m->bars - 1] - m->bar[0]) / (m->bars - 1) : 4 * 60 / m->tempo;
}

// The Camelot wheel's number (1 to 12, a fifth up a step round; a minor key shares its relative major's) and letter (A
// minor, B major); 0 when the key is unknown or unsure.
static int camelot(const SGAutoMixSongMap *m, bool *minor) {
    if (!(m->key >= 0 && m->key <= 11) || !(m->mode >= 0) || m->keyConfidence < kLeastKeyConfidence) return 0;
    *minor = m->mode < 0.5;
    return (((int)m->key * 7) % 12 + (*minor ? 4 : 7)) % 12 + 1;
}

// Spotify's three compatible tiers: the same key, one step round the wheel, or the relative key.
static bool keysClash(int na, bool ma, int nb, bool mb) {
    if (!na || !nb) return false;
    if (na == nb) return false;
    int d = abs(na - nb);
    return !(ma == mb && (d == 1 || d == 11));
}

// Score of a cue that skips `skip` seconds of a song: whole up to the knee (15% of it or 90 s), then falling.
static double diminish(double skip, double duration) {
    double knee = fmin(kKneeShare * duration, kKneeSeconds);
    return skip <= knee ? 1 : fmax(0.5, 1 - 0.5 * (skip - knee) / fmax(knee, 1));
}

typedef struct { double at, score; } Cue;

static int addCue(Cue *cues, int count, int most, double at, double score) {
    for (int i = 0; i < count; i++) {
        if (fabs(cues[i].at - at) < 0.5) {
            if (score > cues[i].score) cues[i].score = score;
            return count;
        }
    }
    if (count < most) cues[count++] = (Cue){at, score};
    return count;
}

// The old song's cues: where its last loud section ends (its best), the starts of its sections in its second half and
// the bar its fade-out starts on, each leaving 4 s to its end (the best already leaves the 3 s it needs).
static int exitCues(const SGAutoMixSongMap *a, const SGAutoMixChoiceInput *in, Cue *cues, int most) {
    if (in->exit > 0) { cues[0] = (Cue){in->exit, 1}; return 1; }
    int n = 0;
    double best = SGAutoMixExitTime(a, 3), latest = a->duration - 4;
    if (best >= in->earliestExit) n = addCue(cues, n, most, best, 1);
    for (int i = 1; i < a->sections; i++) {
        double t = nearestBar(a, a->sectionStart[i]);
        if (t >= a->duration / 2 && t >= in->earliestExit && t <= latest) n = addCue(cues, n, most, t, kNotBest);
    }
    if (a->startOfFadeOut > a->duration / 2) {
        double t = nearestBar(a, a->startOfFadeOut);
        if (t >= in->earliestExit && t <= latest) n = addCue(cues, n, most, t, kNotBest);
    }
    return n;
}

// The new song's: its first full section (its best), the starts of its sections in its first 40% and the bar its
// fade-in ends on.
static int entryCues(const SGAutoMixSongMap *b, const SGAutoMixChoiceInput *in, Cue *cues, int most) {
    if (in->entry >= 0) { cues[0] = (Cue){in->entry, 1}; return 1; }
    int n = addCue(cues, 0, most, SGAutoMixEntryTime(b), 1);
    for (int i = 1; i < b->sections; i++) {
        double t = nearestBar(b, b->sectionStart[i]);
        if (t > 2 && t <= 0.4 * b->duration) n = addCue(cues, n, most, t, kNotBest);
    }
    if (b->endOfFadeIn > 2 && b->endOfFadeIn <= 0.4 * b->duration) n = addCue(cues, n, most, nearestBar(b, b->endOfFadeIn), kNotBest);
    // The hint's entry, as one more cue of the rest (the chooser leans to it, SGAutoMixChoose).
    if (in->hint.on && in->hint.entry > 2 && in->hint.entry <= 0.4 * b->duration) n = addCue(cues, n, most, nearestBar(b, in->hint.entry), kNotBest);
    return n;
}

// How much the hint leans toward an overlap that passes every rule: a few percent each for its preset, its length (half
// that a step away) and its entry. 1 without a hint.
static double hintLean(const SGAutoMixHint *hint, int preset, int bars, double entry) {
    if (!hint->on) return 1;
    double lean = 1;
    if (hint->preset && preset == hint->preset) lean *= 1.06;
    if (hint->bars) {
        int steps = 0;
        for (size_t k = 0; k < sizeof kLengths / sizeof *kLengths; k++) {
            if (kLengths[k] == bars) steps -= (int)k;
            if (kLengths[k] == hint->bars) steps += (int)k;
        }
        lean *= steps == 0 ? 1.05 : abs(steps) == 1 ? 1.02 : 1;
    }
    if (hint->entry >= 0 && fabs(entry - hint->entry) < 0.5) lean *= 1.06;
    return lean;
}

// Whether the hint's preset may stand in for the chooser's own on an overlap: never over clashing keys (Wave hides
// them), Rise only on a grid sure enough for the bass to land, and Blend not on a loose grid (a crossfade hides the
// drift there), as presetFor holds them.
static bool hintPresetFits(const SGAutoMixHint *hint, bool clash, double grid) {
    if (!hint->on || clash) return false;
    switch (hint->preset) {
        case SGAutoMixPresetRise: return grid < 0 || grid >= 0.35;
        case SGAutoMixPresetBlend: return !(grid >= 0 && grid < 0.25);
        case SGAutoMixPresetFade: case SGAutoMixPresetMelt: return true;
    }
    return false;
}

// The preset for an overlap, from the songs (Spotify ranks its presets per overlap by rules it keeps on its servers;
// these follow what each preset is made for, a guess): clashing keys under filters, a drop with the bass landing on it,
// quiet songs melting, a song winding down or a loose grid crossfaded, the rest voice to voice.
static int presetFor(bool clash, bool drop, double grid, double aLoud, double bLoud, const char **why) {
    if (clash) { *why = "the keys clash, so filters over both hide it"; return SGAutoMixPresetWave; }
    if (drop && (grid < 0 || grid >= 0.35) && aLoud >= -10) { *why = "onto the next song's drop: its bass lands on it"; return SGAutoMixPresetRise; }
    if (fmax(aLoud, bLoud) < -13) { *why = "both quiet, so each melts through a high-pass"; return SGAutoMixPresetMelt; }
    if (bLoud < aLoud - 5) { *why = "winding down: an S-curve crossfade"; return SGAutoMixPresetFade; }
    if (grid >= 0 && grid < 0.25) { *why = "a loose grid, so a crossfade hides any drift"; return SGAutoMixPresetFade; }
    *why = "voice to voice: a 3 band fade, the basses swapped in the middle";
    return SGAutoMixPresetBlend;
}

// How much a length is liked: Spotify's caps go to 16 bars; 8 is where its presets are drawn (a guess past that).
static double lengthScore(int bars) {
    switch (bars) {
        case 16: return 0.95;
        case 12: return 0.98;
        case 8: return 1;
        case 6: return 0.97;
        case 4: return 0.92;
    }
    return 0.85;
}

bool SGAutoMixChoose(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, const SGAutoMixChoiceInput *in, SGAutoMixChoice *out) {
    memset(out, 0, sizeof *out);
    out->gridA = out->gridB = -1;
    if (!(a->tempo > 0) || !(b->tempo > 0) || a->bars < 2 || b->bars < 2 || !(a->duration > 0) || !(b->duration > 0)) return false;
    Cue exits[12], entries[12];
    int nx = exitCues(a, in, exits, 12), ne = entryCues(b, in, entries, 12);
    if (!nx || !ne) return false;
    double s = b->tempo / a->tempo;
    if (fabs(s * 2 - 1) < fabs(s - 1)) s *= 2;
    else if (fabs(s / 2 - 1) < fabs(s - 1)) s /= 2;
    double gap = fabs(s - 1);
    out->gap = gap;
    bool steady = !(a->tempoConfidence >= 0 && a->tempoConfidence < kLeastTempoConfidence)
                  && !(b->tempoConfidence >= 0 && b->tempoConfidence < kLeastTempoConfidence);
    bool tempos = (in->canGlide && gap <= kWidestGlide) || (in->canStretch && gap <= kWidestStretch);
    // Spotify's own limit is 10%; past it only the glide, which moves both songs, reaches (16%), and scores less.
    double tempoScore = gap <= 0.05 ? 1 : gap <= 0.10 ? 0.95 : 0.85;
    bool minorA = false, minorB = false;
    int na = camelot(a, &minorA), nb = camelot(b, &minorB);
    if (na) snprintf(out->keyA, sizeof out->keyA, "%d%c", na, minorA ? 'A' : 'B');
    if (nb) snprintf(out->keyB, sizeof out->keyB, "%d%c", nb, minorB ? 'A' : 'B');
    bool clash = keysClash(na, minorA, nb, minorB);
    double barA = barSeconds(a), barB = barSeconds(b);
    double most = fmin(kMostSeconds, kMostShare * fmin(a->duration, b->duration));
    if (in->longestOverlap > 0) most = fmin(most, in->longestOverlap);
    // `best` ranks by the score and the hint's lean; the lean counts only at 0.40 and up, so it never lifts an overlap
    // over Spotify's floor or one under it past one above it.
    double best = -1;
    bool gridless = true, hintPreset = false;
    double unhintedBest = -1;
    // All exit/entry combinations share the same two song peaks and the same measurements
    // at each cue. Walk the bars once per cue, preserving the order used to break score ties.
    double aMost = -100, bMost = -100;
    struct { double intro, loud, grid; bool drop; } measured[sizeof entries / sizeof *entries];
    if (steady && tempos) {
        for (int i = 0; i < a->sections; i++) aMost = fmax(aMost, a->sectionLoudness[i]);
        for (int i = 0; i < b->sections; i++) bMost = fmax(bMost, b->sectionLoudness[i]);
        for (int e = 0; e < ne; e++) {
            double entry = entries[e].at;
            measured[e].intro = loudnessAt(b, entry - 1);
            measured[e].loud = loudnessAt(b, entry + 1);
            measured[e].grid = gridOver(b, entry - 8 * barB, entry + 4 * barB);
            measured[e].drop = SGAutoMixEntryIsDrop(b, entry);
        }
    }
    for (int x = 0; x < nx && steady && tempos; x++) {
        double exit = exits[x].at, aLoud = loudnessAt(a, exit - 1);
        double gridA = gridOver(a, exit - 8 * barA, exit + 0.05);
        if (gridA >= 0 && gridA < kLeastGrid) continue;
        for (int e = 0; e < ne; e++) {
            double entry = entries[e].at, bIntro = measured[e].intro, bLoud = measured[e].loud;
            double gridB = measured[e].grid;
            if (gridB >= 0 && gridB < kLeastGrid) continue;
            gridless = false;
            double grid = gridA < 0 ? gridB : gridB < 0 ? gridA : fmin(gridA, gridB);
            double gridScore = grid < 0 ? 1 : fmin(1, 0.7 + 0.3 * grid / 0.4);
            const char *ownWhy;
            int own = presetFor(clash, measured[e].drop, grid, aLoud, bLoud, &ownWhy);
            // Two full sections on top of each other (the old song still at its loudest, the new one already at its
            // own) are a wall of sound, the nearest the map comes to two voices at once: shorter is better.
            bool dense = aLoud >= aMost - 2 && bIntro >= bMost - 2;
            // The chooser's own preset, and the hint's where it may stand in.
            int presets[2] = {own, 0};
            int kinds = 1;
            if (hintPresetFits(&in->hint, clash, grid) && in->hint.preset != own) presets[kinds++] = in->hint.preset;
            for (int p = 0; p < kinds; p++)
            for (size_t k = 0; k < sizeof kLengths / sizeof *kLengths; k++) {
                int preset = presets[p];
                const char *why = p == 0 ? ownWhy : in->hint.why ? in->hint.why : "the DJ's hint";
                int bars = kLengths[k];
                if (bars > kMostBars) continue;
                double before = preset == SGAutoMixPresetRise ? bars * barB : bars / 2 * barB;
                double after = preset == SGAutoMixPresetRise ? 0 : bars / 2 * barB;
                if (before > in->longestBefore + 0.25 || before + after > most + 0.25) continue;
                if (in->longestAfter >= 0 && after > in->longestAfter + 0.05) continue;
                // The new song's bars before its cue, and the old song's past its own at up to the glide's pace.
                if (entry - before < b->bar[0] - 0.05 || exit + after * (1 + gap) > a->duration - 1) continue;
                if (in->latestEnd > 0 && exit + SGAutoMixTailPast(after, 4 * 60 / a->tempo, in->tailLeast) > in->latestEnd) continue;
                double cue = exits[x].score * entries[e].score * diminish(a->duration - exit - after, a->duration)
                             * diminish(entry - before, b->duration);
                double key = clash ? kClash[bars <= 4 ? 0 : bars <= 8 ? 1 : 2] : 1;
                double energy = (dense && preset != SGAutoMixPresetFade && preset != SGAutoMixPresetMelt ? (bars > 8 ? 0.75 : bars > 4 ? 0.85 : 1) : 1)
                                * (bLoud < aLoud - 6 ? 0.9 : 1);
                double score = cue * key * energy * tempoScore * gridScore * lengthScore(bars);
                if (p == 0 && score > unhintedBest) unhintedBest = score;
                double rank = score >= kLeastScore ? score * hintLean(&in->hint, preset, bars, entry) : score;
                if (rank <= best + 1e-9) continue;
                best = rank;
                *out = (SGAutoMixChoice){exit, entry, preset, bars, before, after, true, score, cue, key, energy, tempoScore,
                                         gridScore, gap, gridA, gridB, "", "", why, false};
                hintPreset = p == 1;
            }
        }
    }
    if (na) snprintf(out->keyA, sizeof out->keyA, "%d%c", na, minorA ? 'A' : 'B');
    if (nb) snprintf(out->keyB, sizeof out->keyB, "%d%c", nb, minorB ? 'A' : 'B');
    if (best >= kLeastScore) {
        // Whether the hint moved the pick off what the score alone would take, for the log.
        out->hinted = in->hint.on && (hintPreset || out->score + 1e-9 < unhintedBest);
        return true;
    }
    // Spotify's fallback: a crossfade on the best cues, the most of each song heard.
    double cueBest = -1, bestScore = best;
    for (int x = 0; x < nx; x++) {
        for (int e = 0; e < ne; e++) {
            double half = kSGAutoMixFallbackSeconds / 2;
            double afterCue = in->longestAfter >= 0 ? fmin(half, in->longestAfter) : half;
            if (exits[x].at + half > a->duration - 1) continue;
            if (in->latestEnd > 0 && exits[x].at + SGAutoMixTailPast(afterCue, 4 * 60 / a->tempo, in->tailLeast) > in->latestEnd) continue;
            // Half the crossfade comes before the new song's cue: one in its first seconds has no room for it, and the
            // engine would drop the crossfade for the plan from the sound.
            if (entries[e].at < half) continue;
            double cue = exits[x].score * entries[e].score * diminish(a->duration - exits[x].at - half, a->duration)
                         * diminish(entries[e].at - half, b->duration);
            if (cue <= cueBest + 1e-9) continue;
            cueBest = cue;
            out->exit = exits[x].at;
            out->entry = entries[e].at;
        }
    }
    if (cueBest < 0) return false;
    out->preset = SGAutoMixPresetFallback;
    out->bars = 0;
    out->before = out->after = kSGAutoMixFallbackSeconds / 2;
    if (in->longestAfter >= 0) out->after = fmin(out->after, in->longestAfter);
    out->beatmatch = false;
    out->cueScore = cueBest;
    out->score = bestScore > 0 ? bestScore : 0;
    out->gap = gap;
    out->why = !steady ? "no steady beat in one of the songs"
             : !tempos ? (gap > kWidestGlide ? "tempos too far apart even to glide" : "no time-stretch unit for the tempo gap")
             : gridless ? "the analysis is not sure of the bars where they would meet"
             : best < 0 ? "no overlap fits the songs and the Transition length"
                        : "the best overlap scored under Spotify's 0.40";
    return true;
}

// At 4x, reading the first six seconds takes 1.5 s. Leave another 1.5 s for the
// track change, pinning and adoption. Seeking or gentle reads keep the full 6 s.
static const double kFromStartRoom = 3, kSeekRoom = 6;

bool SGAutoMixFitGather(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, SGAutoMixChoiceInput in,
                        double pulled, double held, double target, double ratio, SGAutoMixChoice *choice) {
    if (in.exit > 0 || !choice->beatmatch || !(ratio > 0) || !(target > 0)) return false;
    double tail = SGAutoMixTailPast(choice->after, 240 / a->tempo, in.tailLeast);
    bool seek = SGAutoMixEntrySeek(b, choice->entry, fmax(choice->before, 240 / b->tempo)) > 0;
    double need = tail + choice->before * (1 + choice->gap) + (seek ? kSeekRoom : kFromStartRoom);
    // Only the extra fraction of each pull stays in the ring. Leave a little for
    // polling the exit and the first player report. Never speed up the decoder.
    double earliest = pulled + fmax(0, need + 0.2 - held) * (1 + ratio) / ratio - tail;
    if (target < need || choice->exit >= earliest) return false;
    in.entry = choice->entry;
    in.longestBefore = fmin(in.longestBefore, choice->before);
    in.longestAfter = choice->after;
    for (int i = 0; i < a->bars; ++i) {
        in.exit = a->bar[i];
        if (in.exit < earliest) continue;
        if (in.exit + tail > in.latestEnd) break;
        SGAutoMixChoice later;
        if (SGAutoMixChoose(a, b, &in, &later) && later.beatmatch && later.bars == choice->bars &&
            later.preset == choice->preset) {
            *choice = later;
            return true;
        }
    }
    return false;
}

bool SGAutoMixChooseHeld(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, SGAutoMixChoiceInput in,
                         double untilExit, bool fastLookahead, SGAutoMixChoice *out) {
    if (fastLookahead && untilExit < in.longestBefore + kSeekRoom) {
        SGAutoMixChoiceInput direct = in;
        direct.longestBefore = fmin(in.longestBefore, untilExit - kFromStartRoom);
        if (SGAutoMixChoose(a, b, &direct, out) && out->beatmatch &&
            out->before * (1 + out->gap) + kFromStartRoom <= untilExit &&
            SGAutoMixEntrySeek(b, out->entry, fmax(out->before, 240 / b->tempo)) == 0) return true;
    }
    in.longestBefore = fmin(in.longestBefore, untilExit - kSeekRoom);
    return SGAutoMixChoose(a, b, &in, out);
}

// The map's hits: at each segment's start, how far its loudness rises to its peak (dB), on a 5 ms grid from `from`
// seconds, spread over the next and the one before so a hit 5 ms off still meets.
static void mapHits(const SGAutoMixSongMap *m, double from, double step, long points, double *hits) {
    memset(hits, 0, sizeof(double) * points);
    for (int i = 0; i < m->segments; i++) {
        long k = lround((m->segmentStart[i] - from) / step);
        if (k < -1 || k > points) continue;
        double rise = fmax(0, m->segmentPeak[i] - m->segmentLoudness[i]) + 1;
        for (long j = k - 1; j <= k + 1; j++) if (j >= 0 && j < points) hits[j] += j == k ? rise : rise / 2;
    }
}

double SGAutoMixMapZero(const float *mono, uint32_t frames, double rate, const SGAutoMixSongMap *m, double lo, double hi,
                        double from, double seconds, double *score) {
    *score = 0;
    long hop = lround(rate / 200);
    long windows = hop > 0 ? (long)frames / hop : 0;
    long points = lround(seconds * 200);
    if (m->segments < 2 || windows < 4 || points < 200) return lo;
    double step = (double)hop / rate;
    // The sound's hits: how far the loudness of its changes (each frame less the one before, so a hit's attack counts
    // and a pad's hum hardly does) rises over each 5 ms past the 15 ms before (dB), spread as the map's are.
    double *level = malloc(sizeof(double) * windows), *heard = calloc(windows, sizeof(double)), *mapped = malloc(sizeof(double) * points);
    if (!level || !heard || !mapped) {
        free(level); free(heard); free(mapped);
        return lo;
    }
    for (long w = 0; w < windows; w++) {
        double sum = 0;
        for (long i = w * hop; i < (w + 1) * hop; i++) {
            double d = i > 0 ? (double)mono[i] - mono[i - 1] : 0;
            sum += d * d;
        }
        level[w] = fmax(-90, 10 * log10(sum / hop + 1e-14));
    }
    for (long w = 3; w < windows; w++) {
        double rise = fmax(0, level[w] - fmax(level[w - 1], fmax(level[w - 2], level[w - 3])));
        for (long j = w - 1; j <= w + 1; j++) if (j < windows) heard[j] += j == w ? rise : rise / 2;
    }
    mapHits(m, from, step, points, mapped);
#ifdef SG_DEBUG_ZERO
    if (getenv("DBG")) {
        long first = lround((lo + (hi - lo) / 2 + from * rate) / hop);
        fprintf(stderr, "\n[from %.2f for %.2f s, center window %ld of %ld]\nmap:  ", from, seconds, first, windows);
        for (long k = 0; k < 160; k++) fprintf(stderr, "%c", mapped[k] > 0 ? '|' : '.');
        fprintf(stderr, "\nheard:");
        for (long k = 0; k < 160; k++) fprintf(stderr, "%c", first + k < windows && heard[first + k] > 3 ? '|' : '.');
        fprintf(stderr, "\n");
    }
#endif
    double mean = 0, spread = 0;
    for (long k = 0; k < points; k++) mean += mapped[k];
    mean /= points;
    for (long k = 0; k < points; k++) { mapped[k] -= mean; spread += mapped[k] * mapped[k]; }
    double best = lo, bestScore = 0;
    for (double z = lo; z <= hi && spread > 0; z += hop) {
        long first = lround((z + from * rate) / hop);
        if (first < 0 || first + points > windows) continue;
        double sum = 0, sum2 = 0, cross = 0;
        for (long k = 0; k < points; k++) { sum += heard[first + k]; sum2 += heard[first + k] * heard[first + k]; }
        double hMean = sum / points, hSpread = sum2 - points * hMean * hMean;
        if (hSpread <= 0) continue;
        for (long k = 0; k < points; k++) cross += (heard[first + k] - hMean) * mapped[k];
        double r = cross / sqrt(hSpread * spread);
#ifdef SG_DEBUG_ZERO
        if (getenv("DBG")) fprintf(stderr, "%.0f:%.2f ", (z - lo) / rate * 1000, r);
#endif
        if (r > bestScore) { bestScore = r; best = z; }
    }
    free(level);
    free(heard);
    free(mapped);
    *score = bestScore;
    return best;
}

// Spotify's fallback from the maps: a crossfade of kSGAutoMixFallbackSeconds centred on both cues, where the basses
// change hands. Short of room on one side, the other takes what it can; false when under 1.5 s fits.
static bool fallbackOnCues(const SGAutoMixPlanInput *in, double exitFrame, double cueFrame, double pB, double entry,
                           SGAutoMixPlan *out, const char *how) {
    double rate = in->rate, whole = fmin(in->longestIntro, kSGAutoMixFallbackSeconds) * rate, half = whole / 2;
    double roomBefore = fmin(exitFrame - (double)in->aFrom, cueFrame - (double)in->bFrom), roomAfter = (double)in->aTo - exitFrame;
    double pre = fmax(0, fmin(half, roomBefore)), post = fmax(0, fmin(half, roomAfter));
    if (pre < half) post = fmax(0, fmin(roomAfter, whole - pre));
    if (post < half) pre = fmax(0, fmin(roomBefore, whole - post));
    // Each side of the cue at least a second (from nothing on one side the other song would jump in), or all of it
    // before the cue.
    bool split = pre >= rate && post >= rate;
    if (!split) {
        pre = fmax(0, fmin(roomBefore, whole));
        post = 0;
    }
    if (pre + post < 1.5 * rate) return false;
    if (in->bTo && cueFrame - pre > (double)in->bTo) return false;
    out->beatmatched = false;
    out->cut = false;
    out->glide = false;
    out->aRate = 1;
    out->rampFrames = 0;
    out->aStart = (uint64_t)llround(exitFrame - pre);
    out->bStart = (uint64_t)llround(cueFrame - pre);
    out->introFrames = (uint32_t)llround(pre);
    out->outroFrames = (uint32_t)llround(post);
    out->barFrames = (uint32_t)llround(4 * pB);
    out->preset = SGAutoMixPresetFallback;
    out->fallback = true;
    out->split = split;
    out->stepFrames = (uint32_t)llround((pre + post) / 16);
    out->introBeats = 0;
    out->skipSeconds = entry - pre / rate;
    out->how = how;
    return true;
}

bool SGAutoMixMakeMapPlan(const SGAutoMixPlanInput *in, const SGAutoMixSongMap *a, double aZero, double exit,
                          const SGAutoMixSongMap *b, double bZero, double entry, SGAutoMixPlan *out) {
    memset(out, 0, sizeof *out);
    if (a->tempo <= 0 || b->tempo <= 0) return false;
    double rate = in->rate;
    double pA = 60 / a->tempo * rate, pB = 60 / b->tempo * rate;
    out->bpmA = a->tempo;
    out->bpmB = b->tempo;
    // The octave nearest: a song counted at double time by the analysis is still the same groove.
    double s = pA / pB;
    if (fabs(s * 2 - 1) < fabs(s - 1)) { s *= 2; pB /= 2; }
    else if (fabs(s / 2 - 1) < fabs(s - 1)) { s /= 2; pB *= 2; }
    double exitFrame = aZero + exit * rate, cueFrame = bZero + entry * rate;
    double bFromTime = (in->bFrom - bZero) / rate;
    bool drop = SGAutoMixEntryIsDrop(b, entry);
    out->cueSeconds = entry;
    out->outroSkipped = fmax(0, a->duration - exit);
    out->drop = drop;
    // The preset the chooser picked; without one, Rise onto a drop and Blend otherwise. A preset with its middle on the
    // cue takes `after` seconds of the old song past it; with none the whole overlap comes before the cue.
    int preset = in->preset ? in->preset : drop ? SGAutoMixPresetRise : SGAutoMixPresetBlend;
    bool split = preset != SGAutoMixPresetRise && in->after > 0;

    bool glide = in->canGlide && fabs(s - 1) <= kWidestGlide;
    if (!in->cutOnly && preset != SGAutoMixPresetFallback && (glide || (fabs(s - 1) <= kWidestStretch && in->canStretch))) {
        // The bars of the new song before its entry, as many as the chooser's length (the Transition length at most)
        // and the ring allow.
        double earliest = entry;
        for (int i = b->bars - 1; i >= 0; i--) {
            double t = b->bar[i];
            if (t >= entry) continue;
            if (entry - t > in->longestIntro + 0.25 || t < bFromTime) break;
            earliest = t;
        }
        // The old song past the cue: at s, the new song's pace, for the overlap's second half.
        double post = split ? in->after * rate : 0;
        for (;;) {
            // The new song's frames before its cue, and the output frames and old-song frames they take. Gliding, the
            // old song's rate goes linearly from 1 to s over the whole intro and the new one's is always the old one's
            // over s: the new song takes introOut (1 + s) / 2s of its frames and the old song s times as many, so
            // their beats, s apart in length, go by together all the way (both reach the cue and the exit at once).
            // Otherwise the new song plays at 1x and the old one ramps over at most a bar, then holds s.
            double bFrames = (entry - earliest) * rate, introOut, ramp, before;
            if (glide) {
                introOut = 2 * s * bFrames / (1 + s);
                ramp = introOut;
                before = s * bFrames;
            } else {
                introOut = bFrames;
                ramp = fmin(4 * pB, introOut / 3);
                before = introOut > 0 ? ramp * (1 + s) / 2 + (introOut - ramp) * s : 0;
            }
            double start = exitFrame - before;
            // Without a bar of intro there is nothing to move the tempo over (the old song would jump to s, harness
            // LEFT=40, 11% at once) nor to ease the new song in over: the fallback instead.
            bool room = bFrames >= 0.9 * 4 * pB;
            bool fits = room && start >= in->aFrom && exitFrame + fmax(post * s, pA / 4) <= in->aTo &&
                        (!in->bTo || cueFrame - bFrames <= (double)in->bTo);
            if (fits) {
                out->beatmatched = true;
                out->glide = glide;
                out->aRate = s;
                out->rampFrames = (uint32_t)ramp;
                out->aStart = (uint64_t)llround(start);
                out->bStart = (uint64_t)llround(cueFrame - bFrames);
                out->bIntroFrames = (uint32_t)llround(bFrames);
                out->introFrames = (uint32_t)llround(introOut);
                out->outroFrames = (uint32_t)llround(post);
                out->barFrames = (uint32_t)llround(4 * pB);
                out->preset = (uint8_t)preset;
                out->split = split;
                out->stepFrames = (uint32_t)llround(pB / 4);
                out->introBeats = (int)lround(bFrames / pB);
                out->skipSeconds = entry - (entry - earliest);
                out->outroSkipped = fmax(0, a->duration - exit - post * s / rate);
                out->how = glide ? (drop ? "from Spotify's maps: both tempos glide to meet, onto the next song's drop"
                                         : "from Spotify's maps: both tempos glide to meet, on the bar")
                                 : drop ? "from Spotify's maps: beat-matched onto the next song's drop" : "from Spotify's maps: beat-matched on the bar";
                return true;
            }
            // More intro starts the new song earlier: only when A's start was what did not fit.
            if (start >= in->aFrom || earliest >= entry) break;
            // A bar less of intro.
            double next = entry;
            for (int i = 0; i < b->bars; i++) if (b->bar[i] > earliest) { next = b->bar[i]; break; }
            earliest = next;
        }
    }
    if (in->cutOnly) {
        // A cut on the bar, as set: the old song's bass out over its last beat, the new song whole from its entry. The mix
        // starts kCutLead before that last beat, as an echo set on it takes the beat from before its hit.
        double into = pA + fmin(kCutLead * rate, pA / 8);
        if (exitFrame - into < in->aFrom || exitFrame + pA / 2 > in->aTo || cueFrame - into < in->bFrom) return false;
        if (in->bTo && cueFrame - into > (double)in->bTo) return false;
        out->cut = true;
        out->aRate = 1;
        out->aStart = (uint64_t)llround(exitFrame - into);
        out->bStart = (uint64_t)llround(cueFrame - into);
        out->introFrames = (uint32_t)llround(into);
        out->outroFrames = (uint32_t)llround(pA);
        out->barFrames = (uint32_t)llround(4 * pB);
        out->aBeatFrames = (uint32_t)llround(pA);
        out->introBeats = 1;
        out->skipSeconds = entry;
        out->how = "from Spotify's maps: cut on the bar, as set";
        return true;
    }
    // Spotify's fallback: never a cut it was not told to make.
    const char *why = preset == SGAutoMixPresetFallback ? "from Spotify's maps: Spotify's fallback, a crossfade on the cues, as chosen"
                    : fabs(s - 1) > (in->canGlide ? kWidestGlide : kWidestStretch) ? "from Spotify's maps: Spotify's fallback, a crossfade on the cues: tempos too far apart"
                    : !in->canStretch ? "from Spotify's maps: Spotify's fallback, a crossfade on the cues: no time-stretch unit"
                                      : "from Spotify's maps: Spotify's fallback, a crossfade on the cues: too little held to beat-match";
    return fallbackOnCues(in, exitFrame, cueFrame, pB, entry, out, why);
}

// A song's second 0 in the ring, from a guess: by loudness over `from` to `to` (song seconds), then to the hits.
static double pin(const float *mono, uint64_t monoFrom, uint32_t count, double rate, const SGAutoMixSongMap *m, double guess, double wide,
                  double from, double to, double *shift, double *score, double *grid) {
    *shift = *score = *grid = 0;
    double zero = guess;
    // Within under a quarter of a beat either way: hits come every half beat, so further a neighbour can look as right.
    double reach = fmin(wide, 0.22 * 60 / fmax(m->tempo, 60)) * rate, local = guess - (double)monoFrom;
    if (to - from >= 2) {
        double found = SGAutoMixMapZero(mono, count, rate, m, local - reach, local + reach, from, to - from, score);
        if (*score >= 0.3) {
            zero = found + (double)monoFrom;
            *shift = (zero - guess) / rate * 1000;
        }
    }
    double beats[kSGAutoMixMaxBeats];
    int n = 0;
    for (int k = 0; k < m->beats && n < kSGAutoMixMaxBeats; k++) {
        double at = zero + m->beat[k] * rate - (double)monoFrom;
        if (at > 0.1 * rate && at < count - 0.1 * rate) beats[n++] = at;
    }
    double offset = SGAutoMixGridOffset(mono, count, rate, beats, n);
    zero += offset;
    *grid = offset / rate * 1000;
    return zero;
}

bool SGAutoMixPlanFromMaps(const SGAutoMixPlanInput *in, const float *aMono, const SGAutoMixSongMap *a, double aZeroGuess,
                           double exit, const float *bMono, const SGAutoMixSongMap *b, double bZeroGuess, double entry,
                           SGAutoMixPlan *out, SGAutoMixPinning *pinning) {
    double rate = in->rate;
    uint32_t aCount = in->aTo > in->aAnalyzed ? (uint32_t)(in->aTo - in->aAnalyzed) : 0;
    uint32_t bCount = in->bTo > in->bFrom ? (uint32_t)(in->bTo - in->bFrom) : 0;
    // The old song over the 20 s before its exit, the new one over its first 8 s read.
    double aFirst = (in->aAnalyzed - aZeroGuess) / rate + 0.5, aLast = (in->aTo - aZeroGuess) / rate - 0.5;
    double aFrom = fmax(aFirst, fmin(exit, aLast) - 20);
    pinning->aZero = pin(aMono, in->aAnalyzed, aCount, rate, a, aZeroGuess, 0.15, aFrom, fmin(aLast, aFrom + 20),
                         &pinning->aShift, &pinning->aScore, &pinning->aGrid);
    double bFirst = (in->bFrom - bZeroGuess) / rate + 0.5, bLast = (in->bTo - bZeroGuess) / rate - 0.5;
    pinning->bZero = pin(bMono, in->bFrom, bCount, rate, b, bZeroGuess, 0.15, bFirst, fmin(bLast, bFirst + 8),
                         &pinning->bShift, &pinning->bScore, &pinning->bGrid);
    return SGAutoMixMakeMapPlan(in, a, pinning->aZero, exit, b, pinning->bZero, entry, out);
}
