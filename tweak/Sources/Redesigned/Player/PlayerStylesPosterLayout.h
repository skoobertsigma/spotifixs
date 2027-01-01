#pragma once
#include <math.h>
#include <stdbool.h>

// All three arcs share a centre. Angles run from the bottom of the circle
// towards its right edge, so touch position and stroke length agree exactly.
typedef struct {
    double width, scale, x, y, radius, coverRadius, start, end;
} SGRPosterArc;

static inline SGRPosterArc SGRPosterArcIn(double width, double height, bool wide) {
    if (!(width > 0 && height > 0)) return (SGRPosterArc){0};
    double s = fmin(1.4, fmin(width / 384, height / (wide ? 320 : 560)));
    double x = width * .14, dx = width - x;
    double bottom = wide ? height - 94 * s : height * .58;
    // Flatten the arc in a short landscape window so the artwork's far
    // corner and both clock labels remain in view.
    double drop = fmin(.40 * width, .72 * bottom);
    double cover = (dx * dx + drop * drop) / (2 * drop);
    double radius = cover + 22 * s;
    return (SGRPosterArc){width, s, x, bottom - cover, radius, cover,
        asin((.16 * width - x) / radius), asin((.87 * width - x) / radius)};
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
