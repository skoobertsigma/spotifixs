#include "../../tweak/Sources/Shared/MixDJ/MixDJSettle.h"
#include "../../tweak/Sources/Shared/MixDJ/MixDJBrain.h"
#undef NDEBUG
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(SGMixDJResolveBrain(0, false, false, false) == SGMixDJBrainAutomatic);
    assert(SGMixDJResolveBrain(0, false, true, false) == SGMixDJBrainOpenAI);
    assert(SGMixDJResolveBrain(0, true, false, true) == SGMixDJBrainClaude);
    assert(SGMixDJResolveBrain(0, true, true, true) == SGMixDJBrainOpenAI);
    assert(SGMixDJResolveBrain(0, true, true, false) == SGMixDJBrainClaude);
    assert(SGMixDJResolveBrain(1, true, true, true) == SGMixDJBrainDevice);
    assert(SGMixDJResolveBrain(2, false, true, true) == SGMixDJBrainClaude);
    assert(SGMixDJResolveBrain(3, true, false, false) == SGMixDJBrainOpenAI);
    SGMixDJSettle state = SGMixDJSettleWaiting;
    // A restored paused song, play, a pause one second in, then a full interval.
    state = SGMixDJSettleNext(state,1,1,0,0,1,0,0);
    assert(state == SGMixDJSettleWaiting);
    state = SGMixDJSettleNext(state,1,1,0,1,0,0,0);
    assert(state == SGMixDJSettleListening);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,0,0) == state);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,1,1) == SGMixDJSettleWaiting);
    assert(SGMixDJSettleNext(state,0,0,0,1,0,0,1) == SGMixDJSettleWaiting);
    assert(SGMixDJSettleNext(state,1,0,0,1,0,0,1) == SGMixDJSettleOff);
    state = SGMixDJSettleNext(state,1,1,0,1,1,0,1);
    assert(state == SGMixDJSettleWaiting);
    state = SGMixDJSettleNext(state,1,1,0,1,0,0,0);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,0,1) == SGMixDJSettlePick);
    // Clearing Repeat One resumes only a deferred automatic pick.
    state = SGMixDJSettleNext(state,1,1,1,1,0,0,1);
    assert(state == SGMixDJSettleRepeat);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,0,0) == SGMixDJSettleListening);
    assert(SGMixDJSettleNext(SGMixDJSettleOff,1,1,0,1,0,0,0) == SGMixDJSettleOff);
    puts("DJ settling checks passed");
}
