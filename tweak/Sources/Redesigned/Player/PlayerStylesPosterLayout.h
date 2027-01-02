#pragma once
#include <math.h>
#include <stdbool.h>

// All three arcs share a centre. Angles run from the bottom of the circle
// towards its right edge, so touch position and stroke length agree exactly.
typedef struct {
    double width, scale, x, y, radius, coverRadius, start, end, top;
} SGRPosterArc;

static inline double SGRPosterKeyStep(double scale) {
    return fmin(62, fmax(44, round(51 * scale)));
}

static inline double SGRPosterBarGap(double scale) {
    return fmax(10, 21 * scale);
}

// The longest resting bar is 44 units tall. Leave four more for the cubic
// interpolation between samples, then project the tips onto the cover edges.
enum { SGRPosterBarReach = 48 };
typedef struct {
    double radius, outer, first, last;
} SGRPosterBars;

static inline SGRPosterBars SGRPosterBarsIn(SGRPosterArc a) {
    double radius = a.radius + SGRPosterBarGap(a.scale);
    double outer = radius + SGRPosterBarReach * a.scale;
    return (SGRPosterBars){radius, outer, asin((a.width * .023 - a.x) / outer), asin((a.width * .977 - a.x) / outer)};
}

static inline SGRPosterArc SGRPosterArcIn(double width, double height, bool wide) {
    if (!(width > 0 && height > 0 && isfinite(width) && isfinite(height))) return (SGRPosterArc){0};
    double s = fmin(1.4, fmin(width / 384, height / (wide ? 320 : 560)));
    double x = width * .14, dx = width - x;
    // Leave room for the entire moving fan and, in portrait, the key stack.
    // Centre the cover in a tall side column instead of cropping away its sides.
    double railGap = fmax(12, 22 * s);
    double fan = railGap + SGRPosterBarGap(s) + (SGRPosterBarReach + 4) * s;
    double top = wide ? fmax(0, floor((height - fan - width * 1.2) / 2)) : 0;
    double bottom = wide ? height - fan - top : fmin(fmin(height * .58, width * 1.2),
        height - fan - 44 - 3 * SGRPosterKeyStep(s));
    if (!(bottom > top)) return (SGRPosterArc){0};
    // Flatten the arc in a short landscape window so the artwork's far
    // corner and both clock labels remain in view.
    double drop = fmin(.40 * width, .72 * (bottom - top));
    double cover = (dx * dx + drop * drop) / (2 * drop);
    double radius = cover + railGap;
    // Even in a split view, keep both clocks readable beside the rail.
    double start = fmax(.16 * width, 32 + 16 * s);
    double end = width - fmax(.13 * width, 34 + 12 * s);
    if (!(end > start)) return (SGRPosterArc){0};
    return (SGRPosterArc){width, s, x, bottom - cover, radius, cover,
        asin((start - x) / radius), asin((end - x) / radius), top};
}

typedef struct {
    SGRPosterArc arc;
    double pad, keyX, keyY, keyWidth, stepX, stepY;
    double textX, textWidth, lyricY, lyricHeight, textBottom;
    bool row;
} SGRPosterLayout;

// Coordinates are relative to the leading safe edge. The artwork can bleed
// to the top of the screen, while the text and controls stay in the safe area.
static inline SGRPosterLayout SGRPosterLayoutIn(double width, double top, double bottom) {
    if (width < 180 || bottom <= top + 100) return (SGRPosterLayout){0};
    bool wide = width > bottom * .93 || bottom - top < 350;
    // A side stack needs four 44pt keys and clearance below the close button.
    // In a narrow split view a bottom row also gives the words a full column.
    bool row = wide && (width < 510 || bottom - top < 228);
    double textBottom = row ? bottom - 48 : bottom;
    double artWidth = wide ? fmin(width * .5, fmax(120, textBottom * 1.08)) : width;
    SGRPosterArc a = SGRPosterArcIn(artWidth, textBottom, wide);
    double pad = fmin(30, round(a.width * .055));
    double keyWidth = fmin(64, fmax(52, round(56 * a.scale)));
    if (row) {
        pad = fmin(pad, (width - 4 * 44) / 2);
        keyWidth = fmin(keyWidth, (width - 2 * pad) / 4);
    }
    double keyX = row ? pad : width - pad - keyWidth;
    double stepX = row ? (width - 2 * pad - keyWidth) / 3 : 0;
    double stepY = row ? 0 : fmin(SGRPosterKeyStep(a.scale), (bottom - top - 96) / 3);
    double keyY = bottom - 44 - 3 * stepY;
    double textX = (wide ? a.width : 0) + round(pad * 1.28);
    double textWidth = (row ? width - pad : keyX - 12) - textX;
    double lyricY = wide ? top + (row ? 44 : 58) :
        a.y + a.radius + SGRPosterBarGap(a.scale) + (SGRPosterBarReach + 15) * a.scale;
    double lyricHeight = fmax(0, textBottom - (row ? 48 : 60) - lyricY);
    return (SGRPosterLayout){a, pad, keyX, keyY, keyWidth, stepX, stepY,
        textX, textWidth, lyricY, lyricHeight, textBottom, row};
}

// A press must land on the rail. After capture a horizontal drag may wander
// vertically, so project it onto the nearest edge of the rail's working band.
static inline double SGRStyleArcDrag(double dx, double dy, double radius, double start, double end,
                                    double slop, bool tracking) {
    if (!(radius > 0 && end > start && isfinite(dx) && isfinite(dy))) return NAN;
    if (tracking) {
        double inner = fmax(0, radius - slop), outer = radius + slop;
        double low = sqrt(fmax(0, inner * inner - dx * dx));
        double high = sqrt(fmax(0, outer * outer - dx * dx));
        dy = fmax(low, fmin(high, dy));
    }
    double angle = atan2(dx, dy);
    if (!tracking && (fabs(hypot(dx, dy) - radius) > slop ||
        angle < start - slop / radius || angle > end + slop / radius)) return NAN;
    return fmax(0, fmin(1, (angle - start) / (end - start)));
}

static inline double SGRPosterArcFraction(SGRPosterArc a, double x, double y) {
    return SGRStyleArcDrag(x - a.x, y - a.y, a.radius, a.start, a.end, fmax(24, 26 * a.scale), false);
}
