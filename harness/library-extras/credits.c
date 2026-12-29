#include <assert.h>
#include <stdio.h>
#include "../../tweak/Sources/Shared/LibraryExtras/CreditRules.h"

int main(void) {
    assert(SGCreditCompare(true, false, true) == SGCreditNone); // namesakes
    assert(SGCreditCompare(true, true, false) == SGCreditByID); // renamed profile
    assert(SGCreditCompare(false, false, true) == SGCreditByName);
    assert(SGCreditCompare(false, false, false) == SGCreditNone);
    assert(SGCreditStop(0) && SGCreditStop(401) && SGCreditStop(403) && SGCreditStop(429) && SGCreditStop(503));
    assert(!SGCreditStop(404) && !SGCreditStop(200));
    puts("PASS creator identity, missing IDs and credit lookup stop conditions");
    return 0;
}
