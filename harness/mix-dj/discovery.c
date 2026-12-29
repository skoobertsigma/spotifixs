// cc -std=c11 -Wall -Werror harness/mix-dj/discovery.c -o /tmp/echo-discovery && /tmp/echo-discovery
#include "../../tweak/Sources/Shared/MixDJ/EchoDiscoveryScore.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    for (long level = 0; level <= 100; ++level) {
        double familiar = SGEchoDiscoveryBias(level, true, true, true, 0);
        double newRelease = SGEchoDiscoveryBias(level, true, false, true, 0);
        double unknown = SGEchoDiscoveryBias(level, true, false, false, 0);
        if (level < 50) assert(familiar > newRelease && newRelease > unknown);
        if (level > 50) assert(familiar < newRelease && newRelease < unknown);
        if (level == 50) assert(familiar == 0 && newRelease == 0 && unknown == 0);
        assert(SGEchoDiscoveryBias(level, false, false, false, 0) == 0);
        assert(SGEchoDiscoveryBias(level, true, true, true, -0.5) <= 0);
    }
    assert(SGEchoDiscoveryBias(0, false, false, false, 0.5) > 0);
    assert(SGEchoDiscoveryBias(100, false, false, false, 0.5) < 0);
    assert(SGEchoDiscoveryBias(-1, true, true, true, 0) == 0);
    assert(SGEchoDiscoveryBias(101, true, true, true, 0) == 0);
    puts("Echo discovery ranking passed");
}
