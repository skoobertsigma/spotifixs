#import "SGRModeRail.h"

// A single path at the full width. The live fill can slide past every detail
// without rebuilding it, including where chapters split the track.
static void SGRFilmRail(CGMutablePathRef path, SGVisualMode mode, CGFloat width, CGFloat height) {
    CGFloat mid = height / 2;
    // Leave a continuous line under the signal and scale markings.
    if (mode == SGModeNightWatch || mode == SGModeTheSignal || mode == SGModeCaravan ||
        mode == SGModeOctoberFlight || mode == SGModeJellyfishJam || mode == SGModeSixthStation)
        CGPathAddRect(path, NULL, CGRectMake(0, mid - 1.25, width, 2.5));
    CGFloat pitch = mode == SGModeTimeSignal ? 18 : mode == SGModeNightWatch ? 7 :
                    mode == SGModeAfterHours || mode == SGModeLastRide ? 40 :
                    mode == SGModeOctoberFlight || mode == SGModeWingsOfLight ? 48 : 24;
    NSInteger count = MAX(1, lround(width / pitch));
    CGFloat step = width / count;
    // Use local x coordinates throughout. Even a short rail at the end of a
    // slider or in the mode chooser gets one complete motif.
    for (NSInteger i = 0; i < count; i++) {
        CGFloat x = i * step, center = x + step / 2, gap = MIN(step * .1, 1);
        switch (mode) {
            case SGModeAfterHours:
            case SGModeLastRide: {
                BOOL neon = mode == SGModeAfterHours;
                CGFloat offset = neon ? 0 : step * .2;
                CGPathAddRoundedRect(path, NULL, CGRectMake(x+gap+offset, 1, step-2*gap-offset, 3), gap, gap);
                CGPathAddRoundedRect(path, NULL, CGRectMake(x+gap, 5, step-2*gap-(neon ? step*.4 : offset), 3), gap, gap);
                break;
            }
            case SGModeNightWatch:
            case SGModeCaravan: {
                NSInteger marks = mode == SGModeCaravan ? 3 : 1;
                for (NSInteger j = 0; j < marks; ++j) {
                    CGFloat dx = (j - (marks-1)*.5) * step * .19;
                    CGFloat h = marks == 1 ? (i % 5 ? 5 : height) : (j == 1 ? height : 6);
                    CGPathAddRect(path, NULL, CGRectMake(center+dx-gap, mid-h/2, gap*2, h));
                }
                break;
            }
            case SGModeTheSignal:
            case SGModeWildfire: {
                BOOL flame = mode == SGModeWildfire;
                CGPathMoveToPoint(path, NULL, x+gap, flame ? height : mid);
                CGPathAddLineToPoint(path, NULL, x+step*.62, 0);
                CGPathAddLineToPoint(path, NULL, x+step-gap, flame ? height : mid);
                if (!flame) CGPathAddLineToPoint(path, NULL, x+step*.38, height);
                CGPathCloseSubpath(path);
                if (flame) CGPathAddRect(path, NULL, CGRectMake(x, height-2, step, 2));
                break;
            }
            case SGModeTwistContest:
            case SGModeJellyfishJam:
            case SGModeOctoberFlight: {
                BOOL twin = mode == SGModeTwistContest;
                CGFloat diameter = MIN(height, step * .42);
                if (mode == SGModeOctoberFlight) {
                    CGPathMoveToPoint(path, NULL, x, mid);
                    CGPathAddQuadCurveToPoint(path, NULL, center, -mid, x+step, mid);
                    CGPathAddQuadCurveToPoint(path, NULL, center, 2, x, mid);
                    CGPathCloseSubpath(path);
                } else if (twin) {
                    CGFloat w = step / 2 - gap;
                    CGPathAddRoundedRect(path, NULL, CGRectMake(x, 0, w, 6), gap*2, 3);
                    CGPathAddRoundedRect(path, NULL, CGRectMake(center, height-6, w, 6), gap*2, 3);
                } else {
                    CGPathAddEllipseInRect(path, NULL, CGRectMake(center-diameter/2, mid-diameter/2, diameter, diameter));
                }
                break;
            }
            case SGModeBlueSession:
            case SGModeArrakis:
            case SGModeTimeSignal: {
                CGFloat unit = step/3;
                for (NSInteger j = 0; j < 3; ++j) {
                    CGFloat h = mode == SGModeTimeSignal ? height-1 :
                                mode == SGModeArrakis ? (j == 1 ? height : 5) : 3 + j*3;
                    CGFloat w = unit - (mode == SGModeArrakis && j != 2 ? 0 : gap) -
                                (mode == SGModeTimeSignal && j == 2 ? unit*.34 : 0);
                    CGPathAddRect(path, NULL, CGRectMake(x + j*unit, height-h, w, h));
                }
                break;
            }
            case SGModeBlackout:
            case SGModeWingsOfLight: {
                BOOL wings = mode == SGModeWingsOfLight;
                for (int j = 0; j < 2; ++j) {
                    CGFloat start = x + step * j/2 + gap;
                    CGFloat lean = step * .13;
                    CGFloat top = wings && !j ? 0 : lean;
                    CGFloat bottom = lean - top;
                    CGFloat w = step / 2 - lean - 2*gap;
                    CGPathMoveToPoint(path, NULL, start+top, 0);
                    CGPathAddLineToPoint(path, NULL, start+top+w, 0);
                    CGPathAddLineToPoint(path, NULL, start+bottom+w, height);
                    CGPathAddLineToPoint(path, NULL, start+bottom, height);
                    CGPathCloseSubpath(path);
                }
                break;
            }
            case SGModeSixthStation:
                CGPathAddRect(path, NULL, CGRectMake(x+gap, 1, step-2*gap, height-2));
                break;
            case SGModeLastFloor:
            case SGModeTotem: {
                CGFloat left = x+gap, w = step-2*gap;
                CGPathAddRect(path, NULL, CGRectMake(left, 0, w, 2));
                CGPathAddRect(path, NULL, CGRectMake(left, height-2, w, 2));
                if (mode == SGModeLastFloor) {
                    CGPathAddRect(path, NULL, CGRectMake(left, 2, gap*2, height-4));
                    CGPathAddRect(path, NULL, CGRectMake(left+w-2*gap, 2, gap*2, height-4));
                } else CGPathAddRect(path, NULL, CGRectMake(left+w*.15, mid-1, w*.7, 2));
                break;
            }
            default: break;
        }
    }
}

CAShapeLayer *SGRModeRailMask(SGVisualMode mode, CGSize size) {
    CAShapeLayer *mask = [CAShapeLayer layer];
    mask.frame = (CGRect){CGPointZero, size};
    // Append the ticks to one path, even on a wide iPad slider.
    CGMutablePathRef path = CGPathCreateMutable();
    CGFloat width = size.width, height = size.height, mid = height / 2;
    if (SGModeFilmStyle(mode)) {
        SGRFilmRail(path, mode, width, height);
    } else if (mode == SGModeAeroDay || mode == SGModeAeroNight) {
        BOOL day = mode == SGModeAeroDay;
        CGPathAddRoundedRect(path, NULL, CGRectMake(0, day ? 3 : 0, width, 4), 2, 2);
        CGFloat inset = MIN(5, width * .18);
        CGPathAddRoundedRect(path, NULL, CGRectMake(inset, day ? 0 : 5.5, width-2*inset, 1.5), .75, .75);
    } else if (mode == SGModeBubbles || mode == SGModeAurora) {
        NSInteger count = MAX(1, lround(width / (mode == SGModeBubbles ? 23 : 64)));
        CGFloat step = width / count;
        mask.lineWidth = 4;
        mask.strokeColor = UIColor.blackColor.CGColor;
        mask.fillColor = NULL;
        CGPathMoveToPoint(path, NULL, 0, mid);
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat y = mid + (i % 2 ? 1 : -1) * (mid - 2) * 4/3;
            CGPathAddCurveToPoint(path, NULL, (i+0.36)*step, y, (i+0.64)*step, y, (i+1)*step, mid);
        }
    } else if (mode == SGModePeriapsis) {
        // Fine markings below an uninterrupted time line.
        CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 3));
        NSInteger divisions = MAX(1, lround(width / 30)) * 5;
        for (NSInteger i = 0; i <= divisions; ++i) {
            CGFloat x = (width - 1) * i / divisions;
            CGPathAddRect(path, NULL, CGRectMake(x, 4, 1, i % 5 ? 2 : 5));
        }
    } else if (mode == SGModeNightCity) {
        // The bridge in perspective, with the handrail carrying the time.
        CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 2.5));
        CGPathAddRect(path, NULL, CGRectMake(0, height - 1, width, 1));
        NSInteger posts = MAX(1, lround(width / 18));
        CGFloat span = width / posts;
        for (NSInteger i = 0; i < posts; ++i) {
            CGFloat x = (i + .5) * span;
            CGPathMoveToPoint(path, NULL, x - 2, height - 1);
            CGPathAddLineToPoint(path, NULL, x + 1, 2.5);
            CGPathAddLineToPoint(path, NULL, MIN(width, x + 2.5), 2.5);
            CGPathAddLineToPoint(path, NULL, x - .5, height - 1);
            CGPathCloseSubpath(path);
        }
    } else if (mode == SGModeTokyoStereo) {
        // Twin rows of lights are cut into the same mask. Both channels
        // represent track position, including when playback is paused.
        NSInteger count = MAX(1, lround(width / 7));
        CGFloat step = width / count, h = (height - 2) / 2;
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat x = i * step + 0.75;
            CGPathAddRect(path, NULL, CGRectMake(x, 0, step - 1.5, h));
            CGPathAddRect(path, NULL, CGRectMake(x, height - h, step - 1.5, h));
        }
    } else {
        BOOL road = mode == SGModeSundown;
        if (road) {
            CGPathAddRect(path, NULL, CGRectMake(0, 0, width, 1.5));
            CGPathAddRect(path, NULL, CGRectMake(0, height-1.5, width, 1.5));
        }
        CGFloat spacing = road ? 18 : mode == SGModeDigitalRain ? 5 : mode == SGModeLunaXP ? 9 : 14;
        NSInteger count = MAX(1, lround(width / spacing));
        CGFloat step = width / count;
        for (NSInteger i = 0; i < count; ++i) {
            CGFloat h = road ? 2 : mode == SGModeDigitalRain ? (i % 4 ? 5 : height) : height;
            CGFloat gap = road ? step * 0.4 : mode == SGModePixelCity ? 2 : 1;
            CGRect cell = CGRectMake(i*step + gap/2, mid - h/2, step - gap, h);
            if (mode == SGModeLunaXP) CGPathAddRoundedRect(path, NULL, cell, 1.5, 1.5);
            else CGPathAddRect(path, NULL, cell);
        }
    }
    mask.path = path;
    CGPathRelease(path);
    return mask;
}
