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

static inline double SGRPosterArcFraction(SGRPosterArc a, double x, double y) {
    if (!(a.radius > 0 && isfinite(x) && isfinite(y))) return NAN;
    double dx = x - a.x, dy = y - a.y;
    double angle = atan2(dx, dy);
    double slop = fmax(24, 26 * a.scale);
    if (fabs(hypot(dx, dy) - a.radius) > slop ||
        angle < a.start - slop / a.radius || angle > a.end + slop / a.radius) return NAN;
    return fmax(0, fmin(1, (angle - a.start) / (a.end - a.start)));
}
