#include <assert.h>
#include <stdio.h>
#include "../../tweak/Sources/Shared/LibraryExtras/CollectionRules.h"

int main(void) {
    assert(SGLibMayEnrich(true, true, true, true));
    assert(!SGLibMayEnrich(false, true, true, true)); // account switched
    assert(!SGLibMayEnrich(true, false, true, true)); // song removed
    assert(!SGLibMayEnrich(true, true, false, true)); // newer title wins
    assert(!SGLibMayEnrich(true, true, true, false)); // offline
    assert(!SGLibValidTagLength(0, false));
    assert(SGLibValidTagLength(1, false) && SGLibValidTagLength(64, false));
    assert(!SGLibValidTagLength(65, false) && !SGLibValidTagLength(2, true));
    puts("PASS late metadata delivery, account changes and tag bounds");
    return 0;
}
