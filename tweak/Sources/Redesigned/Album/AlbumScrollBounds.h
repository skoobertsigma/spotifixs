#pragma once
#include <math.h>

// PCFF can give a short list a whole viewport below the header so it can
// always collapse. Only its overlay owns that extra travel. Keep the native
// insets intact and account for them once in the overlay's content height.
static inline double SGRAlbumScrollHeight(double nativeHeight, double viewport, double listTop, double lastRow,
                                          double topInset, double bottomInset, double listBottom, double covered) {
    if (!isfinite(nativeHeight) || !isfinite(viewport) || !isfinite(listTop) || !isfinite(lastRow) ||
        !isfinite(topInset) || !isfinite(bottomInset) || !isfinite(listBottom) || !isfinite(covered) ||
        viewport <= 0 || listTop <= 0 || lastRow <= 0) return nativeHeight;

    // Leave a footer gap above the real bars. Ordinary scroll insets can
    // already include that room. A viewport-sized filler inset cannot be
    // treated as another bar, even when supplied by the inner collection.
    double clearance = fmax(0, covered) + 16;
    if (bottomInset <= viewport / 3) clearance = fmax(clearance, bottomInset);
    if (listBottom <= viewport / 3) clearance = fmax(clearance, listBottom);
    if (lastRow + clearance >= viewport) return nativeHeight;

    double height = fmax(viewport - topInset, listTop + lastRow + clearance) - bottomInset;
    return fmin(nativeHeight, fmax(0, height));
}
