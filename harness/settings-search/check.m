// Mod Settings' search index (Settings/SGSettingsIndex.m) against pages of plain rows: the whole path a query takes
// from the page it was typed on to the rows three pages down, and the live field in both looks.
//
// The pages are the real SGModPage.h row model and the real index; the pages themselves are built by blocks of this
// check's own that count their builds, so a page built by a pass is told from one built when its row was read.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "Core/SGPrefs.h"
#import "Core/SGMotion.h"
#import "Core/SGUIMode.h"
#import "Settings/SGPageTheme.h"
#import "Settings/SGPageStyle.h"
#import "../harness-wait.h"
#import "Core/SGCounterStore.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Settings/SGModPage.h"
#import "Settings/SGSettingsIndex.h"
#import "Settings/SGSettingsSearch.h"

void checkPlayerStyleSettings(void);

static NSUInteger checks, failures;

static void check(BOOL ok, NSString *label) {
    fprintf(stdout, "%s %s\n", ok ? "PASS" : "FAIL", label.UTF8String);
    checks++;
    if (!ok) failures++;
}

// How many pages the index built, in all: one per pass, so a pass that builds nothing is a pass that did nothing.
static NSUInteger built;
static NSString *const kGate = @"spotifyglass.harness.searchgate";

static SGModRow *row(NSString *title, NSString *subtitle) {
    SGModRow *r = [SGModRow new];
    r.title = title;
    r.subtitle = subtitle;
    // Rows stand in for real settings, which are remembered by their key; a row of this check is given the title as
    // its name, so the check can say which row a place leads to.
    r.searchIdentifier = [NSString stringWithFormat:@"row.%@", title];
    return r;
}

static SGModRow *pageRow(NSString *title, UIViewController *(^page)(void)) {
    SGModRow *r = row(title, nil);
    r.page = page;
    return r;
}

static SGModPage *pageOf(NSString *title, NSArray<SGModRow *> *rows) {
    return [[SGModPage alloc] initWithTitle:title intro:nil sections:@[SGSection(nil, rows)] footer:nil];
}

// A row at the depth limit, and a page one step beyond it.
static UIViewController *thirdPage(void);

static UIViewController *deeperPage(void) {
    built++;
    return pageOf(@"Deeper", @[row(@"Deeper row", nil), pageRow(@"Third", ^UIViewController *{ return thirdPage(); })]);
}

static UIViewController *deepPage(void) {
    built++;
    return pageOf(@"Deep", @[row(@"Deep row", nil), pageRow(@"Deeper", ^UIViewController *{ return deeperPage(); })]);
}

static UIViewController *thirdPage(void) {
    built++;
    return pageOf(@"Third", @[row(@"Third-level setting", nil), pageRow(@"Fourth", ^UIViewController *{
        return pageOf(@"Fourth", @[row(@"Out of reach", nil)]);
    })]);
}

static UIViewController *carPlayPage(void) {
    built++;
    return pageOf(@"Live Activity", @[SGSearchKeywords(row(@"Artwork", nil), @"dynamic island carplay")]);
}

static UIViewController *appearancePage(void) {
    built++;
    return pageOf(@"Appearance", @[SGSearchKeywords(row(@"Font", nil), @"typeface"), row(@"Accent color", @"Colour")]);
}

static SGModPage *rootPage(void) {
    SGModRow *gate = SGOptionRow(@"Show the hidden rows", nil, kGate);
    SGModRow *hidden = SGSearchKeywords(row(@"Concealed setting", nil), @"advanced controls");
    hidden.visible = ^BOOL { return SGFlag(kGate, NO); };
    return [[SGModPage alloc] initWithTitle:@"Retrine" intro:nil
                                   sections:@[
        SGSection(nil, @[gate, hidden, row(@"Plain title", @"Plain subtitle")]),
        SGSection(nil, @[pageRow(@"Live Activity", ^UIViewController *{ return carPlayPage(); }),
                         pageRow(@"Appearance", ^UIViewController *{ return appearancePage(); }),
                         pageRow(@"Deep", ^UIViewController *{ return deepPage(); })]),
    ] footer:nil];
}

static NSArray<NSString *> *titles(NSArray<SGSettingsHit *> *hits) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (SGSettingsHit *hit in hits) [names addObject:hit.title];
    return names;
}

// One pass at a time, as the run loop does it.
static void pass(SGSettingsIndex *index) {
    [index step];
}

static SGSettingsIndex *started(void) {
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:rootPage()];
    return index;
}

static void checkEveryHitIsUnique(NSArray<SGSettingsHit *> *hits, NSString *label) {
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (SGSettingsHit *hit in hits) {
        NSString *place = [hit.place componentsJoinedByString:@" › "];
        if ([seen containsObject:place]) {
            check(NO, [NSString stringWithFormat:@"%@: %@ listed twice", label, place]);
            return;
        }
        [seen addObject:place];
    }
    check(YES, [NSString stringWithFormat:@"%@: every row once", label]);
}

static void checkRecentPaths(void) {
    __block NSUInteger factories = 0, visibility = 0, readyRequests = 0;
    NSMutableArray *pages = [NSMutableArray array];
    for (NSUInteger i = 0; i < 32; i++) {
        NSString *title = [NSString stringWithFormat:@"Page %02lu", (unsigned long)i];
        SGModRow *link = pageRow(title, ^UIViewController *{
            factories++;
            return pageOf(title, @[row(@"Gain", nil), row(@"Level", nil)]);
        });
        link.visible = ^BOOL { visibility++; return YES; };
        link.whenPageReady = ^(dispatch_block_t ready) { readyRequests++; ready(); };
        [pages addObject:link];
    }
    SGModSection *tools = SGSection(@"Tools", pages);
    tools.category = pageRow(@"Tools", nil);
    SGModPage *root = [[SGModPage alloc] initWithTitle:@"Root" intro:nil sections:@[tools] footer:nil];
    NSArray *legacy = @[@"old.level"], *level = @[@"row.Page 31", @"row.Level"];
    SGSettingsIndexMovesWith(root, ^NSArray *(NSArray *place) { return [place isEqual:legacy] ? level : place; });
    [NSUserDefaults.standardUserDefaults setObject:@[legacy, @[@"row.Page 31", @"row.Gain"], @[@"row.Tools"],
        @[@"row.Page 31"], @[@"removed"]] forKey:SGKeySearchRecents];
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while (index.running) pass(index);
    NSArray *expected = titles(index.recentHits);
    check(factories == 32 && readyRequests == 32 && visibility == 32, @"full query can read all 32 page factories");
    factories = visibility = readyRequests = 0;
    [index startWithRoot:root recentsOnly:YES];
    check(index.recentsOnly && factories == 0 && readyRequests == 1 && visibility == 1,
          @"recents skip unrelated visibility checks and asynchronous requests");
    check([titles(index.recentHits) isEqual:@[@"Tools", @"Page 31"]], @"category and page recents are immediate");
    while (index.running) pass(index);
    check(factories == 1 && [titles(index.recentHits) isEqual:expected] &&
          [expected isEqual:@[@"Level", @"Gain", @"Tools", @"Page 31"]],
          @"one shared branch instead of 32 pages resolves moved and nested recents in order");
    check([index.recentHits.firstObject.trail isEqual:@[@"Tools", @"Page 31"]], @"the category remains in the displayed trail");
    ((SGModRow *)pages.lastObject).visible = ^BOOL { return NO; };
    [index startWithRoot:root recentsOnly:YES];
    while (index.running) pass(index);
    check(factories == 1 && [titles(index.recentHits) isEqual:@[@"Tools"]], @"a hidden parent hides all its recent destinations");

    __block dispatch_block_t complete = nil;
    SGModRow *delayed = pages.lastObject;
    delayed.visible = nil;
    delayed.whenPageReady = ^(dispatch_block_t ready) { complete = [ready copy]; };
    [index startWithRoot:root recentsOnly:YES];
    pass(index);
    check(index.running && complete != nil, @"the requested recent can wait for an asynchronous page");
    [index startWithRoot:pageOf(@"Replacement", @[row(@"Fresh", nil)])];
    if (complete) complete();
    while (index.running) pass(index);
    check(!index.recentsOnly && factories == 1 && !index.recentHits.count && [index hitsForQuery:@"fresh"].count == 1,
          @"a late recent-page callback cannot change the replacement query");
    SGSearchForgetRecents();
}

static void checkShortcuts(void) {
    __block NSUInteger opened = 0;
    SGModRow *player = pageRow(@"Player", ^UIViewController *{
        opened++;
        return pageOf(@"Player", @[row(@"Mini player", nil)]);
    });
    player.searchSuggested = YES;
    SGModRow *shortcut = pageRow(@"Player", player.page);
    shortcut.searchShortcut = YES;
    SGModRow *hidden = pageRow(@"Hidden", player.page);
    hidden.visible = ^BOOL { return NO; };
    hidden.searchSuggested = YES;
    SGModSection *screens = SGSection(@"Screens", @[player, hidden]);
    screens.category = pageRow(@"Screens", nil);
    screens.category.subtitle = @"Customize screens";
    SGModPage *root = [[SGModPage alloc] initWithTitle:@"Settings" intro:nil sections:@[
        SGSection(nil, @[row(@"Player styles", nil), shortcut]), screens] footer:nil];
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root recentsOnly:YES];
    while (index.running) pass(index);
    SGSettingsHit *suggestion = index.suggestedHits.firstObject;
    check(!opened && !index.recentHits.count && index.suggestedHits.count == 1 &&
          [suggestion.trail isEqual:@[@"Screens"]] && [suggestion.place isEqual:@[@"row.Player"]],
          @"empty search suggests a visible canonical path without loading its page");
    check(suggestion.opens && suggestion.open && [suggestion.open().title isEqual:@"Player"] && opened == 1,
          @"a suggestion opens the requested page directly");
    [index rememberPlace:suggestion.place];
    [index startWithRoot:root recentsOnly:YES];
    while (index.running) pass(index);
    check(opened == 1 && [titles(index.recentHits) isEqual:@[@"Player"]], @"a suggestion has one stable recent");
    check(![index suggestionsAfter:index.recentHits].count, @"a recent never appears again as a suggestion");
    [index startWithRoot:root];
    while (index.running) pass(index);
    NSArray *matches = [index hitsForQuery:@"Player"];
    check(opened == 2 && [titles(matches) isEqual:@[@"Player", @"Player styles", @"Mini player"]],
          @"the exact page precedes style prefixes, with each child page read once");
    checkEveryHitIsUnique(matches, @"quick access");
    SGSearchForgetRecents();
}

static void checkSuggestions(void) {
    __block NSUInteger builds = 0;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *name in @[@"Player", @"Lyrics", @"Effects", @"Playback", @"Library", @"Home", @"Backup"]) {
        SGModRow *link = pageRow(name, ^UIViewController *{
            builds++;
            return pageOf(name, @[row(@"Layout", nil)]);
        });
        link.searchSuggested = YES;
        [rows addObject:link];
    }
    SGModPage *root = pageOf(@"Settings", rows);
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root recentsOnly:YES];
    check([index suggestionsAfter:index.recentHits].count == 6 && !builds,
          @"a fresh field immediately offers six settings without building their pages");
    [index rememberPlace:@[@"row.Player"]];
    [index rememberPlace:@[@"row.Home", @"row.Layout"]];
    [index startWithRoot:root recentsOnly:YES];
    check(![index suggestionsAfter:index.recentHits].count && !builds,
          @"suggestions wait for an unresolved recent instead of moving under a finger");
    while (index.running) pass(index);
    check(builds == 1 && [titles(index.recentHits) isEqual:@[@"Layout", @"Player"]] &&
          [titles([index suggestionsAfter:index.recentHits]) isEqual:@[@"Lyrics", @"Effects", @"Playback", @"Library"]],
          @"suggestions fill the space below recent settings without duplicate destinations");
    SGSearchForgetRecents();
}

static void checkPrerequisites(void) {
    NSString *secondary = @"spotifyglass.harness.searchsecondary";
    [NSUserDefaults.standardUserDefaults removeObjectForKey:secondary];
    SGModRow *master = SGOptionRow(@"Music effects", nil, kGate);
    SGModRow *equalizer = SGOptionRow(@"Equalizer", nil, secondary);
    equalizer.waitsOn = kGate;
    __block NSUInteger builds = 0, visibleReads = 0;
    SGModRow *presets = pageRow(@"Presets", ^UIViewController *{
        builds++;
        return pageOf(@"Presets", @[row(@"Deep bass", nil)]);
    });
    presets.waitsOn = secondary;
    presets.searchSuggested = YES;
    SGModRow *hidden = pageRow(@"Custom filter", ^UIViewController *{
        builds++;
        return pageOf(@"Custom filter", @[]);
    });
    hidden.visible = ^BOOL { return SGFlag(secondary, NO); };
    hidden.searchPrerequisite = equalizer;
    hidden.searchKeywords = @"resonance";
    hidden.searchSuggested = YES;
    SGModRow *source = SGMenuRow(@"Source", @[@"Automatic", @"Custom"], nil, nil);
    source.visible = ^BOOL { visibleReads++; return YES; };
    SGModRow *colour = SGMenuRow(@"Tint", @[@"Warm", @"Cool"], nil, nil);
    colour.visible = ^BOOL { return NO; };
    colour.searchPrerequisite = source;
    colour.searchRequirement = @"Custom";
    SGModRow *temperature = row(@"Temperature", nil);
    temperature.visible = ^BOOL { return NO; };
    temperature.searchPrerequisite = colour;
    temperature.searchRequirement = @"Warm";
    SGModRow *unavailable = row(@"Unsupported device", nil);
    unavailable.visible = ^BOOL { return NO; };
    unavailable.waitsOn = kGate;
    SGModRow *badLink = row(@"Inaccessible control", nil);
    badLink.visible = ^BOOL { return NO; };
    badLink.searchPrerequisite = unavailable;
    SGModRow *missing = pageRow(@"Missing switch", presets.page);
    missing.waitsOn = @"spotifyglass.harness.missing";
    SGModPage *settings = [[SGModPage alloc] initWithTitle:@"Audio" intro:nil sections:@[
        SGSection(nil, @[hidden, presets, colour, temperature, badLink, unavailable, missing]),
        SGSection(nil, @[master, equalizer, source])] footer:nil];
    SGModPage *root = pageOf(@"Settings", @[pageRow(@"Audio", ^UIViewController *{ return settings; })]);
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while (index.running) pass(index);
    SGSettingsHit *filter = [index hitsForQuery:@"resonance"].firstObject;
    SGSettingsHit *preset = [index hitsForQuery:@"Presets"].firstObject;
    SGSettingsHit *bass = [index hitsForQuery:@"deep bass"].firstObject;
    check([filter.title isEqual:@"Custom filter"] && [filter.prerequisiteTitle isEqual:master.title] &&
          !filter.opens && filter.open && filter.open() == settings && builds == 1,
          @"an explicitly hidden page leads to the first switch without constructing its hidden destination");
    check(!preset.opens && [preset.prerequisiteTitle isEqual:master.title] && preset.open && preset.open() == settings &&
          !bass.opens && [bass.prerequisiteTitle isEqual:master.title] && bass.open && bass.open() == settings,
          @"a waiting page and its descendants lead to the accessible switch on the earlier page");
    SGSettingsHit *tint = [index hitsForQuery:@"Custom Tint"].firstObject;
    check([tint.prerequisiteTitle isEqual:@"Source"] && [tint.requiredChoice isEqual:@"Custom"] &&
          [tint.trail isEqual:@[@"Audio"]] && visibleReads == 1 && !settings.isViewLoaded,
          @"a choice prerequisite is searchable, with its page and control read once and no view loaded");
    SGSettingsHit *nested = [index hitsForQuery:@"Temperature"].firstObject;
    check([nested.prerequisiteTitle isEqual:@"Source"] && [nested.requiredChoice isEqual:@"Custom"],
          @"when a required choice is itself hidden, search points to the first reachable choice");
    check(![index hitsForQuery:@"unsupported"].count && ![index hitsForQuery:@"inaccessible"].count &&
          ![index hitsForQuery:@"missing switch"].count,
          @"a hidden capability and settings depending on it stay out of search");
    check(!SGFlag(kGate, NO) && !SGFlag(secondary, NO), @"following a search result never enables a switch");
    [index rememberPlace:filter.place];
    SGSetEnabled(kGate, YES);
    [index startWithRoot:root recentsOnly:YES];
    while (index.running) pass(index);
    check([index.recentHits.firstObject.prerequisiteTitle isEqual:equalizer.title] && builds == 1 &&
          [SGSearchRecents() isEqual:@[@[@"row.Audio", @"row.Custom filter"]]],
          @"a recent keeps the original identifier and finds the next switch after a preference change");
    SGSetEnabled(secondary, YES);
    [index startWithRoot:root recentsOnly:YES];
    while (index.running) pass(index);
    SGSettingsHit *enabled = index.recentHits.firstObject;
    check(!enabled.prerequisiteTitle && enabled.opens && enabled.open && [enabled.open().title isEqual:hidden.title],
          @"the same recent goes directly to the requested destination once available");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:secondary];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kGate];
    SGSearchForgetRecents();
    [index startWithRoot:settings recentsOnly:YES];
    check(!index.suggestedHits.count, @"first-use suggestions skip hidden or waiting pages");
}

static void checkIncrementalRanking(void) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < 70; i++)
        [rows addObject:row([NSString stringWithFormat:@"Prior %lu", (unsigned long)i], @"Bass")];
    [rows addObject:pageRow(@"Detail", ^UIViewController *{
        return pageOf(@"Detail", @[row(@"Deep bass", nil), row(@"Bass boost", nil), row(@"가사 Bass", nil)]);
    })];
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:pageOf(@"Root", rows)];
    NSArray *first = [index hitsForQuery:@"bass"];
    check(first.count == 60 && [index hitsForQuery:@"ＢＡＳＳ"] == first, @"an unchanged folded query reuses its snapshot");
    pass(index);
    NSArray<SGSettingsHit *> *next = [index hitsForQuery:@"bass"];
    check(next.count == 60 && [next[0].title isEqual:@"Bass boost"] && [next[1].title isEqual:@"Deep bass"] &&
          [next[2].title isEqual:@"가사 Bass"] && [next.lastObject.title isEqual:@"Prior 56"],
          @"a new page can displace lower-ranked matches after the cap");
    check([((SGSettingsHit *)first.firstObject).title isEqual:@"Prior 0"] && first.count == 60,
          @"the previous table snapshot remains unchanged");
    check([titles([index hitsForQuery:@"ㄱㅅ bass"]) isEqual:@[@"가사 Bass"]], @"mixed initials and text share one query");
    check([[index hitsForQuery:@"bass"] isEqualToArray:next], @"returning to a query restores its full stable order");
    [index stop];
    check(![index hitsForQuery:@"bass"].count, @"stopping drops cached results");
    SGModRow *hint = row(@"Playback", nil);
    hint.info = @"Adjust player volume";
    [index startWithRoot:pageOf(@"Settings", @[hint, pageRow(@"Player", ^UIViewController *{
        return pageOf(@"Player", @[row(@"Volume", nil)]);
    })])];
    check([titles([index hitsForQuery:@"player volume"]) isEqual:@[@"Playback"]], @"compact controls remain searchable by help text");
    pass(index);
    check([titles([index hitsForQuery:@"player volume"]) isEqual:@[@"Volume", @"Playback"]] &&
          [titles([index hitsForQuery:@"volume player"]) isEqual:@[@"Volume", @"Playback"]],
          @"a title plus a page matches ahead of incidental text in either word order");
    SGModRow *guide = row(@"Audio effects", nil);
    guide.searchGoal = @"Adjust bass";
    [index startWithRoot:pageOf(@"Settings", @[row(@"Example", @"Adjust bass"), guide, row(@"Adjust bass", nil)])];
    check([titles([index hitsForQuery:@"ADJUST BÁSS"]) isEqual:@[@"Adjust bass", @"Audio effects", @"Example"]],
          @"an exact guide task finds its destination after a real title and before a mention in help text");
}

static void runChecks(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeySearchRecents];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kGate];
    checkRecentPaths();
    checkShortcuts();
    checkSuggestions();
    checkPrerequisites();
    checkIncrementalRanking();

    __block NSUInteger visibilityReads = 0;
    SGModRow *dynamic = row(@"Dynamic option", nil);
    dynamic.visible = ^BOOL { visibilityReads++; return YES; };
    SGModPage *destination = [[SGModPage alloc] initWithTitle:@"Destination" intro:@"Before"
        sections:@[SGSection(nil, @[dynamic])] footer:@"After"];
    check(!destination.isViewLoaded && visibilityReads == 0, @"a search destination defers its table and visibility checks");
    SGSettingsIndex *probe = [SGSettingsIndex new];
    [probe startWithRoot:pageOf(@"Root", @[pageRow(@"Destination", ^UIViewController *{ return destination; })])];
    pass(probe);
    check(!destination.isViewLoaded && visibilityReads == 1 && [probe hitsForQuery:@"dynamic"].count == 1,
          @"search checks the destination once without loading its view");
    [probe stop];

    // The page itself is read as the field opens, so its own rows are found before a single page under it is built.
    built = 0;
    SGSettingsIndex *index = started();
    check([titles([index hitsForQuery:@"plain"]) isEqual:@[@"Plain title"]], @"the page's own rows are found at once");
    check(built == 0, @"opening the field builds no page under the page");
    check(index.running, @"the pages under the page are still to be read");

    // The first pass builds one page, and its rows join the ones found before it: the pages after it are still to be
    // read, so a row of the page the pass did not build is not found yet.
    pass(index);
    check(built == 1, @"a pass builds one page");
    check([titles([index hitsForQuery:@"carplay"]) isEqual:@[@"Artwork"]], @"a row's keywords are found once its page is read");
    check([index hitsForQuery:@"typeface"].count == 0, @"a page no pass has built yet is not found");
    check([titles([index hitsForQuery:@"plain"]) isEqual:@[@"Plain title"]], @"the rows found before are still found");

    // The next pass adds the page after it.
    pass(index);
    check(built == 2 && [titles([index hitsForQuery:@"typeface"]) isEqual:@[@"Font"]], @"the next pass's page joins the rows found before it");

    // The rows of the pages already read are matched against a new query as they are; nothing is read again.
    NSUInteger before = built;
    check([titles([index hitsForQuery:@"colour"]) isEqual:@[@"Accent color"]], @"a later query matches the rows already read");
    check([titles([index hitsForQuery:@"subtitle"]) isEqual:@[@"Plain title"]], @"a row's subtitle is found");
    check([titles([index hitsForQuery:@"live activity"]) isEqual:(@[@"Live Activity", @"Artwork"])], @"the page above a row is found by its name, and the page itself too");
    check(built == before, @"a new query builds nothing again");

    // Deep destinations are searchable, but a fourth-level page is not traversed.
    while (index.running) pass(index);
    check([titles([index hitsForQuery:@"deeper row"]) isEqual:@[@"Deeper row"]], @"the second level's rows are found");
    check([titles([index hitsForQuery:@"third-level setting"]) isEqual:@[@"Third-level setting"]], @"the third level's rows are found");
    check([index hitsForQuery:@"out of reach"].count == 0, @"a page four levels down is out of reach");

    // A title the query starts lands over a row only its keywords hold.
    SGSettingsIndex *ranked = started();
    while (ranked.running) pass(ranked);
    check([titles([ranked hitsForQuery:@"carplay"]) isEqual:@[@"Artwork"]], @"a keyword-only row is found under the word it was given");
    check([titles([ranked hitsForQuery:@"appearance"]).firstObject isEqual:@"Appearance"], @"a title hit leads the page's own row");
    check([titles([ranked hitsForQuery:@"typeface"]).firstObject isEqual:@"Font"], @"a keyword hit holds the word");
    NSArray<SGSettingsHit *> *accent = [ranked hitsForQuery:@"accent"];
    check(accent.count == 1 && [accent.firstObject.place isEqualToArray:@[@"row.Appearance", @"row.Accent color"]],
          @"a nested row's place is the names of its page and of itself, not their titles");

    // A word a row's title holds lands over the same word a row only its keywords hold.
    SGModPage *titled = pageOf(@"Titled", @[SGSearchKeywords(row(@"Island living", nil), @"carplay"),
                                           SGSearchKeywords(row(@"CarPlay", nil), @"island living")]);
    SGSettingsIndex *order = [SGSettingsIndex new];
    [order startWithRoot:titled];
    check([titles([order hitsForQuery:@"carplay"]) isEqual:(@[@"CarPlay", @"Island living"])], @"a title hit leads a keyword-only hit");
    check([titles([order hitsForQuery:@"island"]) isEqual:(@[@"Island living", @"CarPlay"])], @"and a keyword hit follows a title hit");

    SGModRow *appearance = row(@"Appearance", nil);
    appearance.searchControlTitle = @"App icon";
    [order startWithRoot:pageOf(@"Settings", @[row(@"Music app icons", nil), appearance])];
    check([titles([order hitsForQuery:@"App icon"]) isEqual:@[@"Appearance", @"Music app icons"]],
          @"an exact gallery caption outranks an incidental reference in the player");
    check([titles([order hitsForQuery:@"icon"]) isEqual:@[@"Music app icons", @"Appearance"]],
          @"a partial caption remains an ordinary keyword");
    [order startWithRoot:pageOf(@"Settings", @[row(@"App icon size", nil), appearance, row(@"App icon", nil), row(@"Music app icons", nil)])];
    check([titles([order hitsForQuery:@"  APP ÍCON "]) isEqual:@[@"App icon", @"Appearance", @"App icon size", @"Music app icons"]],
          @"the real title still leads a folded control caption");
    check([titles([order hitsForQuery:@"app"]) isEqual:@[@"App icon size", @"Appearance", @"App icon", @"Music app icons"]],
          @"common prefixes keep the original page order");

    // Width and diacritics fold away, and Korean initials still match.
    check([titles([ranked hitsForQuery:@"ＣＯＬＯＵＲ"]) isEqual:@[@"Accent color"]], @"a full-width query finds the row");
    check([titles([ranked hitsForQuery:@"colôur"]) isEqual:@[@"Accent color"]], @"a diacritic in the query still finds the row");
    check([titles([ranked hitsForQuery:@"ㅇㅍ"]) isEqual:@[]], @"Latin titles have no Korean initials to match");
    SGModPage *korean = pageOf(@"Korean", @[row(@"가사 설정", nil)]);
    SGSettingsIndex *initials = [SGSettingsIndex new];
    [initials startWithRoot:korean];
    check([titles([initials hitsForQuery:@"ㄱㅅ ㅅㅈ"]) isEqual:@[@"가사 설정"]], @"a Korean initial's query finds the row");
    check([titles([initials hitsForQuery:@"가사"]) isEqual:@[@"가사 설정"]], @"a Korean syllable finds the row");

    // A row that would not show is left out, and a switch that brings it in needs the pages read again.
    SGSettingsIndex *gated = started();
    while (gated.running) pass(gated);
    check([gated hitsForQuery:@"concealed"].count == 0, @"a row that would not show is not found");
    check([gated hitsForQuery:@"advanced controls"].count == 0, @"keywords never reveal a hidden setting");
    SGSetEnabled(kGate, YES);
    SGSettingsIndex *shown = started();
    while (shown.running) pass(shown);
    check([titles([shown hitsForQuery:@"concealed"]) isEqual:@[@"Concealed setting"]], @"a row the switch brings in is found");
    check([titles([shown hitsForQuery:@"advanced controls"]) isEqual:@[@"Concealed setting"]], @"a revealed setting is found by its keywords");
    SGSetEnabled(kGate, NO);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kGate];

    // The cap: 60 rows found at most, the page's own rows first.
    NSMutableArray<SGModRow *> *many = [NSMutableArray array];
    NSMutableArray<SGModRow *> *under = [NSMutableArray array];
    for (int i = 0; i < 70; i++) [many addObject:row([NSString stringWithFormat:@"Match %02d", i], nil)];
    for (int i = 0; i < 70; i++) [under addObject:row([NSString stringWithFormat:@"Match under %02d", i], nil)];
    SGModPage *capped = [[SGModPage alloc] initWithTitle:@"Capped" intro:nil sections:@[
        SGSection(nil, many),
        SGSection(nil, @[pageRow(@"Under", ^UIViewController *{ return pageOf(@"Under", under); })]),
    ] footer:nil];
    SGSettingsIndex *cap = [SGSettingsIndex new];
    [cap startWithRoot:capped];
    while (cap.running) pass(cap);
    NSArray<SGSettingsHit *> *all = [cap hitsForQuery:@"match"];
    check(all.count == 60, @"60 rows are found at most");
    check([all.firstObject.title isEqual:@"Match 00"] && [all.lastObject.title isEqual:@"Match 59"], @"the cap keeps the first 60 the pages read");

    [under addObject:row(@"Match", nil)];
    [cap startWithRoot:capped];
    check([[cap hitsForQuery:@"match"].firstObject.title isEqual:@"Match 00"], @"the prefix list is full before a page arrives");
    while (cap.running) pass(cap);
    check([[cap hitsForQuery:@"match"].firstObject.title isEqual:@"Match"], @"an exact title can displace a full prefix list");

    // What picking a hit opens: a row that opens a page opens that page, and a row of a page opens the page it sits
    // on. A choice row's list is not a page of rows, so the choice row itself is what is found.
    SGSettingsIndex *opening = started();
    while (opening.running) pass(opening);
    SGSettingsHit *pageHit = [opening hitsForQuery:@"live activity"].firstObject;
    check(pageHit.opens && pageHit.open != nil && [[pageHit.open() title] isEqualToString:@"Live Activity"],
          @"a row that opens a page is found as that page");
    NSArray<SGSettingsHit *> *rowHits = [opening hitsForQuery:@"artwork"];
    check(rowHits.count == 1 && !rowHits.firstObject.opens && rowHits.firstObject.open != nil &&
          [[rowHits.firstObject.open() title] isEqualToString:@"Live Activity"],
          @"a row of a page opens the page it sits on");

    // A build is stepped one page at a time, and the pass after each of them is asked for through the run loop, not
    // run here: one call builds one page, so the field and the page under it stay answerable between them.
    built = 0;
    SGSettingsIndex *paced = started();
    NSUInteger pacedGeneration = paced.generation;
    [paced stepScheduled:@(pacedGeneration)];
    check(built == 1, @"a pass asked for builds one page and leaves the rest to the run loop");
    [paced stepScheduled:@(pacedGeneration)];
    check(built == 2, @"the pass after it builds the page after that");
    // The paced build asked the run loop for a pass of its own; it is done with, so it is stopped before the run
    // loop below runs, or its pass would build a page there too.
    [paced stop];

    // The real run loop carries the build to the end: `scheduleStep` parks it on the main queue, and each pass asks
    // for the next one, so every page within reach is read and `running` goes false without anything else calling
    // `step`. A pass given its generation as an object is compared as one (a number read as a pointer would never
    // match, and the build would stop after the first page).
    built = 0;
    SGSettingsIndex *walked = started();
    [walked scheduleStep];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:60];
    while (walked.running && deadline.timeIntervalSinceNow > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    check(!walked.running, @"the run loop reads every page and the build ends by itself");
    check(built == 5, [NSString stringWithFormat:@"the run loop built all five reachable pages (%lu)", (unsigned long)built]);
    check([titles([walked hitsForQuery:@"deeper row"]) isEqual:@[@"Deeper row"]], @"a row of the second level down is found after the run loop's passes");
    check([titles([walked hitsForQuery:@"typeface"]) isEqual:@[@"Font"]], @"and so is a row of the first page under the page");

    // The index tells the results when its rows changed, so they show without waiting for the next keystroke: once per
    // pass that read a page, and once more when the last pass finds nothing left, so "No Results" can be put up. The
    // root's rows open three pages, with two more levels on the Deep branch.
    __block NSUInteger grew = 0;
    SGSettingsIndex *watched = started();
    watched.grew = ^{ grew++; };
    while (watched.running) pass(watched);
    check(grew == 6, [NSString stringWithFormat:@"the results are told once per pass that read a page, and once when the pages end (%lu)", (unsigned long)grew]);

    // A build that is stopped is not continued by a pass already asked for.
    built = 0;
    SGSettingsIndex *stopped = started();
    pass(stopped);
    NSUInteger generation = stopped.generation;
    [stopped stop];
    [stopped stepScheduled:@(generation)];
    check(built == 1, @"a pass of a stopped build builds nothing");
    check([stopped hitsForQuery:@"plain"].count == 0, @"a stopped build keeps no rows");

    // A second build over the same index counts the generation up, so the first build's pass leaves it alone.
    [stopped startWithRoot:rootPage()];
    check(stopped.generation > generation, @"a new build counts the generation up");
    [stopped stepScheduled:@(generation)];
    check(built == 1, @"the old build's pass leaves the new one alone");

    // Recents: the newest first, once each, six at most. A place is the setting names the results led through, not
    // the titles on screen.
    SGSearchForgetRecents();
    check(SGSearchRecents().count == 0, @"nothing is stored to begin with");
    NSArray<NSString *> *art = @[@"row.Live Activity", @"row.Artwork"];
    NSArray<NSString *> *accentPlace = @[@"row.Appearance", @"row.Accent color"];
    SGSettingsIndex *history = [SGSettingsIndex new];
    [history rememberPlace:art];
    [history rememberPlace:accentPlace];
    check([SGSearchRecents() isEqualToArray:@[accentPlace, art]], @"a place opened after another comes first");
    [history rememberPlace:art];
    check([SGSearchRecents() isEqualToArray:@[art, accentPlace]], @"a place opened again moves to the front, once");
    for (int i = 0; i < 8; i++) [history rememberPlace:@[[NSString stringWithFormat:@"Place %d", i]]];
    check(SGSearchRecents().count == 6, @"six places are kept at most");
    check([[NSUserDefaults.standardUserDefaults arrayForKey:SGKeySearchRecents] count] == 6, @"six places are stored at most");
    check([SGSearchRecents().firstObject isEqualToArray:@[@"Place 7"]], @"the newest place leads and the oldest goes");
    [history rememberPlace:@[]];
    [history rememberPlace:@[@"Place 7", @""]];
    [history rememberPlace:nil];
    check(SGSearchRecents().count == 6 && [SGSearchRecents().firstObject isEqualToArray:@[@"Place 7"]],
          @"a place that is not a list of names is not stored");

    SGModPage *movedRoot = rootPage();
    NSArray *oldArt = @[@"old.artwork"];
    SGSettingsIndexMovesWith(movedRoot, ^NSArray *(NSArray *place) { return [place isEqual:oldArt] ? art : place; });
    SGSettingsIndex *moved = [SGSettingsIndex new];
    [moved startWithRoot:movedRoot];
    while (moved.running) pass(moved);
    NSArray *others = @[@[@"a"], @[@"b"], @[@"c"], @[@"d"], @[@"e"]];
    [NSUserDefaults.standardUserDefaults setObject:[@[oldArt] arrayByAddingObjectsFromArray:others] forKey:SGKeySearchRecents];
    [moved rememberPlace:moved.recentHits.firstObject.place];
    check([SGSearchRecents() isEqual:[@[art] arrayByAddingObjectsFromArray:others]],
          @"reopening a moved result replaces its old trail without evicting the sixth recent");

    // A place the current look no longer has is left out of what the index shows.
    SGSearchForgetRecents();
    [history rememberPlace:@[@"row.Search"]];
    [history rememberPlace:art];
    SGSettingsIndex *recents = started();
    while (recents.running) pass(recents);
    check([titles([recents recentHits]) isEqual:@[@"Artwork"]], @"a place the current look does not have is skipped");

    // What is stored is setting names, never a title and never what was typed.
    NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeySearchRecents];
    BOOL onlyPlaces = YES;
    for (id entry in stored) for (id name in entry) onlyPlaces = onlyPlaces && [name isKindOfClass:NSString.class];
    check(onlyPlaces && [stored containsObject:art], @"what is stored is the names of the settings the results led to");
    check(![stored containsObject:@[@"Live Activity", @"Artwork"]], @"no title is stored in a place");

    // The places are read from the defaults each time, not kept in memory, so what one run stored the next one reads
    // and what Clear removes stays removed.
    SGSearchForgetRecents();
    [NSUserDefaults.standardUserDefaults setObject:@[@[@"Written elsewhere", @"Row"]] forKey:SGKeySearchRecents];
    check([SGSearchRecents() isEqualToArray:@[@[@"Written elsewhere", @"Row"]]], @"a place written outside the search is read back");
    SGSearchForgetRecents();
    check([NSUserDefaults.standardUserDefaults arrayForKey:SGKeySearchRecents] == nil && SGSearchRecents().count == 0,
          @"Clear removes the stored places, not just what is shown");

    // A look switch: two rows of one title, each remembered in the look it belongs to, and the places never cross
    // looks even though the title is the same, so opening one look's setting never leads to the other look's.
    SGModPage *(^lookPage)(NSString *look) = ^SGModPage *(NSString *look) {
        SGModRow *accent = row(@"Accent color", nil);
        accent.searchIdentifier = [NSString stringWithFormat:@"row.%@.accentcolor", look];
        SGModRow *appearance = pageRow(@"Appearance", ^UIViewController *{ return nil; });
        appearance.searchIdentifier = [NSString stringWithFormat:@"row.%@.appearance", look];
        return pageOf(@"Look", @[accent, appearance]);
    };
    SGModPage *nativeLook = lookPage(@"appearance.native");
    SGModPage *redesignedLook = lookPage(@"appearance.redesigned");

    SGSearchForgetRecents();
    SGSettingsIndex *nativeIndex = [SGSettingsIndex new];
    [nativeIndex startWithRoot:nativeLook];
    while (nativeIndex.running) pass(nativeIndex);
    SGSettingsHit *nativeAccent = [nativeIndex hitsForQuery:@"accent color"].firstObject;
    check([nativeAccent.place isEqualToArray:@[@"row.appearance.native.accentcolor"]], @"the native look's setting is named the native look's");
    [nativeIndex rememberPlace:nativeAccent.place];
    // The look switches: the same titles are there, and the design's rows are named the design's.
    SGSettingsIndex *redesignedIndex = [SGSettingsIndex new];
    [redesignedIndex startWithRoot:redesignedLook];
    while (redesignedIndex.running) pass(redesignedIndex);
    check([redesignedIndex recentHits].count == 0, @"after a look switch the other look's place leads nowhere");
    SGSettingsHit *redesignedAccent = [redesignedIndex hitsForQuery:@"accent color"].firstObject;
    check([redesignedAccent.place isEqualToArray:@[@"row.appearance.redesigned.accentcolor"]] &&
          ![redesignedAccent.place isEqualToArray:nativeAccent.place],
          @"the redesign's setting of the same title is a place of its own");

    // A look that changes under one page that stays open (Redesigned UI flipped, restart put off): the rows are named
    // again by the page's own block each time the index starts, so a place made after the flip is the new look's and
    // a recent of the old look leads nowhere.
    __block NSString *storedLook = @"native";
    SGModRow *lookedRow = pageRow(@"Home", ^UIViewController *{ return pageOf(@"Home", @[row(@"Gradient", nil)]); });
    SGModPage *openRoot = pageOf(@"Retrine", @[lookedRow]);
    SGSettingsIndexRenamesWith(openRoot, ^{ lookedRow.searchIdentifier = [@"page.home." stringByAppendingString:storedLook]; });
    SGSearchForgetRecents();
    SGSettingsIndex *beforeFlip = [SGSettingsIndex new];
    [beforeFlip startWithRoot:openRoot];
    while (beforeFlip.running) pass(beforeFlip);
    SGSettingsHit *homeBefore = [beforeFlip hitsForQuery:@"home"].firstObject;
    check([homeBefore.place isEqualToArray:@[@"page.home.native"]], @"the page row is named for the look stored when the index starts");
    [history rememberPlace:homeBefore.place];
    storedLook = @"redesigned";
    SGSettingsIndex *afterFlip = [SGSettingsIndex new];
    [afterFlip startWithRoot:openRoot];
    while (afterFlip.running) pass(afterFlip);
    SGSettingsHit *homeAfter = [afterFlip hitsForQuery:@"home"].firstObject;
    check([homeAfter.place isEqualToArray:@[@"page.home.redesigned"]], @"after the stored look changes the same page row is named for the new look");
    check([[afterFlip hitsForQuery:@"gradient"].firstObject.place isEqualToArray:(@[@"page.home.redesigned", @"row.Gradient"])],
          @"and so are the rows under it");
    check([afterFlip recentHits].count == 0, @"a recent of the other look does not open this look's page");
    [afterFlip rememberPlace:homeAfter.place];
    check([afterFlip recentHits].count == 1 && [afterFlip recentHits].firstObject == homeAfter, @"a recent of this look opens it");

    // A language switch: the titles are translated, and the stored place still finds its row, because it holds names.
    SGModPage *translated = pageOf(@"외관", @[row(@"강조 색", nil)]);
    translated.sections[0].rows[0].searchIdentifier = @"row.appearance.native.accentcolor";
    SGSearchForgetRecents();
    [nativeIndex rememberPlace:nativeAccent.place];
    SGSettingsIndex *koreanIndex = [SGSettingsIndex new];
    [koreanIndex startWithRoot:translated];
    while (koreanIndex.running) pass(koreanIndex);
    check([titles([koreanIndex recentHits]) isEqual:@[@"강조 색"]], @"after a language switch the place finds the translated row");

    // A title two pages share: each row's own name tells them apart, so a recent opens the one it was.
    SGModRow *first = row(@"Volume", nil);
    first.searchIdentifier = @"row.a.volume";
    SGModRow *second = row(@"Volume", nil);
    second.searchIdentifier = @"row.b.volume";
    SGModPage *twins = [[SGModPage alloc] initWithTitle:@"Twins" intro:nil sections:@[
        SGSection(nil, @[first]),
        SGSection(nil, @[pageRow(@"Other", ^UIViewController *{ return pageOf(@"Other", @[second]); })]),
    ] footer:nil];
    SGSettingsIndex *twin = [SGSettingsIndex new];
    [twin startWithRoot:twins];
    while (twin.running) pass(twin);
    NSArray<SGSettingsHit *> *volumes = [twin hitsForQuery:@"volume"];
    check(volumes.count == 2, @"two rows of one title are both found");
    check(![volumes[0].place isEqualToArray:volumes[1].place], @"their places tell them apart");
    checkEveryHitIsUnique(volumes, @"two rows of one title");
    SGSearchForgetRecents();
    [twin rememberPlace:volumes[1].place];
    check([twin recentHits].count == 1 && [twin recentHits].firstObject == volumes[1],
          @"a place of one of two rows of a title finds that row, not the other");

    // A row the search cannot name is not remembered at all, and neither is a row under a page row it cannot name:
    // a place that guessed would open the wrong page after a change.
    SGModRow *anonymous = [SGModRow new];
    anonymous.title = @"Unnamed action";
    SGModRow *namelessPageRow = pageRow(@"Unnamed page", ^UIViewController *{ return pageOf(@"Under", @[row(@"Named row", nil)]); });
    namelessPageRow.searchIdentifier = nil;   // a page row has to be given one; take it away again
    SGModPage *unnamed = [[SGModPage alloc] initWithTitle:@"Unnamed" intro:nil sections:@[
        SGSection(nil, @[anonymous]),
        SGSection(nil, @[namelessPageRow]),
    ] footer:nil];
    SGSettingsIndex *nameless = [SGSettingsIndex new];
    [nameless startWithRoot:unnamed];
    while (nameless.running) pass(nameless);
    SGSettingsHit *unnamedHit = [nameless hitsForQuery:@"unnamed action"].firstObject;
    check(unnamedHit && unnamedHit.place == nil, @"a row with no name has no place");
    NSArray<SGSettingsHit *> *beneath = [nameless hitsForQuery:@"named row"];
    check(beneath.count == 1 && beneath.firstObject.place == nil, @"a row under a page row with no name has no place either");

    // A switch row is named by its key without being told one.
    SGModRow *switchRow = SGSwitchRow(@"Some switch", nil, @"spotifyglass.harness.someswitch");
    SGModPage *keyed = pageOf(@"Keyed", @[switchRow]);
    SGSettingsIndex *keyedIndex = [SGSettingsIndex new];
    [keyedIndex startWithRoot:keyed];
    SGSettingsHit *switchHit = [keyedIndex hitsForQuery:@"some switch"].firstObject;
    check([switchHit.place isEqual:@[@"spotifyglass.harness.someswitch"]],
          @"a switch row is remembered under the key it stores");

    printf("settings search: %lu/%lu passed\n", (unsigned long)(checks - failures), (unsigned long)checks);
    exit(failures ? 1 : 0);
}

@interface SearchLightTheme : NSObject <SGPageTheme>
@end
@implementation SearchLightTheme
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
- (UIColor *)accent { return UIColor.blueColor; }
- (UIColor *)canvas { return UIColor.whiteColor; }
- (UIColor *)card { return UIColor.whiteColor; }
- (UIColor *)primary { return UIColor.blackColor; }
- (UIColor *)secondary { return UIColor.darkGrayColor; }
- (UIColor *)hairline { return UIColor.grayColor; }
@end

static BOOL styled(UISearchBar *bar, UIColor *color, UIUserInterfaceStyle style) {
    return [bar.tintColor isEqual:color] && [bar.searchTextField.tintColor isEqual:color] &&
           bar.overrideUserInterfaceStyle == style;
}

static UIButton *clearButton(UIView *view) {
    if ([view isKindOfClass:UIButton.class] && [((UIButton *)view).currentTitle isEqual:@"Clear"]) return (UIButton *)view;
    for (UIView *child in view.subviews) {
        UIButton *button = clearButton(child);
        if (button) return button;
    }
    return nil;
}

@interface SearchRevealPage : SGModPage
@property (nonatomic, copy) NSString *revealedTitle;
@end
@implementation SearchRevealPage
- (void)revealRowTitled:(NSString *)title {
    self.revealedTitle = title;
    [super revealRowTitled:title];
}
@end

static SearchRevealPage *searchPage(void) {
    SGModRow *gated = row(@"Conditional", nil);
    gated.visible = ^BOOL { return SGFlag(kGate, NO); };
    SGModRow *suggestion = pageRow(@"Audio effects", ^UIViewController *{ return pageOf(@"Audio effects", @[]); });
    suggestion.searchSuggested = YES;
    suggestion.searchGoal = @"Adjust bass or equalizer settings";
    SGModRow *switchRow = SGOptionRow(@"Music haptics", nil, kGate);
    SGModRow *strength = row(@"Vibration strength", nil);
    strength.waitsOn = kGate;
    SGModRow *source = SGMenuRow(@"Background", @[@"Artwork", @"Photo"], ^{ return @"Artwork"; }, nil);
    SGModRow *photo = row(@"Choose image", nil);
    photo.visible = ^BOOL { return NO; };
    photo.searchPrerequisite = source;
    photo.searchRequirement = @"Photo";
    SearchRevealPage *page = [[SearchRevealPage alloc] initWithTitle:@"Settings" intro:nil sections:@[
        SGSection(nil, @[row(@"Example", nil), gated, suggestion, switchRow, strength, source, photo])] footer:nil];
    page.searchable = YES;
    [page loadViewIfNeeded];
    return page;
}

@interface SearchReloadTable : UITableView
@property (nonatomic) NSUInteger reloads;
@end
@implementation SearchReloadTable
- (void)reloadData {
    _reloads++;
    [super reloadData];
}
@end

static void checkRapidTyping(void) {
    SGModRow *mode = SGSearchKeywords(row(@"Mode", nil), @"Windows 7 Windows XP");
    mode.searchSuggested = YES;
    // Results reference their owner weakly. This test has no navigation stack to retain the page.
    __attribute__((objc_precise_lifetime)) SGModPage *page = pageOf(@"Settings", @[row(@"App layout", nil), mode, row(@"Appearance", nil)]);
    page.searchable = YES;
    [page loadViewIfNeeded];
    UISearchController *search = SGSettingsSearchField(page);
    UITableViewController *results = (id)search.searchResultsController;
    [results loadViewIfNeeded];
    SearchReloadTable *table = [[SearchReloadTable alloc] initWithFrame:CGRectMake(0, 0, 320, 44) style:UITableViewStyleInsetGrouped];
    results.tableView = table;
    table.delegate = results;
    table.dataSource = results;
    void (^type)(NSString *) = ^(NSString *text) {
        search.searchBar.text = text;
        [search.searchResultsUpdater updateSearchResultsForSearchController:search];
    };
    type(@"W");
    HARNESS_CHECK([table numberOfRowsInSection:1] == 1);
    NSUInteger baseline = table.reloads;
    NSString *word = @"Windows";
    for (NSUInteger i = 2; i <= word.length; i++) {
        table.contentOffset = CGPointMake(0, 8);
        type([word substringToIndex:i]);
        HARNESS_CHECK(table.contentOffset.y == -table.contentInset.top);
    }
    HARNESS_CHECK(table.reloads == baseline && [table numberOfRowsInSection:1] == 1);
    type(@"App");
    HARNESS_CHECK(table.reloads > baseline && [table numberOfRowsInSection:1] == 2);
    type(@"No such setting");
    SGSettingsIndex *index = [results valueForKey:@"index"];
    [index step];
    HARNESS_CHECK(!index.running && table.tableFooterView != nil);
    baseline = table.reloads;
    type(@"No such setting here");
    HARNESS_CHECK(table.reloads == baseline && [table numberOfRowsInSection:1] == 0);
    type(@"Mode");
    HARNESS_CHECK(table.tableFooterView == nil && [table numberOfRowsInSection:1] == 1);
    type(@"");
    HARNESS_CHECK([table numberOfRowsInSection:0] == 0 && [table numberOfRowsInSection:1] == 1);
    HARNESS_CHECK([table.delegate tableView:table viewForHeaderInSection:1] != nil);
    type(@"Mode");
    HARNESS_CHECK([table.delegate tableView:table viewForHeaderInSection:1] == nil);
}

static void deliverDefaults(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults];
    __block BOOL delivered = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ delivered = YES; });
    HARNESS_AWAIT(delivered);
}

static void checkRebuilds(SGModPage *page, BOOL active) {
    UISearchController *search = SGSettingsSearchField(page);
    UITableView *table = ((UITableViewController *)search.searchResultsController).tableView;
    __block NSUInteger builds = 0;
    SGSettingsIndexRenamesWith(page, ^{ builds++; });
    search.searchBar.text = @"Conditional";
    [search.searchResultsUpdater updateSearchResultsForSearchController:search];
    SGSettingsIndex *index = [search.searchResultsController valueForKey:@"index"];
    HARNESS_CHECK(index && !index.recentsOnly);
    HARNESS_CHECK((table.window != nil) == active);
    HARNESS_CHECK([table numberOfRowsInSection:1] == 0);
    NSUInteger baseline = builds;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSNumber *value = active ? @1 : @2;
    [store setObject:@{@"Requests":value} forKey:@"spotifyglass.adblock.counts"];
    [store setObject:@{@"Events":value} forKey:@"spotifyglass.privacy.counts"];
    [store setObject:@{@"badge":value} forKey:SGKeySeenNew];
    [store setObject:@[@{@"inode":value}] forKey:SGKeyLocalAudioImported];
    deliverDefaults();
    SGCounterStore *counter = [[SGCounterStore alloc] initWithKey:@"spotifyglass.adblock.counts"
                                                        prepare:^BOOL(NSMutableDictionary *counts) { return NO; }];
    [counter increment:@"Flush"];
    [counter flush];
    HARNESS_CHECK([store dictionaryForKey:@"spotifyglass.adblock.counts"][@"Flush"] != nil);
    [store setObject:value forKey:@"host.unrelated"];
    deliverDefaults();
    if (!active) [search.searchResultsController viewWillAppear:NO];
    HARNESS_CHECK(builds == baseline);
    SGSetEnabled(kGate, YES);
    deliverDefaults();
    if (!active) {
        HARNESS_CHECK(builds == baseline);
        [search.searchResultsController viewWillAppear:NO];
    }
    HARNESS_CHECK(builds == baseline + 1 && [table numberOfRowsInSection:1] == 1);
    NSLog(@"[harness] %@ bookkeeping rebuilds 0, visibility rebuilds 1", active ? @"active" : @"hidden");
    SGSetEnabled(kGate, NO);
    deliverDefaults();
    search.searchBar.text = @"";
    [search.searchResultsUpdater updateSearchResultsForSearchController:search];
    HARNESS_CHECK([table numberOfRowsInSection:0] == 1 && [table numberOfRowsInSection:1] == 1);
}

static void checkPrerequisiteSelection(SearchRevealPage *page) {
    UISearchController *search = SGSettingsSearchField(page);
    UITableView *results = ((UITableViewController *)search.searchResultsController).tableView;
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:1];
    UIListContentConfiguration *(^searchFor)(NSString *) = ^(NSString *query) {
        search.searchBar.text = query;
        [search.searchResultsUpdater updateSearchResultsForSearchController:search];
        HARNESS_CHECK([results numberOfRowsInSection:1] == 1);
        UITableViewCell *cell = [results.dataSource tableView:results cellForRowAtIndexPath:first];
        return (UIListContentConfiguration *)cell.contentConfiguration;
    };
    UIListContentConfiguration *choice = searchFor(@"Choose image");
    HARNESS_CHECK([choice.text isEqual:@"Choose image"] && [choice.secondaryText containsString:@"Choose Photo first."] &&
                  [choice.secondaryText containsString:@"Background"]);
    UIListContentConfiguration *strength = searchFor(@"Vibration strength");
    HARNESS_CHECK([strength.secondaryText isEqual:@"Turn on Music haptics first."]);
    [results.delegate tableView:results didSelectRowAtIndexPath:first];
    HARNESS_AWAIT(!search.active && [page.revealedTitle isEqual:@"Music haptics"]);
    HARNESS_CHECK(!SGFlag(kGate, NO) && [SGSearchRecents().firstObject isEqual:@[@"row.Vibration strength"]]);
}

static void checkSearchMargins(SGModPage *page) {
    UITableView *table = page.tableView;
    [table.window layoutIfNeeded];
    UISearchController *search = SGSettingsSearchField(page);
    UISearchBar *bar = search.searchBar;
    UISearchTextField *field = bar.searchTextField;
    CGRect frame = [bar convertRect:bar.bounds toView:table];
    CGRect pill = [field convertRect:field.bounds toView:table];
    NSLog(@"[harness] active=%d bar=%@ field=%@", search.active, NSStringFromCGRect(frame), NSStringFromCGRect(pill));
    HARNESS_CHECK(fabs(CGRectGetMidX(frame) - CGRectGetMidX(table.bounds)) <= 0.5);
    HARNESS_CHECK(fabs(CGRectGetMinX(pill) - table.layoutMargins.left) <= 0.5);
    if (!search.active) HARNESS_CHECK(fabs(CGRectGetMidX(pill) - CGRectGetMidX(table.bounds)) <= 0.5);
}

// Count actual label measurements as the table lays out repeatedly at the same width.
@interface SGNoteLabel : UILabel
@end
@interface MeasuringNote : SGNoteLabel
@property (nonatomic) NSUInteger measurements;
@end
@implementation MeasuringNote
- (CGSize)sizeThatFits:(CGSize)size {
    self.measurements++;
    return [super sizeThatFits:size];
}
@end

static void checkNoteLayout(void) {
    UITableView *table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 360, 480) style:UITableViewStyleInsetGrouped];
    UIView *wrapper = SGNote(@"A note");
    HARNESS_CHECK([wrapper.subviews.firstObject isKindOfClass:SGNoteLabel.class]);
    [wrapper.subviews.firstObject removeFromSuperview];
    MeasuringNote *label = [MeasuringNote new];
    label.text = @"A note";
    label.numberOfLines = 0;
    [wrapper addSubview:label];
    table.tableFooterView = wrapper;
    SGFitNote(table, wrapper, 12, 16);
    SGFitNote(table, wrapper, 12, 16);
    NSUInteger measured = label.measurements;
    CGFloat height = wrapper.bounds.size.height;
    for (NSUInteger i = 0; i < 120; i++) SGFitNote(table, wrapper, 12, 16);
    HARNESS_CHECK(measured && label.measurements == measured);
    label.text = [@"This page has no matching settings. " stringByPaddingToLength:240 withString:@"Try different words. " startingAtIndex:0];
    SGFitNote(table, wrapper, 12, 16);
    HARNESS_CHECK(wrapper.bounds.size.height > height);
    height = wrapper.bounds.size.height;
    table.frame = CGRectMake(0, 0, 210, 480);
    SGFitNote(table, wrapper, 12, 16);
    HARNESS_CHECK(wrapper.bounds.size.height > height);
}

static void checkFeatureMarks(UINavigationController *nav) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = [defaults dictionaryForKey:SGKeySeenNew];
    [defaults removeObjectForKey:SGKeySeenNew];
    __block NSUInteger opens = 0;
    SGModRow *link = SGWithNew(pageRow(@"Listening Heatmap", ^UIViewController *{
        opens++;
        return pageOf(@"History", @[]);
    }), @"fixture.history");
    link.searchLeaf = YES;
    __block double amount = 50;
    SGModRow *level = SGWithNew(SGSliderRow(@"Discovery", @"Familiar or new music", 0, 100, 1,
        ^double { return amount; }, ^(double n) { amount = n; }, nil), @"fixture.discovery");
    SGModPage *page = pageOf(@"Listening tools", @[link, level]);
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:page];
    [index step];
    HARNESS_CHECK(!index.running && opens == 0 && [index hitsForQuery:@"heatmap"].count == 1);
    HARNESS_CHECK(![defaults dictionaryForKey:SGKeySeenNew].count);
    UIViewController *host = nav.topViewController;
    [nav pushViewController:page animated:NO];
    UITableView *table = page.tableView;
    HARNESS_AWAIT(table.window && !nav.transitionCoordinator && table.visibleCells.count == 2);
    UITableViewCell *cell = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    UISlider *slider = nil;
    for (UIView *view in cell.contentView.subviews)
        if ([view isKindOfClass:UISlider.class]) slider = (UISlider *)view;
    HARNESS_CHECK(slider && [slider.accessibilityLabel hasPrefix:level.title] && ![slider.accessibilityLabel isEqual:level.title]);
    slider.value = 65;
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(amount == 65 && [slider.accessibilityLabel isEqual:level.title]);
    NSDictionary *seen = [defaults dictionaryForKey:SGKeySeenNew];
    HARNESS_CHECK([seen[level.markedNewAs] boolValue] && !seen[link.markedNewAs]);
    SGMarkVisitedPageSeen(link.page());
    HARNESS_CHECK(opens == 1 && [[defaults dictionaryForKey:SGKeySeenNew][link.markedNewAs] boolValue]);
    HARNESS_CHECK([nav popViewControllerAnimated:NO] == page);
    HARNESS_AWAIT(host.view.window && !nav.transitionCoordinator && !table.window);
    if (saved) [defaults setObject:saved forKey:SGKeySeenNew];
    else [defaults removeObjectForKey:SGKeySeenNew];
}

static void checkLiveRows(UINavigationController *nav) {
    checkFeatureMarks(nav);
    __block NSString *current = @"Quiet";
    __block NSUInteger menuReads = 0, linkReads = 0;
    SGSetEnabled(kGate, NO);
    SGModRow *gate = SGOptionRow(@"Enable", nil, kGate);
    SGModRow *menu = SGMenuRow(@"Level", @[@"Quiet", @"Loud"], ^NSString *{ menuReads++; return current; }, nil);
    menu.waitsOn = kGate;
    SGModRow *link = SGPageRow(@"Details", ^UIViewController *{ return [UIViewController new]; });
    link.info = @"About level";
    link.value = ^NSString *{ linkReads++; return current; };
    SGModPage *page = pageOf(@"Controls", @[gate, menu, link]);
    // A table nested inside the search page's table during scene connection can have
    // no visible cells. Exercise the real page lifecycle before testing visible-row ticks.
    UIViewController *host = nav.topViewController;
    [nav pushViewController:page animated:NO];
    UITableView *table = page.tableView;
    HARNESS_AWAIT(table.window && !nav.transitionCoordinator && table.visibleCells.count == 3);
    UISwitch *toggle = (UISwitch *)[table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].accessoryView;
    HARNESS_CHECK([toggle isKindOfClass:UISwitch.class] && !toggle.on);
    UITableViewCell *choice = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    UITableViewCell *details = [table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
    UIButton *initial = (UIButton *)choice.accessoryView;
    HARNESS_CHECK([initial isKindOfClass:UIButton.class]);
    HARNESS_CHECK(!initial.enabled && !initial.userInteractionEnabled);
    HARNESS_CHECK([initial.accessibilityValue isEqual:current]);
    HARNESS_CHECK(details.accessoryView.subviews.count == 2);
    menuReads = linkReads = 0;
    [page tick];
    HARNESS_CHECK(menuReads == 1 && linkReads == 1 && choice.accessoryView == initial);
    current = @"Loud";
    [page tick];
    UIButton *replacement = (UIButton *)choice.accessoryView;
    HARNESS_CHECK(menuReads == 2 && linkReads == 2 && replacement && replacement != initial);
    HARNESS_CHECK(!replacement.enabled && !replacement.userInteractionEnabled && [replacement.accessibilityValue isEqual:current]);
    HARNESS_CHECK(details.accessoryView.subviews.count == 2 && [details.accessoryView.subviews.firstObject isKindOfClass:UIButton.class]);
    if (!SGAccessibilityTextSize()) {
        UILabel *value = (id)details.accessoryView.subviews.lastObject.subviews.firstObject;
        HARNESS_CHECK([value isKindOfClass:UILabel.class] && [value.text isEqual:current]);
    }
    HARNESS_CHECK([nav popViewControllerAnimated:NO] == page);
    HARNESS_AWAIT(host.view.window && !nav.transitionCoordinator && !table.window);
}

// Hold the host's own splash past the last frame, as on a slow cold launch.
@interface SearchLaunchFixture : UIViewController
@end
@implementation SearchLaunchFixture
@end

@interface SGElisionLaunch : UIView
+ (void)coverLaunchController:(Class)controllerClass;
- (void)playInWindow:(UIWindow *)window motion:(SGRMotionMode)motion;
- (BOOL)contentReady;
- (void)dismiss:(NSNotification *)note;
@end

static SGElisionLaunch *checkElisionLaunch(UIWindow *window, BOOL quick) {
    [SGElisionLaunch coverLaunchController:SearchLaunchFixture.class];
    SearchLaunchFixture *fixture = [SearchLaunchFixture new];
    fixture.view.frame = window.bounds;
    UIView *image = [[UIView alloc] initWithFrame:fixture.view.bounds];
    [fixture.view addSubview:image];
    [window.rootViewController.view addSubview:fixture.view];
    [fixture.view setNeedsLayout];
    [fixture.view layoutIfNeeded];
    [fixture viewDidLayoutSubviews];
    UIView *cover = fixture.view.subviews.lastObject;
    HARNESS_CHECK(cover != image && CGRectEqualToRect(cover.frame, fixture.view.bounds));
    HARNESS_CHECK(!cover.userInteractionEnabled && cover.layer.zPosition > image.layer.zPosition);
    HARNESS_CHECK(CGColorGetAlpha(cover.backgroundColor.CGColor) == 1);
    [fixture.view setNeedsLayout];
    [fixture.view layoutIfNeeded];
    [fixture viewDidLayoutSubviews];
    HARNESS_CHECK(fixture.view.subviews.lastObject == cover);

    SGElisionLaunch *still = [[SGElisionLaunch alloc] initWithFrame:window.bounds];
    [still playInWindow:window motion:SGRMotionReduced];
    HARNESS_CHECK(still.window && still.alpha == 1 && ![still contentReady]);
    HARNESS_CHECK(still.subviews.firstObject.layer.sublayers.count == 3);
    for (CALayer *part in still.subviews.firstObject.layer.sublayers) {
        for (CALayer *face in part.sublayers) HARNESS_CHECK(!face.mask.animationKeys.count);
    }
    [still dismiss:nil];
    HARNESS_CHECK(!still.superview);

    SGElisionLaunch *launch = [[SGElisionLaunch alloc] initWithFrame:window.bounds];
    [launch playInWindow:window motion:quick ? SGRMotionSnappy : SGRMotionStandard];
    HARNESS_CHECK(launch.window == window && !launch.userInteractionEnabled && launch.accessibilityElementsHidden);
    HARNESS_CHECK(![launch hitTest:launch.center withEvent:nil] && launch.layer.opacity == 1);
    HARNESS_CHECK(![launch.layer animationForKey:@"opacity"] && ![launch contentReady]);
    NSArray<CALayer *> *layers = launch.subviews.firstObject.layer.sublayers;
    HARNESS_CHECK(layers.count == 4 && layers.lastObject.opacity == 0);
    for (NSUInteger i = 1; i <= 2; ++i) {
        HARNESS_CHECK(layers[i].sublayers.count == 3);
        for (CALayer *face in layers[i].sublayers) {
            CAKeyframeAnimation *fold = (id)[face.mask animationForKey:@"path"];
            HARNESS_CHECK(fold.values.count == 6 && !fold.repeatCount);
            HARNESS_CHECK(fabs(fold.duration - (quick ? 0.60 : 0.78)) < 0.001);
            HARNESS_CHECK(CGPathEqualToPath(((CAShapeLayer *)face.mask).path, (__bridge CGPathRef)fold.values.lastObject));
        }
    }
    [NSTimer scheduledTimerWithTimeInterval:0.89 repeats:NO block:^(NSTimer *timer) {
        HARNESS_CHECK(launch.window && launch.alpha == 1 && ![launch contentReady]);
        [fixture.view removeFromSuperview];
    }];
    return launch;
}

@interface SearchScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation SearchScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSString *domain = NSBundle.mainBundle.bundleIdentifier;
    NSDictionary *saved = [store persistentDomainForName:domain];
    atexit_b(^{
        if (saved) [store setPersistentDomain:saved forName:domain];
        else [store removePersistentDomainForName:domain];
    });
    [store removePersistentDomainForName:domain];
    BOOL redesign = [NSProcessInfo.processInfo.arguments containsObject:@"redesigned"];
    // The player transport reads the look in its focus layout constructor.
    // Set it in the launch arguments, before main, just as the player sees it.
    HARNESS_CHECK(SGRedesignedUIStored() == redesign);
    HARNESS_CHECK(SGRedesignedUI() == redesign);
    NSString *key = redesign ? @"spotifyglass.redesign.accent" : @"spotifyglass.accent";
    [[SGSettingsIndex new] rememberPlace:@[@"row.Example"]];
    SGModPage *cached = searchPage();
    UISearchBar *bar = SGSettingsSearchField(cached).searchBar;
    UIColor *initial = redesign ? [UIColor colorWithRed:139/255.0 green:92/255.0 blue:246/255.0 alpha:1]
        : [UIColor colorWithRed:30/255.0 green:215/255.0 blue:96/255.0 alpha:1];
    HARNESS_CHECK(styled(bar, initial, UIUserInterfaceStyleDark));
    SGSetInt(key, 0xFF00FF);
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.traitOverrides.displayScale = 2;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:cached];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
    SGElisionLaunch *launch = checkElisionLaunch(self.window, redesign);
    checkNoteLayout();
    if (redesign) checkPlayerStyleSettings();
    HarnessWhen(@"inactive search preference", ^BOOL {
        return !launch.superview && cached.tableView.window && cached.tableView.visibleCells.count && !nav.transitionCoordinator &&
               styled(bar, UIColor.magentaColor, UIUserInterfaceStyleDark);
    }, ^{
        puts("PASS Elision launch covers the host splash through the fold, reduced motion and cleanup");
        checkRapidTyping();
        checkLiveRows(nav);
        SearchRevealPage *page = searchPage();
        UISearchController *search = SGSettingsSearchField(page);
        HARNESS_CHECK(styled(search.searchBar, UIColor.magentaColor, UIUserInterfaceStyleDark));
        [nav pushViewController:page animated:NO];
        HARNESS_AWAIT(page.view.window && !nav.transitionCoordinator);
        checkSearchMargins(page);
        search.active = YES;
        [search.searchResultsUpdater updateSearchResultsForSearchController:search];
        UITableView *results = ((UITableViewController *)search.searchResultsController).tableView;
        HARNESS_CHECK([results numberOfRowsInSection:0] == 1);
        HARNESS_AWAIT(search.active && results.window && !search.transitionCoordinator);
        SGSettingsIndex *recent = [search.searchResultsController valueForKey:@"index"];
        HARNESS_CHECK(recent.recentsOnly && page.refreshPaused);
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:0];
        UITableViewCell *destination = [results.dataSource tableView:results cellForRowAtIndexPath:path];
        HARNESS_CHECK(destination.accessoryView && (destination.accessibilityTraits & UIAccessibilityTraitButton));
        checkSearchMargins(page);
        HARNESS_AWAIT(clearButton(results) != nil);
        HARNESS_CHECK([clearButton(results).tintColor isEqual:UIColor.magentaColor]);
        SGSetInt(key, 0x00FFFF);
        HARNESS_AWAIT(styled(search.searchBar, UIColor.cyanColor, UIUserInterfaceStyleDark) &&
                      styled(bar, UIColor.cyanColor, UIUserInterfaceStyleDark) &&
                      [clearButton(results).tintColor isEqual:UIColor.cyanColor]);
        SGPageColors = [SearchLightTheme new];
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:SGPageColors];
        HARNESS_CHECK([SGChevronView().tintColor isEqual:UIAccessibilityDarkerSystemColorsEnabled() ? UIColor.blackColor : UIColor.darkGrayColor]);
        HARNESS_CHECK(styled(search.searchBar, UIColor.blueColor, UIUserInterfaceStyleLight));
        HARNESS_CHECK(styled(bar, UIColor.blueColor, UIUserInterfaceStyleLight));
        HARNESS_AWAIT([clearButton(results).tintColor isEqual:UIColor.blueColor]);
        SGPageColors = nil;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:nil];
        HARNESS_CHECK(styled(search.searchBar, UIColor.cyanColor, UIUserInterfaceStyleDark));
        HARNESS_CHECK(styled(bar, UIColor.cyanColor, UIUserInterfaceStyleDark));
        HARNESS_AWAIT([clearButton(results).tintColor isEqual:UIColor.cyanColor]);
        HARNESS_CHECK(search.active && results.window && [results numberOfRowsInSection:1] == 1);
        [clearButton(results) sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_AWAIT([results numberOfRowsInSection:0] == 0 && [results numberOfRowsInSection:1] == 1);
        NSIndexPath *suggestion = [NSIndexPath indexPathForRow:0 inSection:1];
        UITableViewCell *item = [results.dataSource tableView:results cellForRowAtIndexPath:suggestion];
        HARNESS_CHECK([((UIListContentConfiguration *)item.contentConfiguration).text isEqual:@"Audio effects"]);
        HARNESS_CHECK([((UIListContentConfiguration *)item.contentConfiguration).secondaryText isEqual:@"Adjust bass or equalizer settings"]);
        HARNESS_CHECK(!SGSearchRecents().count);
        // Rebuilds verify that a new recent survives a change of visibility
        // in both the active and hidden search controllers.
        [[SGSettingsIndex new] rememberPlace:@[@"row.Example"]];
        checkRebuilds(page, YES);
        checkRebuilds(cached, NO);
        checkPrerequisiteSelection(page);
        HARNESS_AWAIT(!results.window && !search.transitionCoordinator);
        HARNESS_AWAIT(!page.refreshPaused && ![search.searchResultsController valueForKey:@"index"]);
        checkSearchMargins(page);
        printf("PASS settings search tint: %s, cached and active, preferences and theme, Clear\n", key.UTF8String);
        exit(0);
    });
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        NSArray *args = NSProcessInfo.processInfo.arguments;
        if ([args containsObject:@"native"] || [args containsObject:@"redesigned"])
            return UIApplicationMain(argc, argv, nil, nil);
        check([SGSearchInitials(@"번역") isEqual:@"ㅂㅇ"], @"syllable initials");
        check([SGSearchInitials(@"가사 설정") isEqual:@"ㄱㅅ ㅅㅈ"], @"initials retain spaces");
        check([SGSearchInitials(@"Font 번역") isEqual:@"font ㅂㅇ"], @"Latin folds around initials");
        check(SGSearchWordMatches(@"ㅂㅇ", @"번역", @"ㅂㅇ"), @"initials match");
        check(!SGSearchWordMatches(@"ㅂㅇ", @"가사 설정", @"ㄱㅅ ㅅㅈ"), @"different initials miss");
        check([SGSearchInitials(@"꿀") isEqual:@"ㄲ"], @"double consonant");
        check(SGSearchWordMatches(@"ㄲ", @"꿀", @"ㄲ"), @"double consonant matches");
        check(!SGSearchWordMatches(@"ㄱ", @"꿀", @"ㄲ"), @"single consonant does not match double");
        check(SGSearchWordMatches(@"ㄱㅅ", @"가사 font", @"ㄱㅅ font") &&
              SGSearchWordMatches(@"font", @"가사 font", @"ㄱㅅ font"), @"mixed query");
        check(!SGSearchWordMatches(@"ㄱㅅ", @"가사 font", @"가사 font"), @"initials do not read plain text");
        check(!SGSearchIsInitialsWord(@"font"), @"Latin query is not initials");
        check(!SGSearchStartsTitle(@"font", @"번역", @"ㅂㅇ"), @"unrelated Latin prefix misses");
        check(!SGSearchIsInitialsWord(@"ㅏ"), @"vowel is not an initial");
        check(SGSearchWordMatches(@"ㅏ", @"ㅏ", SGSearchInitials(@"ㅏ")), @"vowel matches literal text");
        check(SGSearchStartsTitle(@"ㅂㅇ", @"번역", @"ㅂㅇ"), @"initial title prefix");
        check(SGSearchStartsTitle(@"ㄱㅅ ㅅㅈ", @"가사 설정", @"ㄱㅅ ㅅㅈ"), @"spaced initial title prefix");
        check(SGSearchStartsTitle(@"번", @"번역", @"ㅂㅇ"), @"plain title prefix");
        check(!SGSearchStartsTitle(@"ㅂㅇ", @"가사 설정", @"ㄱㅅ ㅅㅈ"), @"unrelated initial prefix misses");
        runChecks();
    }
    return 0;
}
