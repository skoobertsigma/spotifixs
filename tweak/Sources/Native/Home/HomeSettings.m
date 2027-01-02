#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/LikedSongs/ArtistSettings.inc"
#import "Native/Appearance/NativePreview.h"
#import "Home.h"

static UIView *gradientPreview(CGSize size, SGHomeChoice choice, NSInteger index) {
    // Substitute just the proposed setting. A disabled gradient can still be
    // inspected without flipping its switch or installing the Home hooks.
    SGHomeGradientStyle style = SGHomeGradientFor(
        choice == SGHomeChoiceTint ? index : SGHomeChoiceValue(SGHomeChoiceTint),
        choice == SGHomeChoiceStrength ? index : SGHomeChoiceValue(SGHomeChoiceStrength),
        choice == SGHomeChoiceHeight ? index : SGHomeChoiceValue(SGHomeChoiceHeight));
    UIView *page = SGNativePreview(size);
    CAGradientLayer *wash = [CAGradientLayer layer];
    CGFloat span = style.height ?: size.height;
    wash.frame = CGRectMake(0, 0, size.width, span);
    SGPaintHomeGradient(wash, style.color, span, 0);
    [page.layer addSublayer:wash];

    BOOL wide = size.width > size.height;
    CGFloat pad = round(MIN(size.width, size.height) * .055);
    CGFloat y = round(size.height * .075), width = size.width - 2 * pad;
    SGNativePreviewIcon(page, @"person.crop.circle.fill", CGPointMake(pad + 17, y + 17), 31, SGColorRGB(0xF5B7AA));
    SGNativePreviewText(page, SGL(@"settings.main.home.title", @"Home"), CGRectMake(pad + 46, y, width - 126, 36), 28, UIFontWeightBold);
    SGNativePreviewIcon(page, @"clock.arrow.circlepath", CGPointMake(size.width - pad - 53, y + 17), 20, UIColor.whiteColor);
    SGNativePreviewIcon(page, @"gearshape", CGPointMake(size.width - pad - 12, y + 17), 20, UIColor.whiteColor);
    y += 36 + pad;

    NSArray *names = @[SGL(@"settings.tabbar.tab.liked_songs", @"Liked Songs"), SGL(@"settings.tabbar.tab.downloads", @"Downloads"),
                       SGL(@"settings.home.playlists.row.title", @"Playlists"), SGL(@"settings.tabbar.tab.podcasts", @"Podcasts")];
    NSArray *glyphs = @[@"heart.fill", @"arrow.down.circle.fill", @"music.note.list", @"mic.fill"];
    static const NSInteger palette[][2] = {{0x4720C6, 0xB9E5DF}, {0x004538, 0x188872}, {0xBE4575, 0xFFB673}, {0x2B3C8F, 0x82BDF6}};
    NSInteger columns = wide ? 4 : 2;
    CGFloat cell = (width + 8) / columns - 8, side = MIN(64, floor(cell * .31));
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = pad + (i % columns) * (cell + 8), top = y + (i / columns) * (side + 8);
        CALayer *row = [CALayer layer];
        row.frame = CGRectMake(x, top, cell, side);
        row.cornerRadius = 5;
        row.backgroundColor = [UIColor colorWithWhite:1 alpha:.10].CGColor;
        [page.layer addSublayer:row];
        SGNativePreviewTile(page, CGRectMake(x, top, side, side), palette[i][0], palette[i][1], glyphs[i]);
        SGNativePreviewText(page, names[i], CGRectMake(x + side + 9, top, cell - side - 14, side), 15, UIFontWeightBold);
    }

    y += (4 / columns) * (side + 8) + pad;
    SGNativePreviewText(page, SGL(@"settings.library.preview.title", @"Your Library"),
                        CGRectMake(pad, y, width, 32), 23, UIFontWeightBold);
    y += 44;
    NSArray *library = @[SGL(@"settings.main.albums.title", @"Albums"), SGL(@"settings.main.artists.title", @"Artists"),
                         SGL(@"settings.localmusic.sort_recent", @"Recently added"), SGL(@"settings.localmusic.songs", @"Songs")];
    NSArray *art = @[@"opticaldisc", @"waveform", @"clock.fill", @"music.note"];
    static const NSInteger sleeves[][2] = {{0xD66A53, 0x63214E}, {0x035A75, 0x3A24A1}, {0x6658B5, 0x4CBEB5}, {0xE59434, 0xA73B47}};
    CGFloat stride = (width + 16) / columns;
    CGFloat shelf = floor(MIN(stride - 16, (size.height - y) / (4 / columns) - 42));
    if (shelf > 0) for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = pad + (i % columns) * stride, top = y + (i / columns) * (shelf + 42);
        SGNativePreviewTile(page, CGRectMake(x, top, shelf, shelf), sleeves[i][0], sleeves[i][1], art[i]);
        SGNativePreviewText(page, library[i], CGRectMake(x, top + shelf + 6, stride - 16, 24), 16, UIFontWeightBold);
    }
    if (size.height - y - (4 / columns) * (shelf + 42) > 64) {
        CGFloat bottom = size.height - 48;
        SGNativePreviewIcon(page, @"house.fill", CGPointMake(size.width * .2, bottom), 25, UIColor.whiteColor);
        SGNativePreviewIcon(page, @"magnifyingglass", CGPointMake(size.width * .5, bottom), 24, UIColor.lightGrayColor);
        SGNativePreviewIcon(page, @"books.vertical", CGPointMake(size.width * .8, bottom), 24, UIColor.lightGrayColor);
    }
    return page;
}

static SGModRow *choiceRow(NSString *title, NSString *subtitle, SGHomeChoice choice) {
    SGModRow *row = SGChoiceRow(title, subtitle, SGHomeChoiceKey(choice), SGHomeChoiceNames(choice), SGHomeChoiceDefault(choice));
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) { return gradientPreview(size, choice, index); };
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
