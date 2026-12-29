#pragma once
#include <stdbool.h>
#include <math.h>

static inline bool SGEchoDurationValid(long days) {
    return days == 1 || days == 3 || days == 7 || days == 14 || days == 30;
}

// Elapsed days are 24-hour intervals. A clock correction or a malformed
// timestamp must not blacklist a song indefinitely.
static inline bool SGEchoRepeatRecent(long days, double played, double now) {
    return SGEchoDurationValid(days) && isfinite(played) && played > 0 &&
        now >= played && now - played < days * 86400.0;
}
