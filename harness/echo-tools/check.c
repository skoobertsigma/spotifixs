#include "Shared/MixDJ/EchoBridgeRules.h"
#include "Shared/MixDJ/EchoControls.h"
#include <assert.h>
#include <stdio.h>

static void bridge(void) {
    SGMixFitSound pool[] = {
        {100, -10, 1, false}, {126, -4, 4, false},
        {118, -6, 3, false}, {110, -8, 2, false},
        {82, -18, 9, false}, {NAN, -7, 1, false}
    };
    size_t chosen[SGEchoBridgeMax];
    assert(!SGEchoBridgeChoose(pool, 2, 1, chosen));
    assert(!SGEchoBridgeChoose(pool, 6, 0, chosen));
    assert(!SGEchoBridgeChoose(pool, 6, SGEchoBridgeMax + 1, chosen));
    assert(!SGEchoBridgeChoose(pool, 37, 3, chosen));
    assert(SGEchoBridgeChoose(pool, 6, 2, chosen) == 2);
    assert(chosen[0] == 3 && chosen[1] == 2);
    assert(SGEchoBridgeChoose(pool, 6, 5, chosen) == 3);
    assert(chosen[0] != chosen[1] && chosen[1] != chosen[2] && chosen[2] != chosen[0]);
    double lengths[] = {180, 180, NAN, 180, 180, 180};
    assert(!SGEchoBridgeTimed(pool, lengths, 6, 0, chosen));
    assert(SGEchoBridgeTimed(pool, lengths, 6, 720, chosen) == 2);
    assert(chosen[0] == 3 && chosen[1] == 2);
    assert(SGEchoBridgeTimed(pool, lengths, 6, 360, chosen) == 1);
    assert(SGEchoBridgeTimed(pool, lengths, 6, 9000, chosen) == 3);
    SGMixFitSound extended[SGEchoBridgePool];
    double timing[SGEchoBridgePool];
    for (size_t i = 0; i < SGEchoBridgePool; i++) {
        extended[i] = pool[2];
        timing[i] = 180;
    }
    assert(SGEchoBridgeTimed(extended, timing, SGEchoBridgePool, 1800, chosen) == 8);
    for (size_t i = 0; i < 8; i++) {
        assert(chosen[i] > 1 && chosen[i] < SGEchoBridgePool);
        for (size_t j = 0; j < i; j++) assert(chosen[i] != chosen[j]);
    }
    pool[1].bpm = 0;
    assert(!SGEchoBridgeChoose(pool, 6, 1, chosen));
}

int main(void) {
    bridge();
    assert(SGEchoHostFor(-1) == SGEchoPresenter && SGEchoHostFor(4) == SGEchoPresenter);
    assert(SGEchoHostFor(3) == SGEchoMinimal && SGEchoHostFor(1) == SGEchoCurator);
    assert(SGEchoNamesSong(true, true) && SGEchoNamesSong(false, false) && !SGEchoNamesSong(false, true));
    assert(SGEchoRotationSize(-2) == 0 && SGEchoRotationSize(4) == 0 && SGEchoRotationSize(10) == 10);
    assert(SGEchoRotationAllowed(0, 0) && SGEchoRotationAllowed(3, 3) && !SGEchoRotationAllowed(3, 2));
    assert(SGEchoMoodBias(50, 50, 160, -20) == 0);
    assert(SGEchoMoodBias(0, 100, NAN, NAN) == 0);
    assert(SGEchoMoodBias(90, 50, 150, -20) > SGEchoMoodBias(90, 50, 80, -4));
    assert(SGEchoMoodBias(50, 10, 80, -20) > SGEchoMoodBias(50, 10, 160, -4));
    assert(SGEchoMoodBias(100, 100, 1000, 900) == 5);
    puts("Echo tools checks passed");
    return 0;
}
