#include "Shared/PlaybackTools/PlaybackRules.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const int songs[] = { 137, 392, 58, 234, 391, 192, 125, 88, 137, 90 };
    bool selected[100] = {false};
    for (int t = 1; t <= 1920; ++t) {
        int best = 0;
        for (int mask = 0; mask < 1024; ++mask) {
            int sum = 0;
            for (int i = 0; i < 10; ++i) if (mask & (1 << i)) sum += songs[i];
            if (sum > best && sum <= t) best = sum;
        }
        int got = SGFitQueue(songs, 10, t, selected);
        int total = 0;
        for (int i = 0; i < 10; ++i) if (selected[i]) total += songs[i];
        assert(got == best && got == total);
    }
    int repeated[100];
    for (int i = 0; i < 100; i++) repeated[i] = 900;
    assert(SGFitQueue(repeated, 100, 90000, selected) == 90000);
    assert(SGFitQueue(repeated, 100, 901, selected) == 900 && selected[0] && !selected[1]);
    assert(!SGFitQueue(repeated, 100, -1, selected));
    assert(!SGFitQueue(repeated, 101, 800, selected));
    assert(SGRemaining(200, 0, 10, 20, 2) == 85);
    assert(SGRemaining(200, 30, 10, 20, .5) == 300);
    assert(SGRemaining(200, 195, 10, 20, 1) == 0);
    assert(isnan(SGRemaining(0, 0, 0, 0, 1)));
    assert(isnan(SGRemaining(200, 0, 0, 0, 0)));
    assert(!SGTrimRange(180, 110, 70));
    assert(!SGTrimRange(NAN, 1, 2));
    assert(SGTrimDecision(0, 200, 10, 20, 1, false, false) == SGTrimSeek);
    assert(SGTrimDecision(0, 200, 10, 20, 1, true, false) == SGTrimWait);
    assert(SGTrimDecision(180, 200, 10, 20, 0, true, false) == SGTrimHold);
    assert(SGTrimDecision(180, 200, 10, 20, 1.25, true, false) == SGTrimAdvance);
    assert(SGTrimDecision(180, 200, 10, 20, 1, true, true) == SGTrimHold);
    assert(SGTrimDecision(190, 200, 0, 0, 1, true, false) == SGTrimHold);
    puts("Playback tools passed 1920 queue budgets, duplicate positions, timing and trim guards");
    return 0;
}
