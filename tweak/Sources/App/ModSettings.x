// Spotifix opens from the Spotify settings list, the drawer or a hold on Home.
// Search, the guide and shortcuts lead into quick controls and the full directory.
//
// Tree (trees/settings.txt): SettingsListViewController.view > SettingsListCollectionView of
//   Element_List cells 402x56: 24pt icon at x 12, 13pt white title and 11pt gray subtitle at
//   x 48, 12pt chevron on the right. A pushed page (trees/settings notifications opened.txt) is a
//   UITableView bg #121212: header with an 11pt gray description at (16, 24), 53pt cells with the
#import <os/lock.h>
#import "Core/SGPowerMode.h"
#import "Core/SGVisualMode.h"
#import "App/ModePicker.h"
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsIndex.h"
#import "Native/Home/Home.h"
#import "Native/Playlist/Playlist.h"
#import "Native/Album/Album.h"
#import "Native/Artist/Artist.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Player/Player.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/Flags/Flags.h"
#import "Shared/AudioEffects/AudioEffectsPage.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/AutoMixMark.h"
#import "Shared/MixDJ/MixDJ.h"
#if SG_CLOVER
#import "Shared/ShaderPort/SGShaderPort.h"
#endif
#import "Shared/MixDJ/MixDJBadge.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningTools/ListeningTools.h"
#import "Shared/AlbumThemes/AlbumThemes.h"
#import "Shared/ModeSchedule/ModeSchedule.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Player/PlayerSettings.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/Sing/Sing.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGFanart.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Redesigned/Album/SGRCoverBeside.h"
#import "Shared/LyricsPiP/LyricsPiP.h"
#import "Shared/Lossless/SGLossless.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Core/SGOptionalWork.h"
#if SG_WIREGUARD
#import "Shared/WireGuard/SGWGSettingsController.h"
#import "Shared/WireGuard/SGWGCore.h"
#endif
#import "App/About/About.h"
#import "App/Onboarding/Onboarding.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Pages.h"
#import "RootHeader.h"

static atomic_bool sg_flagOverrideCountDirty = true;
static NSInteger sg_activeLayout;
static _Atomic(NSUInteger) sg_flagOverrideCount;

static NSUInteger cachedFlagOverrideCount(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
                                                        object:nil
                                                         queue:nil
                                                    usingBlock:^(NSNotification *note) {
            atomic_store_explicit(&sg_flagOverrideCountDirty, true, memory_order_release);
        }];
    });
    if (!atomic_load_explicit(&sg_flagOverrideCountDirty, memory_order_acquire))
        return atomic_load_explicit(&sg_flagOverrideCount, memory_order_acquire);
    atomic_store_explicit(&sg_flagOverrideCountDirty, false, memory_order_release);
    NSUInteger forced = 0;
    for (NSString *key in NSUserDefaults.standardUserDefaults.dictionaryRepresentation) {
        forced += [key hasPrefix:SGFlagOverridePrefix];
    }
    atomic_store_explicit(&sg_flagOverrideCount, forced, memory_order_release);
    return forced;
}

static const CGFloat kRowHeight = 56;
static char kRowKey, kInsetKey;

// Fast-path table of collection views with kRowKey attached (raw addresses, never dereferenced),
// so unrelated UICollectionViews skip objc_getAssociatedObject during scrolling.
enum { kAttachedCap = 8 };
static _Atomic(uintptr_t) sg_attached[kAttachedCap];
static _Atomic(int) sg_attachedActive;
static _Atomic(int) sg_attachedOverflow;
static os_unfair_lock sg_attachedLock = OS_UNFAIR_LOCK_INIT;

static inline BOOL isTrackedList(UICollectionView *list) {
    if (atomic_load_explicit(&sg_attachedActive, memory_order_acquire) == 0) return NO;
    if (atomic_load_explicit(&sg_attachedOverflow, memory_order_acquire) > 0) return YES;
    uintptr_t addr = (uintptr_t)list;
    for (NSUInteger i = 0; i < kAttachedCap; i++) {
        if (atomic_load_explicit(&sg_attached[i], memory_order_relaxed) == addr) return YES;
    }
    return NO;
}

// Each part of Spotify on a tile of its own color, as Settings lists its own, so a row is found by its color.
static SGModRow *pageRow(NSString *title, NSString *symbol, UIColor *color, UIViewController *(^page)(void)) {
    return SGWithTile(SGPageRow(title, page), symbol, color);
}

// iOS may notify on a background thread. All visual changes, including a switch
// flipped while the phone is already conserving power, arrive on main together.
static BOOL lastOptimized;
static void refreshOptimizedMode(void) {
    BOOL active = SGOptimizedModeActive();
    if (lastOptimized == active) return;
    lastOptimized = active;
    [NSNotificationCenter.defaultCenter postNotificationName:SGOptimizedModeDidChange object:nil];
}

// A page row of the main page as the search sees it: the words it is found by besides its title (SGModRow's
// searchKeywords), and the name the search remembers it as when its results lead there (its searchIdentifier), which
// never changes with the language. A page row has no switch key to be named by, so it is named here.
static SGModRow *foundBy(SGModRow *row, NSString *identifier, NSString *keywords) {
    return SGSearchIdentified(SGSearchKeywords(row, keywords), identifier);
}

// Appearance's and Player's pages are one builder that reads the stored look, so their rows are told apart by the
// keys those rows store under (SGModRow.searchIdentifier falls back to the key). Tab bar, Playlists, Albums and Artists
// open a different page under each look, so their places name the look, and a recent from one look never opens the
// other look's page.
static NSString *namedFor(NSString *name) {
    return [NSString stringWithFormat:@"page.%@", name];
}

static NSString *namedForLook(NSString *name) {
    return [NSString stringWithFormat:@"page.%@.%@", name, SGRedesignedUIStored() ? @"redesigned" : @"native"];
}

static NSString *onOff(BOOL on) {
    return on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
}

// A look-named row of the main page, remembered in `looked` as (row, name) so the page can name it again when the
// stored look changes under the open page (modSettingsPage's end).
static SGModRow *foundByLook(NSMutableArray<NSArray *> *looked, SGModRow *row, NSString *name, NSString *keywords) {
    [looked addObject:@[row, name]];
    return foundBy(row, namedForLook(name), keywords);
}

// Recents store trails, not just leaf IDs. Replace only the moved prefix; deeper rows keep their IDs.
static NSArray *canonicalPlace(NSArray *place) {
    NSString *root = place.firstObject;
    NSString *child = place.count > 1 ? place[1] : nil;
    BOOL lyrics = [root isEqual:@"page.lyrics.native"] || [root isEqual:@"page.lyrics.redesigned"];
    BOOL player = [root isEqual:@"page.player.native"] || [root isEqual:@"page.player.redesigned"];
    NSArray *prefix = nil;
    if ([root isEqual:@"page.library.redesigned"]) prefix = @[@"page.search.redesigned"];
    // Keep the original look and insert the new Artist Artwork page only for the former direct switches.
    else if (place.count == 2 && ([root isEqual:@"page.artists.redesigned"] || [root isEqual:@"page.artists.native"]) &&
             ([child isEqual:SGRKeyArtistLogo] || [child isEqual:SGKeyFanartLogos]))
        prefix = @[root, @"page.artistMarks"];
    // Retrine 1.0.2 gave Spotify's own DJ a page, which Spotifix leaves out: its Home rows are Home's again, under the
    // look they were stored for. Its queue rows and Labs flags have no row any more, so a place of theirs finds nothing.
    else if (([root isEqual:@"page.dj.native"] || [root isEqual:@"page.dj.redesigned"]) &&
             [@[SGHideHomeDJ, SGRKeyHomeHideDJ, @"ios-home-evopage-impl.idj_show_dj_button", @"ios-home-evopage-impl.dj_mdc_beta_badge_enabled"] containsObject:child])
        prefix = [root hasSuffix:@".native"] ? @[@"page.home.native"] : @[@"page.home.redesigned"];
    else if (([root isEqual:@"page.albums.redesigned"] || [root isEqual:@"page.playlists.redesigned"]) && [child isEqual:SGRKeyCoverBeside])
        prefix = @[@"page.appearance.redesigned"];
    else if (([root isEqual:@"page.albums.redesigned"] || [root isEqual:@"page.player.redesigned"] || [root isEqual:@"page.lockscreen"]) && [child isEqual:SGKeyMotionLowData])
        prefix = @[@"page.playback"];
    else if ([root isEqual:@"page.lyrics.redesigned"] && [child isEqual:SGKeyLyricsSimplifyTitles]) prefix = @[@"page.player.redesigned"];
    else if (lyrics && [child isEqual:@"page.lyrics.translation"] && place.count == 4 &&
             [@[@"page.lyrics.gemini", @"page.lyrics.claude", @"page.lyrics.openai"] containsObject:place[2]] &&
             [place.lastObject isEqual:SGKeyLyricsTranslationPrompt])
        return @[namedForLook(@"lyrics"), child, place.lastObject];
    else if (lyrics && [child isEqual:@"page.lyrics.translation"] && [place.lastObject isEqual:SGKeyLyricsTranslationPrompt])
        prefix = @[namedForLook(@"lyrics")];
    else if (lyrics && [child isEqual:SGKeyLockScreenLyrics]) prefix = @[@"page.lockscreen"];
    else if (lyrics && [child isEqual:@"page.lyrics.sing"])
        return [@[@"page.sing"] arrayByAddingObjectsFromArray:[place subarrayWithRange:NSMakeRange(2, place.count - 2)]];
    else if ([root isEqual:@"page.mod"] && [child isEqual:SGKeyLanguage]) return [place subarrayWithRange:NSMakeRange(1, place.count - 1)];
    else if ([root isEqual:@"page.mod"] && [child isEqual:SGKeyUpdateBetas]) prefix = @[@"page.mod", @"page.mod.updates"];
    else if ([root isEqual:@"page.mod"] && ([child isEqual:SGKeyShowCacheLimit] || [child isEqual:@"action.spotifyStorage"]))
        prefix = @[@"page.mod", @"page.mod.storage"];
    else if ([root isEqual:@"page.spatialvoice"]) prefix = @[@"page.sing", @"page.spatialvoice"];
    else if ([root isEqual:@"page.ads"] && [child isEqual:SGKeyHideSearchVideos]) prefix = @[@"page.search.native"];
    else if (player && child &&
             [@[@"page.player.blockedartists", @"page.player.blockedsongs", @"page.player.localfiles", SGKeyLoadAhead, SGKeyLossless] containsObject:child])
        prefix = @[@"page.playback"];
    else if ([root isEqual:@"page.workshop"]) {
        if ([child isEqual:@"page.visualizers"]) prefix = @[@"page.player.redesigned"];
        else if ([child isEqual:@"page.lyricsstyles"]) prefix = @[@"page.lyrics.redesigned"];
        else if ([child isEqual:@"page.freefonts"]) prefix = @[namedForLook(@"appearance"), @"page.font"];
        else if ([child isEqual:@"page.audiopresets"] || [child isEqual:@"page.headphones"]) prefix = @[@"page.audioeffects"];
    }
    return prefix ? [prefix arrayByAddingObjectsFromArray:[place subarrayWithRange:NSMakeRange(1, place.count - 1)]] : place;
}

#if SG_WIREGUARD
// The WireGuard page draws its own table, so the search is given its settings by name; a result opens the page.
@interface SGWGSettingsController (Search) <SGSettingsSearchPages>
@end

@implementation SGWGSettingsController (Search)
- (NSArray<SGModRow *> *)sg_searchPageRows {
    NSArray<NSArray<NSString *> *> *named = @[
        @[SGL(@"settings.wireguard.enable", @"Use this connection in the app"), @"wireguard.enable"],
        @[SGL(@"settings.wireguard.section_server", @"Proxy server"), @"wireguard.server"],
        @[SGL(@"settings.wireguard.import_file", @"Import .conf file"), @"wireguard.profile"],
        @[SGL(@"settings.wireguard.lyrics", @"Lyrics requests"), @"wireguard.lyrics"],
        @[SGL(@"settings.wireguard.check_country", @"Check country and exit IP"), @"wireguard.country"],
        @[SGL(@"settings.wireguard.check_copy", @"Copy diagnostics"), @"wireguard.diagnostics"],
    ];
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (NSArray<NSString *> *entry in named) {
        SGModRow *row = [SGModRow new];
        row.title = entry[0];
        [rows addObject:SGSearchIdentified(row, entry[1])];
    }
    return rows;
}
@end
#endif

static SGModSection *category(NSString *name, NSString *title, NSString *hint, NSString *symbol, UIColor *color,
                              NSArray<SGModRow *> *rows, NSString *footer) {
    SGModSection *group = SGNotedSection(title, rows, footer);
    group.category = SGSearchIdentified(pageRow(title, symbol, color, nil), [@"category." stringByAppendingString:name]);
    group.category.subtitle = hint;
    return group;
}

// A second route to an existing setting. Resolve look-specific pages on tap
// and add the goal to the real destination's search terms only once.
static SGModRow *guidedPage(NSString *goal, SGModRow *destination) {
    SGModRow *row = pageRow(goal, destination.symbol, destination.tint, destination.page);
    row.tileGlyph = destination.tileGlyph;
    row.subtitle = destination.title;
    row.visible = destination.visible;
    row.searchShortcut = YES;
    destination.searchGoal = goal;
    return row;
}

static UIViewController *modSettingsPage(void) {
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    NSMutableArray<NSArray *> *looked = [NSMutableArray array];
    // Both mixers start in the shortcut grid.
    SGModRow *dj = foundBy(pageRow(SGL(@"settings.main.dj.title", @"DJ"), @"headphones", SGBrandUltraviolet(), ^UIViewController *{ return SGMixDJSettingsPage(); }),
                           namedFor(@"dj"),
                           SGL(@"settings.search.mixdj.keywords", @"echo dj mix disco voice host talk next song vibe"));
    dj.tileGlyph = SGMixDJBadge(YES, 20);
    dj.value = ^NSString *{ return SGMixDJSummary(); };
    SGWithNew(dj, @"djPage");
    SGModRow *autoMix = foundBy(pageRow(SGL(@"settings.main.automix.title", @"AutoMix"), @"arrow.triangle.merge", UIColor.systemIndigoColor, ^UIViewController *{ return SGAutoMixSettingsPage(); }),
                                namedFor(@"automix"),
                                SGL(@"settings.search.automix.keywords", @"automix crossfade gapless transition mix"));
    autoMix.tileGlyph = SGAutoMixMark(14);
    autoMix.value = ^NSString *{ return SGAutoMixSummary(); };
    SGWithNew(autoMix, @"autoMixPage");

    // Keep signing and device warnings above the settings groups.
    SGModRow *signing = SGSigningWarningRow();
    NSMutableArray<SGModRow *> *warnings = [NSMutableArray arrayWithArray:SGEnvironmentWarningRows()];
    if (signing) [warnings insertObject:signing atIndex:0];
    // A free Apple ID's week runs out with no warning from iOS, so its date waits here too, not only under Mod.
    if (SGSigningWeekLong()) [warnings addObject:SGWithSymbol(SGSigningExpiryRow(), @"clock.badge.exclamationmark")];
    if (warnings.count) [sections addObject:SGSection(nil, warnings)];

    NSUInteger quickIndex = sections.count;
    NSArray<NSString *> *layouts = SGLayoutChoiceNames();
    SGModRow *layout = SGChoiceRow(SGL(@"settings.home.layout.title", @"App layout"), nil, SGRKeyHomeLayout, layouts, SGRLayoutClassic);
    layout.page = ^UIViewController *{ return SGLayoutChoicePage(NO); };
    layout.visible = ^BOOL { return SGRedesignedUIStored(); };
    SGWithTile(layout, @"rectangle.grid.2x2.fill", UIColor.systemIndigoColor);

    NSArray *looks = SGClassicModeTitles();
    NSArray<NSString *> *notes = @[
        SGL(@"settings.visual_mode.normal_note", @"Use your usual theme and backgrounds."),
        SGL(@"settings.visual_mode.day_note", @"Wind turbines, clear water and silver glass in the midday sun."),
        SGL(@"settings.visual_mode.night_note", @"The same shoreline under the stars, with deep blue glass."),
        SGL(@"settings.visual_mode.pixel_note", @"Arcade cabinets with soft gold highlights."),
        SGL(@"settings.visual_mode.bubbles_note", @"A sunlit bubble off the coast of Cabo San Lucas."),
        SGL(@"settings.visual_mode.night_city_note", @"A pink hologram over Los Angeles in Blade Runner 2049."),
        SGL(@"settings.visual_mode.periapsis_note", @"Saturn as seen in Interstellar."),
        SGL(@"settings.visual_mode.rain_note", @"Green code from The Matrix."),
        SGL(@"settings.visual_mode.aurora_note", @"Northern lights over a village with mint controls."),
        SGL(@"settings.visual_mode.sundown_note", @"A roadside motel in the amber light of dusk."),
        SGL(@"settings.visual_mode.luna_note", @"Green hills and the blue skies of Windows XP."),
        SGL(@"settings.visual_mode.tokyo_stereo_note", @"A Tokyo street at night with a hint of mint green.")
    ];
    // The three original cinema modes retain their public names and IDs.
    NSMutableArray *titles = [looks mutableCopy], *details = [notes mutableCopy];
    NSMutableArray *searchTerms = [looks mutableCopy];
    for (SGVisualMode mode = SGModeNightCity; mode < SGModeCount; ++mode) {
        const SGCinemaStyle *film = SGModeCinema(mode);
        if (!film) continue;
        [searchTerms addObjectsFromArray:@[film->film, film->scene]];
        if (!SGModeFilmStyle(mode)) continue;
        [titles addObject:film->film];
        [details addObject:[NSString stringWithFormat:SGL(@"settings.visual_mode.cinema_note", @"Wallpaper · %@"), film->scene]];
    }
    SGModRow *visual = SGChoiceRow(SGL(@"settings.visual_mode.title", @"Mode"), nil, SGKeyVisualMode, titles, SGModeNormal);
    visual.visible = layout.visible;
    visual.page = ^UIViewController *{ return SGModePicker(titles, details); };
    SGWithTile(visual, @"sun.horizon.fill", UIColor.systemCyanColor);
    SGModRow *schedule = SGSearchIdentified(pageRow(SGL(@"settings.schedule.title", @"Scheduled modes"),
        @"clock.fill", UIColor.systemIndigoColor, ^UIViewController *{ return SGModeSchedulePage(); }), @"appearance.schedule");
    SGModRow *albumsMode = SGSearchIdentified(pageRow(SGL(@"settings.albumthemes.title", @"Album themes"),
        @"rectangle.stack.fill", UIColor.systemPinkColor, ^UIViewController *{ return SGAlbumThemesPage(); }), @"appearance.albumThemes");
    schedule.visible = albumsMode.visible = visual.visible;
    SGWithNew(schedule, @"160.listening.schedule");
    SGWithNew(albumsMode, @"160.listening.albumThemes");
    albumsMode.searchLeaf = YES;

    SGModRow *appearance = pageRow(SGL(@"settings.main.appearance.title", @"Appearance"), @"paintpalette.fill",
                                  UIColor.systemTealColor, ^UIViewController *{ return SGAppearancePage(); });
    appearance.searchControlTitle = SGL(@"settings.appicon.title", @"App icon");

    SGModRow *language = SGChoiceRow(SGL(@"settings.mod.language.title", @"Language"), nil, SGKeyLanguage,
        @[SGL(@"settings.mod.language.system", @"System"),
          SGL(@"settings.mod.language.english", @"English"),
          SGL(@"settings.mod.language.korean", @"한국어"),
          SGL(@"settings.mod.language.spanish", @"Español"),
          SGL(@"settings.mod.language.french", @"Français"),
          SGL(@"settings.mod.language.russian", @"Русский"),
          SGL(@"settings.mod.language.vietnamese", @"Tiếng Việt"),
          SGL(@"settings.mod.language.chinese", @"简体中文"),
          SGL(@"settings.mod.language.italian", @"Italiano")], 0);
    language.choiceFooter = SGL(@"settings.mod.language.footer", @"Changes the Spotifix menu only. Restart Spotify to apply.");
    SGWithTile(language, @"globe", UIColor.systemBlueColor);

    SGModRow *power = SGSwitchRow(SGL(@"settings.main.optimized.title", @"Optimized mode"),
        SGL(@"settings.main.optimized.detail", @"Reduce visual effects when your device warms up or enters Low Power Mode. Music and synced lyrics keep playing."),
        SGKeyOptimizeLowPower);
    SGWithTile(power, @"battery.75percent", UIColor.systemYellowColor);
    power.changed = ^(BOOL on) { refreshOptimizedMode(); };

    // The tile colors are the system palette's, in dark mode except where SGColorRGB gives a lighter or deeper shade.
    // None is a violet (hue 230 to 300) but the DJ's and AutoMix's, which are the brand's ultraviolet: one violet on the page.
#if SG_CLOVER
    NSString *cloverTitle = SGL(@"clover.settings.title", @"Clover");
    SGModRow *clover = foundBy(pageRow(cloverTitle, SGCloverSymbol, UIColor.systemTealColor, ^UIViewController *{
        SGModPage *page = [[SGModPage alloc] initWithTitle:cloverTitle intro:nil sections:SGShaderPortSections() footer:nil];
        page.tiles = YES;
        return page;
    }), SGKeyShaderPort, [SGL(@"clover.settings.search", @"shaders Metal WGSL player lyrics lock screen")
        stringByAppendingFormat:@" Chroma %@", SGL(@"settings.tabbar.shader.title", @"Tab bar shader")]);
    clover.value = ^{ return SGShaderPortOn() ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off"); };
#endif
    [sections addObject:category(@"look", SGL(@"settings.main.look.header", @"Look & navigation"),
        SGL(@"settings.main.look.summary", @"Appearance, layout, tabs and language"), @"paintpalette.fill", UIColor.systemTealColor, @[
        SGRedesignedUIRow(),
        foundBy(layout, SGRKeyHomeLayout, [layouts componentsJoinedByString:@" "]),
        foundBy(visual, SGKeyVisualMode, [[searchTerms componentsJoinedByString:@" "] stringByAppendingString:@" Windows 7 Windows XP Bliss Frutiger Aero Cinema Chroma"]),
        schedule, albumsMode,
        foundByLook(looked, appearance, @"appearance",
                SGL(@"settings.search.appearance.keywords", @"theme colour color typeface font amoled black dark icon")),
#if SG_CLOVER
        clover,
#endif
        foundBy(power, SGKeyOptimizeLowPower, SGL(@"settings.search.optimized.keywords", @"battery energy saver animations performance heat heating hot lag stutter low power")),
        foundBy(language, SGKeyLanguage, SGL(@"settings.search.language.keywords", @"language system English Korean Spanish French Russian 한국어 언어 español idioma français langue русский язык Italian italiano lingua")),
        foundByLook(looked, pageRow(SGL(@"settings.main.tabbar.title", @"Tab bar"), @"rectangle.bottomthird.inset.filled", UIColor.systemGrayColor, ^UIViewController *{ return SGNavbarPage(); }),
                @"tabbar",
                SGBelowiOS26() && SGRedesignedUIStored() ?
                    [SGL(@"settings.search.tabbar.keywords", @"navigation bar tabs bottom") stringByAppendingFormat:@" %@", SGL(@"settings.tabbar.lens_accent.title", @"Tabs in the accent")] :
                    SGL(@"settings.search.tabbar.keywords", @"navigation bar tabs bottom")),
    ], SGRestartNote)];

    // Each row opens the screen settings of the look currently selected.
    SGModRow *playlists = foundByLook(looked, pageRow(SGL(@"settings.home.playlists.row.title", @"Playlists"), @"music.note.list", UIColor.systemBlueColor, ^UIViewController *{ return SGRedesignedUIStored() ? SGRPlaylistSettingsPage() : SGPlaylistSettingsPage(); }),
                                  @"playlists",
                                  SGL(@"settings.search.playlists.keywords", @"playlist page album cover"));
    SGModRow *search = foundByLook(looked, pageRow(SGL(@"settings.main.search_library.title", @"Search & Library"), @"magnifyingglass", UIColor.systemYellowColor, ^UIViewController *{ return SGSearchLibrarySettingsPage(); }),
                               @"search",
                               SGL(@"settings.search.search_library.keywords", @"browse categories chips sort grid compact carousel"));
    SGWithNew(search, @"searchPage");
    SGModRow *albums = foundByLook(looked, pageRow(SGL(@"settings.main.albums.title", @"Albums"), @"square.stack.fill", SGColorRGB(0x34C759), ^UIViewController *{ return SGRedesignedUIStored() ? SGRAlbumSettingsPage() : SGAlbumSettingsPage(); }),
                               @"albums",
                               SGL(@"settings.search.albums.keywords", @"album cover notes credits"));
    SGModRow *artists = foundByLook(looked, pageRow(SGL(@"settings.main.artists.title", @"Artists"), @"music.mic", SGColorRGB(0x30B0C7), ^UIViewController *{ return SGRedesignedUIStored() ? SGRArtistSettingsPage() : SGArtistSettingsPage(); }),
                                @"artists",
                                SGL(@"settings.search.artists.keywords", @"artist header photo bio"));
    SGModRow *home = foundByLook(looked, pageRow(SGL(@"settings.main.home.title", @"Home"), @"house.fill", UIColor.systemBrownColor, ^UIViewController *{ return SGRedesignedUIStored() ? SGRHomeSettingsPage() : SGHomeSettingsPage(); }),
                                       @"home",
                                       SGL(@"settings.search.home.keywords", @"home page gradient"));
    SGModRow *player = foundByLook(looked, pageRow(SGL(@"settings.main.player.title", @"Player"), @"play.fill", UIColor.systemPinkColor,
        ^UIViewController *{ return SGPlayerSettingsPage(); }), @"player",
        SGL(@"settings.search.player.keywords", @"now playing shuffle repeat gestures queue"));
    SGModRow *lyrics = foundByLook(looked, pageRow(SGL(@"settings.main.lyrics.title", @"Lyrics"), @"quote.bubble.fill", UIColor.systemOrangeColor,
        ^UIViewController *{ return SGLyricsSettingsPage(); }), @"lyrics",
        SGL(@"settings.search.lyrics.keywords", @"karaoke translation romanization furigana sync delay"));
    SGModRow *styles = SGRPlayerStylesSettingsRow();
    styles.visible = layout.visible;
    SGModRow *quickPower = SGWithTile(SGSwitchRow(power.title, nil, power.key), power.symbol, power.tint);
    quickPower.info = power.subtitle;
    quickPower.changed = power.changed;
    quickPower.searchShortcut = YES;
    [sections insertObject:SGSection(SGL(@"settings.main.quick_access.header", @"Quick access"),
        @[styles, quickPower]) atIndex:quickIndex];

    [sections addObject:category(@"screens", SGL(@"settings.main.screens.header", @"Screens"),
        SGL(@"settings.main.screens.summary", @"Home, Player, Lyrics and Library"), @"square.grid.2x2.fill", UIColor.systemBlueColor, @[
        home, search, player, lyrics, albums, artists, playlists,
    ], nil)];

    // Sing and the audio effects work on the sound, so both looks have them; Audio effects says how many are on.
    SGModRow *sing = foundBy(pageRow(SGL(@"settings.main.sing.title", @"Karaoke"), @"mic.fill", UIColor.systemOrangeColor, ^UIViewController *{ return SGSingSettingsPage(); }),
                             namedFor(@"sing"),
                             SGL(@"settings.search.sing.keywords", @"sing karaoke vocals voice remove spatial headphones"));
    sing.value = ^NSString *{ return SGSingSummary(); };
    SGModRow *audioEffects = foundBy(pageRow(SGL(@"settings.main.audio_effects.title", @"Audio effects"), @"slider.vertical.3", UIColor.systemRedColor, ^UIViewController *{ return SGDSPSettingsPage(); }),
                                     namedFor(@"audioeffects"),
                                     SGL(@"settings.search.audio_effects.keywords", @"equalizer eq bass treble crossfeed reverb compressor limiter"));
    audioEffects.value = ^NSString *{ return SGDSPSummary(); };
    SGModRow *playback = foundBy(pageRow(SGL(@"settings.playback.title", @"Playback & local files"), @"play.square.stack.fill", UIColor.systemGreenColor,
        ^UIViewController *{ return SGPlaybackSettingsPage(); }), namedFor(@"playback"),
        SGL(@"settings.search.playback.keywords", @"sleep timer blocked artists songs lossless import load ahead prefetch"));
    playback.value = ^NSString *{
        if (SGFlag(SGKeyLossless, NO)) return SGL(@"settings.lossless.files.title", @"Lossless files");
        if (SGFlag(SGKeyArtistBlock, NO)) return SGL(@"settings.player.blocked_artists.title", @"Blocked artists");
        if (SGEnabled(SGKeyLoadAhead)) return SGL(@"settings.load_ahead.title", @"Load ahead");
        return nil; // No master switch: a timer or blocked song can still be in effect.
    };
    SGModRow *stats = foundBy(pageRow(SGL(@"settings.main.listening_stats.title", @"Listening stats"), @"chart.bar.fill", UIColor.systemBlueColor, ^UIViewController *{ return SGListeningStatsPage(); }),
        namedFor(@"listeningstats"), SGL(@"settings.search.listening_stats.keywords", @"statistics history top songs streaks charts"));
    stats.value = ^NSString *{ return SGListeningStatsSummary(); };
    SGModRow *listening = SGSearchIdentified(pageRow(SGL(@"settings.listening.title", @"Listening tools"),
        @"music.note.list", UIColor.systemTealColor, ^UIViewController *{ return SGListeningToolsPage(); }), @"listening.tools");
    SGWithNew(listening, @"160.listening.tools");
    [sections addObject:category(@"audio", SGL(@"settings.main.audio.header", @"Audio & playback"),
        SGL(@"settings.main.audio.summary", @"Effects, karaoke, local files and stats"), @"waveform", UIColor.systemPinkColor,
        @[audioEffects, dj, autoMix, sing, playback, listening, stats], nil)];

    SGModRow *lock = foundBy(pageRow(SGL(@"settings.main.lock_screen.title", @"Lock screen"), @"lock.iphone", SGColorRGB(0x32ADE6), ^UIViewController *{ return SGLockScreenWidgetPage(); }),
        namedFor(@"lockscreen"), SGL(@"settings.search.lock_screen.keywords", @"lock screen wallpaper moving artwork lyrics widget"));
    lock.value = ^NSString *{
#if SG_CLOVER
        if (SGShaderPortLockOverride()) return SGL(@"settings.clover.name", @"Clover");
#endif
        switch (SGLockScreenArtwork()) {
            case SGLockArtworkMotion: return SGL(@"settings.lockscreen.artwork.choice.moving", @"Moving artwork");
            case SGLockArtworkEverySong: return SGL(@"settings.lockscreen.artwork.choice.every_song", @"Every song");
            case SGLockArtworkMotionLyrics: return SGL(@"settings.lockscreen.artwork.choice.moving_with_lyrics", @"Moving artwork with lyrics");
            case SGLockArtworkLyrics: return SGL(@"settings.main.lyrics.title", @"Lyrics");
            default: return SGFlag(SGKeyLockScreenLyrics, NO) ? SGL(@"settings.main.lyrics.title", @"Lyrics") : onOff(NO);
        }
    };
    NSMutableArray *outside = [NSMutableArray arrayWithObject:lock];
    // The Live Activity works under both looks, where ActivityKit's card does.
    if (@available(iOS 17.0, *)) {
        SGModRow *liveActivity = foundBy(pageRow(SGL(@"settings.main.live_activity.title", @"Live Activity"), @"iphone", UIColor.systemOrangeColor, ^UIViewController *{ return SGLiveActivitySettingsPage(); }),
                                         namedFor(@"liveactivity"),
                                         SGL(@"settings.search.live_activity.keywords", @"dynamic island lock screen apple watch carplay card activity"));
        liveActivity.value = ^NSString *{ return SGLiveActivitySummary(); };
        [outside addObject:liveActivity];
    }
    SGModRow *pip = SGWithTile(SGLyricsPiPRow(), @"pip", UIColor.systemBlueColor);
    pip.title = SGL(@"settings.main.pip.title", @"Picture in Picture");
    foundBy(pip, namedFor(@"lyricspip"), SGL(@"settings.search.pip.keywords", @"PiP floating lyrics video"));
    pip.value = ^NSString *{ return onOff(SGFlag(SGKeyLyricsPiP, NO)); };
    SGModRow *airpods = foundBy(pageRow(SGL(@"settings.main.airpods_gestures.title", @"AirPods gestures"), @"airpods", UIColor.systemCyanColor, ^UIViewController *{ return SGHeadGesturesSettingsPage(); }),
                namedFor(@"airpods"),
                SGL(@"settings.search.airpods.keywords", @"head gestures nod shake headphones airpods"));
    airpods.value = ^NSString *{ return onOff(SGFlag(SGKeyHeadGestures, NO)); };
    SGModRow *vibrations = foundBy(pageRow(SGL(@"settings.main.vibrations.title", @"Vibrations"), @"waveform", UIColor.systemGreenColor, ^UIViewController *{ return SGVibrationsSettingsPage(); }),
        namedFor(@"vibrations"), SGL(@"settings.search.vibrations.keywords", @"haptics vibration haptic feedback buzz"));
    vibrations.value = ^NSString *{
        BOOL controls = SGEnabled(SGKeyControlHaptics);
        if (SGMusicHapticsOn() || SGMusicHapticsInBackground())
            return controls ? SGL(@"settings.vibrations.both", @"Controls & music") : SGL(@"settings.vibrations.music.title", @"Music Haptics");
        return controls ? SGL(@"settings.vibrations.controls.title", @"Controls") : onOff(NO);
    };
    [outside addObjectsFromArray:@[pip, airpods, vibrations]];
    [sections addObject:category(@"outside", SGL(@"settings.main.outside.header", @"Outside Spotify & devices"),
        SGL(@"settings.main.outside.summary", @"Lock screen, AirPods and vibrations"), @"iphone", UIColor.systemIndigoColor, outside, nil)];
    NSMutableArray *privacy = [NSMutableArray arrayWithObject:
        foundBy(pageRow(SGL(@"settings.main.premium_ads_privacy.title", @"Premium, ads & privacy"), @"hand.raised.fill", UIColor.systemBlueColor, ^UIViewController *{ return SGAdsSettingsPage(); }),
                namedFor(@"ads"), SGL(@"settings.search.premium_ads_privacy.keywords", @"ads adverts block telemetry tracking privacy sponsors"))];
#if SG_WIREGUARD
    SGModRow *wireguard = foundBy(pageRow(SGL(@"settings.main.wireguard.title", @"WireGuard & proxy"), @"network", UIColor.systemTealColor,
                               ^UIViewController *{ return [SGWGSettingsController new]; }), @"wireguard",
                               SGL(@"settings.search.wireguard.keywords", @"lyrics requests Genius direct blocked sources tunnel proxy VPN"));
    wireguard.value = ^NSString *{
        switch (SGWGCurrentState()) {
            case SGWGStateOff: return onOff(NO);
            case SGWGStateRunning: return SGWGReady()
                ? SGL(@"settings.wireguard.state_running", @"Engine started")
                : SGL(@"settings.main.proxy.blocked", @"Blocked");
            case SGWGStateExternalProxy: return SGWGReady()
                ? SGL(@"settings.main.proxy.applied", @"Proxy applied")
                : SGL(@"settings.main.proxy.blocked", @"Blocked");
            case SGWGStateStarting: return SGL(@"settings.wireguard.state_starting", @"Starting");
            case SGWGStatePaused: return SGL(@"settings.main.proxy.paused", @"Paused (offline)");
            case SGWGStateWaitingProfile: return SGL(@"settings.main.proxy.waiting", @"Waiting for unlock");
            case SGWGStateUnsupported: return SGL(@"settings.karaoke.status.unavailable", @"Unavailable");
            default: return SGL(@"settings.main.proxy.blocked", @"Blocked");
        }
    };
    [privacy addObject:wireguard];
#endif
    [sections addObject:category(@"privacy", SGL(@"settings.main.privacy.header", @"Privacy, network & downloads"),
        nil, @"hand.raised.fill", UIColor.systemGreenColor, privacy, nil)];

    // About keeps the Mod page's search name so recent places under it still open.
    SGModRow *about = foundBy(pageRow(SGL(@"settings.main.about.title", @"About"), @"info.circle", SGColorRGB(0x7D7D81), ^UIViewController *{ return SGAboutPage(); }),
                              namedFor(@"mod"),
                              SGL(@"settings.search.about.keywords", @"about version licenses storage"));
    about.value = ^NSString *{ return @(SG_VERSION); };
    SGModRow *backup = foundBy(pageRow(SGL(@"settings.main.backup.title", @"Backup & reset"), @"externaldrive.fill", SGColorRGB(0x636366), ^UIViewController *{ return SGBackupPage(); }),
                               namedFor(@"backup"),
                               SGL(@"settings.search.backup.keywords", @"export import backup restore reset keychain diagnostics report"));
    // Search can offer these immediately, before any subpage is opened.
    audioEffects.searchSuggested = playback.searchSuggested = lock.searchSuggested = backup.searchSuggested = YES;
    SGModRow *flags = foundBy(pageRow(SGL(@"settings.main.all_flags.title", @"All flags"), @"flag.fill", UIColor.systemOrangeColor, ^UIViewController *{ return SGAllFlagsPage(); }),
                              namedFor(@"allflags"),
                              SGL(@"settings.search.all_flags.keywords", @"remote config feature flags overrides"));
    flags.value = ^NSString *{
        NSUInteger forced = cachedFlagOverrideCount();
        return forced ? @(forced).stringValue : nil;
    };
    [sections addObject:category(@"advanced", SGL(@"settings.main.advanced.header", @"Advanced & about"),
        SGL(@"settings.main.advanced.summary", @"Labs, flags, backups and version"), @"gearshape.fill", UIColor.systemGrayColor, @[
            foundBy(pageRow(SGL(@"settings.main.labs.title", @"Labs"), @"testtube.2", UIColor.systemGreenColor, ^UIViewController *{ return SGLabsPage(); }),
                    namedFor(@"labs"),
                    SGL(@"settings.search.labs.keywords", @"experimental experiments flags")),
            // No page for Spotify's own DJ, which Retrine 1.0.2 has here: the one DJ in these settings is Spotifix's, above.
            flags,
            about,
            backup,
    ], nil)];
    SGModRow *discord = SGLinkRow(SGL(@"settings.main.discord.title", @"Discord"),
        SGL(@"settings.main.discord.subtitle", @"Join the Spotifix community"), @"https://discord.gg/QwBHfgSM9W");
    SGWithTile(discord, @"bubble.left.and.bubble.right.fill", SGColorRGB(0x5865F2));
    [sections addObject:SGSection(nil, @[SGSearchIdentified(discord, @"community.discord")])];
    SGModPage *page = [[SGModPage alloc] initWithTitle:@"Spotifix" intro:nil sections:sections footer:nil];
    // The wordmark under the bar says the name, so the bar does not say it again: the page keeps its title (what reads
    // the controller's still finds it) and only the bar's is empty. Pages pushed from here still go back to "Spotifix".
    page.navigationItem.title = @"";
    page.navigationItem.backButtonTitle = @"Spotifix";
    page.tiles = YES;
    page.searchable = YES;
    // Leave Search visible on first entry in either look. The table keeps
    // the user's scroll position when returning from a category.
    page.searchStartsHidden = NO;
    SGVisualMode activeMode = SGCurrentVisualMode();
    NSString *look = nil;
    if (SGRedesignedUI() && (NSUInteger)sg_activeLayout < layouts.count && (NSUInteger)activeMode < titles.count)
        look = [NSString stringWithFormat:@"%@ · %@", layouts[sg_activeLayout], titles[activeMode]];
    // Help people choose by goal without turning on a preset or changing any
    // preferences. The guide and the directory open the same controllers.
    SGModRow *translate = pageRow(SGL(@"settings.lyrics.translation_ai.title", @"Translation & AI"),
        @"character.bubble.fill", UIColor.systemOrangeColor, ^UIViewController *{ return SGLyricsTranslationSettingsPage(); });
    SGSearchIdentified(translate, namedFor(@"lyrics.translation"));
    SGModRow *reduce = SGWithTile(SGSwitchRow(SGL(@"settings.guide.power", @"Reduce heat and battery use"),
        power.subtitle, power.key), power.symbol, power.tint);
    reduce.changed = power.changed;
    power.searchGoal = reduce.title;
    NSArray *goals = @[
        SGSection(SGL(@"settings.main.look.header", @"Look & navigation"), @[
            guidedPage(SGL(@"settings.guide.player", @"Choose a player style"), styles),
            guidedPage(SGL(@"settings.guide.appearance", @"Change colors, fonts or the app icon"), appearance),
            guidedPage(SGL(@"settings.guide.lock", @"Show artwork or lyrics on the Lock Screen"), lock)]),
        SGSection(SGL(@"settings.main.audio.header", @"Audio & playback"), @[
            guidedPage(SGL(@"settings.guide.translation", @"Translate lyrics automatically"), translate),
            guidedPage(SGL(@"settings.guide.automix", @"Blend one song into the next"), autoMix),
            guidedPage(SGL(@"settings.guide.effects", @"Adjust bass or equalizer settings"), audioEffects)]),
        SGSection(nil, @[reduce, guidedPage(SGL(@"settings.guide.backup", @"Save or restore my settings"), backup)])
    ];
    NSString *guideTitle = SGL(@"settings.guide.title", @"What can I change?");
    SGModRow *guide = SGPageRow(guideTitle, ^UIViewController *{
        SGModPage *child = [[SGModPage alloc] initWithTitle:guideTitle intro:nil sections:goals footer:nil];
        child.tiles = YES;
        return child;
    });
    // Only named pages can be pinned. Reuse the rows so destinations stay lazy
    // and their visibility follows the selected look even after a change.
    NSMutableArray<SGModRow *> *catalog = [NSMutableArray arrayWithObjects:styles, translate, nil];
    for (SGModSection *section in sections) {
        if (!section.category) continue;
        for (SGModRow *row in section.rows) {
            if (row.page && row.searchIdentifier.length && !row.searchShortcut) [catalog addObject:row];
        }
    }
#if SG_CLOVER
    SGModRow *lastShortcut = clover;
#else
    SGModRow *lastShortcut = audioEffects;
#endif
    NSArray<SGModRow *> *defaults = @[player, lyrics, appearance, dj, autoMix, lastShortcut];
    SGRootHeader *header = [[SGRootHeader alloc] initWithLook:look shortcuts:defaults catalog:catalog guide:guide owner:page];
    page.banner = header;
    __weak SGRootHeader *weakHeader = header;
    page.ticked = ^{ [weakHeader refresh]; };
    SGSettingsIndexMovesWith(page, ^NSArray *(NSArray *place) { return canonicalPlace(place); });
    // The page can stay open as Redesigned UI is flipped and the root is not rebuilt (the restart can be put off), so
    // the search names these rows again whenever it reads the page, with the page each of them opens.
    SGSettingsIndexRenamesWith(page, ^{
        for (NSArray *entry in looked) ((SGModRow *)entry[0]).searchIdentifier = namedForLook(entry[1]);
    });
    return page;
}

#pragma mark - row in the settings list and the side drawer

// The last row of Spotify's settings list, chevron and all, or the first of the side drawer's,
// drawn like the drawer's own rows: no chevron, icon and title 4pt further in. Both use the white mixer outline.
@interface SGModSettingsRow : UIControl
@property (nonatomic) BOOL drawer;
- (void)trackForList:(UICollectionView *)list;
- (void)untrack;
@end

@implementation SGModSettingsRow {
    UIImageView *_icon;
    UILabel *_title;
    UIImageView *_chevron;
    int _trackSlot;
    BOOL _tracked;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _trackSlot = -1;
    UIImage *mark = SGBrandSettingsMark(24);
    if (SGCurrentVisualMode()) mark = [mark imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    _icon = [[UIImageView alloc] initWithImage:mark];
    if (SGCurrentVisualMode()) _icon.tintColor = UIColor.whiteColor;
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _title = [UILabel new];
    _title.text = SGL(@"settings.main.entry.title", @"Spotifix");
    _title.textColor = UIColor.whiteColor;
    // One button for VoiceOver, saying where it leads; the title alone reads as a name.
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = SGL(@"settings.main.entry.a11y", @"Spotifix settings");
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _chevron = SGSymbolView(@"chevron.right", 11, UIImageSymbolWeightSemibold, 12);
    for (UIView *v in @[_icon, _title, _chevron]) [self addSubview:v];
    [self addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)trackForList:(UICollectionView *)list {
    if (!list) return;
    uintptr_t addr = (uintptr_t)list;
    os_unfair_lock_lock(&sg_attachedLock);
    if (_tracked) {
        os_unfair_lock_unlock(&sg_attachedLock);
        return;
    }
    int slot = -1;
    for (NSUInteger i = 0; i < kAttachedCap; i++) {
        if (atomic_load_explicit(&sg_attached[i], memory_order_relaxed) == 0) {
            atomic_store_explicit(&sg_attached[i], addr, memory_order_release);
            slot = (int)i;
            break;
        }
    }
    if (slot < 0) atomic_fetch_add_explicit(&sg_attachedOverflow, 1, memory_order_release);
    atomic_fetch_add_explicit(&sg_attachedActive, 1, memory_order_release);
    _trackSlot = slot;
    _tracked = YES;
    os_unfair_lock_unlock(&sg_attachedLock);
}

- (void)untrack {
    os_unfair_lock_lock(&sg_attachedLock);
    if (!_tracked) {
        os_unfair_lock_unlock(&sg_attachedLock);
        return;
    }
    _tracked = NO;
    int slot = _trackSlot;
    _trackSlot = -1;
    if (slot >= 0) atomic_store_explicit(&sg_attached[slot], 0, memory_order_release);
    else atomic_fetch_sub_explicit(&sg_attachedOverflow, 1, memory_order_release);
    atomic_fetch_sub_explicit(&sg_attachedActive, 1, memory_order_release);
    os_unfair_lock_unlock(&sg_attachedLock);
}

- (void)dealloc {
    [self untrack];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _title.font = SGSpotifyListFont();
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat inset = self.drawer ? 16 : 12, start = inset + 36, end = self.drawer ? 16 : 40;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _icon.frame = CGRectMake(rtl ? width - inset - 24 : inset, floor((height - 24) / 2), 24, 24);
    _title.frame = CGRectMake(rtl ? end : start, 0, MAX(0, width - start - end), height);
    _chevron.bounds = CGRectMake(0, 0, 12, 12);
    _chevron.center = CGPointMake(rtl ? 18 : width - 18, height / 2);
    _chevron.transform = CGAffineTransformMakeScale(rtl ? -1 : 1, 1);
    _chevron.hidden = self.drawer;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.5 : 1;
}

static UIViewController *settingsListIn(UIViewController *page, Class kind) {
    if ([page isKindOfClass:kind]) return page;
    for (UIViewController *child in page.childViewControllers) {
        UIViewController *found = settingsListIn(child, kind);
        if (found) return found;
    }
    return nil;
}

// The drawer is presented over the app, so its row closes it first and pushes onto the stack it
// was covering, the way the drawer's own rows open their pages.
- (void)open {
    UIViewController *owner = nil;
    for (UIResponder *r = self; r && !owner; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    }
    UIViewController *presenting = self.drawer ? owner.presentingViewController : nil;
    if (!presenting) {
        SGShowPage(owner, modSettingsPage());
        return;
    }
    [presenting dismissViewControllerAnimated:YES completion:^{
        UINavigationController *nav = (UINavigationController *)settingsListIn(presenting, UINavigationController.class);
        SGShowPage(nav.topViewController ?: presenting, modSettingsPage());
    }];
}

@end

// The tab bar's controller holds no stack itself; the selected tab's sits among its parent's children.
void SGOpenModSettings(UIView *source) {
    UIViewController *owner = nil;
    for (UIResponder *r = source; r && !owner; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    }
    UINavigationController *nav = nil;
    for (UIViewController *page = owner; page && !nav; page = page.parentViewController)
        nav = (UINavigationController *)settingsListIn(page, UINavigationController.class);
    SGShowPage(nav.topViewController ?: SGTopController(), modSettingsPage());
}

// At the end of the settings list, or above the first row of the drawer's, with the inset for it
// added again whenever Spotify resets the inset.
static void placeRow(UICollectionView *list, SGModSettingsRow *row) {
    SGAdoptFonts(list, row);
    CGFloat bottom = list.contentSize.height;
    row.hidden = !row.drawer && bottom <= 0;
    row.frame = CGRectMake(0, row.drawer ? -kRowHeight : bottom, list.bounds.size.width, kRowHeight);

    UIEdgeInsets inset = list.contentInset;
    NSValue *applied = objc_getAssociatedObject(list, &kInsetKey);
    if (applied && UIEdgeInsetsEqualToEdgeInsets(inset, applied.UIEdgeInsetsValue)) return;
    if (row.drawer) inset.top += kRowHeight;
    else inset.bottom += kRowHeight;
    objc_setAssociatedObject(list, &kInsetKey, [NSValue valueWithUIEdgeInsets:inset], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    list.contentInset = inset;
}

// Media quality, Playback, Account and most of the rest of settings are the same controller class
// as the list they were opened from, which is why the row turned up at the end of all of them.
// What is on the navigation stack is not that controller though: every page in the app is wrapped
// in a MusicAppPageHostingViewController (trees/settings notifications opened.txt), and Spotify
// pushes a settings sub page as a page of its own, leaving the list it came from on the stack
// underneath. So the settings list inside the lowest wrapper that holds one is the list the row
// belongs at the end of, and a controller with no stack to be found on keeps the row rather than
// losing it.
static BOOL isSettingsRoot(UIViewController *list) {
    for (UIViewController *page in list.navigationController.viewControllers) {
        UIViewController *found = settingsListIn(page, list.class);
        if (found) return found == list;
    }
    return YES;
}

%hook _TtC21Settings_PlatformImpl26SettingsListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    BOOL root = isSettingsRoot((UIViewController *)self);
    for (UIView *sub in ((UIViewController *)self).view.subviews) {
        if (![sub isKindOfClass:UICollectionView.class]) continue;
        SGModSettingsRow *row = objc_getAssociatedObject(sub, &kRowKey);
        // A page that laid itself out before it was on the stack looked like the list for as long
        // as that took; the row goes again as soon as it can be seen for what it is.
        if (!root && !row.drawer) {
            UICollectionView *list = (UICollectionView *)sub;
            NSValue *applied = objc_getAssociatedObject(list, &kInsetKey);
            objc_setAssociatedObject(list, &kInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [row untrack];
            [row removeFromSuperview];
            objc_setAssociatedObject(sub, &kRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UIEdgeInsets inset = list.contentInset;
            if (row && applied && inset.bottom == applied.UIEdgeInsetsValue.bottom) {
                inset.bottom -= kRowHeight;
                list.contentInset = inset;
            }
            continue;
        }
        if (row) continue;
        row = [[SGModSettingsRow alloc] initWithFrame:CGRectZero];
        [row trackForList:(UICollectionView *)sub];
        objc_setAssociatedObject(sub, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sub addSubview:row];
    }
}
%end

// The drawer's list (trees/test6.txt: SideDrawerListCollectionView under the profile header, Your
// plan its first cell) is one of several collection views on the page, so it is found by name, and
// its class is kept for the list's own layout below to know it by. Spotify 9.1.90 and 9.2.0 both
// hold two classes of that name (hashes 1D8CA7A9… and EC26843C…) and the drawer shows EC26843C…,
// which is looked up at launch so the list gets its row on its first layout, even before its
// controller's; the controller still records whichever one it holds.
static Class sg_drawerList;

// Spotify can take the list's subviews away and fill it again while keeping the list itself, so a
// row that has lost its place is put back rather than a second one made.
static void attachDrawerRow(UICollectionView *list) {
    SGModSettingsRow *row = objc_getAssociatedObject(list, &kRowKey);
    if (!row) {
        row = [[SGModSettingsRow alloc] initWithFrame:CGRectZero];
        row.drawer = YES;
        [row trackForList:list];
        objc_setAssociatedObject(list, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (row.superview != list) [list addSubview:row];
}

%hook _TtC23SideDrawer_ListPageImpl18ListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    static char listKey;
    UIView *root = ((UIViewController *)self).view;
    UICollectionView *list = (id)SGFindRemembered(root, &listKey, ^BOOL(UIView *v) {
        return [v isKindOfClass:UICollectionView.class] && SGClassNamed(v.class, @"SideDrawerListCollectionView");
    });
    if (!list) return;
    sg_drawerList = list.class;
    attachDrawerRow(list);
}
%end

// The lists lay out after their controllers and again whenever their content changes. The drawer's
// can fill after its controller laid out, so its row is made or put back there too. Either list's row
// that Spotify took away with the list's subviews is put back before it is placed.
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    BOOL drawer = sg_drawerList && [self isKindOfClass:sg_drawerList];
    if (!drawer && !isTrackedList(self)) return;
    if (drawer) attachDrawerRow(self);
    SGModSettingsRow *row = objc_getAssociatedObject(self, &kRowKey);
    if (!row) return;
    if (row.superview != self) [self addSubview:row];
    placeRow(self, row);
}
%end

%ctor {
    // A pending restart should not relabel the running layout.
    sg_activeLayout = [NSUserDefaults.standardUserDefaults integerForKey:SGRKeyHomeLayout];
    lastOptimized = SGOptimizedModeActive();
    for (NSString *name in @[NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
                             UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ refreshOptimizedMode(); });
        }];
    }
    SGWarmSigningProfile();
    sg_drawerList = SGFileprivateViewClass("_TtC23SideDrawer_ListPageImplP33_EC26843CE7F7B34D401C435D0D00839328SideDrawerListCollectionView", UICollectionView.class);
    %init;
    SGRequireClasses(@[@"_TtC21Settings_PlatformImpl26SettingsListViewController", @"_TtC23SideDrawer_ListPageImpl18ListViewController"]);
    SGRegisterPages();
    SGCheckSigningOnce();
}
