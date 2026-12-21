// harness/automix: SGTimePitch.h's pull mode as a plain resampler (the rate changes pitch too, which a timing check
// does not mind), with no latency, so the engine's deck runs off Apple platforms.
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "Shared/Player/SGTimePitch.h"

struct SGTimePitch {
    double sampleRate, rate, position;    // position: the fractional input frame the next output frame is read at
    SGTimePitchSource source; void *context;
    float history[2][2 * kSGTimePitchMaxFrames + 8]; double base; int have;
};

SGTimePitch *SGTimePitchCreate(double sampleRate, UInt32 channels, SGTimePitchSource source, void *context) {
    SGTimePitch *u = calloc(1, sizeof *u);
    u->sampleRate = sampleRate; u->rate = 1; u->source = source; u->context = context;
    return u;
}
double SGTimePitchSampleRate(const SGTimePitch *u) { return u->sampleRate; }
UInt32 SGTimePitchChannels(const SGTimePitch *u) { return 2; }
SGRateResult SGTimePitchSetRate(SGTimePitch *u, float rate) { u->rate = rate; return SGRateApplied; }
bool SGTimePitchSetSemitones(SGTimePitch *u, float s) { return s == 0; }
void SGTimePitchSetFollows(SGTimePitch *u, bool f) {}
bool SGTimePitchSwitchPending(const SGTimePitch *u) { return false; }
bool SGTimePitchReset(SGTimePitch *u) { u->position = 0; u->have = 0; u->base = 0; return true; }
double SGTimePitchLatency(const SGTimePitch *u) { return 0; }
// Input frames are fetched from the source as the read position needs them; two are kept back for the interpolation.
OSStatus SGTimePitchRender(SGTimePitch *u, UInt32 frames, AudioBufferList *data) {
    for (UInt32 i = 0; i < frames; i++) {
        double p = u->position;
        while (p + 2 > u->base + u->have) {
            float a[1], b[1];
            struct { AudioBufferList list; AudioBuffer second; } one = {{2, {{1, 4, a}}}, {1, 4, b}};
            u->source(u->context, 1, &one.list);
            if (u->have >= (int)(sizeof u->history[0] / sizeof(float))) {
                memmove(u->history[0], u->history[0] + 1, sizeof(float) * (u->have - 1));
                memmove(u->history[1], u->history[1] + 1, sizeof(float) * (u->have - 1));
                u->have--; u->base++;
            }
            u->history[0][u->have] = a[0]; u->history[1][u->have] = b[0]; u->have++;
        }
        int k = (int)floor(p - u->base); double f = p - u->base - k;
        for (int c = 0; c < 2; c++) ((float *)data->mBuffers[c].mData)[i] = (float)(u->history[c][k] * (1 - f) + u->history[c][k + 1] * f);
        u->position += u->rate;
        // Forget what is behind the read position.
        int drop = (int)floor(u->position - u->base) - 1;
        if (drop > 0) {
            memmove(u->history[0], u->history[0] + drop, sizeof(float) * (u->have - drop));
            memmove(u->history[1], u->history[1] + drop, sizeof(float) * (u->have - drop));
            u->have -= drop; u->base += drop;
        }
    }
    return noErr;
}
