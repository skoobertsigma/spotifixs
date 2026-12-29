#pragma once
#include <stdbool.h>
#include <math.h>

// All coordinates are measured from the safe area's origin. In a narrow
// window reserve the lower part for lyrics. A wide window uses two columns.
typedef struct {
    double x, y, side;
    double linesX, linesY, linesWidth, linesHeight;
} SGRImmersiveLayout;

static inline SGRImmersiveLayout SGRImmersiveFrames(double w, double h, bool timed, bool rtl) {
    w = fmax(0, w);
    h = fmax(0, h);
    double gap = fmin(24, fmin(w, h) * .05);
    bool wide = w >= 640 && w > h * .85;
    if (wide) {
        double column = floor(w * .44);
        double side = floor(fmin(column - gap * 2, h * .82));
        return (SGRImmersiveLayout){
            (rtl ? w - column : 0) + (column - side) / 2, (h - side) / 2, side,
            rtl ? 0 : column, gap, w - column, h - gap * 2
        };
    }
    double side = floor(fmin(w * .82, h * (timed ? .34 : .58)));
    double top = timed ? gap : (h - side) * .32;
    double lines = top + side + gap;
    return (SGRImmersiveLayout){(w - side) / 2, top, side, 0, lines, w, h - lines};
}
