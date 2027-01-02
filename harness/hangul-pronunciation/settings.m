// Real settings factories and callbacks, with lightweight row/page and preference-store doubles.
#import "Settings/SGModPage.h"
#import "Core/SGPrefs.h"
#import "Core/SGLocalize.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/Lyrics/PixieLyricsQueue.h"
#import "Shared/LocalFiles/LocalLyrics.h"
#import "Settings/SGPageStyle.h"

static BOOL pixieAvailable, sourcesEnabled, eeveeOn;
static NSUInteger queueChanges, missingRequests, deletions;
NSNotificationName const SGPixieLyricsProgress = @"test.lyrics.progress";
BOOL SGPixieLyricsAvailable(void) { return pixieAvailable; }
BOOL SGLyricsEnabled(void) { return sourcesEnabled; }
BOOL SGEeveeLyricsOn(void) { return eeveeOn; }
void SGPixieLyricsSettingsChanged(void) { queueChanges++; }
void SGPixieLyricsDownloadMissing(void) { missingRequests++; }
void SGPixieLyricsDeleteSaved(void (^done)(unsigned long long)) { deletions++; done(0); }
void SGLyricsStoreSize(void (^done)(unsigned long long)) { done(1024); }
NSDictionary<NSString *, NSNumber *> *SGPixieLyricsCounts(void) {
    return @{@"saved": @3, @"missing": @2, @"deferred": @0};
}
NSString *const SGImportedLRCKey = @"test.imported";
NSArray<NSString *> *SGImportedLRCFiles(void) { return @[@"a.lrc"]; }
UIViewController *SGImportedLRCPage(void) { return nil; }
UIViewController *SGLyricsSourcesPage(void) { return nil; }
NSArray<NSString *> *SGLyricsOrder(void) { return @[]; }
NSArray<SGLyricsProvider *> *SGLyricsAllProviders(void) { return @[]; }
SGLyricsProvider *SGLyricsProviderFor(NSString *key) { return nil; }
SGLyricsTypes SGLyricsSourceTypes(NSString *key) { return SGLyricsTypesAny; }
void SGLyricsSetSourceTypes(NSString *key, SGLyricsTypes types) {}
SGModRow *SGSpicyLyricsKeyRow(void) { return SGActionRow(@"Spicy Lyrics key", nil, ^{}); }
SGModRow *SGDeezerARLRow(void) { return SGActionRow(@"Deezer ARL", nil, ^{}); }
UIViewController *SGTopController(void) { return nil; }
UIViewController *SGFavouriteLyricsPage(void) { return nil; }
UIViewController *SGSavedLyricsSearchPage(void) { return nil; }

@implementation SGModRow
@end
@implementation SGModSection
@end
@implementation SGPage
@end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    if ((self = [super init])) _sections = sections;
    return self;
}
- (void)refreshVisibility {}
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections { _sections = [sections copy]; }
- (void)tick {}
- (void)revealRowTitled:(NSString *)title {}
@end

NSString *SGL(NSString *key, NSString *english) { return english; }
NSInteger SGInt(NSString *key, NSInteger fallback) { return fallback; }
BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
void SGSetEnabled(NSString *key, BOOL on) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *domain = [[defaults volatileDomainForName:NSArgumentDomain] mutableCopy];
    domain[key] = @(on);
    [defaults setVolatileDomain:domain forName:NSArgumentDomain];
}
SGModRow *SGOptionRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = [SGModRow new]; row.title = title; row.subtitle = subtitle; row.key = key; return row;
}
SGModRow *SGSwitchRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = SGOptionRow(title, subtitle, key); row.defaultOn = YES; return row;
}
SGModRow *SGActionRow(NSString *title, NSString *subtitle, void (^action)(void)) {
    SGModRow *row = [SGModRow new]; row.title = title; row.subtitle = subtitle; row.action = action; return row;
}
SGModRow *SGChoiceRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback) {
    SGModRow *row = [SGModRow new]; row.title = title; row.subtitle = subtitle; row.choice = YES; return row;
}
SGModRow *SGPageRow(NSString *title, UIViewController *(^page)(void)) {
    SGModRow *row = [SGModRow new]; row.title = title; row.page = page; return row;
}
SGModRow *SGWithNew(SGModRow *row, NSString *identifier) { row.markedNewAs = identifier; return row; }
SGModRow *SGMenuRow(NSString *title, NSArray<NSString *> *choices, NSString *(^value)(void), void (^chosen)(NSInteger)) {
    SGModRow *row = [SGModRow new]; row.title = title; row.menu = choices; row.value = value; row.chosen = chosen; return row;
}
SGModSection *SGSection(NSString *title, NSArray<SGModRow *> *rows) {
    SGModSection *section = [SGModSection new]; section.title = title; section.rows = rows; return section;
}
SGModSection *SGNotedSection(NSString *title, NSArray<SGModRow *> *rows, NSString *footer) {
    SGModSection *section = SGSection(title, rows); section.footer = footer; return section;
}

static NSUInteger failures;
static void check(BOOL ok, NSString *name) {
    if (ok) return;
    failures++;
    fprintf(stderr, "FAIL %s\n", name.UTF8String);
}

static SGModRow *directRow(NSArray<SGModSection *> *sections, NSString *identifier) {
    for (SGModSection *section in sections) {
        if (section.category) continue;
        for (SGModRow *row in section.rows)
            if ([row.key isEqual:identifier] || [row.searchIdentifier isEqual:identifier]) return row;
    }
    return nil;
}

static void checkLyricsSections(void) {
    sourcesEnabled = YES;
    NSArray<SGModSection *> *native = SGLyricsSourcesSections(NO);
    check(!directRow(native, SGKeyLyricsCredit) && !directRow(native, SGKeyLyricsBesideEevee) &&
          !directRow(native, SGKeyPixieLyrics), @"Native lyrics omit unsupported and unavailable controls");
    pixieAvailable = YES;
    sourcesEnabled = NO;
    eeveeOn = YES;
    NSArray<SGModSection *> *conflict = SGLyricsSourcesSections(YES);
    check(directRow(conflict, SGKeyLyricsBesideEevee) && !directRow(conflict, SGKeyPixieLyrics),
        @"The Eevee warning stays available while sources are off");
    eeveeOn = NO;
    sourcesEnabled = YES;
    NSArray<SGModSection *> *sections = SGLyricsSourcesSections(YES);
    SGModRow *search = directRow(sections, @"page.lyrics.searchSaved");
    SGModRow *favourites = directRow(sections, @"page.lyrics.favourites");
    check(search.searchLeaf && favourites.searchLeaf && [sections.firstObject.rows containsObject:search] &&
          [sections.firstObject.rows containsObject:favourites], @"Saved lyrics actions are first and do not index song data");
    SGModRow *imported = directRow(sections, @"page.lyrics.imported");
    SGModRow *sources = directRow(sections, @"page.lyrics.sources");
    check(sources.subtitle.length && imported.value && [imported.value() isEqual:@"1"] && directRow(sections, SGKeyLyricsCredit),
        @"Source priority, imports and source credit remain on the main page");
    BOOL accounts = NO;
    for (SGModSection *section in sections) {
        if (![section.category.searchIdentifier isEqual:@"page.lyrics.accounts"]) continue;
        accounts = section.rows.count == 2 && section.rows.firstObject.action && section.rows.lastObject.action &&
            [section.rows.firstObject.searchIdentifier isEqual:@"action.lyrics.spicyKey"] &&
            [section.rows.lastObject.searchIdentifier isEqual:@"action.lyrics.deezerARL"];
    }
    check(accounts, @"Both source account actions share a searchable category");
    SGModRow *offline = directRow(sections, SGKeyLyricsOffline);
    SGModRow *bulk = directRow(sections, SGKeyPixieLyrics);
    SGModRow *pause = directRow(sections, SGKeyPixieLyricsPaused);
    SGModRow *missing = directRow(sections, @"action.lyrics.downloadMissing");
    SGModRow *remove = directRow(sections, @"action.lyrics.deleteSaved");
    check(offline.defaultOn && !bulk.defaultOn && [bulk.waitsOn isEqual:offline.key] &&
          !pause.visible && [pause.waitsOn isEqual:bulk.key] && !missing.visible && [missing.waitsOn isEqual:bulk.key],
        @"The visible Pixie controls wait for both switches");
    check(!SGFlag(SGKeyLyricsOffline, YES) && !SGFlag(SGKeyPixieLyrics, YES) &&
          !queueChanges && !missingRequests && !deletions, @"Opening settings never enables or starts downloads");
    check(remove.action && sections.lastObject.rows.lastObject == remove && !remove.waitsOn,
        @"Storage can reach the delete action independently of download settings");
    if (offline.changed) offline.changed(YES);
    if (bulk.changed) bulk.changed(YES);
    if (pause.changed) pause.changed(NO);
    if (missing.action) missing.action();
    check(queueChanges == 3 && missingRequests == 1 && !deletions, @"Pixie callbacks still target their own actions");
    if (remove.action) remove.action();
    check(deletions == 1 && [remove.subtitle isEqual:@"None"], @"Deleting refreshes the saved size");
}

int main(void) {
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults setVolatileDomain:@{
            SGKeyLyricsRomanised:@NO, SGKeyLyricsJapaneseKana:@YES, SGKeyLyricsPronunciationHangul:@NO,
            SGKeyLyricsOffline:@NO, SGKeyPixieLyrics:@NO
        } forName:NSArgumentDomain];
        checkLyricsSections();
        SGModRow *toggle = SGLyricsRomanisedRow();
        check([toggle.key isEqual:@"spotifyglass.lyricsRomanised"] && !toggle.defaultOn,
            @"Showing pronunciation retains the existing off-by-default switch");
        SGModRow *alphabet = SGLyricsAlphabetRow();
        SGModRow *japanese = SGLyricsJapaneseReadingRow();
        check([alphabet.value() isEqual:@"Latin"], @"Alphabet defaults to Latin");
        check([alphabet.waitsOn isEqual:@"spotifyglass.lyricsRomanised"], @"Choices wait for pronunciation");
        check([alphabet.menu isEqual:@[@"Latin", @"Hangul"]], @"Alphabet offers Latin and Hangul");
        check([japanese.waitsOn isEqual:toggle.key] && japanese.visible && japanese.visible(),
            @"Japanese reading is visible under Latin and waits for pronunciation");
        __block BOOL notified = NO;
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGLyricsRomanisedDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) { notified = YES; }];
        alphabet.chosen(1);
        check(notified && [alphabet.value() isEqual:@"Hangul"] &&
              [SGLyricsRomanised(@"きって", YES) isEqual:@"킷테"],
            @"Picking Hangul immediately updates the reading and the menu");
        check(!SGFlag(SGKeyLyricsRomanised, YES), @"Choosing an alphabet never enables pronunciation");
        check(japanese.visible && !japanese.visible(), @"Hangul replaces the Japanese reading menu");
        check(SGFlag(SGKeyLyricsJapaneseKana, NO), @"Hangul leaves the saved Japanese choice intact");
        notified = NO;
        alphabet.chosen(0);
        check(notified && japanese.visible && japanese.visible() && [SGLyricsRomanised(@"君の名前を呼ぶ", YES) isEqual:@"きみのなまえをよぶ"],
            @"Returning to Latin restores the saved hiragana choice");
        notified = NO;
        japanese.chosen(0);
        check(notified && [SGLyricsRomanised(@"東京", YES) isEqual:@"toukyou"],
            @"Japanese reading still applies immediately");
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        printf("%s: lyrics settings and pronunciation callbacks (%lu failures)\n", failures ? "FAIL" : "PASS", (unsigned long)failures);
        return failures ? 1 : 0;
    }
}
