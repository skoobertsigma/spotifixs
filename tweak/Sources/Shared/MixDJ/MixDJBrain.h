#pragma once
#include <stdbool.h>

// Persisted choice indices. Automatic without a key leaves the local route available.
typedef enum {
    SGMixDJBrainAutomatic,
    SGMixDJBrainDevice,
    SGMixDJBrainClaude,
    SGMixDJBrainOpenAI,
} SGMixDJBrain;

static inline SGMixDJBrain SGMixDJResolveBrain(long setting, bool claude, bool openAI, bool openAINewer) {
    if (setting >= SGMixDJBrainDevice && setting <= SGMixDJBrainOpenAI) return (SGMixDJBrain)setting;
    if (openAI && (!claude || openAINewer)) return SGMixDJBrainOpenAI;
    return claude ? SGMixDJBrainClaude : SGMixDJBrainAutomatic;
}
