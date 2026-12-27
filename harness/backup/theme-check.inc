static void checkThemeBackup(NSUserDefaults *store, NSString *suite) {
    NSDictionary *background = @{@"spotifyglass.background.mode":@2, @"spotifyglass.background.rgb":@0xFFEEDD};
    NSMutableDictionary *local = background.mutableCopy;
    local[@"spotifyglass.background.photo"] = @"background.jpg";
    local[@"spotifyglass.background.path"] = @"/local/private";
    local[@"spotifyglass.background.data"] = @"photo";
    HARNESS_CHECK([exportSettings(local) isEqual:background]);
    importSettings(exportSettings(local), store, @{});
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:background]);
    for (id invalid in @[@YES, @(-1), @0.5, @0x1000000, @"1"]) {
        NSDictionary *bad = @{SGKeyAppBackgroundMode:invalid, SGKeyAppBackgroundRGB:invalid};
        importSettings(bad, store, background);
        HARNESS_CHECK(!exportSettings(bad).count && [[store persistentDomainForName:suite] isEqual:background]);
    }
    HARNESS_CHECK(!exportSettings(@{SGKeyAppBackgroundMode:@4}).count);
    for (NSInteger mode = SGModeNormal; mode < SGModeCount; ++mode) {
        NSDictionary *settings = @{SGKeyVisualMode:@(mode), SGKeyModePlayerBackground:@(SGRPlayerBackgroundScene)};
        NSDictionary *exported = exportSettings(settings);
        HARNESS_CHECK([exported isEqual:settings]);
        NSData *json = [NSJSONSerialization dataWithJSONObject:exported options:0 error:nil];
        NSDictionary *decoded = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
        HARNESS_CHECK(!importSettings(decoded, store, [store persistentDomainForName:suite]));
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:settings]);
    }
    for (NSString *key in @[SGKeyVisualMode, SGKeyModePlayerBackground]) {
        NSInteger limit = [key isEqual:SGKeyVisualMode] ? SGModeCount : SGRPlayerBackgroundScene + 1;
        NSDictionary *saved = @{key:@(limit - 1)};
        [store setPersistentDomain:saved forName:suite];
        for (id invalid in @[@YES, @NO, @(-1), @0.5, @(limit), @"1", NSNull.null, @[], @{}]) {
            NSDictionary *bad = @{key:invalid};
            HARNESS_CHECK(!exportSettings(bad).count);
            HARNESS_CHECK(!importSettings(bad, store, saved));
            HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
        }
    }
    [store removePersistentDomainForName:suite];
    puts("background backup: portable mode/RGB, no photo and invalid values passed");
    NSString *identifier = @"4606FD8C-28F4-4F62-9941-0AAF06B0E812";
    NSDictionary *preset = @{@"id":identifier, @"name":@"Ocean", @"base":@"artwork",
        @"roles":@{@"card":@0, @"primary":@0xFFFFFF}, @"pages":@{@"home":@{@"accent":@0x117799}}};
    NSDictionary *theme = @{@"spotifyglass.redesign.theme":@{@"active":identifier, @"custom":@[preset]}};
    NSData *themeJSON = [NSJSONSerialization dataWithJSONObject:exportSettings(theme) options:0 error:nil];
    importSettings([NSJSONSerialization JSONObjectWithData:themeJSON options:0 error:nil], store, @{});
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:theme]);
    NSMutableArray *oversized = [NSMutableArray array];
    for (NSUInteger i = 0; i < 17; i++) {
        NSMutableDictionary *copy = preset.mutableCopy;
        copy[@"id"] = NSUUID.UUID.UUIDString;
        [oversized addObject:copy];
    }
    NSMutableArray *invalidThemes = [@[@YES, @{}, @{@"active":identifier, @"custom":@[]},
        @{@"active":@"dark", @"custom":oversized}, @{@"active":@"light", @"custom":@[preset, preset]},
        @{@"active":@"bad", @"custom":@[]}, @{@"active":@"light", @"custom":@[], @"extra":@1}] mutableCopy];
    for (NSDictionary *change in @[@{@"base":@"unknown"}, @{@"name":@" "}, @{@"name":@"a\nb"},
        @{@"name":[@"A" stringByPaddingToLength:41 withString:@"A" startingAtIndex:0]},
        @{@"extra":@0}, @{@"id":@"dark"}, @{@"roles":@{@"unknown":@1}}, @{@"pages":@{@"unknown":@{}}},
        @{@"pages":@{@"detail":@{@"unknown":@1}}}, @{@"roles":@{@"primary":@YES}},
        @{@"roles":@{@"card":@(-1)}}, @{@"roles":@{@"glass":@0x1000000}}, @{@"roles":@{@"canvas":@1.5}},
        @{@"pages":@{@"player":@{@"accent":@NO}}}, @{@"pages":@{@"library":@{@"accent":@"123"}}}]) {
        NSMutableDictionary *bad = preset.mutableCopy;
        [bad addEntriesFromDictionary:change];
        [invalidThemes addObject:@{@"active":@"light", @"custom":@[bad]}];
    }
    for (id bad in invalidThemes) {
        NSDictionary *rejected = @{SGRKeyTheme:bad};
        importSettings(rejected, store, theme);
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:theme] && !exportSettings(rejected).count);
    }
    [store removePersistentDomainForName:suite];
    puts("theme backup: round-trip and malformed documents passed");
}
