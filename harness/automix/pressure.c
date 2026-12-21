// Fail each analysis allocation in turn, including partial sets of scratch buffers.
#undef NDEBUG
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <math.h>
#include <string.h>

static int failAt, attempts, live;

static void *allocate(size_t count, size_t size, int clear) {
    if (++attempts == failAt) return NULL;
    void *result = clear ? calloc(count, size) : malloc(size);
    if (result) live++;
    return result;
}

static void releaseBuffer(void *buffer) {
    if (buffer) live--;
    free(buffer);
}

#define malloc(size) allocate(1, (size), 0)
#define calloc(count, size) allocate((count), (size), 1)
#define free(buffer) releaseBuffer(buffer)
#include "../../tweak/Sources/Shared/AutoMix/SGAutoMixAnalysis.m"
#include "../../tweak/Sources/Shared/AutoMix/SGAutoMixPlan.m"
#undef malloc
#undef calloc
#undef free

int main(void) {
    enum { rate = 44100, frames = 4 * rate };
    static float mono[frames];
    for (int i = 0; i < frames; i += rate / 2) mono[i] = 1;
    SGAutoMixBeats beats;
    assert(!SGAutoMixAnalyze(NULL, frames, rate, 0, &beats));
    assert(!SGAutoMixAnalyze(mono, frames, rate, 0, NULL));
    assert(SGAutoMixAnalyze(mono, frames, rate, 0, &beats));
    int allocations = attempts;
    assert(!live && allocations > 0);
    SGAutoMixPlanInput input = {.aTo = frames, .bFrom = frames, .rate = rate, .longestIntro = 3};
    for (failAt = 1; failAt <= allocations; failAt++) {
        attempts = 0;
        bool read = SGAutoMixAnalyze(mono, frames, rate, 0, &beats);
        assert(!live && attempts >= failAt);
        // Timing refinement is optional. Missing beat data must still allow a crossfade.
        if (read) assert(isfinite(beats.bpm) && beats.bpm > 0);
        else {
            SGAutoMixPlan plan;
            assert(!beats.bpm && SGAutoMixMakePlan(&input, NULL, NULL, &plan));
            assert(plan.fallback && plan.introFrames && plan.bStart == frames);
        }
    }
    double starts[] = {0, .5}, levels[] = {-10, -10};
    SGAutoMixSongMap map = {.segments = 2, .segmentStart = starts, .segmentPeak = levels, .segmentLoudness = levels};
    for (failAt = 1; failAt <= 3; failAt++) {
        attempts = 0;
        double score;
        double zero = SGAutoMixMapZero(mono, frames, rate, &map, -500, 500, 0, 1, &score);
        assert(!live && attempts >= failAt && zero == -500 && score == 0);
    }
    printf("Passed %d allocation failures with no outstanding buffers\n", allocations + 3);
    return 0;
}
