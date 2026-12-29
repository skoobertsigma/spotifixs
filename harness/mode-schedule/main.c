#include "Shared/ModeSchedule/ModeScheduleRules.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    for (int now = 0; now < 1440; ++now) {
        long normal = now >= 420 && now < 1140 ? 1 : 2;
        assert(SGAutomaticModeChoice(-1, true, now, 420, 1140, 1, 2, 29) == normal);
        assert(SGAutomaticModeChoice(-1, true, now, 1140, 420, 2, 1, 29) == normal);
        assert(SGAutomaticModeChoice(0, true, now, 420, 1140, 1, 2, 29) == 0);
        assert(SGAutomaticModeChoice(28, false, now, 420, 1140, 1, 2, 29) == 28);
        assert(SGAutomaticModeChoice(29, false, now, 420, 1140, 1, 2, 29) == -1);
        assert(SGAutomaticModeChoice(-1, true, now, 420, 420, 1, 2, 29) == -1);
    }
    assert(SGAutomaticModeChoice(-1, true, 0, 0, 1, 0, 2, 29) == 0);
    assert(SGAutomaticModeChoice(-1, true, 1, 0, 1, 0, 2, 29) == 2);
    assert(SGAutomaticModeChoice(-1, true, 1, 0, 1, 1, 29, 29) == -1);
    assert(SGAutomaticModeChoice(-1, true, 0, -1, 1, 1, 2, 29) == -1);
    assert(SGAutomaticModeChoice(-1, true, 1, 0, 1440, 1, 2, 29) == -1);
    puts("mode schedule rules passed");
}
