#pragma once

static inline double SGTrainingProgress(unsigned pass, unsigned count) {
    if (count < 2 || pass >= count - 1) return 1;
    return (double)pass / (count - 1);
}
static inline double SGTrainingSpeed(unsigned pass, unsigned count) {
    return .75 + .25 * SGTrainingProgress(pass, count);
}
static inline float SGTrainingVoice(unsigned pass, unsigned count) {
    return 1 - SGTrainingProgress(pass, count);
}
