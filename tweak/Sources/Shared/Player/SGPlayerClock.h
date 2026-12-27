#import "Headers/SPTPlayer.h"
#import <math.h>

// Match the lyric clock's negative sentinel before converting a missing,
// non-finite or out-of-range sample to a signed millisecond position.
static inline NSInteger SGPlayerClockPositionMs(SPTPlayerState *state) {
    if (!state) return -1;
    double seconds = state.isPaused ? state.positionAsOfTimestamp : state.position;
    double ms = seconds * 1000;
    return (ms >= 0 && ms < (double)NSIntegerMax) ? (NSInteger)ms : -1;
}

// The rate for a deadline tied to media time. A player can report "playing"
// while its clock is stopped. Keep the displayed position and wait for the
// next player report in that case, even if this build has no buffering flag.
static inline double SGPlayerClockRate(SPTPlayerState *state) {
    if (!state.isPlaying || state.isPaused) return 0;
    double rate = state.playbackSpeed;
    if (!isfinite(rate) || rate <= 0) return 0;
    if ([state respondsToSelector:@selector(isLoading)] && state.isLoading) return 0;
    if ([state respondsToSelector:@selector(isBuffering)] && state.isBuffering) return 0;
    return rate;
}
