#pragma once
#import "Core/SGGlass.h"

// Keep the listener's glass material under the mode tint.
UIView *SGRPlaybackGlassInside(UIView *control, const void *key, CGSize size);

static inline UIView *SGRPlaylistPlaySurface(UIView *pane) {
    if ([pane isKindOfClass:UIVisualEffectView.class]) return ((UIVisualEffectView *)pane).contentView;
    if ([pane isKindOfClass:SGLegacyGlassView.class]) return ((SGLegacyGlassView *)pane).contentView;
    return pane;
}

// A native glass pane can refract past its outline. Round just the tinted
// fill so its corners never form a rectangle behind the capsule.
static inline void SGRFillPlaylistPlay(UIView *pane, UIColor *shade) {
    UIView *surface = SGRPlaylistPlaySurface(pane);
    CGFloat radius = MIN(pane.bounds.size.width, pane.bounds.size.height) / 2;
    if (surface.layer.cornerRadius != radius) surface.layer.cornerRadius = radius;
    if (surface.layer.cornerCurve != kCACornerCurveContinuous) surface.layer.cornerCurve = kCACornerCurveContinuous;
    if (![surface.backgroundColor isEqual:shade]) surface.backgroundColor = shade;
}
