// cc -std=c11 -Itweak/Sources harness/mix-compatibility/main.c -lm -o /tmp/mix-compatibility && /tmp/mix-compatibility
#include "Shared/MixCompatibility/MixCompatibilityGrade.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    SGMixFitSound a = {120, -8, 12, false};
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){60, -8, 1, false}) == SGMixSmooth);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){124, -7, 12, true}) == SGMixSmooth);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){120, -8, 0, false}) == SGMixModerate);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){132, -8, 12, false}) == SGMixModerate);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){141, -8, 12, false}) == SGMixWide);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){120, -20, 6, false}) == SGMixWide);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){0}) == SGMixUnknown);
    assert(SGMixCompatibilityGrade(a, (SGMixFitSound){NAN, -8, 1, false}) == SGMixUnknown);
    puts("Mix compatibility grade checks passed");
}
