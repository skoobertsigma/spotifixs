#import "Core/SGPrefs.h"
#import "Core/SGGlass.h"
#import "Core/SGUIMode.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import <objc/runtime.h>

#define SGRKeyTabTint @"spotifyglass.redesign.navbar.tintRGB"
#define SGRKeyMiniTint @"spotifyglass.redesign.nowPlayingBar.tintRGB"
#define SGRKeyMiniTintMode @"spotifyglass.redesign.nowPlayingBar.tintMode"

// Only styles with a custom tab shape need to replace UIKit's platter.
static inline BOOL SGRUsesCustomTabSurface(void) {
    SGVisualMode mode = SGCurrentVisualMode();
    return mode != SGModeNormal && !SGModeCinema(mode);
}

static inline BOOL SGRUsesLegacyPlatter(void) {
    return SGBelowiOS26() || SGRUsesCustomTabSurface();
}

typedef NS_ENUM(NSInteger, SGRMiniTintMode) {
    SGRMiniTintDefault, SGRMiniTintArtwork, SGRMiniTintCustom
};

static inline NSInteger SGRMiniTintRGB(void) {
    return SGInt(SGRKeyMiniTint, SGRDefaultAccent);
}

static inline NSString *SGRBarTintTitle(void) {
    return SGL(@"settings.appearance.glass_tint.title", @"Glass tint");
}

// A stretched pixel keeps a picked brand green out of the accent hook on CALayer backgrounds.
static inline UIImage *SGRBarTintImage(UIColor *color) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetFillColorWithColor(context.CGContext, color.CGColor);
        CGContextFillRect(context.CGContext, CGRectMake(0, 0, 1, 1));
    }];
}

static inline UIImageView *SGRBarTintSwatch(NSInteger rgb) {
    UIImageView *swatch = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 20, 20)];
    swatch.image = SGRBarTintImage(SGColorRGB(rgb));
    swatch.clipsToBounds = YES;
    swatch.layer.cornerRadius = 5;
    swatch.layer.borderWidth = 1;
    swatch.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
    return swatch;
}

// Keep UIKit's platter effect intact: handing it a replacement changes its optics even after a reset.
static inline const void *SGRBarFilmKey(void) {
    return sel_registerName("sgr_barTintFilm");
}

static inline void SGRPlaceBarFilm(UIView *pane, UIColor *color, CGFloat radius, BOOL platter) {
    UIImageView *film = objc_getAssociatedObject(pane, SGRBarFilmKey());
    if (!color && !SGCurrentVisualMode()) {
        if (film) {
            [film removeFromSuperview];
            if ([pane isKindOfClass:UIVisualEffectView.class] && [pane conformsToProtocol:@protocol(SGAdaptiveGlass)]) {
                UIVisualEffectView *blur = (id)pane;
                blur.contentView.hidden = !blur.effect;
            }
            objc_setAssociatedObject(pane, SGRBarFilmKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    UIView *host = pane;
    if ([pane isKindOfClass:UIVisualEffectView.class]) {
        host = ((UIVisualEffectView *)pane).contentView;
        // The legacy blur hides its otherwise empty content when it switches to a solid fill.
        if ([pane conformsToProtocol:@protocol(SGAdaptiveGlass)]) host.hidden = NO;
    }
    if (!film) {
        film = [UIImageView new];
        film.clipsToBounds = YES;
        film.userInteractionEnabled = NO;
        film.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        film.layer.cornerCurve = kCACornerCurveContinuous;
        if (SGCurrentVisualMode()) {
            CAGradientLayer *finish = SGRModePlateFor(SGCurrentVisualMode(), platter ? SGRModeTabs : SGRModeBar);
            finish.cornerCurve = kCACornerCurveContinuous;
            [film.layer addSublayer:finish];
            objc_setAssociatedObject(film, SGRBarFilmKey(), finish, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(pane, SGRBarFilmKey(), film, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (film.superview != host) {
        if (platter) [host insertSubview:film atIndex:0];
        else [host addSubview:film];
    }
    if (!CGRectEqualToRect(film.frame, pane.bounds)) film.frame = pane.bounds;
    film.layer.cornerRadius = radius;
    if (SGCurrentVisualMode()) {
        CAGradientLayer *finish = objc_getAssociatedObject(film, SGRBarFilmKey());
        CGFloat opacity = SGModeCinema(SGCurrentVisualMode()) ? SGRCinemaBarOpacity() : 1;
        if (!CGRectEqualToRect(finish.frame, film.bounds) || finish.cornerRadius != radius ||
            finish.opacity != (float)opacity) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            finish.frame = film.bounds;
            finish.cornerRadius = radius;
            finish.opacity = opacity;
            [CATransaction commit];
        }
        return;
    }
    if (![objc_getAssociatedObject(film, SGRBarFilmKey()) isEqual:color]) {
        film.image = SGRBarTintImage(color);
        objc_setAssociatedObject(film, SGRBarFilmKey(), color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static inline void SGRCopyBarFilm(UIView *pane, UIView *copy) {
    UIImageView *film = objc_getAssociatedObject(pane, SGRBarFilmKey());
    if (!film) return;
    // Both Cinema panes use the same tint. Copies are hosted in a fresh effect view.
    SGRPlaceBarFilm(copy, SGCurrentVisualMode() ? nil : objc_getAssociatedObject(film, SGRBarFilmKey()), film.layer.cornerRadius, NO);
}

static inline UIColor *SGRBarFilmColor(UIColor *color) {
    BOOL themed = SGRThemeEnabled();
    if (!color && themed) color = SGRThemeForPage(nil).glass;
    if (!color) return nil;
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled();
    if (!solid && !themed) return [color colorWithAlphaComponent:0.22];
    CGFloat r, g, b;
    [color getRed:&r green:&g blue:&b alpha:NULL];
    const CGFloat shade = 0.32;
    return [UIColor colorWithRed:r*shade green:g*shade blue:b*shade alpha:solid ? 1 : SGRThemeGlassOpacity];
}

// The moving ink and play glyph share a film's key color.
static inline UIColor *SGRBarSelectedInk(void) {
    SGVisualMode mode = SGCurrentVisualMode();
    if (SGModeCinema(mode)) return SGRModeMiniInk(mode);
    if (mode == SGModeLunaXP) return UIColor.whiteColor;
    if (mode) return SGColorRGB(0x071B30);
    if (!SGRThemeEnabled()) return SGRAccent();
    CGFloat r, g, b;
    [SGRAccent() getRed:&r green:&g blue:&b alpha:NULL];
    const CGFloat floor = 0.86;
    return [UIColor colorWithRed:floor+(1-floor)*r green:floor+(1-floor)*g blue:floor+(1-floor)*b alpha:1];
}

static inline UIColor *SGRBarTextInk(BOOL secondary) {
    if (secondary && SGModeCinema(SGCurrentVisualMode())) return SGColorRGB(0xE0E4EA);
    if (SGCurrentVisualMode() == SGModeTokyoStereo) return SGColorRGB(secondary ? 0xC1D1CD : 0x93FFDC);
    if (SGCurrentVisualMode() == SGModeAeroDay) return SGColorRGB(secondary ? 0x294862 : 0x082947);
    if (!SGRThemeEnabled()) return secondary ? SGRSecondary() : SGRPrimary();
    return secondary ? [UIColor colorWithWhite:0.90 alpha:1] : UIColor.whiteColor;
}

static inline UIColor *SGRTabIdleInk(void) {
    if (SGModeCinema(SGCurrentVisualMode()) && !UIAccessibilityDarkerSystemColorsEnabled())
        return SGColorRGB(0xD9DADD);
    return SGRBarTextInk(NO);
}

static inline void SGRTintTabPane(UIView *pane, BOOL platter) {
    if (SGCurrentVisualMode()) {
        SGRPlaceBarFilm(pane, nil, pane.bounds.size.height / 2, platter);
        return;
    }
    NSInteger rgb = SGInt(SGRKeyTabTint, -1);
    SGRPlaceBarFilm(pane, SGRBarFilmColor(rgb < 0 ? nil : SGColorRGB(rgb)), pane.bounds.size.height / 2, platter);
}
