// cc -std=c11 -Itweak/Sources harness/transition-templates/main.c -lm -o /tmp/templates && /tmp/templates
#include "Shared/AutoMix/SGTransitionTemplate.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>

int main(void) {
    double slow[] = {0, 3, 6, 9, 12, 15};
    double fast[] = {0.1, 1.6, 3.2, 4.6, 6.1, 7.6, 9.2};
    SGAutoMixSongMap a = {.bars = 6, .bar = slow}, b = {.bars = 7, .bar = fast}, empty = {0};
    SGTransitionTemplate style = {SGAutoMixVolumeRise, SGAutoMixEQFilter, SGAutoMixEffectEcho,
        SGTransitionBarIndex(&a, 6) - SGTransitionBarIndex(&a, 12),
        SGTransitionBarIndex(&a, 9) - SGTransitionBarIndex(&a, 3)};
    assert(SGTransitionTemplateValid(style));
    assert(style.exitBars == -2 && style.entryBars == 2);
    assert(SGTransitionOffsetCue(&b, 6.13, style.exitBars) == 3.2);
    assert(SGTransitionOffsetCue(&b, 1.61, style.entryBars) == 4.6);
    assert(SGTransitionOffsetCue(&b, 6.1, 300) == 9.2);
    assert(SGTransitionOffsetCue(&b, 1.6, -300) == 0.1);
    assert(SGTransitionOffsetCue(&b, 4.6, 0) == 4.6);
    assert(SGTransitionOffsetCue(&empty, 2.7, 1) == 2.7);
    assert(SGTransitionBarIndex(&a, 4.5) == 1);
    assert(SGTransitionTemplateValid((SGTransitionTemplate){0}));
    assert(!SGTransitionTemplateValid((SGTransitionTemplate){.volume = SGAutoMixVolumeCut + 1}));
    assert(!SGTransitionTemplateValid((SGTransitionTemplate){.eq = -1}));
    assert(!SGTransitionTemplateValid((SGTransitionTemplate){.effect = SGAutoMixEffectReverb + 1}));
    assert(!SGTransitionTemplateValid((SGTransitionTemplate){.entryBars = INT_MAX}));
    puts("AutoMix template style, relative cue transfer and bounds checks passed");
}
