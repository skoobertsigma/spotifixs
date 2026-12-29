// cc -std=c11 -Itweak/Sources harness/mix-order/main.c -lm -o /tmp/mix-order && /tmp/mix-order
#include "Shared/MixOrder/MixFit.h"
#include <assert.h>
#include <stdio.h>

static SGMixFitSlot slot(size_t i, double bpm, int wheel, double loudness) {
    return (SGMixFitSlot){{bpm, loudness, wheel, false}, 1, i, true};
}

static double total(const SGMixFitSlot *slots, size_t n) {
    double sum = 0;
    for (size_t i = 1; i < n; i++) sum += SGMixFitEdge(slots, n, i);
    return sum;
}

int main(void) {
    SGMixFitSlot queue[] = {slot(0, 120, 12, -4), slot(1, 140, 6, -15), slot(2, 61, 1, -4)};
    queue[0].selected = false;
    double before = total(queue, 3);
    assert(SGMixFitArrange(queue, 3));
    assert(queue[0].source == 0 && queue[1].source == 2 && queue[2].source == 1);
    assert(total(queue, 3) < before);
    assert(SGMixFitSteps(queue[0].sound, queue[1].sound) == 1);
    queue[1].sound.minor = true;
    assert(SGMixFitSteps(queue[0].sound, queue[1].sound) == 2);
    queue[1].sound.wheel = 0;
    assert(SGMixFitSteps(queue[0].sound, queue[1].sound) == -1);
    assert(isnan(SGMixFitCost(queue[0].sound, slot(1, 0, 1, -4).sound)));
    assert(SGMixFitCost(queue[0].sound, slot(1, 60, 12, -4).sound) == 0);
    assert(SGMixFitCost(queue[0].sound, slot(1, 120, 12, -12).sound) > 0);
    assert(SGMixFitCost(queue[0].sound, slot(1, 120, 3, -4).sound) > 0);
    assert(isfinite(SGMixFitCost(queue[0].sound, slot(1, 120, 0, NAN).sound)));

    // An unavailable slot, two equal songs and a gap between selected songs.
    SGMixFitSlot fixed[] = {slot(0, 100, 3, -2), slot(1, 135, 9, -10), slot(2, 100, 3, -2),
                            slot(3, 0, 1, NAN), slot(4, 100, 3, -2)};
    fixed[0].selected = fixed[2].selected = false;
    assert(SGMixFitArrange(fixed, 5));
    assert(fixed[0].source == 0 && fixed[2].source == 2 && fixed[3].source == 3);
    assert(fixed[1].source == 4 && fixed[4].source == 1);
    fixed[1].selected = false;
    assert(!SGMixFitArrange(fixed, 5));
    SGMixFitSwap(&fixed[1], &fixed[4]);
    fixed[4].selected = true;
    fixed[4].group = 2;
    assert(SGMixFitArrange(fixed, 5));
    assert(fixed[1].source == 1 && fixed[4].source == 4);

    SGMixFitSlot many[SGMixFitLimit + 1];
    for (size_t i = 0; i <= SGMixFitLimit; i++) many[i] = slot(i, 120, 6, -6);
    assert(!SGMixFitArrange(many, SGMixFitLimit + 1));
    assert(SGMixFitArrange(many, SGMixFitLimit));
    for (size_t i = 0; i <= SGMixFitLimit; i++) assert(many[i].source == i);

    // Across many different selection masks, never worsen total cost, lose an
    // occurrence, dislodge a pinned song, or cross a provider boundary.
    for (unsigned mask = 0; mask < (1u << 10); mask++) {
        SGMixFitSlot set[10];
        for (size_t i = 0; i < 10; i++) {
            set[i] = slot(i, 75 + ((i * 29 + mask) % 68), 1 + (i * 5) % 12, -(double)(i % 6));
            set[i].group = i / 6;
            set[i].selected = (mask >> i) & 1u;
        }
        double initial = total(set, 10);
        SGMixFitArrange(set, 10);
        assert(total(set, 10) <= initial + 1e-6);
        unsigned seen = 0;
        for (size_t i = 0; i < 10; i++) {
            assert(set[i].source / 6 == i / 6);
            assert(((mask >> i) & 1u) || set[i].source == i);
            seen |= 1u << set[i].source;
        }
        assert(seen == 1023);
    }
    puts("Smart queue order passed all scoring and permutation checks");
}
