// Spotifix's own look: the fixed colors and display type of the mod's own surfaces (the root page's header, the DJ,
// AutoMix, the notices they send). These are not the accent the listener picks (SGGreen / SGRAccent), which keeps
// coloring switches, sliders and Spotify's screens; they are what makes a Spotifix surface read as Spotifix
// whatever accent is chosen.
//
// The violet mirror globe identifies the app, the headphones identify the DJ, and two records identify AutoMix.
// Only the large logo is a bitmap. Small controls use native tintable silhouettes.
// Use the wide face for names and the regular page face for rows and explanatory text.
//
// Contrast (WCAG) on black / the settings card #1C1C1E / dark glass: ultraviolet is a FILL only (3.7 on black, so
// never text; white ink on it is 5.7); lilac is the text and mark color (8.7 / 7.0 / 5.8); spot 10.0 / 8.1 / 6.7;
// mirror 16.6 / 13.5 / 11.0.
#import <UIKit/UIKit.h>

// Full-color artwork, cached and sized in points for the caller. Main thread.
UIImage *SGBrandLogo(CGFloat side);
// White outlined mixer for the Spotifix row in the drawer and Spotify settings.
UIImage *SGBrandSettingsMark(CGFloat side);
// The settings header. Echo lights the leading half, AutoMix the other.
UIImage *SGBrandStatusMark(BOOL dj, BOOL autoMix);

// The colors are constants and safe on any thread.
UIColor *SGBrandUltraviolet(void); // #7C3AED: filled buttons and tiles. White ink on it. Never text.
// Settings pages also use these text colors in small standalone targets
// without the artwork renderer or resource bundle.
static inline UIColor *SGBrandLilac(void) { // #B794FF
    return [UIColor colorWithRed:0xB7 / 255.0 green:0x94 / 255.0 blue:1 alpha:1];
}
UIColor *SGBrandSpot(void);        // #FF8FCB: the sparkle, warm flecks, AutoMix's progress.
UIColor *SGBrandMirror(void);      // #E9E4F5: the ball's lit facets, the brightest flecks.
UIColor *SGBrandOnAir(void);       // #FF3B5C: live states, always beside a word that says the same.

// Words and small marks in the brand's color on dark: lilac, and white while Increase Contrast is on. Read when the
// text is colored, on the main thread; a view that stays up colors itself again when that setting changes if it
// needs to follow at once.
static inline UIColor *SGBrandAccentText(void) {
    return UIAccessibilityDarkerSystemColorsEnabled() ? UIColor.whiteColor : SGBrandLilac();
}

// Main thread. Spotifix, DJ, AutoMix and a hero's title: SF Pro Expanded Heavy. Follows Dynamic Type through `style`
// up to 1.6 times `size`. It does not go through +systemFontOfSize:weight:, which the app font feature replaces
// (Shared/Fonts), so the brand face holds whatever app font is picked.
UIFont *SGBrandDisplayFont(CGFloat size, UIFontTextStyle style);
