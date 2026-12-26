// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGShaderPort.h"
#import "SGPortPerformance.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"

static NSString *spotSubtitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"clover.settings.player_note", @"Draws over the player background");
        case SGShaderPortSpotTabBar: return SGL(@"settings.tabbar.shader.subtitle", @"Works independently of Enable Clover and the bar fade.");
        case SGShaderPortSpotLyrics: return SGL(@"clover.settings.lyrics_note", @"Styles lyrics or their background in the player, full screen and landscape");
        case SGShaderPortSpotLockScreen: return SGL(@"clover.settings.lock_note", @"Replaces Lock Screen artwork and lyrics until turned off");
    }
    return nil;
}

static NSString *spotTitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"settings.player.title", @"Player");
        case SGShaderPortSpotLyrics: return SGL(@"settings.clover.full_lyrics", @"Full-screen lyrics");
        case SGShaderPortSpotLockScreen: return SGL(@"settings.clover.lock_screen", @"Lock Screen");
        case SGShaderPortSpotTabBar: return SGL(@"settings.clover.tab_bar", @"Tab bar");
    }
}

@interface SGSceneParameters : SGModPage
@end

@implementation SGSceneParameters
- (void)sceneChanged:(NSNotification *)note { [self refreshVisibility]; }
@end

static NSString *parameterLabel(SGPortShader *shader, SGPortShaderParam *param) {
    if (!shader.bundledTabEffect) return param.label;
    NSString *key = param.identifier;
    if ([key isEqual:@"light"]) return SGL(@"settings.clover.tab_glow", @"Glow");
    if ([key isEqual:@"speed"]) return SGL(@"settings.clover.tab_speed", @"Drift speed");
    if ([key isEqual:@"halo"]) return SGL(@"settings.clover.tab_halo", @"Orbit color");
    if ([key isEqual:@"jump"]) return SGL(@"settings.clover.tab_bounce", @"Bounce");
    if ([key isEqual:@"response"]) return SGL(@"settings.clover.tab_beat", @"Beat response");
    if ([key isEqual:@"width"]) return SGL(@"settings.clover.tab_width", @"Beam width");
    if ([key isEqual:@"height"]) return SGL(@"settings.clover.tab_height", @"Wave height");
    if ([key isEqual:@"tint"]) return SGL(@"settings.clover.tab_tint", @"Color");
    return param.label;
}

static void fillParameters(SGShaderPortSpot spot, SGSceneParameters *page) {
    SGPortShader *shader = SGShaderPortPick(spot);
    NSMutableArray *rows = [NSMutableArray array];
    if (shader.usesSceneVideo) {
        if (shader.bundledSceneVideo) {
            NSString *key = SGPortSceneVideoPreference(shader);
            SGModRow *movie = SGBlockSwitchRow(SGL(@"settings.clover.bundled_video", @"Use included video"),
                SGL(@"settings.clover.bundled_hint", @"Loops silently offline. Turn off to use the original animation."),
                ^BOOL { return SGEnabled(key); }, ^(BOOL on) {
                    SGSetEnabled(key, on);
                    [NSNotificationCenter.defaultCenter postNotificationName:SGPortSceneVideoChanged object:shader];
                });
            movie.visible = ^BOOL { return !SGPortSceneVideoURL(shader); };
            [rows addObject:movie];
        }
        [rows addObject:SGActionRow(SGL(@"settings.clover.video", @"Choose scene video"),
            SGL(@"settings.clover.video_hint", @"Loop a silent clip from Files, up to 30 seconds. It stays on this device."),
            ^{ SGPortChooseSceneVideo(shader); })];
        SGModRow *remove = SGActionRow(SGL(@"settings.clover.video_remove", @"Remove scene video"), nil, ^{
            SGPortRemoveSceneVideo(shader);
        });
        remove.visible = ^BOOL { return SGPortSceneVideoURL(shader) != nil; };
        [rows addObject:remove];
    }
    for (SGPortShaderParam *p in shader.params) {
        NSString *label = parameterLabel(shader, p);
        void (^change)(double) = ^(double value) {
            if (p.value == (float)value) return;
            p.value = value;
            [NSUserDefaults.standardUserDefaults setDouble:value forKey:p.preference];
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(spot)];
        };
        SGModRow *row = nil;
        if (p.color) {
            row = SGStatActionRow(label, nil, ^{ return [NSString stringWithFormat:@"#%06X",(unsigned)p.value]; }, ^{
                SGPickColor(label,p.value,^(NSInteger rgb) { change(rgb); });
            });
            row.swatch = ^{ return SGColorRGB(p.value); };
        } else if (p.toggle || p.options.count) {
            NSArray *choices = p.toggle ? @[SGL(@"common.off", @"Off"),SGL(@"common.on", @"On")] : p.options;
            row = SGMenuRow(label,choices,^{
                return choices[MIN((NSUInteger)MAX(0,p.value),choices.count-1)];
            },^(NSInteger index) { change(index); });
        } else if (p.maximum > p.minimum && p.step > 0) {
            row = SGSliderRow(label,nil,p.minimum,p.maximum,p.step,^{ return (double)p.value; },change,
                ^(double value) { return [NSString stringWithFormat:@"%.4g",value]; });
        }
        if (row) [rows addObject:row];
    }
    if (spot == SGShaderPortSpotLyrics && [shader.identifier hasPrefix:@"workshop:spotifix.lyrics."]) {
        // Reuse the Lyrics preference so both screens always agree on estimates.
        [rows addObject:SGLyricsWordTimingRow()];
    }
    if (rows.count) {
        [rows addObject:SGActionRow(SGL(@"settings.clover.reset", @"Reset to defaults"),nil,^{
            if (shader.bundledSceneVideo && !SGEnabled(SGPortSceneVideoPreference(shader))) {
                SGSetEnabled(SGPortSceneVideoPreference(shader), YES);
                [NSNotificationCenter.defaultCenter postNotificationName:SGPortSceneVideoChanged object:shader];
            }
            for (SGPortShaderParam *p in shader.params) {
                [NSUserDefaults.standardUserDefaults removeObjectForKey:p.preference];
                p.value = p.initial;
            }
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(spot)];
        })];
    }
    NSString *title = shader.name ?: spotTitle(spot);
    NSString *intro = rows.count ? nil : SGL(@"settings.clover.adjust_hint", @"Select a shader with adjustable parameters first.");
    NSArray *sections = rows.count ? @[SGSection(nil,rows)] : @[];
    page.title = title;
    [page updateIntro:intro sections:sections];
    if (shader.usesSceneVideo)
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(sceneChanged:) name:SGPortSceneVideoChanged object:shader];
}

static UIViewController *parameters(SGShaderPortSpot spot) {
    SGSceneParameters *page = [[SGSceneParameters alloc] initWithTitle:spotTitle(spot) intro:nil sections:@[] footer:nil];
    __weak SGSceneParameters *pending = page;
    SGShaderPortWhenReady(^{
        SGSceneParameters *current = pending;
        if (current) fillParameters(spot, current);
    });
    return page;
}

static NSString *failureHint(SGPortShader *shader) {
    if (!shader.canRetry) return shader.problem;
    NSString *reason = [shader.problem componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet].firstObject;
    return [NSString stringWithFormat:@"%@\n%@", reason, SGL(@"settings.clover.retry", @"Tap to retry.")];
}

// Preparation can finish after the table has drawn the checkmark.
@interface SGCloverPicker : SGModPage
@property (nonatomic, strong) NSMapTable<SGPortShader *, SGModRow *> *effectRows;
@end
@implementation SGCloverPicker
- (void)viewDidLoad {
    [super viewDidLoad];
    [self loadPosters];
}

- (void)loadPosters {
    // Only an open picker needs thumbnails. Decode away from playback and
    // update the table once, keeping the same tile size while loading.
    NSMutableDictionary<NSURL *, SGModRow *> *posters = [NSMutableDictionary dictionary];
    for (SGPortShader *shader in self.effectRows.keyEnumerator)
        if (shader.cinemaPoster) posters[shader.cinemaPoster] = [self.effectRows objectForKey:shader];
    if (!posters.count) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableDictionary *tiles = [NSMutableDictionary dictionary];
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.scale = 3;
        CGFloat side = SGTileSide;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format];
        for (NSURL *url in posters) @autoreleasepool {
            if (!weakSelf) return;
            UIImage *photo = [UIImage imageWithContentsOfFile:url.path];
            if (!photo) continue;
            tiles[url] = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                CGRect rect = CGRectMake(side/8, 0, side*.75, side);
                [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:4] addClip];
                [photo drawInRect:rect];
            }];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!weakSelf) return;
            for (NSURL *url in tiles) posters[url].tileImage = tiles[url];
            [weakSelf.tableView reloadData];
        });
    });
}

- (void)videoChanged:(NSNotification *)note {
    if (self.viewIfLoaded.window) [self refreshVisibility];
}

- (void)powerChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.viewIfLoaded.window) [self refreshVisibility];
    });
}

- (void)renderFailed:(NSNotification *)note {
    SGModRow *row = [self.effectRows objectForKey:note.object];
    if (!row) return;
    row.subtitle = failureHint(note.object);
    if (!self.viewIfLoaded.window) return;
    [self refreshVisibility];
    [self.tableView reloadData];
}
@end

static void fillPicker(SGShaderPortSpot spot, SGCloverPicker *page) {
    // SGModPage's readValues updates value labels, not checked accessories.
    __weak SGModPage *picker = page;
    void (^select)(SGPortShader *) = ^(SGPortShader *shader) {
        SGShaderPortSetPick(spot, shader.identifier);
        [UIView performWithoutAnimation:^{ [picker refreshVisibility]; [picker.tableView reloadData]; }];
    };
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    SGModRow *paused = SGActionRow(SGL(@"settings.clover.paused", @"Clover is paused"),
        SGL(@"settings.clover.resume", @"Effects resume when Low Power Mode is off and your device is cool."), nil);
    paused.visible = ^BOOL { return SGCloverPaused(); };
    [rows addObject:paused];
    SGModRow *off = SGActionRow(SGL(@"common.off", @"Off"), nil, ^{
        select(nil);
    });
    off.checked = ^{
        return [SGShaderPortPickIdentifier(spot) isEqualToString:@"off"];
    };
    [rows addObject:off];
    NSMapTable *effectRows = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableDictionary<NSString *, NSMutableArray *> *groups = [NSMutableDictionary dictionary];
    NSMutableArray *imports = [NSMutableArray array];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.spot != spot) continue;
        BOOL builtin = [shader.identifier hasPrefix:@"builtin:"];
        NSString *subtitle = [shader.name isEqual:shader.film] ? nil : shader.film;
        if ([shader.identifier isEqual:@"builtin:match"])
            subtitle = SGL(@"settings.clover.match_note", @"Follow your Player scene or use its collection’s lyric card.");
        else if ([shader.identifier isEqual:@"album:Sleeve"])
            subtitle = SGL(@"settings.clover.sleeve_detail", @"A film strip drawn from the album cover.");
        else if ([shader.identifier hasPrefix:@"album:"] || (shader.lockStyle[@"album"] && !shader.film)) subtitle = nil;
        else if (shader.bundledTabEffect) {
            if ([shader.identifier isEqual:@"spotifix.tab.metaballs"])
                subtitle = SGL(@"settings.clover.metaballs_note", @"Pools of album color drift together around the tabs.");
            else if ([shader.identifier isEqual:@"spotifix.tab.ripple"])
                subtitle = SGL(@"settings.clover.ripple_note", @"Rings spread from the music and the tab you select.");
            else if ([shader.identifier isEqual:@"spotifix.tab.sheen"])
                subtitle = SGL(@"settings.clover.sheen_note", @"A streak of light sweeps across the glass.");
            else if ([shader.identifier isEqual:@"spotifix.tab.waveform"])
                subtitle = SGL(@"settings.clover.waveform_note", @"A thin line traces the music across the tabs.");
            else if ([shader.identifier isEqual:@"spotifix.tab.orbit"])
                subtitle = SGL(@"settings.clover.orbit_note", @"A little cat follows your tabs and naps when you pause.");
            else if ([shader.identifier isEqual:@"spotifix.tab.city"])
                subtitle = SGL(@"settings.clover.tab_city_note", @"Bass lights up the traffic behind rain-streaked glass.");
            else if ([shader.identifier isEqual:@"spotifix.tab.periapsis"])
                subtitle = SGL(@"settings.clover.tab_periapsis_note", @"The beat shifts the sunlit crescent of a moon.");
            else if ([shader.identifier isEqual:@"spotifix.tab.rain"])
                subtitle = SGL(@"settings.clover.tab_rain_note", @"Code lights up on the beat in colors from the cover.");
            else if ([shader.identifier isEqual:@"spotifix.tab.aurora"])
                subtitle = SGL(@"settings.clover.tab_aurora_note", @"Bass lifts a curtain of light beyond the frost.");
            else if ([shader.identifier isEqual:@"spotifix.tab.route66"])
                subtitle = SGL(@"settings.clover.tab_route66_note", @"Steer into a sunset tinted by the album cover.");
            else if ([shader.identifier isEqual:@"spotifix.tab.spotlight"])
                subtitle = SGL(@"settings.clover.tab_spotlight_note", @"The beat brightens the projector as the film advances.");
            else if ([shader.identifier isEqual:@"spotifix.tab.echo"])
                subtitle = SGL(@"settings.clover.tab_echo_note", @"Rings of album color pulse out from your music.");
            else if ([shader.identifier isEqual:@"spotifix.tab.leak"])
                subtitle = SGL(@"settings.clover.tab_leak_note", @"Bass widens the light and high notes catch the glass.");
        }
        else if ([shader.identifier isEqual:@"workshop:spotifix.lyrics.trace"])
            subtitle = SGL(@"settings.clover.trace_note", @"Fine lines follow the live waveform.");
        else if ([shader.identifier isEqual:@"workshop:spotifix.lyrics.levels"])
            subtitle = SGL(@"settings.clover.levels_note", @"A segmented meter for each frequency band.");
        else if ([shader.identifier isEqual:@"workshop:spotifix.lyrics.iris"])
            subtitle = SGL(@"settings.clover.iris_note", @"A ring of frequencies that opens with the bass.");
        else if (builtin) subtitle = SGL(@"settings.clover.included", @"Included with Clover");
        else if (shader.lockStyle && !shader.film) subtitle = SGL(@"settings.clover.card", @"Synced lyrics card");
        SGModRow *row = SGActionRow(shader.name, shader.problem ? failureHint(shader) : subtitle, nil);
        if (shader.cinemaPoster) row.symbol = @"film";
        __weak SGModRow *weakRow = row;
        row.action = ^{
            if (shader.canRetry) {
                shader.problem = nil;
                shader.canRetry = NO;
                weakRow.subtitle = subtitle;
            }
            select(shader);
        };
        row.checked = ^BOOL {
            return !shader.problem && [SGShaderPortPickIdentifier(spot) isEqualToString:shader.identifier];
        };
        if (shader.problem && !shader.canRetry) { row.color = UIColor.secondaryLabelColor; row.action = nil; }
        [effectRows setObject:row forKey:shader];
        NSMutableArray *section = rows;
        if (!builtin) {
            section = imports;
            if (shader.collection.length) {
                if (!groups[shader.collection]) groups[shader.collection] = [NSMutableArray array];
                section = groups[shader.collection];
            }
        }
        [section addObject:row];
        if (shader.usesSceneVideo && !shader.problem) {
            // Included clips play automatically. Keep the personal picker in Adjust effect.
            if (shader.bundledSceneVideo) continue;
            NSString *hint = [shader.manifest[@"danceRig"] isEqual:@YES]
                ? SGL(@"settings.clover.dance", @"The dancers move with the music. Add a video only if you want to replace the animation.")
                : SGL(@"settings.clover.video_hint", @"Loop a silent clip from Files, up to 30 seconds. It stays on this device.");
            SGModRow *choose = SGActionRow(SGL(@"settings.clover.video", @"Choose scene video"), hint,
                ^{ SGPortChooseSceneVideo(shader); });
            choose.visible = ^BOOL { return SGShaderPortPick(spot) == shader && !SGPortSceneVideoURL(shader); };
            SGModRow *clip = SGPageRow(SGL(@"settings.clover.attached", @"Scene video added"), ^{ return parameters(spot); });
            clip.subtitle = SGL(@"settings.clover.clip_note", @"Loops silently during playback. Reduce Motion keeps the still.");
            clip.visible = ^BOOL { return SGShaderPortPick(spot) == shader && SGPortSceneVideoURL(shader) != nil; };
            [section addObjectsFromArray:@[choose, clip]];
        }
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (spot == SGShaderPortSpotLockScreen) {
        SGModRow *dim = SGOptionRow(SGL(@"settings.lockscreen.dim_artwork.title", @"Dim the whole artwork"),
            SGL(@"settings.lockscreen.dim_artwork.subtitle", @"Blurs and darkens the whole artwork, moving artwork included, and floats the lyrics over it instead of shading only around them."), SGKeyLockScreenDimArtwork);
        dim.changed = ^(BOOL on) { SGShaderPortChanged(); };
        [sections addObject:SGSection(nil, @[dim])];
        dim.visible = ^BOOL { return !SGShaderPortLockPick().cinemaCard && !SGPortUsesWebLayout(SGShaderPortLockPick()); };
        SGModRow *motion = SGBlockSwitchRow(SGL(@"settings.clover.card_motion", @"Animate cards"),
            SGL(@"settings.clover.card_motion_detail", @"Play a silent loop on the Lock Screen. Turn off for still artwork."),
            ^BOOL { return SGEnabled(SGKeyShaderPortCardMotion); }, ^(BOOL on) {
                SGSetEnabled(SGKeyShaderPortCardMotion, on);
                [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(SGShaderPortSpotLockScreen)];
            });
        motion.visible = ^BOOL {
            return (SGShaderPortLockPick().cinemaCard || SGPortUsesWebLayout(SGShaderPortLockPick()));
        };
        SGModRow *trace = SGBlockSwitchRow(SGL(@"settings.clover.card_trace", @"Trace lyrics (experimental)"),
            SGL(@"settings.clover.card_trace_detail", @"Highlight timed words on animated cards. iOS may start the lyrics late."),
            ^BOOL { return SGFlag(SGKeyShaderPortCardTrace, NO); }, ^(BOOL on) {
                SGSetEnabled(SGKeyShaderPortCardTrace, on);
                [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(SGShaderPortSpotLockScreen)];
            });
        trace.visible = ^BOOL {
            return (SGShaderPortLockPick().cinemaCard || SGPortUsesWebLayout(SGShaderPortLockPick())) && SGEnabled(SGKeyShaderPortCardMotion);
        };
        [sections addObject:SGSection(nil, @[motion, trace])];
        SGModRow *web = SGBlockSwitchRow(SGL(@"settings.clover.web_layout", @"Use original design"), nil, ^BOOL{
            return SGPortUsesWebLayout(SGShaderPortPick(spot));
        }, ^(BOOL on) {
            NSString *key = SGShaderPortPick(spot).webLayoutPreference;
            if (!key.length) return;
            SGSetEnabled(key, on);
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(SGShaderPortSpotLockScreen)];
        });
        web.visible = ^BOOL { return SGShaderPortPick(spot).webLayoutPreference.length > 0; };
        [sections addObject:SGNotedSection(nil, @[web], SGL(@"settings.clover.web_layout_note",
            @"Clover uses a simplified native layout by default. Showing the imported design with WebKit can use more battery."))];
    } else {
        SGModRow *adjust = SGPageRow(SGL(@"clover.settings.adjust", @"Adjust selected shader"), ^{ return parameters(spot); });
        if (spot == SGShaderPortSpotTabBar)
            adjust.visible = ^BOOL { return SGShaderPortPick(spot).params.count > 0; };
        adjust.value = ^{ return SGShaderPortPickName(spot); };
        [sections addObject:SGSection(nil, @[adjust])];
    }
    [sections addObject:SGSection(nil, rows)];
    for (NSString *folder in [groups.allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)])
        [sections addObject:SGSection(SGShaderPortCollectionTitle(folder), groups[folder])];
    if (imports.count) [sections addObject:SGSection(SGL(@"settings.clover.imported", @"Imported"), imports)];
    page.effectRows = effectRows;
    [page updateIntro:nil sections:sections];
    if (page.isViewLoaded) [page loadPosters];
}

static UIViewController *pickPage(SGShaderPortSpot spot) {
    NSString *footer = spot == SGShaderPortSpotLockScreen
        ? SGL(@"settings.clover.lock_note", @"Keep Spotify open while Prism prepares its first loop. Lyric cards update as the song plays.")
        : SGL(@"settings.clover.background", @"Choose Off to use your usual background.");
    if (spot == SGShaderPortSpotTabBar) footer = SGL(@"settings.clover.bar_note", @"Tap an effect to preview it for four seconds. It moves during playback and when you tap a tab. Reduce Motion and Reduce Transparency hide effects.");
    SGCloverPicker *page = [[SGCloverPicker alloc] initWithTitle:spotTitle(spot) intro:nil sections:@[] footer:footer];
    fillPicker(spot, page);
    if (SGShaderPortLibraryLoading()) {
        __weak SGCloverPicker *pending = page;
        SGShaderPortWhenReady(^{
            SGCloverPicker *current = pending;
            if (current) fillPicker(spot, current);
        });
    }
    page.tiles = YES;
    if (spot == SGShaderPortSpotPlayer)
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(videoChanged:) name:SGPortSceneVideoChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(renderFailed:) name:SGShaderPortRenderFailedNotification object:nil];
    for (NSString *name in @[NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(powerChanged:) name:name object:nil];
    return page;
}

UIViewController *SGShaderPortTabBarPage(void) {
    return pickPage(SGShaderPortSpotTabBar);
}

static SGModRow *pickRow(SGShaderPortSpot spot, NSString *symbol, UIColor *tint) {
    SGModRow *row = SGPageRow(spotTitle(spot), ^UIViewController *{ return pickPage(spot); });
    row.whenPageReady = ^(dispatch_block_t ready) { SGShaderPortWhenReady(ready); };
    row.subtitle = spotSubtitle(spot);
    row.symbol = symbol;
    row.tint = tint;
    row.value = ^NSString *{
        if (spot == SGShaderPortSpotLockScreen && SGShaderPortOn()) {
            NSString *status = SGShaderPortLockPick().clipStatus;
            if (status) return status;
        }
        return SGShaderPortPickName(spot);
    };
    if (spot != SGShaderPortSpotTabBar) row.waitsOn = SGKeyShaderPort;
    return row;
}

static SGModRow *performanceRow(void) {
    NSString *title = SGL(@"clover.performance.title", @"Performance");
    NSArray *names = @[SGL(@"clover.performance.auto", @"Automatic"), SGL(@"clover.performance.saver", @"Battery Saver"),
                       SGL(@"clover.performance.balanced", @"Balanced"), SGL(@"clover.performance.quality", @"Quality")];
    SGModRow *entry = SGPageRow(title, ^UIViewController *{
        __block __weak SGModPage *picker;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSInteger mode = SGAutomatic; mode <= SGQuality; mode++) {
            SGPerformanceLimits limits = SGLimits(mode, NSProcessInfoThermalStateNominal);
            NSString *detail = mode == SGAutomatic
                ? [NSString stringWithFormat:SGL(@"clover.performance.device", @"On this device: %@"), names[SGDeviceMode(MTLCreateSystemDefaultDevice())]]
                : mode == SGQuality
                ? [NSString stringWithFormat:SGL(@"clover.performance.full", @"Up to %ld FPS · Original shader resolution"), (long)limits.fps]
                : [NSString stringWithFormat:SGL(@"clover.performance.scaled", @"Up to %ld FPS · %ld%% player resolution"), (long)limits.fps, lround(limits.scale * 100)];
            SGModRow *row = SGActionRow(names[mode], detail, ^{
                SGSetInt(SGPerformanceKey, mode);
                [NSNotificationCenter.defaultCenter postNotificationName:SGPerformanceChanged object:nil];
                [picker.tableView reloadData];
            });
            row.checked = ^BOOL{ return SGSelectedMode() == mode; };
            [rows addObject:row];
        }
        NSArray *sections = @[SGNotedSection(nil, rows, SGL(@"clover.performance.note", @"Player and lyrics effects slow down when the device gets warm. Individual shaders may run at lower frame rates."))];
        SGModPage *page = [[SGModPage alloc] initWithTitle:title intro:nil sections:sections footer:nil];
        picker = page;
        return page;
    });
    entry.symbol = @"speedometer";
    entry.tint = UIColor.systemGreenColor;
    entry.value = ^NSString *{ return names[SGSelectedMode()]; };
    return entry;
}

NSArray<SGModSection *> *SGShaderPortSections(void) {
    SGModRow *toggle = SGOptionRow(SGL(@"clover.settings.enable", @"Enable Clover"), SGRedesignedUI()
        ? SGL(@"clover.settings.select", @"Select a shader for each surface below")
        : SGL(@"clover.settings.redesign", @"Enable Redesigned UI and restart Spotify for in-app shaders"), SGKeyShaderPort);
    toggle.changed = ^(BOOL on) { SGShaderPortChanged(); };
    toggle.symbol = SGCloverSymbol;
    toggle.tint = UIColor.systemTealColor;
    toggle.info = SGL(@"clover.settings.info", @"Import a WGSL draft ZIP, Workshop JSON package or Metal file from Files. Clover compiles shaders on your device. They can react to the music, playback position and cover colors. Lock Screen videos are prepared while Spotify is active.");

    SGModRow *hdr = SGOptionRow(SGL(@"clover.settings.hdr", @"HDR highlights"),
        SGL(@"clover.settings.hdr.subtitle", @"Make bright areas of live shaders shine more on supported displays"), SGKeyShaderPortHDR);
    hdr.symbol = @"sun.max.fill";
    hdr.tint = UIColor.systemOrangeColor;
    hdr.changed = ^(BOOL on) { SGShaderPortChanged(); };

    SGModRow *rescan = SGActionRow(SGL(@"clover.settings.rescan", @"Rescan library"), nil, ^{
        SGShaderPortReloadLibrary();
    });
    rescan.value = ^NSString *{
        NSUInteger imported = 0, broken = 0;
        NSArray *library = SGShaderPortLibrary();
        if (SGShaderPortLibraryLoading()) return @"…";
        for (SGPortShader *shader in library) {
            if (![shader.identifier hasPrefix:@"builtin:"]) imported++;
            if (shader.problem) broken++;
        }
        return broken ? [NSString stringWithFormat:SGL(@"clover.settings.issues", @"Issues: %lu"), (unsigned long)broken]
                      : [NSString stringWithFormat:SGL(@"clover.settings.count", @"Imported: %lu"), (unsigned long)imported];
    };

    NSMutableArray *rows = [@[
        pickRow(SGShaderPortSpotPlayer, @"music.note.house.fill", UIColor.systemPurpleColor),
        pickRow(SGShaderPortSpotTabBar, @"rectangle.bottomthird.inset.filled", UIColor.systemCyanColor),
        pickRow(SGShaderPortSpotLyrics, @"music.quarternote.3", UIColor.systemPinkColor),
    ] mutableCopy];
    if (@available(iOS 26.0, *))
        [rows addObject:pickRow(SGShaderPortSpotLockScreen, @"lock.fill", UIColor.systemBlueColor)];
    SGModRow *import = SGActionRow(SGL(@"clover.settings.import", @"Import shader from Files"),
        SGL(@"clover.settings.formats", @"WGSL draft ZIP, Workshop JSON or Metal source"),
        ^{ SGShaderPortImport(); });
    import.symbol = @"square.and.arrow.down";
    import.tint = UIColor.systemGreenColor;
    rescan.symbol = @"arrow.clockwise";
    rescan.tint = UIColor.systemOrangeColor;
    return @[
        SGSection(nil, @[toggle, performanceRow(), hdr]),
        SGSection(nil, rows),
        SGNotedSection(nil, @[import, rescan], SGL(@"clover.settings.power", @"Effects pause in Low Power Mode or when the device gets too hot.")),
        SGSection(nil, @[
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.github", @"GitHub"), nil, @"https://github.com/SpyGdev/Clover"), @"chevron.left.forwardslash.chevron.right"),
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.telegram", @"Telegram"), nil, @"https://t.me/spyg_vault"), @"paperplane"),
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.discord", @"Discord"), nil, @"https://discord.gg/JsJBJE4AvX"), @"bubble.left.and.bubble.right")
        ])
    ];
}
