#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "About.h"
#import "App/Onboarding/Onboarding.h"
#import "App/Pages.h"
#import "Redesigned/ArtworkStudio/SGRArtworkStudio.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGFanart.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGArtistLogos.h"
#import "Shared/ArtistProfile/SGArtistProfileStore.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/Flags/Flags.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Lossless/LosslessQuality.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/WireGuard/SGWGCredentials.h"
#if SG_WIREGUARD
#import "Shared/WireGuard/SGWGCore.h"
#endif

// Every key of the mod's is under one prefix, so a reset is a sweep of the defaults with the stock
// marker of SGPrefs.h left behind; the hooks read them at launch, so it ends in a restart.
static void resetAll(void) {
    // Spotify's own settings that AutoMix and Lossless changed go back first, while the keys that hold them are there.
    SGAutoMixApply(NO);
    SGLosslessLowerQuality(NO);
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSUInteger removed = 0;
    for (NSString *key in [store persistentDomainForName:NSBundle.mainBundle.bundleIdentifier].allKeys) {
        if (![key hasPrefix:@"spotifyglass."]) continue;
        [store removeObjectForKey:key];
        removed++;
    }
    [store setBool:YES forKey:SGKeyStock];
    SGLog(@"reset: removed %lu keys", (unsigned long)removed);
    SGRestartSpotify();
}

static void confirmReset(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.reset.alert.title", @"Reset all settings?")
                                                                  message:SGL(@"settings.mod.reset.alert.message", @"This erases every Spotifix setting: each switch, your lyrics sources, flag overrides and the tab bar layout. Spotify settings that AutoMix and Lossless changed go back to what they were, and Spotify restarts as it came, with Spotifix doing nothing until you turn things on again. Keys saved in the Keychain stay. This cannot be undone, so export your settings first if you want them back.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.reset.action.reset_and_restart", @"Reset and restart") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { resetAll(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

// Reset all leaves the Keychain alone, so a key outlives a reset; this takes every item Spotifix keeps there,
// by each service's own name, and keeps the settings.
static void confirmClearKeychain(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.keychain.alert.title", @"Clear Keychain?")
#if SG_PERSONAL
                                                                  message:SGL(@"settings.mod.keychain.alert.personal", @"This removes saved service keys, login tokens and any connection profiles from earlier Spotifix builds. Other settings stay. This cannot be undone.")
#else
                                                                  message:SGL(@"settings.mod.keychain.alert.message", @"This removes what Spotifix saved in the Keychain: lyrics and translation keys, the fanart.tv key, the Deezer ARL, and the WireGuard profile and proxy credentials. WireGuard and proxy settings are cleared with them, and Spotify restarts if either connection is active. Your other settings stay. This cannot be undone.")
#endif
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.keychain.action.clear", @"Clear Keychain") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        // Every service is asked even after one refuses, so a locked Keychain leaves as little as possible behind.
        BOOL cleared = YES;
        cleared &= SGGeminiForgetKey();
        cleared &= SGClaudeForgetKey();
        cleared &= SGOpenAIForgetKeys();
        cleared &= SGDeepLForgetKey();
        cleared &= SGSpicyLyricsForgetKey();
        cleared &= SGDeezerForgetKey();
        cleared &= SGFanartSaveKey(nil);
        BOOL networkCleared = SGWGForgetAllCredentials();
        cleared &= networkCleared;
        BOOL restart = NO;
#if SG_WIREGUARD
        restart = networkCleared && SGWGActiveThisLaunch();
#endif
        // The translators' rows, their pages and the lyrics menu follow this notification, as their own
        // Remove does. The lyrics sources read their key at each ask; their rows and the lyrics view hear
        // the sources' own change, so the track playing is announced reloaded and builds its lines again.
        SGLyricsTranslationServiceSettingsChanged();
        NSString *playing = SGKaraokePlayingTrack();
        if (playing.length) [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDidReloadNotification object:playing];
        if (cleared) {
            SGLog(@"%@", @"reset: keychain cleared");
            if (restart) SGRestartSpotify();
            return;
        }
        SGLog(@"%@", @"reset: keychain not cleared, the Keychain refused a delete");
        UIAlertController *failed = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.keychain.failed.title", @"Keychain not cleared")
                                                                        message:SGL(@"settings.mod.keychain.failed.message", @"The Keychain could not remove every key, so some are still saved on this iPhone. Use Clear Keychain again.")
                                                                 preferredStyle:UIAlertControllerStyleAlert];
        [failed addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
            if (restart) SGRestartSpotify();
        }]];
        SGPresentDark(failed);
        [SGTopController() presentViewController:failed animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void showStorageAction(SGModPage *page, NSString *title) {
    [page revealRowTitled:title];
    SGShowPage(SGTopController(), page);
}

static NSString *artistLogoUsage(void) {
    NSUInteger count;
    uint64_t bytes;
    return SGArtistLogosUsage(&count, &bytes, NULL) ?
        [NSString stringWithFormat:SGL(@"settings.mod.storage.logos.usage", @"Artists: %lu · %@"), (unsigned long)count,
            [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]] :
        SGL(@"settings.artist.logo.unavailable", @"Custom logo storage is unavailable.");
}
static NSString *clearArtistLogos(void) {
    switch (SGArtistLogosRemoveAll(NULL)) {
        case SGArtistLogoClearNotCommitted: return SGL(@"settings.mod.storage.logos.failed", @"Custom logos were not removed. Your choices are unchanged.");
        case SGArtistLogoClearCleanupIncomplete: return SGL(@"settings.mod.storage.logos.incomplete", @"Your logo choices were removed, but some files remain. Use Remove all again to finish.");
        case SGArtistLogoClearComplete: return SGL(@"settings.mod.storage.logos.complete", @"All custom artist logos were removed.");
    }
}
static SGModRow *artistLogoStorage(void) {
    NSString *title = SGL(@"settings.mod.storage.logos", @"Custom artist logos");
    __block NSString *size;
    __block NSUInteger measurement = 0;
    void (^measure)(void) = ^{
        NSUInteger generation = ++measurement;
        size = SGL(@"settings.artwork_clear.calculating", @"Calculating…");
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSString *value = artistLogoUsage();
            dispatch_async(dispatch_get_main_queue(), ^{ if (measurement == generation) size = value; });
        });
    };
    return SGStatActionRow(title, nil, ^NSString *{ if (!size) measure(); return size; }, ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:SGL(@"settings.mod.storage.logos.confirm", @"Remove every custom artist logo? Artists go back to their automatic logo or name. This cannot be undone.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.storage.covers.remove", @"Remove all")
            style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    NSString *message = clearArtistLogos();
                    dispatch_async(dispatch_get_main_queue(), ^{
                        measure();
                        SGPresentInformation(SGTopController(), title, message);
                    });
                });
            }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
}

static SGModRow *artistProfileStorage(void) {
    NSString *title = SGL(@"settings.mod.storage.profiles", @"Custom artist photos and videos");
    NSString *unavailable = SGL(@"settings.mod.storage.profiles.unavailable", @"Artist artwork is unavailable for this account.");
    __block SGAccountScope *measured;
    __block NSString *size;
    return SGStatActionRow(title, nil, ^NSString *{
        SGAccountScope *scope = SGAccountScope.current;
        if (!scope) return unavailable;
        if (measured != scope) {
            measured = scope;
            size = SGL(@"settings.artwork_clear.calculating", @"Calculating…");
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                NSUInteger count;
                uint64_t bytes;
                NSString *value = SGArtistProfileUsage(scope, &count, &bytes) ?
                    [NSString stringWithFormat:SGL(@"settings.mod.storage.logos.usage", @"Artists: %lu · %@"), (unsigned long)count,
                        [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]] : unavailable;
                dispatch_async(dispatch_get_main_queue(), ^{ if (measured == scope) size = value; });
            });
        }
        return size;
    }, ^{
        SGAccountScope *scope = SGAccountScope.current;
        if (!scope || scope != measured) { SGPresentInformation(SGTopController(), title, unavailable); return; }
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:SGL(@"settings.mod.storage.profiles.confirm", @"Remove all custom artist photos and videos for this account on this device?")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.storage.covers.remove", @"Remove all")
            style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    SGProfileClearResult status = SGArtistProfilesClear(scope);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        measured = nil;
                        if (scope != SGAccountScope.current) return;
                        NSString *message = status == SGProfileClearComplete ?
                            SGL(@"settings.mod.storage.profiles.complete", @"Custom artist photos and videos removed.") :
                            status == SGProfileClearIncomplete ?
                            SGL(@"settings.mod.storage.profiles.incomplete", @"Some files remain. Use Remove all again to finish cleanup.") : unavailable;
                        SGPresentInformation(SGTopController(), title, message);
                    });
                });
            }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
}

SGModPage *SGStoragePage(void) {
    NSString *title = SGL(@"settings.mod.storage.covers", @"Custom album covers");
    __block NSString *size;
    __block NSUInteger measurement = 0;
    void (^measure)(void) = ^{
        size = SGL(@"settings.artwork_clear.calculating", @"Calculating…");
        NSUInteger generation = ++measurement;
        SGAlbumCoverUsage(^(NSUInteger count, uint64_t bytes, NSError *error) {
            if (generation != measurement) return;
            size = error.localizedDescription ?: [NSString stringWithFormat:SGL(@"settings.mod.storage.covers.usage", @"Albums: %lu (%@)"), (unsigned long)count,
                [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]];
        });
    };
    SGModRow *covers = SGStatActionRow(title, nil, ^NSString *{
        if (!size) measure();
        return size;
    }, ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:SGL(@"settings.mod.storage.covers.confirm", @"Remove every album cover you chose, selected editions included? Albums go back to their automatic artwork. This cannot be undone.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.storage.covers.remove", @"Remove all") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            NSError *error;
            if (!SGAlbumCoverRemoveAll(&error)) SGPresentInformation(SGTopController(), title, error.localizedDescription);
            measure();
        }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
    SGModRow *cacheLimit = SGSwitchRow(SGL(@"settings.mod.storage.limit", @"Show cache size limit"), SGRestartNote, SGKeyShowCacheLimit);
    SGModRow *storage = SGActionRow(SGL(@"settings.mod.storage.open", @"Open Spotify storage settings"), nil, ^{
        SGOpenSpotifyURI([NSURL URLWithString:@"spotify:config:storage"]);
    });
    storage.searchIdentifier = @"action.spotifyStorage";
    SGModRow *lyrics = SGDeleteSavedLyricsRow(^{
        showStorageAction((SGModPage *)SGLyricsSettingsPage(), SGL(@"settings.lyrics.offline.delete", @"Delete saved lyrics"));
    });
    NSString *erase = SGL(@"settings.stats.action.erase", @"Erase listening history");
    SGModRow *history = SGActionRow(erase, nil, ^{
        showStorageAction((SGModPage *)SGListeningStatsPage(), erase);
    });
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.mod.storage.title", @"Storage") intro:nil sections:@[
        SGNotedSection(@"Spotify", @[cacheLimit, storage],
            SGL(@"settings.mod.storage.footer", @"Spotify trims its cache to the size you choose and keeps your downloads. With a small cache, Pixie may need to download a streamed track before exporting it.")),
        SGSection(@"Spotifix", @[SGSearchIdentified(SGArtworkCacheRow(), @"action.artwork.clear"), covers,
            SGPageRow(SGL(@"studio.folder_covers", @"Custom folder covers"), ^{ return SGRFolderCoverManager(); }),
            artistLogoStorage(), artistProfileStorage(), lyrics,
            SGSavedTranslationsRow(), SGSearchIdentified(history, @"action.stats.history")]),
    ] footer:nil];
}

#pragma mark - About's header

// The top of About: the logo, the name set wide and the version in plain words, straight on the page with no card
// behind them (Core/SGBrand.h has the rules), at the sizes the other headers use: the name at 25, the line at the
// status size. One stop for VoiceOver, which reads the name and then the version.
@interface SGAboutHeader : UIView
- (instancetype)initWithBuild:(NSString *)build;
// Places the three for a table this wide whose cards start `inset` in, and answers the height they take. Asked at
// every layout pass, it measures again only for another width, inset or text size.
- (CGFloat)layoutForWidth:(CGFloat)width inset:(CGFloat)inset;
@end

@implementation SGAboutHeader {
    UIImageView *_logo;
    UILabel *_name, *_build;
    // The height last laid out, and what it was laid out for.
    CGFloat _fitHeight, _fitWidth, _fitInset;
    UIFont *_fitFont;
}

- (instancetype)initWithBuild:(NSString *)build {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _logo = [[UIImageView alloc] initWithImage:SGBrandLogo(64)];
    _logo.accessibilityLabel = @"Spotifix";
    [self addSubview:_logo];
    _name = [UILabel new];
    _name.text = @"Spotifix";
    _name.textColor = UIColor.whiteColor;
    // It grows with the text size, and shrinks rather than lose its end on a narrow screen.
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumScaleFactor = 0.6;
    [self addSubview:_name];
    _build = [UILabel new];
    _build.text = build;
    _build.textColor = SGQuietText();
    _build.numberOfLines = 0;
    [self addSubview:_build];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = [NSString stringWithFormat:@"Spotifix. %@", build];
    self.accessibilityTraits = UIAccessibilityTraitStaticText | UIAccessibilityTraitHeader;
    return self;
}

- (CGFloat)layoutForWidth:(CGFloat)width inset:(CGFloat)inset {
    // The title's font is made again at another text size, and once Spotify's typeface is there: with the width and
    // the inset, everything the layout depends on. A table lays out at every frame of a scroll.
    UIFont *title = SGTitleFont();
    if (_fitHeight > 0 && _fitWidth == width && _fitInset == inset && _fitFont == title) return _fitHeight;
    _name.font = SGBrandDisplayFont(25, UIFontTextStyleTitle2);
    _build.font = SGStatusFont();
    const CGFloat top = 12, bottom = 10, gap = 12, textGap = 3;
    CGSize logo = _logo.image.size;
    CGFloat lead = logo.width > 0 ? logo.width + gap : 0;
    CGFloat textWidth = MAX(0, width - 2 * inset - lead);
    CGFloat nameHeight = ceil(_name.font.lineHeight);
    CGFloat buildHeight = ceil([_build sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    CGFloat textHeight = nameHeight + textGap + buildHeight;
    CGFloat height = MAX(logo.height, textHeight);
    // The words centered beside the logo; once larger text makes them the taller, the logo keeps to the name's line.
    CGFloat textY = top + (height - textHeight) / 2;
    CGFloat logoY = textHeight > logo.height ? top + MAX(0, (nameHeight - logo.height) / 2) : top;
    BOOL rightToLeft = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _logo.frame = CGRectMake(rightToLeft ? width - inset - logo.width : inset, logoY, logo.width, logo.height);
    CGFloat textX = rightToLeft ? inset : inset + lead;
    _name.frame = CGRectMake(textX, textY, textWidth, nameHeight);
    _build.frame = CGRectMake(textX, textY + nameHeight + textGap, textWidth, buildHeight);
    _fitHeight = top + height + bottom;
    _fitWidth = width;
    _fitInset = inset;
    _fitFont = title;
    return _fitHeight;
}
@end

// About, with that header over its rows; laid out the way Appearance lays out its own (App/Appearance/Studio.m).
@interface SGAboutModPage : SGModPage
@property (nonatomic, copy) NSString *build;
@end

@implementation SGAboutModPage {
    SGAboutHeader *_header;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _header = [[SGAboutHeader alloc] initWithBuild:self.build];
    self.tableView.tableHeaderView = _header;
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    UITableView *table = self.tableView;
    CGFloat width = table.bounds.size.width;
    if (width <= 0) return;
    CGFloat height = [_header layoutForWidth:width inset:MAX(16, table.layoutMargins.left)];
    if (CGSizeEqualToSize(_header.bounds.size, CGSizeMake(width, height))) return;
    _header.frame = CGRectMake(0, 0, width, height);
    table.tableHeaderView = _header;
}
@end

// Spotifix's own: which build this is and what it runs on, the tour and the licenses, and the storage
// the mod keeps. It checks nothing upstream while SGUpdateURL is nil: the fork moves when its owner says, not with
// every release of Retrine's, and the Updates row comes back only with a URL.
UIViewController *SGAboutPage(void) {
    NSString *spotify = SGSpotifyVersion();
    if ([SGSpotifyLikelyWorksVersions containsObject:spotify]) spotify = [spotify stringByAppendingString:SGL(@"settings.mod.spotify_version.likely_works", @", likely works")];
    else if (![SGSpotifySupportedVersions containsObject:spotify]) spotify = [NSString stringWithFormat:SGL(@"settings.mod.spotify_version.made_for", @"%@, made for %@"), spotify, SGSpotifyMadeFor];
    NSMutableArray<SGModRow *> *links = [NSMutableArray array];
    if (SGRepoURL) [links addObject:SGWithSymbol(SGLinkRow(@"GitHub", nil, SGRepoURL), @"chevron.left.forwardslash.chevron.right")];
    [links addObjectsFromArray:@[
        SGWithSymbol(SGPageRow(SGL(@"settings.mod.licenses.title", @"Licenses"), ^UIViewController *{ return SGLicensesPage(); }), @"doc.text"),
        SGWithSymbol(SGActionRow(SGL(@"settings.mod.tour.title", @"Welcome tour"), nil, ^{ SGShowOnboarding(); }), @"map"),
    ]];
    if (SGWhatsNewChanges().count) [links insertObject:SGWithSymbol(SGActionRow(SGL(@"settings.mod.whats_new.title", @"What's new"), nil, ^{ SGShowWhatsNew(); }), @"sparkles") atIndex:links.count - 1];
    // The version is the header's line; the card under it starts with what Spotify it runs on.
    NSMutableArray<SGModRow *> *build = [NSMutableArray arrayWithObject:SGStatRow(@"Spotify", ^NSString *{ return spotify; })];
    if (SGUpdateURL) {
        // The row reads out where the build stands and opens the changelog of everything newer than it.
        SGModRow *updates = SGPageRow(SGL(@"settings.mod.updates.title", @"Updates"), ^UIViewController *{ return SGUpdatePage(); });
        updates.value = ^NSString *{ return SGUpdateStatus(); };
        updates.searchIdentifier = @"page.mod.updates";
        [build insertObject:updates atIndex:0];
    }
    SGModRow *signedUntil = SGSigningExpiryRow();
    if (signedUntil) [build addObject:signedUntil];
    SGAboutModPage *page = [[SGAboutModPage alloc] initWithTitle:SGL(@"settings.mod.about.title", @"About") intro:nil sections:@[
        SGSection(nil, build),
        SGSection(nil, links),
        SGSection(nil, @[SGSearchIdentified(SGPageRow(SGL(@"settings.mod.storage.title", @"Storage"), ^UIViewController *{ return SGStoragePage(); }), @"page.mod.storage")]),
    ] footer:nil];
    // The header says the version, once: no row under it repeats it, and Spotify's has its own row with its qualifier.
    page.build = [NSString stringWithFormat:SGL(@"settings.mod.about.header.version", @"Version %@"), @(SG_VERSION)];
    return page;
}

// The settings out and back in, a report for a bug, and the two ways to start over.
UIViewController *SGBackupPage(void) {
    __block __weak SGModPage *owner = nil;
    SGModRow *capture = SGOptionRow(SGL(@"settings.mod.capture.title", @"Offer bug reports after captures"),
        SGL(@"settings.mod.capture.subtitle", @"Turn on to preview a report after a screenshot or screen recording. Nothing is shared until you choose."),
        SGKeyCaptureReport);
    capture.changed = ^(BOOL on) { SGRefreshCaptureReport(); };
    SGModRow *reset = SGWithSymbol(SGActionRow(SGL(@"settings.mod.reset.title", @"Reset all settings"), nil, ^{ confirmReset(); }), @"trash");
    reset.color = SGRed();
    // Reset all removes the settings; the keys live in the Keychain, which it leaves alone, so this takes them.
    SGModRow *clearKeys = SGWithSymbol(SGActionRow(SGL(@"settings.mod.keychain.title", @"Clear Keychain"), nil, ^{ confirmClearKeychain(); }), @"key");
    clearKeys.color = SGRed();
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.mod.backup.title", @"Backup & reset") intro:nil sections:@[
        SGSection(nil, @[
            SGWithSymbol(SGActionRow(SGL(@"settings.mod.export_settings.title", @"Export settings"), nil, ^{ SGExportSettings(); }), @"square.and.arrow.up"),
            SGWithSymbol(SGActionRow(SGL(@"settings.mod.import_settings.title", @"Import settings"), nil, ^{ SGImportSettings(owner); }), @"square.and.arrow.down"),
        ]),
        SGSection(SGL(@"settings.mod.support", @"Support & diagnostics"), @[
            SGWithSymbol(capture, @"camera.viewfinder"),
            SGWithSymbol(SGActionRow(SGL(@"settings.mod.share_diagnostics.title", @"Share diagnostics"), SGL(@"settings.mod.share_diagnostics.subtitle", @"For a bug report: versions, ad counts, this launch's log and Spotify's config. Song names can show."),
                                   ^{ SGShareDiagnostics(owner); }), @"stethoscope"),
            SGWithNew(SGWithSymbol(SGPageRow(SGL(@"settings.mod.report.title", @"Report a problem"), ^UIViewController *{ return SGReportListPage(); }), @"exclamationmark.bubble"), @"reportProblem"),
        ]),
        SGSection(nil, @[clearKeys, reset]),
    ] footer:nil];
    owner = page;
    return page;
}
