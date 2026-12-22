// Manual comparison, not a timing gate. Compile this same file against both revisions:
// cc -std=c11 -O3 -Wall -Wextra -Werror harness/echo-stage/perf.c -lm -o /tmp/stage-perf
// The stem case measures playback of already separated samples, not model inference.
#include <stdio.h>
#include <time.h>
#include "../../tweak/Sources/Shared/MixDJ/EchoStageDSP.h"

enum { frames = 512, rate = 48000, blocks = 2048, trials = 7 };
static SGEchoRoom room;
static float l[frames], r[frames], bass[frames], drums[frames], voice[frames];
static volatile float result;

static void run(int stems, int moving, int count) {
    SGEchoScene scene = SGEchoPreset(SGEchoClub, 75);
    float a[frames], b[frames];
    room.metering = moving;
    for (int block = 0; block < count; ++block) {
        float turn = moving ? .005f * ((block / 3) % 60) : 0;
        if (stems) {
            SGEchoStemBegin(&room, scene, turn, 1, rate);
            for (int i = 0; i < frames; ++i)
                SGEchoStemFrame(&room, l[i], r[i], bass[i], bass[i], drums[i], .75f * drums[i],
                                voice[i], voice[i], &a[i], &b[i]);
        } else {
            memcpy(a, l, sizeof a);
            memcpy(b, r, sizeof b);
            SGEchoRenderScene(&room, scene, turn, 1, a, b, frames, rate);
        }
        result += a[block % frames] + b[block % frames] + room.meters[SGEchoLead];
    }
}

int main(void) {
    for (int i = 0; i < frames; ++i) {
        float t = i * 6.2831853f / frames;
        bass[i] = .16f * sinf(t);
        drums[i] = .21f * sinf(t * 23) * expf(-.023f * i);
        voice[i] = .12f * sinf(t * 5);
        l[i] = bass[i] + drums[i] + voice[i] + .05f * sinf(t * 67);
        r[i] = bass[i] + .75f * drums[i] + voice[i] + .03f * sinf(t * 69);
    }
    printf("Stereo at %d Hz, %d-frame buffers, %zu bytes/room\n", rate, frames, sizeof room);
    for (int moving = 0; moving <= 1; ++moving) {
        for (int stems = 0; stems <= 1; ++stems) {
            run(stems, moving, 128);
            double cost[trials];
            for (int n = 0; n < trials; ++n) {
                clock_t start = clock();
                run(stems, moving, blocks);
                double ns = (double)(clock() - start) * 1e9 / (CLOCKS_PER_SEC * (double)blocks * frames);
                int p = n;
                while (p && cost[p - 1] > ns) { cost[p] = cost[p - 1]; --p; }
                cost[p] = ns;
            }
            printf("%s %s median %.2f ns/frame (%.2f to %.2f)\n", stems ? "Stems" : "Bands",
                   moving ? "meters+motion" : "steady", cost[trials / 2], cost[0], cost[trials - 1]);
        }
    }
    return !isfinite(result);
}
