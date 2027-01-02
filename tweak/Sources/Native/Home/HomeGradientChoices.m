// What the Gradient page offers and what the hooks read back, one entry per setting: the names, the
// key it is stored under and the index it falls back to.
#import "Core/SGCore.h"
#import "Home.h"

static NSDictionary *choiceDef(SGHomeChoice choice) {
    static NSDictionary<NSNumber *, NSDictionary *> *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{
            // Eight rotations of the green the wash was born as, at the same depth and saturation
            // around the wheel, so each of them sits behind white text the way the green does.
            @(SGHomeChoiceTint): @{
                @"key": @"spotifyglass.homeGradientTint",
                @"default": @0,
                @"names": @[SGL(@"settings.home.gradient.tint.spotify_green", @"Spotify green"), SGL(@"settings.home.gradient.tint.teal", @"Teal"),
                            SGL(@"settings.home.gradient.tint.blue", @"Blue"), SGL(@"settings.home.gradient.tint.indigo", @"Indigo"),
                            SGL(@"settings.home.gradient.tint.purple", @"Purple"), SGL(@"settings.home.gradient.tint.pink", @"Pink"),
                            SGL(@"settings.home.gradient.tint.red", @"Red"), SGL(@"settings.home.gradient.tint.amber", @"Amber")],
            },
            @(SGHomeChoiceStrength): @{
                @"key": @"spotifyglass.homeGradientStrength",
                @"default": @1,
                @"names": @[SGL(@"settings.home.gradient.strength.subtle", @"Subtle"), SGL(@"settings.home.gradient.strength.medium", @"Medium"),
                            SGL(@"settings.home.gradient.strength.bold", @"Bold")],
            },
            @(SGHomeChoiceHeight): @{
                @"key": @"spotifyglass.homeGradientHeight",
                @"default": @1,
                @"names": @[SGL(@"settings.home.gradient.height.short", @"Short"), SGL(@"settings.home.gradient.height.medium", @"Medium"),
                            SGL(@"settings.home.gradient.height.tall", @"Tall"), SGL(@"settings.home.gradient.height.whole_screen", @"The whole screen")],
            },
        };
    });
    return table[@(choice)] ?: table[@(SGHomeChoiceTint)];
}

NSArray<NSString *> *SGHomeChoiceNames(SGHomeChoice choice) {
    return choiceDef(choice)[@"names"];
}

NSString *SGHomeChoiceKey(SGHomeChoice choice) {
    return choiceDef(choice)[@"key"];
}

NSInteger SGHomeChoiceDefault(SGHomeChoice choice) {
    return [choiceDef(choice)[@"default"] integerValue];
}

NSInteger SGHomeChoiceValue(SGHomeChoice choice) {
    NSDictionary *def = choiceDef(choice);
    NSInteger fallback = [def[@"default"] integerValue];
    NSInteger index = SGInt(def[@"key"], fallback);
    return index >= 0 && index < (NSInteger)[def[@"names"] count] ? index : fallback;
}

SGHomeGradientStyle SGHomeGradientFor(NSInteger tint, NSInteger strength, NSInteger height) {
    // The default green is level under the Home header and gone by 390pt.
    // Vary the channels themselves so the wash stays saturated at every strength.
    static const uint32_t colors[] = {0x0B4110, 0x0B4138, 0x0B2B41, 0x160B41, 0x330B41, 0x410B2E, 0x410B10, 0x412A0B};
    static const CGFloat factors[] = {.62, 1, 1.45}, heights[] = {260, 390, 560, 0};
    uint32_t rgb = colors[MIN(MAX(tint, 0), (NSInteger)(sizeof(colors) / sizeof(*colors)) - 1)];
    CGFloat factor = factors[MIN(MAX(strength, 0), (NSInteger)(sizeof(factors) / sizeof(*factors)) - 1)];
    CGFloat span = heights[MIN(MAX(height, 0), (NSInteger)(sizeof(heights) / sizeof(*heights)) - 1)];
    uint32_t color = 0;
    for (int shift = 16; shift >= 0; shift -= 8) {
        uint32_t channel = (uint32_t)round(MIN(255.0, ((rgb >> shift) & 0xFF) * factor));
        color |= channel << shift;
    }
    return (SGHomeGradientStyle){color, span};
}

void SGPaintHomeGradient(CAGradientLayer *gradient, uint32_t color, CGFloat span, CGFloat overscroll) {
    UIColor *tint = [UIColor colorWithRed:((color >> 16) & 255) / 255.0 green:((color >> 8) & 255) / 255.0
                                    blue:(color & 255) / 255.0 alpha:1];
    gradient.colors = @[(id)tint.CGColor, (id)tint.CGColor, (id)[tint colorWithAlphaComponent:0].CGColor];
    gradient.locations = @[@0, @((overscroll + 52) / (overscroll + span)), @1];
}
