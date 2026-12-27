#pragma once
#include <math.h>
#include <stdbool.h>

// Use the native row clock at the same display target as the Metal words.
// The row link can park between words. Never coast on an old sample or
// smooth away an explicit seek. All song positions already include delay.
static inline double SGPortLyricPosition(double raw, double held, double sampled, double target,
                                         double rate, bool stopped, bool seeking) {
    double elapsed = target - sampled;
    if (!isfinite(held) || !isfinite(elapsed) || sampled <= 0 || elapsed < -.01 || elapsed > .09) return raw;
    if (seeking) return held;
    if (raw < 0 || stopped || !isfinite(rate) || rate <= 0) return raw;
    double next = held + fmax(0., elapsed) * 1000. * rate;
    return fabs(next - raw) <= 100. ? next : raw;
}

// Accelerate the text plane for the incoming fade, row glide and live
// word sweep. A static hold or instrumental returns to the artwork rate.
static inline bool SGPortLyricMoving(double age, double duration, bool timed) {
    return (age >= -.42 && age < .72) || (timed && age >= 0 && age < duration) ||
           (age >= duration && age < duration + .38);
}

static inline bool SGPortReuseLyricBackground(double last, double target, double fps) {
    return last > 0 && target > last && fps > 0 && (target - last) * fps < .96;
}

// Round the full-size drawable first, just as the two-pass renderer does.
// Only the separate colour plane is scaled. The word atlas stays native.
static inline unsigned SGPortLyricPixels(double points, float pixelsPerPoint, float scale) {
    return (unsigned)ceilf(fmaxf(1, (float)round(points * pixelsPerPoint)) * scale);
}

// Text-only frames do not advance the envelope. Use time between audio
// samples so 60 Hz words and 30 Hz words have the same beat response.
static inline float SGPortLyricSampleDelta(double last, double target, float delta) {
    return last > 0 && target > last ? (float)fmin(.1, target - last) : delta;
}
