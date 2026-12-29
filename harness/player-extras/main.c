#include "Shared/PlayerExtras/AdaptiveRules.h"
#include "Shared/PlayerExtras/TrainingRules.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(SGAdaptiveSound(SGAdaptTempo, NAN, -6) == -1);
    assert(SGAdaptiveSound(SGAdaptTempo, 30, -9) == -1);
    assert(SGAdaptiveSound(SGAdaptTempo, 94, -7) == 0);
    assert(SGAdaptiveSound(SGAdaptTempo, 95, -15) == 1);
    assert(SGAdaptiveSound(SGAdaptTempo, 123, -15) == 2);
    assert(SGAdaptiveSound(SGAdaptEnergy, 116, -22) == 0);
    assert(SGAdaptiveSound(SGAdaptEnergy, 116, -3) == 2);
    assert(SGAdaptiveSound(SGAdaptEnergy, 116, NAN) == 1);
    assert(SGAdaptiveArt(81, 88, 230) == 0);
    assert(SGAdaptiveArt(220, 128, 89) == 2);
    assert(SGAdaptiveArt(10, 10, 10) == 0);
    assert(SGAdaptiveArt(247, 249, 255) == 1);
    for (unsigned count = 2; count <= 8; count++) {
        assert(SGTrainingVoice(0, count) == 1 && SGTrainingSpeed(0, count) == .75);
        for (unsigned pass = 1; pass < count; pass++) {
            assert(SGTrainingSpeed(pass - 1, count) < SGTrainingSpeed(pass, count));
            assert(SGTrainingVoice(pass - 1, count) > SGTrainingVoice(pass, count));
        }
        assert(SGTrainingSpeed(count - 1, count) == 1 && SGTrainingVoice(count - 1, count) == 0);
        assert(SGTrainingSpeed(count + 1, count) == 1 && SGTrainingVoice(count + 1, count) == 0);
    }
    puts("Adaptive theme and karaoke training checks passed");
}
