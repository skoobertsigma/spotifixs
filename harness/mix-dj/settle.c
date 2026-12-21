#include "../../tweak/Sources/Shared/MixDJ/MixDJSettle.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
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
