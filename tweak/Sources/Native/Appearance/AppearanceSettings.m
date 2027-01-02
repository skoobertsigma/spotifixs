#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGLikedColorRow.inc"
#import "Appearance.h"
#import "NativePreview.h"
#import "Shared/ContextMenu/MenuSettings.h"

// The preset is read off the color stored, so the hooks keep the one key they read and a color set before
// presets existed stays in effect: Apple Music's red reads as Apple Music, any other color as Custom, none
// as Spotify. The custom color is put aside while a preset is in place, so Custom brings it back.
static NSArray<NSString *> *presets(void) {
    return @[@"Spotify", @"Apple Music", SGL(@"settings.appearance.accent_preset.choice.custom", @"Custom")];
}

static NSInteger preset(void) {
    NSInteger rgb = SGInt(SGKeyAccent, -1);
    if (rgb < 0 || rgb > 0xFFFFFF) return 0;
    return rgb == SGAppleMusicRed ? 1 : 2;
}

static NSInteger presetRGB(NSInteger index) {
    if (index == 0) return SGSpotifyGreen;
    if (index == 1) return SGAppleMusicRed;
    NSInteger custom = SGInt(preset() == 2 ? SGKeyAccent : SGKeyAccentCustom, SGSpotifyGreen);
    return custom >= 0 && custom <= 0xFFFFFF ? custom : SGSpotifyGreen;
}

static void choosePreset(NSInteger index) {
    if (preset() == 2) SGSetInt(SGKeyAccentCustom, SGInt(SGKeyAccent, -1));
    SGSetInt(SGKeyAccent, index == 0 ? -1 : presetRGB(index));
}

@interface SGNativeAccentPreview : UIView
- (instancetype)initWithSize:(CGSize)size preset:(NSInteger)index;
@end

@implementation SGNativeAccentPreview {
    SGNativeTile _cover;
    UILabel *_heading, *_title, *_detail;
    UIImageView *_check, *_shuffle, *_previous, *_play, *_next, *_repeat;
}

- (instancetype)initWithSize:(CGSize)size preset:(NSInteger)index {
    if (!(self = [super initWithFrame:(CGRect){CGPointZero, size}])) return nil;
    SGConfigureNativePreview(self);
    NSInteger rgb = presetRGB(index);
    UIColor *accent = SGColorRGB(rgb);
    UIColor *detail = [UIColor colorWithWhite:1 alpha:.7];
    _cover = SGNativePreviewTile(self, 0x4720C6, 0xB9E5DF, @"heart.fill");
    _heading = SGNativePreviewText(self, SGL(@"settings.player.queue.now", @"Now Playing"), 16, UIFontWeightBold);
    _heading.textAlignment = NSTextAlignmentCenter;
    _title = SGNativePreviewText(self, SGL(@"settings.tabbar.tab.liked_songs", @"Liked Songs"), 26, UIFontWeightBold);
    NSString *detailText = index == 2 ? [NSString stringWithFormat:@"#%06lX", (long)rgb] :
        SGL(@"settings.pixie.category.playlist", @"Playlist");
    _detail = SGNativePreviewText(self, detailText, 17, UIFontWeightMedium);
    _detail.textColor = detail;
    // Use actual symbol ink. A background filled with Spotify green would
    // be replaced by the currently active native accent hook.
    _check = SGNativePreviewIcon(self, @"checkmark.circle.fill", 28, accent);
    _shuffle = SGNativePreviewIcon(self, @"shuffle", 20, accent);
    _previous = SGNativePreviewIcon(self, @"backward.end.fill", 23, UIColor.whiteColor);
    _play = SGNativePreviewIcon(self, @"play.circle.fill", 60, accent);
    _next = SGNativePreviewIcon(self, @"forward.end.fill", 23, UIColor.whiteColor);
    _repeat = SGNativePreviewIcon(self, @"repeat", 20, detail);
    [self setNeedsLayout];
    [self layoutIfNeeded];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;
    BOOL wide = size.width > size.height;
    CGFloat margin = round(MIN(size.width, size.height) * .075);
    CGFloat width = (wide ? size.width * .55 : size.width) - 2 * margin;
    CGFloat x = size.width - margin - width, mid = x + width / 2;
    CGFloat side = MIN((wide ? size.width * .45 : size.width) - 2 * margin, size.height * (wide ? .76 : .42));
    CGFloat top = wide ? (size.height - side) / 2 : size.height * .16;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    SGPlaceNativeTile(&_cover, CGRectMake(wide ? margin : mid - side / 2, top, side, side));
    CGFloat y = wide ? size.height * .34 : size.height * .62;
    _heading.frame = CGRectMake(x, size.height * .07, width, 24);
    _title.frame = CGRectMake(x, y, MAX(0, width - 50), 33);
    _detail.frame = CGRectMake(x, y + 34, MAX(0, width - 50), 21);
    _check.center = CGPointMake(x + width - 16, y + 26);
    CGFloat controls = wide ? size.height * .75 : size.height * .84;
    _shuffle.center = CGPointMake(x + 12, controls);
    _previous.center = CGPointMake(mid - width * .26, controls);
    _play.center = CGPointMake(mid, controls);
    _next.center = CGPointMake(mid + width * .26, controls);
    _repeat.center = CGPointMake(x + width - 12, controls);
    [CATransaction commit];
}
@end

// A color from the sheet, a swatch's or the picker's: Custom, and first among the recent colors when it is another.
static void chooseColor(NSInteger rgb) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray<NSNumber *> *recent = SGAccentRecentFrom([store objectForKey:SGKeyAccentRecent]);
    [store setObject:SGAccentRecentAdding(recent, rgb, SGAccentRGB()) forKey:SGKeyAccentRecent];
    SGSetInt(SGKeyAccent, rgb);
    SGSetInt(SGKeyAccentCustom, rgb);
}

// The native look's rows of the Appearance page (App/Pages.m): the preset from a menu, then the color in
// effect, which opens the sheet of recent colors and the picker; a color stored from there is Custom.
NSArray<SGModSection *> *SGNativeAppearanceSections(void) {
    SGModRow *explicit = SGOptionRow(SGL(@"settings.appearance.hide_explicit.title", @"Hide explicit badge"),
        SGL(@"settings.appearance.hide_explicit.subtitle", @"Hide the E mark, without changing content restrictions or VoiceOver"), SGKeyHideExplicit);
    explicit.changed = ^(BOOL on) { SGRefreshExplicitBadges(); };
    SGModRow *menu = SGMenuRow(SGL(@"settings.appearance.accent_preset.title", @"Accent color preset"), presets(), ^NSString *{ return presets()[(NSUInteger)preset()]; },
                               ^(NSInteger index) { choosePreset(index); });
    menu.visualPreview = ^UIView *(NSInteger index, CGSize size) {
        return [[SGNativeAccentPreview alloc] initWithSize:size preset:index];
    };
    SGModRow *colour = SGStatActionRow(SGL(@"settings.appearance.accent_color.title", @"Accent color"), nil, ^NSString *{ return [NSString stringWithFormat:@"#%06lX", (long)SGAccentRGB()]; }, ^{
        SGPickAccent(SGL(@"settings.appearance.accent_color.title", @"Accent color"), SGAccentRGB(),
                     SGAccentRecentFrom([NSUserDefaults.standardUserDefaults objectForKey:SGKeyAccentRecent]), ^(NSInteger rgb) { chooseColor(rgb); });
    });
    colour.swatch = ^UIColor *{ return SGColorRGB(SGAccentRGB()); };
    return @[
        SGSection(SGL(@"settings.appearance.theme.header", @"Theme"), @[
            SGWithSymbol(SGOptionRow(SGL(@"settings.appearance.amoled_background.title", @"AMOLED background"), nil, SGKeyAmoled), @"moon")]),
        SGSection(SGL(@"settings.appearance.accent.header", @"Accent"), @[
            SGWithSymbol(SGSearchIdentified(menu, @"menu.native.accentPreset"), @"paintpalette"),
            SGWithSymbol(SGSearchIdentified(colour, SGKeyAccent), @"eyedropper"),
            SGLikedColorRow(SGAccentRGB(), SGPickAccent)]),
        SGMenuSection(NO),
        SGSection(SGL(@"settings.appearance.pages.header", @"Pages & badges"), @[SGWithSymbol(explicit, @"e.square")]),
    ];
}
