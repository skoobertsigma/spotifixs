#include "../../tweak/Sources/Redesigned/Player/PlayerImmersiveLayout.h"
#include "../../tweak/Sources/Redesigned/Player/PlayerStylesPosterLayout.h"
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

static bool validPoster(double w, double top, double h) {
    SGRPosterLayout l = SGRPosterLayoutIn(w, top, h);
    SGRPosterArc a = l.arc;
    double right = a.width - a.x;
    if (a.y + sqrt(a.coverRadius * a.coverRadius - right * right) <= a.top ||
        a.y + a.radius + 66 * a.scale > h || !(a.end > a.start)) return false;
    // A full-height bar must stay above the controls. In the narrow portrait
    // layout the heart used to cover the last part of the rail.
    SGRPosterBars bars = SGRPosterBarsIn(a);
    double fan = a.y + bars.outer;
    if (a.x + bars.outer * sin(bars.first) < 2.25 * a.scale ||
        a.x + bars.outer * sin(bars.last) > a.width - 2.25 * a.scale) return false;
    if (l.keyWidth < 44 || l.keyX < 0 || l.keyY < top ||
        l.keyX + l.keyWidth + 3 * l.stepX > w + .001 || l.keyY + 44 + 3 * l.stepY > h + .001 ||
        (l.row ? l.stepX < l.keyWidth || l.keyY < l.textBottom : l.stepY < 44 || l.keyY < top + 49)) return false;
    if (l.textWidth < 96 || l.textX < 0 || l.textX + l.textWidth > (l.row ? w : l.keyX) ||
        l.lyricY < top + 44 || l.lyricHeight < 44 || l.lyricY + l.lyricHeight > l.textBottom - 44) return false;
    if (a.width == w ? fan > fmin(l.lyricY, l.keyY) : a.width > l.textX || fan > l.textBottom) return false;
    double gap = 8 * a.scale, half = fmax(7, fmin(10, 12 * a.scale));
    double start = a.x + a.radius * sin(a.start), end = a.x + a.radius * sin(a.end);
    double length = (a.width - end - half * sin(a.end) - gap / 2) / cos(a.end) - gap;
    if (start - 2 * gap < 31.99 || length < 32 ||
        a.y + a.radius * cos(a.end) - (gap + length) * sin(a.end) - half * cos(a.end) < 0) return false;
    for (int part = 0; part <= 10; ++part) {
        double f = part / 10., t = a.start + f * (a.end - a.start);
        for (int offset = -22; offset <= 22; offset += 22) {
            double x = a.x + (a.radius + offset) * sin(t);
            double y = a.y + (a.radius + offset) * cos(t);
            double value = SGRPosterArcFraction(a, x, y);
            if (!isfinite(value) || fabs(value - f) > 1e-8) return false;
            double drag = SGRStyleArcDrag(x - a.x, y - a.y, a.radius, a.start, a.end, fmax(24, 26 * a.scale), true);
            if (!isfinite(drag) || fabs(drag - value) > 1e-8) return false;
        }
    }
    // After capture, a drag far above or below the rail still travels in order
    // from the beginning to the end. It must not wrap around the arc's pivot.
    for (int sign = -1; sign <= 1; sign += 2) {
        double last = -1;
        for (int step = -10; step <= 100; step++) {
            double x = step * a.width * .012 - a.x;
            double drag = SGRStyleArcDrag(x, sign * 3 * a.radius, a.radius, a.start, a.end, fmax(24, 26 * a.scale), true);
            if (!isfinite(drag) || drag < last || drag < 0 || drag > 1 || (step == -10 && drag != 0)) return false;
            last = drag;
        }
        if (last != 1) return false;
    }
    return isnan(SGRPosterArcFraction(a, a.x, a.y)) && isnan(SGRPosterArcFraction(a, NAN, 1));
}

int main(void) {
    if (!isnan(SGRPosterArcFraction(SGRPosterArcIn(0, 0, false), 0, 0))) return 1;
    if (!validPoster(320, 28, 560) || !validPoster(430, 67, 890) ||
        !validPoster(568, 8, 312) || !validPoster(240, 8, 192)) return 1;
    int count = 0;
    for (int w = 240; w <= 1600; w += 8)
        for (int h = 200; h <= 1500; h += 8) {
            if (!validPoster(w, 8, h)) {
                fprintf(stderr, "FAIL poster layout %dx%d\n", w, h);
                return 1;
            }
            for (int flags = 0; flags < 4; ++flags) {
                if (!valid(w, h, flags & 1, flags & 2)) {
                    fprintf(stderr, "FAIL immersive layout %dx%d flags %d\n", w, h, flags);
                    return 1;
                }
                ++count;
            }
        }
    printf("Passed %d immersive layouts\n", count);
    return 0;
}
