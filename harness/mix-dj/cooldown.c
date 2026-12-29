// cc -std=c11 -Wall -Werror harness/mix-dj/cooldown.c -o /tmp/echo-repeat && /tmp/echo-repeat
#include "../../tweak/Sources/Shared/MixDJ/EchoCooldownTime.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const double played = 1736000000;
    const long durations[] = { 1, 3, 7, 14, 30 };
    for (size_t i = 0; i < sizeof(durations) / sizeof(*durations); ++i) {
        long days = durations[i];
        double expiry = played + days * 86400;
        assert(SGEchoRepeatRecent(days, played, played));
        assert(SGEchoRepeatRecent(days, played, expiry - 0.001));
        assert(!SGEchoRepeatRecent(days, played, expiry));
        assert(!SGEchoRepeatRecent(days, played, expiry + 1));
        assert(!SGEchoRepeatRecent(days, played, played - 1));
    }
    assert(!SGEchoRepeatRecent(0, played, played));
    assert(!SGEchoRepeatRecent(-7, played, played));
    assert(!SGEchoRepeatRecent(365, played, played));
    assert(!SGEchoRepeatRecent(7, NAN, played));
    assert(!SGEchoRepeatRecent(7, 0, 10));
    assert(!SGEchoRepeatRecent(7, played, INFINITY));
    assert(!SGEchoRepeatRecent(7, played, NAN));
    puts("Echo repeat intervals passed");
}
