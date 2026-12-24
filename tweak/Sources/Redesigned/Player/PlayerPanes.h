#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>
#include <math.h>

typedef struct {
    CGRect controls, artwork, stage;
    bool stacked;
} SGRPlayerPanes;

static const CGFloat SGRPlayerMinimumPaneWidth = 320 + 24 + 150;

// Input rectangles are in the player's coordinate space. A zero result leaves
// Spotify's existing stack alone, including in a narrow Split View or side panel.
static inline SGRPlayerPanes SGRFitPlayerPanes(CGRect safe, CGRect fold, bool rtl) {
    const CGFloat controlsMin = 320, stageMin = 300, gap = 24;
    if (CGRectIsEmpty(safe)) return (SGRPlayerPanes){0};
    CGFloat left = CGRectGetMinX(safe), right = CGRectGetMaxX(safe);
    CGFloat top = CGRectGetMinY(safe), bottom = CGRectGetMaxY(safe);
    CGFloat room = safe.size.width - gap;
    bool divided = CGRectIntersectsRect(safe, fold);
    if (divided && fold.size.width > fold.size.height) {
        // Laptop pose. Keep the live controls below the fold, beside the cover.
        // The entire upper pane is available to the lyrics or queue.
        CGFloat y = CGRectGetMaxY(fold), height = bottom - y;
        if (safe.size.width < SGRPlayerMinimumPaneWidth || height < 220 || CGRectGetMinY(fold) - top < 200)
            return (SGRPlayerPanes){0};
        CGFloat width = fmax(controlsMin, round(room * 0.55));
        CGFloat art = room - width;
        return (SGRPlayerPanes){
            .controls = CGRectMake(rtl ? left : right - width, y, width, height),
            .artwork = CGRectMake(rtl ? right - art : left, y, art, height),
            .stage = CGRectMake(left, top, safe.size.width, CGRectGetMinY(fold) - top),
            .stacked = true,
        };
    }
    if (!divided && room < controlsMin + stageMin) return (SGRPlayerPanes){0};
    CGFloat share = safe.size.height > safe.size.width ? 0.5 : 0.42;
    CGFloat width = fmin(fmax(round(room * share), controlsMin), room - stageMin);
    CGFloat side = room - width;
    if (divided) {
        // The fold is not necessarily centered in the visible safe rectangle.
        CGFloat a = CGRectGetMinX(fold) - left, b = right - CGRectGetMaxX(fold);
        width = rtl ? b : a;
        side = rtl ? a : b;
        if (width < controlsMin || side < stageMin) return (SGRPlayerPanes){0};
    }
    CGRect column = CGRectMake(rtl ? right - width : left, top, width, safe.size.height);
    return (SGRPlayerPanes){
        .controls = column, .artwork = column,
        .stage = CGRectMake(rtl ? left : right - side, top, side, safe.size.height),
    };
}
