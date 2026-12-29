#include "../../tweak/Sources/Shared/HistoryExtras/HistoryRules.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

static void anniversaries(void) {
    assert(SGHistorySameDay(2, 29, 2, 29));
    assert(!SGHistorySameDay(2, 29, 2, 28));
    assert(!SGHistorySameDay(1, 1, 2, 1));
    for (int hours = 23; hours <= 25; hours++) {
        SGHistoryRange r = {100, 100 + hours * 3600};
        assert(!SGHistoryContains(r, 99));
        assert(SGHistoryContains(r, 100));
        assert(SGHistoryContains(r, r.end - 1));
        assert(!SGHistoryContains(r, r.end));
    }
    assert(!SGHistoryContains((SGHistoryRange){0, 0}, 0));
}

static void heatmap(void) {
    SGHistoryRange r[] = {{100, 123}, {123, 148}, {149, 173}};
    assert(SGHistoryIndex(NULL, 0, 0) == 0);
    assert(SGHistoryIndex(r, 3, 99) == 3);
    assert(SGHistoryIndex(r, 3, 100) == 0);
    assert(SGHistoryIndex(r, 3, 122) == 0);
    assert(SGHistoryIndex(r, 3, 123) == 1);
    assert(SGHistoryIndex(r, 3, 148) == 3);
    assert(SGHistoryIndex(r, 3, 172) == 2);
    assert(SGHistoryIndex(r, 3, 173) == 3);
    assert(SGHeatLevel(0) == 0 && SGHeatLevel(1) == 1 && SGHeatLevel(4) == 1);
    assert(SGHeatLevel(5) == 2 && SGHeatLevel(9) == 2 && SGHeatLevel(10) == 3);
    assert(SGHeatLevel(19) == 3 && SGHeatLevel(20) == 4 && SGHeatLevel(999) == 4);
}

static void sessions(void) {
    SGSessionEntry entries[] = {
        {4200, 60000, 3}, {100, 60000, 1}, {2340, 600000, 2}, {100, 30000, 0}, {8600, 120000, 4}
    };
    qsort(entries, 5, sizeof(*entries), SGSessionOrder);
    for (size_t i = 0; i < 5; i++) assert(entries[i].index == i);
    assert(SGSessionStart(entries[0]) == 70);
    assert(SGSessionFirst(entries, 5) == 4);
    assert(SGSessionFirst(entries, 4) == 3); // exact half hour
    assert(SGSessionFirst(entries, 3) == 0); // long track, shorter pause
    assert(SGSessionFirst(entries, 0) == 0);
    entries[3].end--;
    assert(SGSessionFirst(entries, 4) == 0);
}

static void skipWindows(void) {
    assert(!SGEarlyNext(-1, 150, 0));
    assert(!SGEarlyNext(15, 30, 0));
    assert(!SGEarlyNext(30, 240, 0));
    assert(!SGEarlyNext(10, 35, 25));
    assert(SGEarlyNext(0.5, 40, 0));
    assert(!SGConfirmedNext(0, 2) && !SGConfirmedNext(10, 9));
    assert(SGConfirmedNext(10, 15) && !SGConfirmedNext(10, 15.01));
    for (unsigned bits = 0; bits < 64; bits++) {
        SGSkipWindow window = {0};
        unsigned before = 0, after = 0;
        for (int i = 5; i >= 0; i--) {
            bool skip = (bits >> i) & 1;
            if (i >= 3) before += skip;
            else after += skip;
            assert(!SGSkipRising(window));
            window = SGSkipAppend(window, skip);
        }
        assert(SGSkipRising(window) == (after >= 2 && after > before));
        window = SGSkipAppend(window, false);
        assert(window.bits == ((bits << 1) & 63) && window.count == 6);
    }
}

static void evolution(void) {
    int64_t hours[24] = {0};
    assert(SGHistoryPeakHour(hours) == 0);
    hours[23] = 500;
    assert(SGHistoryPeakHour(hours) == 23);
    hours[3] = 500;
    assert(SGHistoryPeakHour(hours) == 3);
    hours[0] = 501;
    assert(SGHistoryPeakHour(hours) == 0);
}

int main(void) {
    anniversaries();
    heatmap();
    sessions();
    skipWindows();
    evolution();
    puts("History extras checks passed");
    return 0;
}
