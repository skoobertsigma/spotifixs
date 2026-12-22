#pragma once
#include <math.h>
#include <stdbool.h>

// The knob and touch conversion share the same endpoints in both layouts.
// Leave a gap between adjacent rails for scrolling the sheet.
typedef struct {
    double top, bottom, grab;
} SGEchoRail;

static inline double SGEchoRailWidth(double column) {
    return fmin(56, fmax(44, column - 24));
}

static inline SGEchoRail SGEchoRailFit(double height, bool expanded) {
    double top = expanded ? 44 : 25;
    return (SGEchoRail){top, fmax(top + 1, height - (expanded ? 18 : 7)), expanded ? 20 : 10};
}

static inline double SGEchoRailY(SGEchoRail rail, int level) {
    return rail.bottom - (rail.bottom - rail.top) * level / 100;
}

static inline double SGEchoRailOffset(SGEchoRail rail, int level, double y) {
    double delta = y - SGEchoRailY(rail, level);
    return fabs(delta) <= rail.grab ? delta : 0;
}

static inline int SGEchoRailLevel(SGEchoRail rail, double y, double offset) {
    double level = 100 * (rail.bottom - (y - offset)) / (rail.bottom - rail.top);
    return (int)lround(fmax(0, fmin(100, level)));
}

typedef struct {
    double map, rack, controls, sliderWidth, sliderOffset;
} SGEchoStageLayout;

// Reserve the parameter row even for the listener so that picking up a
// marker never changes the map's coordinate system during a drag. Short
// screens scroll instead of shrinking the touch targets.
static inline SGEchoStageLayout SGEchoStageFit(double width, double available, bool expanded, double labelWidth) {
    double half = floor((width - 22) / 2);
    bool stack = half < fmax(144, labelWidth + 62);
    double controls = (expanded ? 72 : 4 + 44 + 36 + 44 + 72) + (stack ? 70 : 0);
    double rack = available < 540 ? 128 : 144;
    double map = fmin(width, fmin(346, fmax(196, available - rack - controls)));
    if (expanded) rack = fmax(312, available - controls);
    return (SGEchoStageLayout){map, rack, controls, stack ? width : half, stack ? 70 : 0};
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
