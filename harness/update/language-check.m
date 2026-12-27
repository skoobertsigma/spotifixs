#import <objc/runtime.h>
#import "Core/SGLocalize.h"
#import "../harness-fail.h"

static NSUInteger sg_dictAllocs;
static IMP sg_origDict;
static id sg_countedDict(id self, SEL _cmd) {
    sg_dictAllocs++;
    return ((id (*)(id, SEL))sg_origDict)(self, _cmd);
}

static void checkSettingsRoutes(NSString *language) {
    NSString *about = SGL(@"settings.main.about.title", @"About");
    NSString *backup = SGL(@"settings.main.backup.title", @"Backup & reset");
    HARNESS_CHECK([about isEqual:SGL(@"settings.mod.about.title", @"About")]);
    HARNESS_CHECK([backup isEqual:SGL(@"settings.mod.backup.title", @"Backup & reset")]);
    NSString *version = @"1.6.0";
    NSString *header = [NSString stringWithFormat:SGL(@"settings.mod.about.header.version", @"Version %@"), version];
    NSString *notes = [NSString stringWithFormat:SGL(@"settings.whatsnew.version", @"Version %s"), version.UTF8String];
    HARNESS_CHECK([header isEqual:notes] && [header containsString:version]);
    NSString *later = SGL(@"settings.layout.later", @"You can change this later in Spotifix → Look & navigation → App layout.");
    HARNESS_CHECK([later containsString:SGL(@"settings.main.look.header", @"Look & navigation")]);
    HARNESS_CHECK([later containsString:SGL(@"settings.home.layout.title", @"App layout")]);
    BOOL vi = [language isEqual:@"vi"];
    if (vi || [language isEqual:@"zh-Hans"]) {
        HARNESS_CHECK([about isEqual:vi ? @"Giới thiệu" : @"关于"]);
        HARNESS_CHECK([backup isEqual:vi ? @"Sao lưu & đặt lại" : @"备份与重置"]);
        NSString *info = SGL(@"settings.search.about.keywords", @"about version licenses storage");
        NSString *restore = SGL(@"settings.search.backup.keywords", @"export import backup restore reset keychain diagnostics report");
        HARNESS_CHECK([info containsString:vi ? @"phiên bản" : @"版本"] && [info containsString:@"version"]);
        HARNESS_CHECK([restore containsString:vi ? @"khôi phục" : @"恢复"] && [restore containsString:@"restore"]);
        // A Chinese caption is a single search word. Spaces within the caption prevent a match.
        if (!vi) {
            HARNESS_CHECK([restore containsString:SGL(@"settings.mod.import_settings.title", @"Import settings")]);
            HARNESS_CHECK([restore containsString:SGL(@"settings.mod.export_settings.title", @"Export settings")]);
        }
    }
    if ([language isEqual:@"fr"]) {
        HARNESS_CHECK([SGL(@"settings.player.lyric_line.title", @"Lyrics Line") containsString:@"paroles"]);
        HARNESS_CHECK([SGL(@"settings.player.lyric_line.size", @"Lyrics line size") containsString:@"paroles"]);
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 4);
        NSString *choice = @(argv[1]);
        NSMutableDictionary *defaults = [@{@"AppleLanguages": @[@(argv[3])]} mutableCopy];
        if (![choice isEqualToString:@"absent"]) defaults[SGKeyLanguage] = @([choice integerValue]);
        [NSUserDefaults.standardUserDefaults setVolatileDomain:defaults forName:NSArgumentDomain];
        NSString *language = @(argv[2]);
        NSString *expected = @{@"en": @"Cancel", @"ko": @"취소", @"es": @"Cancelar", @"fr": @"Annuler",
                               @"vi": @"Hủy", @"ru": @"Отмена", @"zh-Hans": @"取消", @"it": @"Annulla"}[language];
        HARNESS_CHECK([SGLanguage() isEqualToString:language]);
        HARNESS_CHECK([SGL(@"common.cancel", @"Cancel") isEqualToString:expected]);
        checkSettingsRoutes(language);
        // A preference change waits for the next process, rather than mixing languages mid-launch.
        defaults[SGKeyLanguage] = @1;
        [NSUserDefaults.standardUserDefaults setVolatileDomain:defaults forName:NSArgumentDomain];
        HARNESS_CHECK([SGL(@"common.cancel", @"Cancel") isEqualToString:expected]);
        HARNESS_CHECK([SGL(@"harness.missing", @"English fallback") isEqualToString:@"English fallback"]);

        if ([language isEqualToString:@"it"]) {
            HARNESS_CHECK([SGL(@"settings.mod.language.title", @"Language") isEqualToString:@"Lingua"]);
            NSString *usage = [NSString stringWithFormat:SGL(@"settings.mod.storage.logos.usage", @"Artists: %lu · %@"), 2UL, @"1 MB"];
            HARNESS_CHECK([usage isEqualToString:@"Artisti: 2 · 1 MB"]);
        }
        if ([SGLanguage() isEqualToString:@"ko"]) {
            // Format validation is keyed by both (key, english) and caches both pass and fail.
            NSString *usageKey = @"settings.mod.storage.logos.usage";
            NSString *koUsage = @"아티스트 %lu명 · %@";
            for (int i = 0; i < 3; i++) {
                HARNESS_CHECK([SGL(usageKey, @"Artists: %lu · %@") isEqualToString:koUsage]);
                HARNESS_CHECK([SGL(usageKey, @"%2$@ · %1$lu") isEqualToString:koUsage]);
                HARNESS_CHECK([SGL(usageKey, @"Artists: %d") isEqualToString:@"Artists: %d"]);
            }
            // Formatted outputs reflect each call's own arguments.
            NSString *first = [NSString stringWithFormat:SGL(usageKey, @"Artists: %lu · %@"), 2UL, @"1 MB"];
            NSString *second = [NSString stringWithFormat:SGL(usageKey, @"Artists: %lu · %@"), 5UL, @"9 MB"];
            HARNESS_CHECK([first isEqualToString:@"아티스트 2명 · 1 MB"]);
            HARNESS_CHECK([second isEqualToString:@"아티스트 5명 · 9 MB"]);

            // Width/precision, %%, and star-width mismatches preserve exact validation semantics.
            NSString *runKey = @"settings.audioeffects.status.running_format";
            NSString *koRun = @"%@ kHz에서 실행 중, 부하 %.1f%%";
            HARNESS_CHECK([SGL(runKey, @"Running at %@ kHz, load %.1f%%") isEqualToString:koRun]);
            HARNESS_CHECK([SGL(runKey, @"%@ %05.2f%%") isEqualToString:koRun]);
            HARNESS_CHECK([SGL(runKey, @"%@ %.*f%%") isEqualToString:@"%@ %.*f%%"]);
            HARNESS_CHECK([SGL(@"player.speed_pitch.reverb_value", @"%02ld%%") isEqualToString:@"%02ld%%"]);

            // More than 16 distinct English formats for one key all validate and remain cached.
            NSMutableArray<NSString *> *validFormats = [NSMutableArray array];
            NSMutableArray<NSString *> *invalidFormats = [NSMutableArray array];
            for (int i = 0; i < 20; i++) {
                NSString *okFmt = [NSString stringWithFormat:@"V%d: %%lu · %%@", i];
                NSString *badFmt = [NSString stringWithFormat:@"B%d: %%d", i];
                [validFormats addObject:okFmt];
                [invalidFormats addObject:badFmt];
                HARNESS_CHECK([SGL(usageKey, okFmt) isEqualToString:koUsage]);
                HARNESS_CHECK([SGL(usageKey, badFmt) isEqualToString:badFmt]);
            }
            Method dictMethod = class_getClassMethod(NSMutableDictionary.class, @selector(dictionary));
            sg_dictAllocs = 0;
            sg_origDict = method_setImplementation(dictMethod, (IMP)sg_countedDict);
            for (NSUInteger i = 0; i < validFormats.count; i++) {
                HARNESS_CHECK([SGL(usageKey, validFormats[i]) isEqualToString:koUsage]);
                HARNESS_CHECK([SGL(usageKey, invalidFormats[i]) isEqualToString:invalidFormats[i]]);
            }
            method_setImplementation(dictMethod, sg_origDict);
            HARNESS_CHECK(sg_dictAllocs == 0);

            dispatch_apply(64, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t idx) {
                if (idx % 2 == 0) {
                    HARNESS_CHECK([SGL(usageKey, @"Artists: %lu · %@") isEqualToString:koUsage]);
                } else {
                    HARNESS_CHECK([SGL(usageKey, @"Artists: %d") isEqualToString:@"Artists: %d"]);
                }
            });
        }
        NSLog(@"[harness] language %@ system %s -> %@ PASS", choice, argv[3], language);
    }
    return 0;
}
