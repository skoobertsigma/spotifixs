#pragma once
#include <stdbool.h>

// Local minutes since midnight. Each interval includes its start.
static inline bool SGModeDaytime(long now, long day, long night) {
    return day < night ? now >= day && now < night : now >= day || now < night;
}

// Normal (0) explicitly clears a theme. Only -1 restores the manual choice.
static inline long SGAutomaticModeChoice(long album, bool enabled, long now, long day,
                                        long night, long dayMode, long nightMode, long count) {
    if (album >= 0 && album < count) return album;
    if (!enabled || day == night || day < 0 || day >= 1440 || night < 0 || night >= 1440 ||
        now < 0 || now >= 1440) return -1;
    long choice = SGModeDaytime(now, day, night) ? dayMode : nightMode;
    return choice >= 0 && choice < count ? choice : -1;
}
