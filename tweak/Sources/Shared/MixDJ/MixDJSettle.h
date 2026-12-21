#pragma once
#include <stdbool.h>

// Only automatic song changes enter this state machine. An explicit request
// still works on a paused song. A missing song during loading is not a skip.
typedef enum {
    SGMixDJSettleOff,
    SGMixDJSettleWaiting,
    SGMixDJSettleRepeat,
    SGMixDJSettleListening,
    SGMixDJSettlePick
} SGMixDJSettle;

static inline SGMixDJSettle SGMixDJSettleNext(SGMixDJSettle current, bool hasTrack, bool matches,
                                              bool repeatOne, bool playing, bool paused, bool loading,
                                              bool timerFired) {
    if (current == SGMixDJSettleOff || (hasTrack && !matches)) return SGMixDJSettleOff;
    if (!hasTrack) return SGMixDJSettleWaiting;
    if (repeatOne) return SGMixDJSettleRepeat;
    if (loading || paused || !playing) return SGMixDJSettleWaiting;
    if (timerFired && current == SGMixDJSettleListening) return SGMixDJSettlePick;
    return SGMixDJSettleListening;
}
