#include "Shared/SongSnooze/SnoozeRules.h"
#include <stdio.h>

int main(void) {
    const double now = 1760000000;
    const double spans[] = {23 * 3600, 24 * 3600, 25 * 3600, 7 * 86400,
                            28 * 86400, 29 * 86400, 30 * 86400, 31 * 86400 + 3600};
    for (unsigned i = 0; i < sizeof spans / sizeof spans[0]; ++i) {
        double deadline = now + spans[i];
        if (!SGSnoozeInEffect(now, deadline) || !SGSnoozeInEffect(deadline - 0.001, deadline) ||
            SGSnoozeInEffect(deadline, deadline) || SGSnoozeInEffect(deadline + 1, deadline)) return 1;
    }
    if (SGSnoozeInEffect(now, INFINITY) || SGSnoozeInEffect(now, NAN) ||
        SGSnoozeInEffect(NAN, now) || SGSnoozeInEffect(now, now + 365 * 86400)) return 1;
    puts("PASS song snooze deadline boundaries");
    return 0;
}
