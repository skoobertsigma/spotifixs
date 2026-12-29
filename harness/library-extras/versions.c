#include <assert.h>
#include <stdio.h>
#include "../../tweak/Sources/Shared/LibraryExtras/VersionRules.h"

int main(void) {
    assert(SGVersionCanPair(false, false, false));
    for (int i = 1; i < 8; ++i) assert(!SGVersionCanPair(i & 1, i & 2, i & 4));
    SGVersionBudget b = {0};
    assert(!SGVersionAllow(&b, 0, NAN, true, true, false));
    assert(!SGVersionAllow(&b, 0, 3.1, true, true, false));
    assert(!SGVersionAllow(&b, 0, 0, true, false, false));
    assert(!SGVersionAllow(&b, 0, 0, false, true, false));
    assert(SGVersionAllow(&b, 0, 0, true, true, false));
    assert(!SGVersionAllow(&b, 1, 0, true, true, false));
    assert(!SGVersionAllow(&b, 8, 0, true, true, true));
    assert(SGVersionAllow(&b, 8, 0, true, true, false));
    assert(SGVersionAllow(&b, 17, 0, true, true, false));
    assert(!SGVersionAllow(&b, 40, 0, true, true, false));
    assert(SGVersionAllow(&b, 60, 0, true, true, false));
    for (int i = 0; i < 16; ++i)
        assert(SGVersionCanSkip(i & 1, i & 2, i & 4, i & 8, 3.99) == (i == 15));
    assert(!SGVersionCanSkip(true, true, true, true, 4.0));
    puts("PASS version conflicts, playback guards, timeout and loop budget");
    return 0;
}
