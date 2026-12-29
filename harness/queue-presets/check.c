#include "Shared/QueuePresets/PresetDecision.h"
#include <stdio.h>

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #test); return 1; } } while (0)

int main(void) {
    CHECK(SGPresetPositionValid(0, 1));
    CHECK(SGPresetPositionValid(241.153, 242));
    CHECK(!SGPresetPositionValid(-1, 242));
    CHECK(!SGPresetPositionValid(242, 242));
    CHECK(!SGPresetPositionValid(NAN, 242));
    CHECK(!SGPresetPositionValid(1, INFINITY));
    bool reached = false;
    CHECK(SGPresetDecide(false, true, false, false, true, 17, 30, 17, &reached) == SGPresetWait);
    CHECK(SGPresetDecide(false, false, false, false, true, 17, 30, 17, &reached) == SGPresetStop);
    CHECK(SGPresetDecide(true, false, true, false, true, 17, 30, 17, &reached) == SGPresetWait);
    CHECK(SGPresetDecide(true, false, false, false, true, 17, 0, 0, &reached) == SGPresetWait);
    CHECK(SGPresetDecide(true, false, false, false, true, 17, 15, 0, &reached) == SGPresetStop);
    CHECK(SGPresetDecide(true, false, false, false, false, 17, 30, 0, &reached) == SGPresetSeek);
    CHECK(SGPresetDecide(true, false, false, true, true, 17, 30, 0, &reached) == SGPresetWait);
    CHECK(!reached);
    CHECK(SGPresetDecide(true, false, false, true, false, 17, 30, 17.25, &reached) == SGPresetWait);
    CHECK(reached);
    CHECK(SGPresetDecide(true, false, false, true, true, 17, 30, 19, &reached) == SGPresetConfirmed);
    CHECK(SGPresetDecide(false, true, false, true, true, 17, 30, 19, &reached) == SGPresetStop);
    reached = false;
    CHECK(SGPresetDecide(true, false, false, true, true, 0, 30, -0.001, &reached) == SGPresetWait);
    CHECK(SGPresetDecide(true, false, false, true, true, 0, 30, 0.5, &reached) == SGPresetConfirmed);
    puts("PASS Queue Presets position validation, one seek, order confirmation and stale playback");
    return 0;
}
