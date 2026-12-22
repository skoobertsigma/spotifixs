#pragma once
#include <math.h>
#include <stdbool.h>

typedef struct {
    double map, rack, controls;
} SGEchoStageLayout;

// Reserve the parameter row even for the listener so that picking up a
// marker never changes the map's coordinate system during a drag. Short
// screens scroll instead of shrinking the touch targets.
static inline SGEchoStageLayout SGEchoStageFit(double width, double available, bool expanded) {
    double controls = expanded ? 72 : 4 + 44 + 36 + 44 + 72;
    double rack = available < 540 ? 116 : 128;
    double map = fmin(width, fmin(346, fmax(196, available - rack - controls)));
    if (expanded) rack = fmax(map + rack, available - controls);
    return (SGEchoStageLayout){map, rack, controls};
}

typedef struct {
    double venue, tools;
    bool seat;
} SGEchoToolbar;

static inline SGEchoToolbar SGEchoToolbarFit(double width, double venue, double toggle) {
    double available = width - toggle;
    bool seat = venue + 3 * 44 + 24 <= available;
    double freeWidth = available - (seat ? 3 : 2) * 44;
    venue = fmax(1, fmin(venue, freeWidth - 16));
    return (SGEchoToolbar){venue, floor((freeWidth + venue) / 2), seat};
}

static inline bool SGEchoShowRemote(bool playing, bool paused, bool loading, bool confirmed, bool outputRunning) {
    return playing && !paused && !loading && confirmed && !outputRunning;
}
