#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/LikedSongs/ArtistSettings.inc"
#import "Native/Appearance/NativePreview.h"
#import "Home.h"

@interface SGNativeGradientPreview : UIView
- (instancetype)initWithSize:(CGSize)size choice:(SGHomeChoice)choice index:(NSInteger)index;
@end

@implementation SGNativeGradientPreview {
    SGHomeGradientStyle _style;
    CAGradientLayer *_wash;
    UIImageView *_avatar, *_history, *_settings, *_home, *_search, *_books;
    UILabel *_heading, *_library, *_names[4], *_captions[4];
    CALayer *_rows[4];
    SGNativeTile _shortcuts[4], _sleeves[4];
}

- (instancetype)initWithSize:(CGSize)size choice:(SGHomeChoice)choice index:(NSInteger)index {
    if (!(self = [super initWithFrame:(CGRect){CGPointZero, size}])) return nil;
    SGConfigureNativePreview(self);
    // Substitute just the proposed setting. A disabled gradient can still be
    // inspected without flipping its switch or installing the Home hooks.
    _style = SGHomeGradientFor(choice == SGHomeChoiceTint ? index : SGHomeChoiceValue(SGHomeChoiceTint),
                               choice == SGHomeChoiceStrength ? index : SGHomeChoiceValue(SGHomeChoiceStrength),
                               choice == SGHomeChoiceHeight ? index : SGHomeChoiceValue(SGHomeChoiceHeight));
    _wash = [CAGradientLayer layer];
    [self.layer addSublayer:_wash];
    _avatar = SGNativePreviewIcon(self, @"person.crop.circle.fill", 31, SGColorRGB(0xF5B7AA));
    _heading = SGNativePreviewText(self, SGL(@"settings.main.home.title", @"Home"), 28, UIFontWeightBold);
    _history = SGNativePreviewIcon(self, @"clock.arrow.circlepath", 20, UIColor.whiteColor);
    _settings = SGNativePreviewIcon(self, @"gearshape", 20, UIColor.whiteColor);
    _library = SGNativePreviewText(self, SGL(@"settings.library.preview.title", @"Your Library"), 23, UIFontWeightBold);
    NSArray *names = @[SGL(@"settings.tabbar.tab.liked_songs", @"Liked Songs"), SGL(@"settings.tabbar.tab.downloads", @"Downloads"),
                       SGL(@"settings.home.playlists.row.title", @"Playlists"), SGL(@"settings.tabbar.tab.podcasts", @"Podcasts")];
    NSArray *glyphs = @[@"heart.fill", @"arrow.down.circle.fill", @"music.note.list", @"mic.fill"];
    static const NSInteger palette[][2] = {{0x4720C6, 0xB9E5DF}, {0x004538, 0x188872}, {0xBE4575, 0xFFB673}, {0x2B3C8F, 0x82BDF6}};
    NSArray *library = @[SGL(@"settings.main.albums.title", @"Albums"), SGL(@"settings.main.artists.title", @"Artists"),
                         SGL(@"settings.localmusic.sort_recent", @"Recently added"), SGL(@"settings.localmusic.songs", @"Songs")];
    NSArray *art = @[@"opticaldisc", @"waveform", @"clock.fill", @"music.note"];
    static const NSInteger sleeves[][2] = {{0xD66A53, 0x63214E}, {0x035A75, 0x3A24A1}, {0x6658B5, 0x4CBEB5}, {0xE59434, 0xA73B47}};
    for (NSInteger i = 0; i < 4; i++) {
        _rows[i] = [CALayer layer];
        _rows[i].cornerRadius = 5;
        _rows[i].backgroundColor = [UIColor colorWithWhite:1 alpha:.10].CGColor;
        [self.layer addSublayer:_rows[i]];
        _shortcuts[i] = SGNativePreviewTile(self, palette[i][0], palette[i][1], glyphs[i]);
        _names[i] = SGNativePreviewText(self, names[i], 15, UIFontWeightBold);
        _sleeves[i] = SGNativePreviewTile(self, sleeves[i][0], sleeves[i][1], art[i]);
        _captions[i] = SGNativePreviewText(self, library[i], 16, UIFontWeightBold);
    }
    _home = SGNativePreviewIcon(self, @"house.fill", 25, UIColor.whiteColor);
    _search = SGNativePreviewIcon(self, @"magnifyingglass", 24, UIColor.lightGrayColor);
    _books = SGNativePreviewIcon(self, @"books.vertical", 24, UIColor.lightGrayColor);
    [self setNeedsLayout];
    [self layoutIfNeeded];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (size.width <= 0 || size.height <= 0) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat span = _style.height ?: size.height;
    if (span != _wash.bounds.size.height) SGPaintHomeGradient(_wash, _style.color, span, 0);
    _wash.frame = CGRectMake(0, 0, size.width, span);
    CGFloat pad = round(MIN(size.width, size.height) * .055);
    CGFloat y = round(size.height * .075), width = size.width - 2 * pad;
    _avatar.center = CGPointMake(pad + 17, y + 17);
    _heading.frame = CGRectMake(pad + 46, y, MAX(0, width - 126), 36);
    _history.center = CGPointMake(size.width - pad - 53, y + 17);
    _settings.center = CGPointMake(size.width - pad - 12, y + 17);
    y += 36 + pad;
    NSInteger columns = size.width > size.height ? 4 : 2;
    CGFloat cell = (width + 8) / columns - 8, side = MIN(64, floor(cell * .31));
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = pad + (i % columns) * (cell + 8), top = y + (i / columns) * (side + 8);
        _rows[i].frame = CGRectMake(x, top, cell, side);
        SGPlaceNativeTile(&_shortcuts[i], CGRectMake(x, top, side, side));
        _names[i].frame = CGRectMake(x + side + 9, top, MAX(0, cell - side - 14), side);
    }
    y += (4 / columns) * (side + 8) + pad;
    _library.frame = CGRectMake(pad, y, width, 32);
    y += 44;
    CGFloat stride = (width + 16) / columns;
    CGFloat shelf = MAX(0, floor(MIN(stride - 16, (size.height - y) / (4 / columns) - 42)));
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = pad + (i % columns) * stride, top = y + (i / columns) * (shelf + 42);
        SGPlaceNativeTile(&_sleeves[i], CGRectMake(x, top, shelf, shelf));
        _captions[i].frame = CGRectMake(x, top + shelf + 6, stride - 16, 24);
    }
    _home.hidden = _search.hidden = _books.hidden = size.height - y - (4 / columns) * (shelf + 42) <= 64;
    CGFloat bottom = size.height - 48;
    _home.center = CGPointMake(size.width * .2, bottom);
    _search.center = CGPointMake(size.width * .5, bottom);
    _books.center = CGPointMake(size.width * .8, bottom);
    [CATransaction commit];
}
@end

static SGModRow *choiceRow(NSString *title, NSString *subtitle, SGHomeChoice choice) {
    SGModRow *row = SGChoiceRow(title, subtitle, SGHomeChoiceKey(choice), SGHomeChoiceNames(choice), SGHomeChoiceDefault(choice));
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) {
        return [[SGNativeGradientPreview alloc] initWithSize:size choice:choice index:index];
    };
    return row;
}

UIViewController *SGHomeGradientPage(void) {
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.home.gradient.title", @"Gradient")
                                      intro:SGL(@"settings.home.gradient.intro", @"Turning it on or off applies after you restart Spotify.")
                                   sections:@[
        SGSection(SGL(@"settings.home.gradient.header", @"Gradient"), @[
            SGOptionRow(SGL(@"settings.home.gradient.show.title", @"Show"), nil, SGKeyHomeGradient),
            choiceRow(SGL(@"settings.home.gradient.color.title", @"Color"), nil, SGHomeChoiceTint),
            choiceRow(SGL(@"settings.home.gradient.strength.title", @"Strength"), nil, SGHomeChoiceStrength),
            choiceRow(SGL(@"settings.home.gradient.height.title", @"Height"), nil, SGHomeChoiceHeight),
        ]),
    ] footer:nil];
}

SGModSection *SGNativeLibrarySection(void) {
    return SGSection(SGL(@"settings.home.library.header", @"Library"), @[
            SGArtistSearchPinnedRow(),
            SGFlagRow(SGL(@"settings.home.library.denser_rows.title", @"Denser rows"), @"ios-feature-yourlibaryx.denser_rows_enabled"),
            SGFlagRow(SGL(@"settings.home.library.sort_playlists_recent.title", @"Sort playlists by recently updated"), @"ios-feature-yourlibaryx.recently_updated_playlists_sort_enabled"),
            SGFlagRow(SGL(@"settings.home.library.sort_artists_recent.title", @"Sort artists by recently updated"), @"ios-feature-yourlibaryx.recently_updated_artists_sort_enabled"),
            SGFlagRow(SGL(@"settings.home.library.recents.title", @"Recents"), @"ios-feature-yourlibaryx.recents_enabled"),
            SGFlagRow(SGL(@"settings.home.library.recents_sort_order.title", @"Recents sort order"), @"ios-feature-yourlibaryx.recents_sort_order_enabled"),
            SGFlagRow(SGL(@"settings.home.library.library_settings.title", @"Library settings"), @"ios-feature-yourlibaryx.library_settings_enabled"),
            SGFlagRow(SGL(@"settings.home.library.library_pro.title", @"Library Pro"), @"ios-feature-yourlibaryx.your_library_pro_enabled"),
    ]);
}

UIViewController *SGHomeSettingsPage(void) {
    // The row reads its own state out, so the section says which color is set without being opened.
    SGModRow *gradient = SGPageRow(SGL(@"settings.home.gradient.row.title", @"Gradient"), ^UIViewController *{ return SGHomeGradientPage(); });
    gradient.value = ^NSString *{
        if (!SGFlag(SGKeyHomeGradient, NO)) return SGL(@"common.off", @"Off");
        return SGHomeChoiceNames(SGHomeChoiceTint)[(NSUInteger)SGHomeChoiceValue(SGHomeChoiceTint)];
    };

    NSArray<SGModSection *> *sections = @[
        SGSection(SGL(@"settings.home.header", @"Home"), @[
            SGWithSymbol(gradient, @"rectangle.tophalf.inset.filled"),
            SGFlagRow(SGL(@"settings.home.pull_to_refresh.title", @"Pull to refresh"), @"ios-home-evopage-impl.pull_to_refresh_enabled"),
        ]),
        SGSection(SGL(@"settings.home.hide.header", @"Hide on Home"), @[
            SGHideRow(SGL(@"settings.home.hide.pills.title", @"Filter pills"), nil, SGHideHomePills),
            SGHideRow(SGL(@"settings.home.hide.shortcuts.title", @"Shortcuts grid"), nil, SGHideHomeShortcuts),
            SGHideRow(SGL(@"settings.home.hide.promo.title", @"Promo cards"), nil, SGHideHomePromo),
            SGHideRow(SGL(@"settings.home.hide.previews.title", @"Preview cards"), nil, SGHideHomePreviews),
            // The card of Spotify's own DJ and its two marks, with Home's other parts: Retrine 1.0.2 moved them to a page
            // for that DJ, which Spotifix leaves out (Shared/Player/DJQueue.h).
            SGHideRow(SGL(@"settings.home.hide.dj_card.title", @"Spotify DJ card"), nil, SGHideHomeDJ),
            SGKillRow(SGL(@"settings.home.hide.dj_button.title", @"DJ button"), @"ios-home-evopage-impl.idj_show_dj_button"),
            SGKillRow(SGL(@"settings.home.hide.dj_beta_badge.title", @"DJ beta badge"), @"ios-home-evopage-impl.dj_mdc_beta_badge_enabled"),
        ]),
    ];
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.main.home.title", @"Home") intro:SGRestartNote sections:sections footer:nil];
}
