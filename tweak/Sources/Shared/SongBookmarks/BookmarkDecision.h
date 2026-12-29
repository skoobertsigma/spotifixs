#pragma once
#include <stdbool.h>
#include <math.h>

typedef enum {
    SGBookmarkWait, SGBookmarkSeek, SGBookmarkReached, SGBookmarkStop
} SGBookmarkDecision;

static inline SGBookmarkDecision SGDecideBookmark(bool target, bool stillStarting, bool busy, bool sent,
                                                 double desired, double duration, double position) {
    if (!isfinite(desired) || desired < 0) return SGBookmarkStop;
    if (!target) return stillStarting && !sent ? SGBookmarkWait : SGBookmarkStop;
    if (busy || !isfinite(duration) || duration <= 0) return SGBookmarkWait;
    if (desired >= duration) return SGBookmarkStop;
    if (!sent) return SGBookmarkSeek;
    return isfinite(position) && fabs(position - desired) < 2 ? SGBookmarkReached : SGBookmarkWait;
}
