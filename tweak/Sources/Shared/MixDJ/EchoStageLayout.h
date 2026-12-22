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

static inline bool SGEchoShowRemote(bool playing, bool paused, bool loading, bool remote) {
    return playing && !paused && !loading && remote;
}
