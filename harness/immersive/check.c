#include "../../tweak/Sources/Redesigned/Player/PlayerImmersiveLayout.h"
#include <stdio.h>

static bool valid(double w, double h, bool timed, bool rtl) {
    SGRImmersiveLayout l = SGRImmersiveFrames(w, h, timed, rtl);
    if (l.x < 0 || l.y < 0 || l.side <= 0 || l.x + l.side > w || l.y + l.side > h) return false;
    if (l.linesX < 0 || l.linesY < 0 || l.linesWidth <= 0 || l.linesHeight <= 0 ||
        l.linesX + l.linesWidth > w + .001 || l.linesY + l.linesHeight > h + .001) return false;
    if (timed && l.linesHeight < h * .50) return false;
    if (l.linesWidth == w) return l.y + l.side < l.linesY;
    return rtl ? l.linesX + l.linesWidth < l.x : l.x + l.side < l.linesX;
}

int main(void) {
    int count = 0;
    for (int w = 240; w <= 1600; w += 8)
        for (int h = 200; h <= 1500; h += 8)
            for (int flags = 0; flags < 4; ++flags) {
                if (!valid(w, h, flags & 1, flags & 2)) {
                    fprintf(stderr, "FAIL immersive layout %dx%d flags %d\n", w, h, flags);
                    return 1;
                }
                ++count;
            }
    printf("Passed %d immersive layouts\n", count);
    return 0;
}
