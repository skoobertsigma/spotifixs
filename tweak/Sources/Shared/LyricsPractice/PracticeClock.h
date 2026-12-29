#pragma once
#include <stdbool.h>
#include <math.h>

typedef struct {
    double start, end;
} SGPracticeRange;

// The lyric clock is in milliseconds. Playback speed only scales the
// wall-clock deadline, never the media positions sent to the player.
static inline SGPracticeRange SGPracticeBounds(double first, double last, double delay, double duration) {
    if (!isfinite(first) || !isfinite(last) || !isfinite(delay) || !isfinite(duration) ||
        first < 0 || last <= first || duration <= 0) return (SGPracticeRange){0};
    double start = fmax(0, first + delay);
    // Let a final line loop before the player advances to a new track.
    double end = fmin(last + delay, duration - 80);
    return end - start >= 100 ? (SGPracticeRange){start, end} : (SGPracticeRange){0};
}

typedef enum { SGPracticeIdle, SGPracticeSchedule, SGPracticeRepeat, SGPracticeGiveUp } SGPracticeStep;

static inline SGPracticeStep SGPracticeNext(SGPracticeRange range, double position, double rate,
                                          bool *awaiting, double sinceSeek, double *wake) {
    if (range.end <= range.start) return SGPracticeGiveUp;
    if (!isfinite(rate) || rate <= 0) return SGPracticeIdle;
    if (*awaiting) {
        if (position >= range.start - 100 && position >= 0 && position < range.end &&
            position <= range.start + 600 * fmax(1, rate)) *awaiting = false;
        else if (sinceSeek >= 2) return SGPracticeGiveUp;
        else { *wake = .06; return SGPracticeSchedule; }
    }
    if (!isfinite(position) || position < 0) return SGPracticeIdle;
    if (position >= range.end || position < range.start - 100) return SGPracticeRepeat;
    *wake = fmax(.016, (range.end - position) / (rate * 1000));
    return SGPracticeSchedule;
}
