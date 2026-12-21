#pragma once
#import <CoreGraphics/CoreGraphics.h>
#include <math.h>

// Top picks is one horizontal row. Once its inner layout reports room for the
// actual card and heading, that measurement replaces the outer cell's estimate.
// The estimate can belong to a different shelf, or already include the resize.
static inline CGFloat SGRHomeShelfHeight(CGFloat estimate, CGFloat measured, CGFloat minimum, CGFloat rowEnd) {
    // Horizontal layouts can report the old viewport height even after their
    // only row has become shorter. A verified last edge takes precedence.
    if (minimum > 0 && rowEnd >= minimum && isfinite(rowEnd)) return ceil(rowEnd);
    if (!isfinite(measured) || measured <= 0) return estimate;
    if (minimum > 0 && measured >= minimum) return ceil(measured);
    return fmax(estimate, ceil(measured));
}

static inline CGFloat SGRHomeCoverWidth(CGFloat width, int gallery) {
    return gallery ? fmin(340, fmax(160, round(width * 0.66)))
                   : fmin(192, fmax(128, round(width * 0.36)));
}

static inline CGFloat SGRHomeCoverHeight(CGFloat width, int gallery) {
    return SGRHomeCoverWidth(width, gallery) + (gallery ? 64 : 54);
}
