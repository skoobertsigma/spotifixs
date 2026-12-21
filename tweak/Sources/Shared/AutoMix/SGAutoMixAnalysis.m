// SGAutoMixAnalysis.h: an onset envelope from a short-time spectrum, its autocorrelation for the tempo, a comb over it
// for the beat's phase, and the bass on each beat for the bar's first. Plain C (see the header).
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "SGAutoMixAnalysis.h"

enum { kWindow = 2048, kHop = 512, kLog2Window = 11 };

static const double kSlowest = 70, kFastest = 140;

#pragma mark - spectrum

// In-place radix-2 FFT of n = 1 << log2n complex values.
static void fft(double *re, double *im, int log2n) {
    int n = 1 << log2n;
    for (int i = 1, j = 0; i < n; i++) {
        int bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) {
            double t = re[i]; re[i] = re[j]; re[j] = t;
            t = im[i]; im[i] = im[j]; im[j] = t;
        }
    }
    for (int size = 2; size <= n; size <<= 1) {
        double angle = -2 * M_PI / size;
        double wr = cos(angle), wi = sin(angle);
        for (int start = 0; start < n; start += size) {
            double cr = 1, ci = 0;
            for (int k = 0; k < size / 2; k++) {
                int a = start + k, b = a + size / 2;
                double tr = re[b] * cr - im[b] * ci, ti = re[b] * ci + im[b] * cr;
                re[b] = re[a] - tr; im[b] = im[a] - ti;
                re[a] += tr; im[a] += ti;
                double nr = cr * wr - ci * wi;
                ci = cr * wi + ci * wr;
                cr = nr;
            }
        }
    }
}

// Per hop: the positive change of the log spectrum up to 8 kHz (onsets), that of 30-150 Hz alone (the kick), and the
// energy of 30-150 Hz and of everything.
static int spectra(const float *mono, uint32_t frames, double rate, float **flux, float **kick, float **low, float **all) {
    if (frames < kWindow * 4) return 0;
    int count = (int)((frames - kWindow) / kHop);
    int bins = kWindow / 2;
    double *re = malloc(sizeof(double) * kWindow), *im = malloc(sizeof(double) * kWindow), *hann = malloc(sizeof(double) * kWindow);
    float *previous = calloc(bins, sizeof(float)), *magnitude = malloc(sizeof(float) * bins);
    *flux = calloc(count, sizeof(float));
    *kick = calloc(count, sizeof(float));
    *low = calloc(count, sizeof(float));
    *all = calloc(count, sizeof(float));
    // The caller releases all four output buffers, including a partially allocated set.
    if (!re || !im || !hann || !previous || !magnitude || !*flux || !*kick || !*low || !*all) {
        free(re); free(im); free(hann); free(previous); free(magnitude);
        return 0;
    }
    for (int i = 0; i < kWindow; i++) hann[i] = 0.5 - 0.5 * cos(2 * M_PI * i / kWindow);
    int lowFrom = (int)ceil(30.0 * kWindow / rate), lowTo = (int)floor(150.0 * kWindow / rate);
    int fluxTo = (int)fmin(bins, 8000.0 * kWindow / rate);
    if (lowFrom < 1) lowFrom = 1;
    for (int f = 0; f < count; f++) {
        const float *x = mono + (size_t)f * kHop;
        for (int i = 0; i < kWindow; i++) { re[i] = x[i] * hann[i]; im[i] = 0; }
        fft(re, im, kLog2Window);
        double lowEnergy = 0, energy = 0, change = 0, lowChange = 0;
        for (int k = 1; k < bins; k++) {
            double power = re[k] * re[k] + im[k] * im[k];
            energy += power;
            if (k >= lowFrom && k <= lowTo) lowEnergy += power;
            float m = (float)log1p(100 * sqrt(power));
            if (k < fluxTo && f > 0 && m > previous[k]) change += m - previous[k];
            if (k >= lowFrom && k <= lowTo && f > 0 && m > previous[k]) lowChange += m - previous[k];
            magnitude[k] = m;
        }
        memcpy(previous, magnitude, sizeof(float) * bins);
        (*flux)[f] = (float)change;
        (*kick)[f] = (float)lowChange;
        (*low)[f] = (float)lowEnergy;
        (*all)[f] = (float)energy;
    }
    free(re); free(im); free(hann); free(previous); free(magnitude);
    return count;
}

#pragma mark - tempo and phase

static double autocorrelation(const float *x, int n, int lag) {
    double sum = 0;
    for (int i = 0; i + lag < n; i++) sum += (double)x[i] * x[i + lag];
    return n > lag ? sum / (n - lag) : 0;
}

// The onset envelope with its local mean taken off, half-wave rectified: a steady loud passage reads as no onsets.
static void whiten(float *flux, int n, int radius, float *mean) {
    double running = 0;
    int from = 0, to = 0;
    for (int i = 0; i < n; i++) {
        while (to < n && to <= i + radius) running += flux[to++];
        while (from < i - radius) running -= flux[from++];
        mean[i] = (float)(running / (to - from));
    }
    for (int i = 0; i < n; i++) flux[i] = fmaxf(0, flux[i] - mean[i]);
}

// The grid's phase from the waveform itself: the spectrum's windows are 46 ms long and its log scale hears a hit as it
// enters one, so the comb's beats came early, by 14 to 64 ms depending on the song (harness/automix), and two songs off
// by different amounts flammed. Around each beat (70 ms either way) the steepest rise of the transient energy (the
// signal's first difference, squared, over 2 ms) is where the hit lands; the grid moves by the median of those offsets.
// The transient energy of `mono`: its first difference squared, summed over `smooth` frames. malloc'd.
static float *transients(const float *mono, uint32_t frames, uint32_t smooth) {
    float *energy = malloc(sizeof(float) * frames);
    if (!energy) return NULL;
    double running = 0;
    float previous = 0;
    for (uint32_t i = 0; i < frames; i++) {
        float d = mono[i] - previous;
        previous = mono[i];
        running += (double)d * d;
        if (i >= smooth) {
            float old = mono[i - smooth] - (i > smooth ? mono[i - smooth - 1] : 0);
            running -= (double)old * old;
        }
        energy[i] = (float)fmax(0, running);
    }
    return energy;
}

static int compareDoubles(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return x < y ? -1 : x > y;
}

// The median offset of the steepest rise near each of the beats, NAN with fewer than four.
static double medianOffset(const float *energy, uint32_t frames, double rate, uint32_t smooth, const double *beats, int count) {
    uint32_t reach = (uint32_t)(0.07 * rate);
    double offsets[512];
    int found = 0;
    for (int k = 0; k < count && found < 512; k++) {
        double t = beats[k];
        if (t < reach + smooth || t + reach + smooth >= frames) continue;
        uint32_t from = (uint32_t)(t - reach), to = (uint32_t)(t + reach);
        double best = 0, at = t;
        for (uint32_t i = from; i < to; i++) {
            double rise = energy[i] - energy[i - smooth];
            if (rise > best) { best = rise; at = i - smooth / 2.0; }
        }
        if (best > 0) offsets[found++] = at - t;
    }
    if (found < 4) return NAN;
    qsort(offsets, found, sizeof(double), compareDoubles);
    return offsets[found / 2];
}

double SGAutoMixGridOffset(const float *mono, uint32_t frames, double rate, const double *beats, int count) {
    uint32_t smooth = (uint32_t)fmax(8, 0.002 * rate);
    float *energy = transients(mono, frames, smooth);
    if (!energy) return 0;
    double offset = medianOffset(energy, frames, rate, smooth, beats, count);
    free(energy);
    return isnan(offset) ? 0 : offset;
}

// The grid's phase from the waveform itself: the spectrum's windows are 46 ms long and its log scale hears a hit as it
// enters one, so the comb's beats came early, by 14 to 64 ms depending on the song (harness/automix), and two songs off
// by different amounts flammed. The grid moves by the median offset of the steepest rises near its beats.
static double retime(const float *mono, uint32_t frames, double rate, double first, double period) {
    double beats[256];
    int count = 0;
    for (double t = first; t < frames && count < 256; t += period) beats[count++] = t;
    double offset = SGAutoMixGridOffset(mono, frames, rate, beats, count);
    double moved = first + offset;
    while (moved < 0) moved += period;
    while (moved >= period) moved -= period;
    return moved;
}

static float level(double energy) {
    return (float)(10 * log10(energy + 1e-12));
}

bool SGAutoMixAnalyze(const float *mono, uint32_t frames, double rate, double near, SGAutoMixBeats *out) {
    if (!out) return false;
    memset(out, 0, sizeof *out);
    if (!mono || !isfinite(rate) || rate < kHop * kFastest / 60 || !isfinite(near)) return false;
    float *flux = NULL, *kick = NULL, *low = NULL, *all = NULL;
    int n = spectra(mono, frames, rate, &flux, &kick, &low, &all);
    // Reuse the broadband buffer as scratch for both passes.
    float *broad = n >= 64 ? malloc(sizeof(float) * n) : NULL;
    if (!broad) {
        free(flux); free(kick); free(low); free(all);
        return false;
    }
    double hopsPerSecond = rate / kHop;
    whiten(flux, n, (int)(hopsPerSecond / 2), broad);
    whiten(kick, n, (int)(hopsPerSecond / 2), broad);
    // One onset envelope: the broadband changes and the kick's, each scaled to a mean of 1, the kick counted twice,
    // as it is what marks the beat in most songs a DJ mixes, where hi-hats and syncopation fill the rest.
    // The beat's phase is read from the broadband changes alone: in hip-hop the kick is syncopated and the snare on
    // two and four marks the beat, and with the kick weighted the comb settled on the off-beat half the time.
    double fluxMean = 0, kickMean = 0;
    for (int i = 0; i < n; i++) { fluxMean += flux[i]; kickMean += kick[i]; }
    fluxMean = fluxMean / n + 1e-9; kickMean = kickMean / n + 1e-9;
    for (int i = 0; i < n; i++) {
        broad[i] = (float)(flux[i] / fluxMean);
        flux[i] = (float)(broad[i] + 2 * kick[i] / kickMean);
    }
    free(kick);

    // The tempo: the lag whose autocorrelation repeats a beat, two beats and a bar later. A rate the hi-hats or a
    // triplet feel suggest (4/3 of the beat, say) lines up one beat on but not on the bar.
    int shortest = (int)floor(60 * hopsPerSecond / kFastest), longest = (int)ceil(60 * hopsPerSecond / kSlowest);
    // A tempo to read near (the other song's) only picks the octave of the tempo found (below): forced into a window
    // around it, a song far from it in tempo was given a beat that was not its own (73 read as 97, its 4/3).
    if (near > 0) {
        while (near > kFastest) near /= 2;
        while (near < kSlowest) near *= 2;
    }
    if (longest * 2 >= n) {
        free(flux); free(broad); free(low); free(all);
        return false;
    }
    double *score = calloc(longest + 2, sizeof(double));
    double *sorted = malloc(sizeof(double) * (longest - shortest + 1));
    if (!score || !sorted) {
        free(score); free(sorted);
        free(flux); free(broad); free(low); free(all);
        return false;
    }
    double best = -1;
    int bestLag = shortest;
    for (int lag = shortest; lag <= longest + 1; lag++) {
        double sum = 0, weights = 0;
        const int multiples[] = {1, 2, 4};
        const double weight[] = {1, 1, 1.5};
        for (int m = 0; m < 3; m++) {
            if (multiples[m] * lag * 1.25 >= n) continue;
            sum += weight[m] * autocorrelation(flux, n, multiples[m] * lag);
            weights += weight[m];
        }
        score[lag] = weights > 0 ? sum / weights : 0;
        if (lag <= longest && score[lag] > best) { best = score[lag]; bestLag = lag; }
    }
    // How clearly the beat stands out: the best score against the typical one over the range.
    for (int lag = shortest; lag <= longest; lag++) sorted[lag - shortest] = score[lag];
    int count = longest - shortest + 1;
    for (int i = 1; i < count; i++) for (int j = i; j > 0 && sorted[j - 1] > sorted[j]; j--) {
        double t = sorted[j]; sorted[j] = sorted[j - 1]; sorted[j - 1] = t;
    }
    double median = sorted[count / 2];
    free(sorted);
    double lag = bestLag;
    if (bestLag > shortest && bestLag < longest) {
        double l = score[bestLag - 1], c = score[bestLag], r = score[bestLag + 1], d = l - 2 * c + r;
        if (d < 0) lag += 0.5 * (l - r) / d;
    }
    free(score);
    double period = lag * kHop;                  // frames per beat

    // The phase: the offset whose comb of beats lands on the most onset.
    int steps = (int)ceil(lag);
    double bestPhase = 0, bestSum = -1;
    for (int phase = 0; phase < steps; phase++) {
        double sum = 0;
        for (double t = phase; t < n; t += lag) {
            int i = (int)lround(t);
            if (i < n) sum += broad[i] + 0.5 * (i > 0 ? broad[i - 1] : 0) + 0.5 * (i + 1 < n ? broad[i + 1] : 0);
        }
        if (sum > bestSum) { bestSum = sum; bestPhase = phase; }
    }
    // The octave: with a tempo to read near, the one of this tempo, its double and its half nearest it (the other
    // song's 130 and this one's 71.5 are read 143); without, a reading over 140 is counted at half time. A double is
    // the same comb at half the lag; a half takes every other beat, on whichever comb lands on more onsets. Chosen
    // before the refinement, so the grid is refined at the tempo it ends up at.
    {
        double tempoNow = 60 * hopsPerSecond / lag;
        int octave = 0;
        if (near > 0) {
            double here = fabs(log2(tempoNow / near)), doubled = fabs(log2(2 * tempoNow / near)), halved = fabs(log2(tempoNow / 2 / near));
            if (doubled < here && doubled < halved) octave = 1;
            else if (halved < here) octave = -1;
        } else if (tempoNow > kFastest + 1) {
            octave = -1;
        }
        if (octave == 1) {
            lag /= 2;
            period = lag * kHop;
        }
        if (octave == -1) {
            double even = 0, odd = 0;
            for (double t = bestPhase; t < n - 1; t += 2 * lag) even += broad[(int)t];
            for (double t = bestPhase + lag; t < n - 1; t += 2 * lag) odd += broad[(int)t];
            if (odd > even) bestPhase += lag;
            lag *= 2;
            period = lag * kHop;
        }
    }
    // Refined together, below a hop: periods within 1.5% of the coarse one and phases a quarter hop apart, each scored by
    // the onsets its comb lands on (read between hops). Two songs' drums overlap for a dozen beats or more, where a
    // 0.5% tempo error or half a hop of phase is heard as a flam.
    {
        double bestScore = -1, bestLag = lag, bestAt = bestPhase;
        for (double candidate = lag * 0.975; candidate <= lag * 1.025; candidate += lag * 0.001) {
            // Near the coarse phase only: half a beat away is the off-beat, which the coarse comb already ruled out.
            for (double phase = bestPhase - 0.15 * lag; phase <= bestPhase + 0.15 * lag; phase += 0.25) {
                if (phase < 0) continue;
                double sum = 0;
                for (double t = phase; t < n - 1; t += candidate) {
                    int i = (int)t;
                    double f = t - i;
                    sum += broad[i] * (1 - f) + broad[i + 1] * f;
                }
                if (sum > bestScore) { bestScore = sum; bestLag = candidate; bestAt = phase; }
            }
        }
        lag = bestLag;
        bestPhase = bestAt;
        period = lag * kHop;
    }
    // An onset hop stands for the change between its window and the last one: about half a hop into its window, whose
    // middle is kWindow / 2 frames in.
    double first = bestPhase * kHop + kWindow / 2.0 - kHop / 2.0;
    while (first >= period) first -= period;

    first = retime(mono, frames, rate, first, period);

    out->bpm = 60 * rate / period;
    out->period = period;
    out->firstBeat = first;
    out->confidence = fmin(1, fmax(0, (best - median) / (best + 1e-12)));
    out->beats = (int)fmin(kSGAutoMixMaxBeats, floor((frames - first) / period));

    // Per beat: the mean energies over the hops inside it.
    for (int beat = 0; beat < out->beats; beat++) {
        double from = (first + beat * period - kWindow / 2.0) / kHop, to = from + lag;
        int a = (int)fmax(0, floor(from)), b = (int)fmin(n, ceil(to));
        double lowSum = 0, allSum = 0;
        for (int i = a; i < b; i++) { lowSum += low[i]; allSum += all[i]; }
        int count = b > a ? b - a : 1;
        out->low[beat] = level(lowSum / count);
        out->level[beat] = level(allSum / count);
    }
    // The bar's first beat: the one of the four whose bass, over every bar read, is strongest (the kick on the one).
    double bars[4] = {0};
    for (int beat = 0; beat < out->beats; beat++) bars[beat % 4] += pow(10, out->low[beat] / 10);
    int downbeat = 0;
    for (int m = 1; m < 4; m++) if (bars[m] > bars[downbeat]) downbeat = m;
    out->downbeat = downbeat;
    free(flux); free(broad); free(low); free(all);
    return true;
}

uint32_t SGAutoMixSoundEnd(const float *mono, uint32_t frames, uint32_t tail) {
    const uint32_t block = 512;
    const float quiet = 0.004f;    // -48 dBFS
    uint32_t end = frames;
    while (end > 0) {
        uint32_t start = end > block ? end - block : 0;
        float peak = 0;
        for (uint32_t i = start; i < end; i++) peak = fmaxf(peak, fabsf(mono[i]));
        if (peak >= quiet) break;
        end = start;
    }
    return end + tail < frames ? end + tail : frames;
}
