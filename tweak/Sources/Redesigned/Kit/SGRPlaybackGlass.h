#pragma once
#import "Core/SGGlass.h"

// Playback controls use the listener's glass material. Only the playlist
// Play capsule has a bright face, so its label stays dark in every mode.
UIView *SGRPlaybackGlassInside(UIView *control, const void *key, CGSize size);

static inline UIColor *SGRPlaylistPlayInk(void) {
    static UIColor *ink;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ink = [UIColor colorWithRed:16/255. green:13/255. blue:21/255. alpha:1];
    });
    return ink;
}

static inline UIColor *SGRPlaylistPlayFill(UIColor *accent, BOOL solid) {
    CGFloat r = 1, g = 1, b = 1;
    [accent getRed:&r green:&g blue:&b alpha:NULL];
    // Keep the glass near white. Full saturation belongs to the saved state.
    return [UIColor colorWithRed:.96 * (248/255.) + .04 * r
                           green:.96 * (247/255.) + .04 * g
                            blue:.96 * (249/255.) + .04 * b alpha:solid ? 1 : .94];
}

static inline UIView *SGRPlaylistPlaySurface(UIView *pane) {
    if ([pane isKindOfClass:UIVisualEffectView.class]) return ((UIVisualEffectView *)pane).contentView;
    if ([pane isKindOfClass:SGLegacyGlassView.class]) return ((SGLegacyGlassView *)pane).contentView;
    return pane;
}

// A native glass pane can refract past its outline. Round just the bright
// fill so its corners never form a white rectangle behind the capsule.
static inline void SGRFillPlaylistPlay(UIView *pane, UIColor *shade) {
    UIView *surface = SGRPlaylistPlaySurface(pane);
    CGFloat radius = MIN(pane.bounds.size.width, pane.bounds.size.height) / 2;
    if (surface.layer.cornerRadius != radius) surface.layer.cornerRadius = radius;
    if (surface.layer.cornerCurve != kCACornerCurveContinuous) surface.layer.cornerCurve = kCACornerCurveContinuous;
    if (![surface.backgroundColor isEqual:shade]) surface.backgroundColor = shade;
}
