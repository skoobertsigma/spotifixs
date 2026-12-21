// harness/automix/gains.c: the mix's gains frame by frame (SGAutoMixEngine.m's schedule) for each of Spotify's presets,
// its fallback, the sounds a listener can set for a pair and a cut, and the largest step any of them takes from one frame
// to the next. A step is a click: a gain that jumps from 0 to 1 in one frame (the hard cut) shows as 1, an eased one as a
// few hundred-thousandths. Also the level heard (each song's presence through its bands and filters, under the bus
// trim): its lowest and highest over the mix (a dip toward silence, or a bump), and the gains at the mix's last frame,
// where the new song goes on alone at 1.
//
//   gains [A_BPM B_BPM]     the old and the new song's tempos (128 and 126 by default)
//
// It includes the engine itself, so it builds with the stand-in time-stretch unit and SGAutoMixPlan.m only.
#include <stdio.h>
#include "../../tweak/Sources/Shared/AutoMix/SGAutoMixEngine.m"

uint64_t SGAutoMixHarnessNow(void) { return 0; }

static const double kRate = 44100;

// A beat-matched preset plan of `bars` bars of the new song: Rise's all before the cue, the rest centred on it.
static SGAutoMixPlan presetPlan(int preset, double bpmA, double bpmB, int bars, bool glide) {
    double pB = 60 / bpmB * kRate;
    SGAutoMixPlan p = {0};
    p.beatmatched = true;
    p.glide = glide;
    p.aRate = bpmB / bpmA;
    p.preset = (uint8_t)preset;
    p.split = preset != SGAutoMixPresetRise;
    p.introFrames = (uint32_t)llround((p.split ? bars / 2 : bars) * 4 * pB);
    p.outroFrames = p.split ? (uint32_t)llround(bars / 2 * 4 * pB) : 0;
    p.rampFrames = glide ? p.introFrames : (uint32_t)llround(4 * pB);
    p.barFrames = (uint32_t)llround(4 * pB);
    p.stepFrames = (uint32_t)llround(pB / 4);
    return p;
}

// Spotify's fallback: a crossfade centred on the cues (`split`), or over the old song's last seconds.
static SGAutoMixPlan fallbackPlan(double bpmB, bool split) {
    SGAutoMixPlan p = {0};
    double whole = kSGAutoMixFallbackSeconds * kRate;
    p.aRate = 1;
    p.preset = SGAutoMixPresetFallback;
    p.fallback = true;
    p.split = split;
    p.introFrames = (uint32_t)(split ? whole / 2 : whole);
    p.outroFrames = (uint32_t)(split ? whole / 2 : 0);
    p.barFrames = (uint32_t)llround(4 * 60 / bpmB * kRate);
    p.stepFrames = (uint32_t)(whole / 16);
    return p;
}

static SGAutoMixPlan cutPlan(double bpmA, double bpmB) {
    double pA = 60 / bpmA * kRate, pB = 60 / bpmB * kRate;
    SGAutoMixPlan p = {0};
    p.cut = true;
    p.aRate = 1;
    p.introFrames = (uint32_t)llround(pA + fmin(0.03 * kRate, pA / 8));   // SGAutoMixPlan.m's cut: kCutLead before the beat
    p.outroFrames = (uint32_t)llround(pA);
    p.barFrames = (uint32_t)llround(4 * pB);
    p.aBeatFrames = (uint32_t)llround(pA);
    return p;
}

static double heard(const SGAutoMixPlan *p, const Shape *s) {
    double trim = busTrim(p, s);
    double a = p->cut ? s->gA : presence(s->gA, s->aBass, s->aMid, s->aHigh, s->aCorner, s->aLow);
    double b = p->cut ? s->gB : presence(s->gB, s->bBass, s->bMid, s->bHigh, s->bCorner, s->bLow);
    return trim * sqrt(a * a + b * b);
}

static int failures;

static void run(const char *name, SGAutoMixPlan plan, int volume, int eq, int effect) {
    SGAutoMixPlanStyle(&plan, volume, eq, effect);
    R.rate = kRate;
    startEffect(&plan);
    uint64_t total = mixTotal(&plan), overlap = (uint64_t)plan.introFrames + plan.outroFrames;
    Shape last = schedule(&plan, 0);
    double stepA = 0, stepB = 0, stepBand = 0, stepTrim = 0, halfB = 0, fullB = 0, low = 1e9, high = 0, lowAt = 0, lastTrim = busTrim(&plan, &last);
    bool half = false, full = false;
    double firstA = last.gA, startHeard = heard(&plan, &last);
    for (uint64_t o = 1; o <= total; o++) {
        Shape s = schedule(&plan, (double)o);
        double trim = busTrim(&plan, &s);
        stepA = fmax(stepA, fabs(trim * s.gA - lastTrim * last.gA));
        stepB = fmax(stepB, fabs(trim * s.gB - lastTrim * last.gB));
        stepTrim = fmax(stepTrim, fabs(trim - lastTrim));
        double bands[6] = {s.aBass - last.aBass, s.aMid - last.aMid, s.aHigh - last.aHigh, s.bBass - last.bBass, s.bMid - last.bMid, s.bHigh - last.bHigh};
        for (int k = 0; k < 6; k++) stepBand = fmax(stepBand, fabs(bands[k]));
        if (o <= overlap) {
            double h = heard(&plan, &s);
            if (h < low) { low = h; lowAt = (double)o / overlap; }
            high = fmax(high, h);
        }
        if (!half && s.gB >= 0.5) { half = true; halfB = ((double)o - plan.introFrames) / kRate; }
        if (!full && s.gB >= 0.999) { full = true; fullB = ((double)o - plan.introFrames) / kRate; }
        last = s;
        lastTrim = trim;
    }
    double endHeard = heard(&plan, &last);
    bool clicks = !plan.cut || plan.eased ? stepA > 0.002 || stepB > 0.002 || stepBand > 0.05 : false;
    bool ends = fabs(last.gB - 1) > 1e-6 || last.gA > 1e-6 || fabs(lastTrim - 1) > 1e-6 || fabs(last.bBass) > 1e-6 || last.bLow > 0
                || last.bCorner >= 20 || fabs(firstA - 1) > 1e-6;
    bool dips = !plan.cut && low < 0.5;
    if (clicks || ends || dips) failures++;
    printf("%-26s %s%s | step a frame: A %.5f B %.5f band %.4f dB trim %.5f | heard %.2f (at %.2f)..%.2f (start %.2f end %.2f) | B half %+.2f s, "
           "whole %+.2f s from the cue | end A %.3f B %.3f (%.2f s mix)%s%s%s\n",
           name, plan.cut ? "cut" : SGAutoMixPresetName(plan.preset), plan.split ? " split" : "", stepA, stepB, stepBand, stepTrim, low, lowAt, high,
           startHeard, endHeard, halfB, fullB, last.gA, last.gB, total / kRate, clicks ? "  CLICK" : "", ends ? "  ENDS WRONG" : "",
           dips ? "  DIPS" : "");
}

int main(int argc, char **argv) {
    double a = argc > 2 ? atof(argv[1]) : 128, b = argc > 2 ? atof(argv[2]) : 126;
    printf("%.0f into %.0f BPM, 8 bars, glided\n", a, b);
    run("Rise", presetPlan(SGAutoMixPresetRise, a, b, 8, true), 0, 0, 0);
    run("Blend", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), 0, 0, 0);
    run("Wave", presetPlan(SGAutoMixPresetWave, a, b, 8, true), 0, 0, 0);
    run("Fade", presetPlan(SGAutoMixPresetFade, a, b, 8, true), 0, 0, 0);
    run("Melt", presetPlan(SGAutoMixPresetMelt, a, b, 8, true), 0, 0, 0);
    run("Rise, 2 bars", presetPlan(SGAutoMixPresetRise, a, b, 2, true), 0, 0, 0);
    run("Blend, 16 bars", presetPlan(SGAutoMixPresetBlend, a, b, 16, true), 0, 0, 0);
    run("Blend, stretched (ramp)", presetPlan(SGAutoMixPresetBlend, a, b, 8, false), 0, 0, 0);
    run("fallback on the cues", fallbackPlan(b, true), 0, 0, 0);
    run("fallback at the end", fallbackPlan(b, false), 0, 0, 0);
    printf("set for the pair, over Blend\n");
    run("volume Rise", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), SGAutoMixVolumeRise, 0, 0);
    run("volume Fade", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), SGAutoMixVolumeFade, 0, 0);
    run("volume Crossfade", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), SGAutoMixVolumeCrossfade, 0, 0);
    run("EQ Bass Swap", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), 0, SGAutoMixEQBassSwap, 0);
    run("EQ Filter Sweep", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), 0, SGAutoMixEQFilter, 0);
    run("EQ Full", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), 0, SGAutoMixEQFull, 0);
    run("Rise + Full", presetPlan(SGAutoMixPresetRise, a, b, 8, true), SGAutoMixVolumeRise, SGAutoMixEQFull, 0);
    run("Echo Out", presetPlan(SGAutoMixPresetBlend, a, b, 8, true), 0, 0, SGAutoMixEffectEcho);
    run("Reverb Wash", presetPlan(SGAutoMixPresetRise, a, b, 8, true), 0, 0, SGAutoMixEffectReverb);
    run("fallback + Filter Sweep", fallbackPlan(b, true), 0, SGAutoMixEQFilter, 0);
    run("cut set by hand", cutPlan(a, b), SGAutoMixVolumeCut, 0, 0);
    run("cut set, Echo Out", cutPlan(a, b), SGAutoMixVolumeCut, 0, SGAutoMixEffectEcho);
    printf("%s\n", failures ? "FAILED" : "all eased, ending on the new song alone");
    return failures != 0;
}
