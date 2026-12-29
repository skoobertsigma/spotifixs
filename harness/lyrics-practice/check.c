#include "../../tweak/Sources/Shared/LyricsPractice/PracticeClock.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    SGPracticeRange range = SGPracticeBounds(1000, 4200, 250, 9000);
    assert(range.start == 1250 && range.end == 4450);
    SGPracticeRange early = SGPracticeBounds(400, 4200, -600, 9000);
    assert(early.start == 0 && early.end == 3600);
    SGPracticeRange last = SGPracticeBounds(6000, 9100, 100, 9000);
    assert(last.start == 6100 && last.end < 9000);
    assert(!SGPracticeBounds(4000, 4000, 200, 9000).end);
    assert(!SGPracticeBounds(3000, 4000, -5000, 9000).end);
    assert(!SGPracticeBounds(7000, 8000, 100, 4000).end);
    assert(!SGPracticeBounds(7000, NAN, 100, 9000).end);
    bool awaiting = false;
    double delay = 0;
    assert(SGPracticeNext(range, 2450, .5, &awaiting, 1, &delay) == SGPracticeSchedule && delay == 4.);
    assert(SGPracticeNext(range, 2450, 2, &awaiting, 1, &delay) == SGPracticeSchedule && delay == 1.);
    assert(SGPracticeNext(range, 4450, 1, &awaiting, 2, &delay) == SGPracticeRepeat);
    assert(SGPracticeNext(range, 4450, 0, &awaiting, 2, &delay) == SGPracticeIdle);
    assert(SGPracticeNext(range, 4450, NAN, &awaiting, 2, &delay) == SGPracticeIdle);
    assert(SGPracticeNext(range, -1, 1, &awaiting, 1, &delay) == SGPracticeIdle);
    awaiting = true;
    assert(SGPracticeNext(range, 4520, 1, &awaiting, .2, &delay) == SGPracticeSchedule && awaiting);
    assert(SGPracticeNext(range, 4520, 1, &awaiting, 2, &delay) == SGPracticeGiveUp);
    assert(SGPracticeNext(range, 1300, 1, &awaiting, .4, &delay) == SGPracticeSchedule && !awaiting);
    assert(SGPracticeNext(range, 4450, 1, &awaiting, 2, &delay) == SGPracticeRepeat);
    puts("Practice loop timing, offsets, speed, pauses and pending seeks passed");
    return 0;
}
