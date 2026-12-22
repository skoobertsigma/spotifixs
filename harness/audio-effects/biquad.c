#include "Shared/AudioEffects/SGDSPFilters.h"
#include <stdio.h>
#include <string.h>

enum { sections = 4, capacity = 1024 };

// Original independent channel path, including rounding after each section.
static void reference(const SGBiquad *q, SGBiquadState *states, float *lane, unsigned frames) {
    for (int s = 0; s < sections; s++) {
        SGBiquadState state = states[s];
        if (q[s].b0 == 1 && q[s].b1 == q[s].a1 && q[s].b2 == q[s].a2 &&
            fabs(state.s1) + fabs(state.s2) < 1e-9) {
            states[s] = (SGBiquadState){0};
            continue;
        }
        for (unsigned i = 0; i < frames; i++) lane[i] = (float)SGBiquadTick(&q[s], &state, lane[i]);
        states[s] = state;
    }
}

int main(void) {
    SGBiquad flat = {1, -1.61, .67, -1.61, .67};
    SGBiquad q[sections] = {{.12, .24, .12, -.77, .25}, flat, flat, {.95, -1.9, .95, -1.84, .91}};
    // Each flat section has a tail in a different channel. The other
    // channel must be cleared independently even when just below threshold.
    SGBiquadState states[2][sections] = {
        {{0}, {.35, -.1}, {9e-10, 0}, {0}},
        {{0}, {0, 1e-11}, {-.25, .08}, {0}}
    }, expected[2][sections];
    memcpy(expected, states, sizeof states);
    const unsigned sizes[] = {0, 1, 2, 31, 32, 33, 127, 471, 512, 1024, 3};
    float input[2][capacity], output[2][capacity];
    uint32_t seed = 17;
    for (unsigned block = 0; block < sizeof sizes / sizeof *sizes; block++) {
        unsigned frames = sizes[block];
        if (block == 7) q[0] = flat; // live EQ change, tails on both sides
        for (int ch = 0; ch < 2; ch++) {
            for (unsigned i = 0; i < capacity; i++) {
                seed = 1664525u * seed + 1013904223u;
                input[ch][i] = (float)(seed >> 8) / 8388608.f - 1;
            }
        }
        memcpy(output, input, sizeof output);
        SGBiquadRunStereo(q, states[0], states[1], sections, output[0], output[1], frames);
        for (int ch = 0; ch < 2; ch++) {
            reference(q, expected[ch], input[ch], frames);
            if (memcmp(input[ch], output[ch], sizeof output[ch]) ||
                memcmp(states[ch], expected[ch], sizeof states[ch])) {
                fprintf(stderr, "Stereo biquad mismatch at block %u, channel %d\n", block, ch);
                return 1;
            }
        }
    }
    puts("Stereo biquad samples and filter states match the independent channels.");
    return 0;
}
