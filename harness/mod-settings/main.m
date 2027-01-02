// Mod Settings' main page as App/ModSettings.x builds it, opened the way holding Home opens it
// (SGOpenModSettings), with the real App/Pages.m behind its Redesigned UI switch and the real Settings/
// framework and About page; stubs.m stands in for other pages and actions. The launch line sets the look up and then plays
// actions, one every 0.9 s from 1 s in; screenshot after.
//
//     THEOS=$HOME/theos ./build.sh && xcrun simctl install <udid> build/ModSettingsHarness.app
//     xcrun simctl launch <udid> com.retrine.modsettingsharness [setup...] [action...]
//
// Setup: redesign (Redesigned UI stored on), warning (a red environment row at the top), keep (the stored
// look stays; otherwise it is cleared first), system (the window in the system's appearance under a dark
// navigation stack, as Spotify's is; light-check.sh).
// Actions: toggle=<section>.<row> (that row's switch flipped the way a tap does), cancel (the alert that
// switch brings up closed with Later), bottom (scrolled to the end), dump (the rows of each section and
// what each reads beside its chevron, to the log), gated (a page of a switch, ten rows, a headed and noted
// section of twelve rows shown only while the switch is on, and a row that comes by itself), later (that row
// let come; the page's ticker brings it), top (scrolled to the start), layout (the scroll offset, and each
// section's rows and heading and note heights, to the log), needs (the Lock screen artwork section below iOS
// 26), tap=<section>.<row> (that row selected, and the alert it brings up logged), rows (the row the mod adds to
// Spotify's settings list and drawer, after each list is emptied of its subviews, counted to the log), alerts (a
// page of SGModPage's alerts) with info, lock and toggle=0.1 bringing each up, information (SGPresentInformation
// over the page), look (the controller on top, its appearance and its presentation's, and its frame, to the log).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGPowerMode.h"
#import "Core/SGAccentWash.h"
#import "Native/Home/Home.h"
#import "Settings/SGPage.h"
#import "Settings/SGModPage.h"
#import "Settings/SGVisualGallery.h"
#import "Settings/SGPageStyle.h"
#import <CoreText/SFNTLayoutTypes.h>
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Flags/Flags.h"
#import "Shared/Gestures/Gestures.h"
#import "App/About/About.h"
#import "App/Appearance/Studio.h"
#import "App/Pages.h"
#import "Core/SGVisualMode.h"
#import "App/Onboarding/Onboarding.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "../harness-wait.h"
#import <stdatomic.h>

extern atomic_uint playbackReads;
extern BOOL holdPlaybackResult;
extern dispatch_block_t heldPlaybackResult;

// Spotify's page protocol, so SGRegisterPages finds one and the page is pushed as on the phone.
@protocol SPTPageController <NSObject>
@end

// Settings/SGSettingsIndex.m's search rules, tested without a search bar.
#import "Settings/SGSettingsIndex.h"
#import "Settings/SGSettingsSearch.h"

// A page of the search's own: rows whose titles stand in for real settings, and one row that opens a page under it.
// The real SGSettingsResults and the real UISearchController are what the checks drive.
@interface SGSearchFixturePage : SGModPage
@property(nonatomic,strong) UINavigationController *fallback;
@end
@implementation SGSearchFixturePage
- (void)presentViewController:(UIViewController *)page animated:(BOOL)animated completion:(void (^)(void))completion {
    if ([page isKindOfClass:UINavigationController.class]) self.fallback=(id)page;
    else [super presentViewController:page animated:animated completion:completion];
}
@end
static SGModPage *searchHarnessPage(void) {
    SGModRow *plain = SGModRow.new;
    plain.title = @"Plain row";
    plain.key = @"spotifyglass.harness.search.plain";
    SGModRow *under = SGModRow.new;
    under.title = @"Second row";
    under.key = @"spotifyglass.harness.search.second";
    under.markedNewAs = @"fixtureChild";
    SGModRow *page = SGWithNew(SGPageRow(@"Live Activity", ^UIViewController *{
        return [[SGModPage alloc] initWithTitle:@"Live Activity" intro:nil
                                       sections:@[SGSection(nil, @[under])] footer:nil];
    }), @"fixturePage");
    page.searchIdentifier = @"page.liveactivity";
    SGModRow *foreign = SGPageRow(@"Pixie Download Manager", ^UIViewController *{
        UIViewController *result=[UIViewController new];result.title=@"Unregistered page";return result;
    });
    return [[SGSearchFixturePage alloc] initWithTitle:@"Search" intro:nil sections:@[
        SGSection(nil, @[plain]),
        SGSection(nil, @[page,foreign]),
    ] footer:nil];
}

// The field's results table is the search's own: for an empty field (the recents' case) and an emptied one, the field
// must be showing it. UIKit's own rule, left on, takes it away whenever the text is empty.
static NSUInteger searchControllerChecks(void) {
    __block NSUInteger failures = 0;
    void (^check)(BOOL, NSString *) = ^(BOOL ok, NSString *what) {
        if (!ok) {
            failures++;
            fprintf(stderr, "[harness] search controller FAIL %s\n", what.UTF8String);
        }
    };
    // Two places to show on the empty field, stored the way the results would store them.
    SGSearchForgetRecents();
    SGSettingsIndex *history = [SGSettingsIndex new];
    [history rememberPlace:@[@"page.liveactivity"]];
    [history rememberPlace:@[@"spotifyglass.harness.search.plain"]];

    SGModPage *page = searchHarnessPage();
    page.searchable = YES;
    // The field is made in viewDidLoad, which the page needs a window for.
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
    window.rootViewController = nav;
    window.hidden = NO;
    [page loadViewIfNeeded];
    [page viewDidAppear:NO];
    UISearchController *search = SGSettingsSearchField(page);
    check(search != nil, @"a searchable page heads itself with a field");
    check(search.searchResultsController != nil, @"the field shows the search's own results table");
    // UIKit's default is the field's automatic rule, which hides the results table until something is typed and takes
    // it away again when the text is cleared; the search takes the field off that rule when it attaches it.
    check(search.automaticallyShowsSearchResultsController == NO,
          @"the field's automatic results rule is off, so an empty field still shows the results");

    // An empty field, up: the recents' table is what shows, and it holds them.
    search.active = YES;
    check(search.showsSearchResultsController, @"an empty field up shows its results");
    UITableView *table = ((UITableViewController *)search.searchResultsController).tableView;
    [search.searchResultsController loadViewIfNeeded];
    NSInteger recents = [table.dataSource tableView:table numberOfRowsInSection:0];
    check(recents == 2, @"the empty field's results hold both stored places");

    id<UISearchResultsUpdating> updater = (id<UISearchResultsUpdating>)search.searchResultsController;
    // Typed, then cleared: the table stays, and the recents come back.
    search.searchBar.text = @"plain";
    [updater updateSearchResultsForSearchController:search];
    check(search.showsSearchResultsController && [table.dataSource tableView:table numberOfRowsInSection:1] == 1,
          @"a typed query shows its row");
    search.searchBar.text = @"";
    [updater updateSearchResultsForSearchController:search];
    check(search.showsSearchResultsController, @"an emptied field still shows its results");
    check([table.dataSource tableView:table numberOfRowsInSection:0] == 2, @"the recents are back on an emptied field");

    // Closing the field takes its table down with it (UIKit's own dismissal), and the search leaves it down until the
    // field is up again, so a page whose field was closed does not keep a table over it.
    search.showsSearchResultsController = NO;
    check(!search.showsSearchResultsController, @"a closed field shows no results");
    // Up again with nothing typed: the table comes back, the recents with it.
    search.showsSearchResultsController = YES;
    check([table.dataSource tableView:table numberOfRowsInSection:0] == 2, @"up again, the recents are shown once more");

    search.searchBar.text=@"Pixie Download Manager";
    [updater updateSearchResultsForSearchController:search];
    if ([table.dataSource tableView:table numberOfRowsInSection:1]==1) {
        [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
        [search.delegate didDismissSearchController:search];
        check(nav.topViewController==page && [((SGSearchFixturePage *)page).fallback.topViewController.title isEqual:@"Unregistered page"],
              @"nonconforming search destination is presented outside the host stack");
    }else check(NO,@"Pixie row is indexed");

    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = [store dictionaryForKey:SGKeySeenNew];
    [store removeObjectForKey:SGKeySeenNew];
    search.active = YES;
    search.searchBar.text = @"Live Activity";
    [updater updateSearchResultsForSearchController:search];
    HARNESS_CHECK([table.dataSource tableView:table numberOfRowsInSection:1] > 0);
    [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
    [search.delegate didDismissSearchController:search];
    NSDictionary *seen = [store dictionaryForKey:SGKeySeenNew];
    [store setObject:saved forKey:SGKeySeenNew];
    HARNESS_CHECK([seen[@"fixturePage"] boolValue] && ![seen[@"fixtureChild"] boolValue]);

    SGSearchForgetRecents();
    window.hidden = YES;
    fprintf(stderr, "[harness] search controller checks: %lu failure(s)\n", (unsigned long)failures);
    return failures;
}

// Previewing another look keeps the stored value and any pending first-launch choice until Set.
static void checkLayoutSettings(SGModRow *layout) {
    HARNESS_CHECK(layout.choice && layout.page && layout.value);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id old = [prefs objectForKey:SGRKeyHomeLayout];
    id pending = [prefs objectForKey:SGKeyLayoutChoicePending];
    [prefs setObject:@"fixture" forKey:SGKeyLayoutChoicePending];
    for (NSNumber *stored in @[@(-1), @4, @0, @1, @3, @2]) {
        SGSetInt(SGRKeyHomeLayout, stored.integerValue);
        UIViewController *picker = layout.page();
        SGVisualGallery *gallery = (id)picker.view;
        HARNESS_CHECK([gallery isKindOfClass:SGVisualGallery.class]);
        NSInteger current = (NSUInteger)stored.integerValue < 4 ? stored.integerValue : SGRLayoutClassic;
        UIPageControl *dots = [gallery valueForKey:@"dots"];
        HARNESS_CHECK(gallery.savedIndex == current && gallery.selectedIndex == current && dots.numberOfPages == 4);
        HARNESS_CHECK([dots.accessibilityLabel isEqual:layout.value()]);
        NSInteger other = (current + 1) % 4;
        gallery.selectedIndex = other;
        HARNESS_CHECK(gallery.selectedIndex == other && gallery.savedIndex == current);
        HARNESS_CHECK([dots.accessibilityLabel isEqual:SGLayoutChoiceNames()[other]] && gallery.notes[other].length);
        if (current != SGRLayoutFocus) gallery.onBack();
        HARNESS_CHECK(SGInt(SGRKeyHomeLayout, 99) == stored.integerValue);
        HARNESS_CHECK([prefs objectForKey:SGKeyLayoutChoicePending]);
        if (current != SGRLayoutFocus) continue;
        gallery.frame = CGRectMake(0, 0, 390, 844);
        [gallery layoutIfNeeded];
        HARNESS_CHECK(gallery.currentPreview && [dots.accessibilityHint containsString:SGRestartNote]);
        UIButton *apply = [gallery valueForKey:@"apply"];
        [apply sendActionsForControlEvents:UIControlEventTouchUpInside];
        HARNESS_CHECK(SGInt(SGRKeyHomeLayout, 99) == SGRLayoutGallery && !SGRestartPending());
        HARNESS_CHECK([layout.value() isEqual:dots.accessibilityLabel]);
        HARNESS_CHECK(![prefs objectForKey:SGKeyLayoutChoicePending]);
        break;
    }
    [prefs setObject:old forKey:SGRKeyHomeLayout];
    [prefs setObject:pending forKey:SGKeyLayoutChoicePending];
    SGPrefsChanged();
}

// Rebuild the real switch between taps. The simulator normally never enters
// Low Power Mode, which would hide a mismatch between the row and renderer.
static void checkOptimizedMode(SGModRow *power) {
    HARNESS_CHECK(power.defaultOn && !power.inverted && power.changed);
    if (!power.changed) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id old = [defaults objectForKey:power.key], stock = [defaults objectForKey:SGKeyStock];
    [defaults removeObjectForKey:power.key];
    [defaults removeObjectForKey:SGKeyStock];
    SGPrefsChanged();

    Method method = class_getInstanceMethod(NSProcessInfo.processInfo.class, @selector(isLowPowerModeEnabled));
    __block BOOL lowPower = NO;
    IMP fake = imp_implementationWithBlock(^BOOL(id process) { return lowPower; });
    IMP original = method_setImplementation(method, fake);
    Method thermal = class_getInstanceMethod(NSProcessInfo.processInfo.class, @selector(thermalState));
    __block NSProcessInfoThermalState heat = NSProcessInfoThermalStateNominal;
    IMP fakeHeat = imp_implementationWithBlock(^NSProcessInfoThermalState(id process) { return heat; });
    IMP originalHeat = method_setImplementation(thermal, fakeHeat);
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    UISwitch *(^openSwitch)(void) = ^UISwitch *{
        SGModPage *page = [[SGModPage alloc] initWithTitle:power.title intro:nil
                                                  sections:@[SGSection(nil, @[power])] footer:nil];
        window.rootViewController = page;
        window.hidden = NO;
        [page.tableView layoutIfNeeded];
        NSIndexPath *path = [NSIndexPath indexPathForRow:0 inSection:0];
        return (UISwitch *)[page.tableView cellForRowAtIndexPath:path].accessoryView;
    };
    UISwitch *toggle = openSwitch();
    HARNESS_CHECK(toggle.isOn && !SGOptimizedModeActive() && ![defaults objectForKey:power.key]);
    heat = NSProcessInfoThermalStateFair;
    HARNESS_CHECK(SGOptimizedModeActive() && ![defaults objectForKey:power.key]);
    heat = NSProcessInfoThermalStateNominal;
    HARNESS_CHECK(!SGOptimizedModeActive());
    lowPower = YES;
    HARNESS_CHECK(SGOptimizedModeActive());
    for (NSNumber *enabled in @[@NO, @YES, @NO]) {
        toggle.on = enabled.boolValue;
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK([[defaults objectForKey:power.key] isEqual:enabled]);
        lowPower = NO;
        HARNESS_CHECK(!SGOptimizedModeActive());
        heat = NSProcessInfoThermalStateFair;
        HARNESS_CHECK(SGOptimizedModeActive() == enabled.boolValue);
        heat = NSProcessInfoThermalStateNominal;
        SGPrefsChanged();
        toggle = openSwitch();
        HARNESS_CHECK(toggle && toggle.isOn == enabled.boolValue);
        lowPower = YES;
        HARNESS_CHECK(SGOptimizedModeActive() == enabled.boolValue);
    }
    [defaults removeObjectForKey:power.key];
    SGSetEnabled(SGKeyStock, YES);
    HARNESS_CHECK(!openSwitch().isOn && !SGOptimizedModeActive());
    window.hidden = YES;
    method_setImplementation(thermal, originalHeat);
    imp_removeBlock(fakeHeat);
    method_setImplementation(method, original);
    imp_removeBlock(fake);
    [defaults setObject:stock forKey:SGKeyStock];
    [defaults setObject:old forKey:power.key];
    SGPrefsChanged();
    power.changed(SGEnabled(power.key));
}

@interface StudioLightTheme : NSObject <SGPageTheme>
@end
@implementation StudioLightTheme
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
- (UIColor *)accent { return UIColor.blueColor; }
- (UIColor *)canvas { return UIColor.whiteColor; }
- (UIColor *)card { return UIColor.whiteColor; }
- (UIColor *)primary { return UIColor.blackColor; }
- (UIColor *)secondary { return UIColor.darkGrayColor; }
- (UIColor *)hairline { return UIColor.lightGrayColor; }
@end

@protocol HeaderLayout <NSObject>
- (CGFloat)layoutForWidth:(CGFloat)width inset:(CGFloat)inset;
@end

@protocol StudioAccentPicker <NSObject>
- (UIViewController *)accentGalleryPage;
@end

static void checkStudioAccentGallery(UIView<StudioAccentPicker> *header) {
    UIControl *hero = [header valueForKey:@"preview"];
    HARNESS_CHECK([hero isKindOfClass:UIControl.class] && (hero.accessibilityTraits & UIAccessibilityTraitButton));
    HARNESS_CHECK([[hero actionsForTarget:header forControlEvent:UIControlEventTouchUpInside] containsObject:@"openAccentGallery"]);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    BOOL redesigned = SGRedesignedUIStored();
    NSString *key = redesigned ? SGRKeyAccent : SGKeyAccent;
    NSString *custom = redesigned ? SGRKeyAccentCustom : SGKeyAccentCustom;
    id previous = [prefs objectForKey:key], saved = [prefs objectForKey:custom], automatic = [prefs objectForKey:SGRKeyAccentAuto];
    NSString *icon = UIApplication.sharedApplication.alternateIconName;
    SGSetInt(key, -1);
    SGSetInt(custom, -1);
    SGSetEnabled(SGRKeyAccentAuto, YES);
    __attribute__((objc_precise_lifetime)) UIViewController *page = [header accentGalleryPage];
    SGVisualGallery *gallery = (id)page.view;
    UIPageControl *dots = [gallery valueForKey:@"dots"];
    HARNESS_CHECK([gallery isKindOfClass:SGVisualGallery.class] && dots.numberOfPages == 11 && gallery.savedIndex == 1);
    gallery.frame = CGRectMake(0, 0, 390, 844);
    [gallery layoutIfNeeded];
    NSMutableSet *colors = [NSMutableSet new];
    for (NSInteger i = 0; i < dots.numberOfPages; i++) {
        gallery.selectedIndex = i;
        UIView *sample = gallery.currentPreview;
        [sample layoutIfNeeded];
        UIImageView *paint = [sample valueForKey:@"paint"];
        UILabel *hex = [sample valueForKey:@"subtitle"];
        HARNESS_CHECK(sample.class == hero.class && paint.image && hex.text.length == 7);
        HARNESS_CHECK(!CGRectIntersectsRect(paint.frame, hex.frame) && CGRectContainsRect(sample.bounds, paint.frame));
        [colors addObject:hex.text];
        HARNESS_CHECK(SGInt(key, 0) == -1 && SGInt(custom, 0) == -1 && SGFlag(SGRKeyAccentAuto, NO));
    }
    HARNESS_CHECK(colors.count == 11);
    gallery.onBack();
    HARNESS_CHECK(SGInt(key, 0) == -1 && SGFlag(SGRKeyAccentAuto, NO));

    SGSetInt(key, 0x123456);
    page = [header accentGalleryPage];
    gallery = (id)page.view;
    gallery.frame = CGRectMake(0, 0, 844, 390);
    [gallery layoutIfNeeded];
    dots = [gallery valueForKey:@"dots"];
    HARNESS_CHECK(dots.numberOfPages == 12 && gallery.savedIndex == 11 && gallery.selectedIndex == 11);
    gallery.selectedIndex = 2;
    HARNESS_CHECK(SGInt(key, 0) == 0x123456 && SGFlag(SGRKeyAccentAuto, NO));
    gallery.onSet(2);
    HARNESS_CHECK(SGInt(key, 0) == SGRBurgundyAccent && SGInt(custom, 0) == 0x123456);
    HARNESS_CHECK(SGFlag(SGRKeyAccentAuto, NO) == !redesigned);
    page = [header accentGalleryPage];
    gallery = (id)page.view;
    HARNESS_CHECK(gallery.savedIndex == 2 && ((UIPageControl *)[gallery valueForKey:@"dots"]).numberOfPages == 12);
    gallery.onSet(11);
    HARNESS_CHECK(SGInt(key, 0) == 0x123456);
    NSString *current = UIApplication.sharedApplication.alternateIconName;
    HARNESS_CHECK(icon == current || [icon isEqual:current]);
    [prefs setObject:previous forKey:key];
    [prefs setObject:saved forKey:custom];
    [prefs setObject:automatic forKey:SGRKeyAccentAuto];
    SGPrefsChanged();
    SGRefreshAccentWash();
}

@interface SGStudioIconTile : UIControl
- (instancetype)initWithName:(NSString *)name;
- (void)loadPictureIfNeeded;
@end
@interface SGStudioIconScroll : UIScrollView
- (void)displayTiles:(NSArray<SGStudioIconTile *> *)tiles;
@end
@interface StudioTileProbe : SGStudioIconTile
@property (nonatomic) NSUInteger requests;
@end
@implementation StudioTileProbe
- (void)loadPictureIfNeeded {
    self.requests++;
    [super loadPictureIfNeeded];
}
@end

static void checkIconStrip(void) {
    SGStudioIconScroll *strip = [[SGStudioIconScroll alloc] initWithFrame:CGRectMake(0, 0, 320, 108)];
    NSMutableArray<StudioTileProbe *> *tiles = [NSMutableArray array];
    for (NSUInteger i = 0; i < 24; i++) {
        StudioTileProbe *tile = [[StudioTileProbe alloc] initWithName:nil];
        tile.frame = CGRectMake(i * 84, 0, 84, 108);
        [strip addSubview:tile];
        [tiles addObject:tile];
        HARNESS_CHECK(!((UIImageView *)[tile valueForKey:@"image"]).image);
    }
    strip.contentSize = CGSizeMake(tiles.count * 84, 108);
    [strip displayTiles:tiles];
    for (NSUInteger i = 0; i < 120; i++) {
        [strip setNeedsLayout];
        [strip layoutIfNeeded];
    }
    for (NSUInteger i = 0; i < tiles.count; i++) HARNESS_CHECK(tiles[i].requests == (i < 5));
    strip.contentOffset = CGPointMake(12 * 84, 0);
    [strip layoutIfNeeded];
    for (NSUInteger i = 0; i < tiles.count; i++) HARNESS_CHECK(tiles[i].requests == (i < 5 || (i >= 11 && i < 17)));
}

static void checkSettingsHeaders(void) {
    checkIconStrip();
    id<SGPageTheme> saved = SGPageColors;
    SGPageColors = [StudioLightTheme new];
    UITableViewController *appearance = (id)SGStudioAppearancePage(@[]);
    UITableViewController *about = (id)SGAboutPage();
    UIView<HeaderLayout> *header = (id)appearance.tableView.tableHeaderView;
    UIView<HeaderLayout> *identity = (id)about.tableView.tableHeaderView;
    HARNESS_CHECK(header && identity);
    UIView *preview = [header valueForKey:@"preview"];
    UILabel *name = [identity valueForKey:@"name"], *title = [preview valueForKey:@"title"];
    UILabel *accent = [header valueForKey:@"accentName"];
    HARNESS_CHECK([name.textColor isEqual:UIColor.blackColor] && SGColorReadsOn(title.textColor, preview.backgroundColor, 4.5));
    HARNESS_CHECK(SGColorReadsOn(accent.textColor, SGPageBackground(), 4.5));
    CGFloat height = [header layoutForWidth:320 inset:16];
    HARNESS_CHECK(height > 0 && preview.frame.size.width == 288);
    UIButton *collections = [header valueForKey:@"collectionButton"];
    UIMenu *menu = collections.menu;
    for (NSUInteger i = 0; i < 120; i++) HARNESS_CHECK([header layoutForWidth:320 inset:16] == height);
    [NSNotificationCenter.defaultCenter postNotificationName:SGAccentWashDidChangeNotification object:nil];
    HARNESS_CHECK(collections.menu == menu && preview.accessibilityValue.length);
    [header layoutForWidth:440 inset:24];
    HARNESS_CHECK(preview.frame.size.width == 392);
    checkStudioAccentGallery((id)header);
    identity.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    [identity layoutForWidth:320 inset:16];
    UIImageView *logo = [identity valueForKey:@"logo"];
    HARNESS_CHECK(CGRectGetMinX(logo.frame) == 16);
    identity.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [identity layoutForWidth:320 inset:16];
    HARNESS_CHECK(CGRectGetMaxX(logo.frame) == 304);
    SGPageColors = saved;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPageThemeDidChange object:saved];
    HARNESS_CHECK([name.textColor isEqual:SGPagePrimary()]);
}

#import "mode-preview-check.inc"

// A real search over the page Mod Settings makes: the places its rows are stored as are the rows' own names (their
// searchIdentifier, else their key), never their titles, so a place survives a language switch and a look switch.
static NSUInteger searchPlacesChecks(void) {
    __block NSUInteger failures = 0;
    void (^check)(BOOL, NSString *) = ^(BOOL ok, NSString *what) {
        if (!ok) {
            failures++;
            fprintf(stderr, "[harness] search places FAIL %s\n", what.UTF8String);
        }
    };
    SGSearchForgetRecents();
    // The page the app opens, over a navigation stack of the harness's own.
    UIViewController *home = [UIViewController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:home];
    UIWindow *window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    window.rootViewController = nav;
    window.hidden = NO;
    SGOpenModSettings(home.view);
    SGModPage *page = (SGModPage *)nav.topViewController;
    [page loadViewIfNeeded];
    SGSettingsIndex *index = [SGSettingsIndex new];
    NSArray *headings = @[SGL(@"settings.main.look.header", @"Look & navigation"), SGL(@"settings.main.screens.header", @"Screens"),
        SGL(@"settings.main.audio.header", @"Audio & playback"), SGL(@"settings.main.outside.header", @"Outside Spotify & devices"),
        SGL(@"settings.main.privacy.header", @"Privacy, network & downloads"), SGL(@"settings.main.advanced.header", @"Advanced & about")];
    NSMutableArray *namedSections = [NSMutableArray array];
    NSArray<SGModRow *> *shortcuts = [[page.banner valueForKey:@"buttons"] valueForKey:@"row"];
    check(shortcuts.count == 6 && [shortcuts[3].searchIdentifier isEqual:@"page.dj"] &&
          [shortcuts[4].searchIdentifier isEqual:@"page.automix"], @"both mixers remain one tap away");
    SGModRow *guide = [page.banner valueForKey:@"guideRow"];
    BOOL optimized = SGEnabled(SGKeyOptimizeLowPower);
    SGModPage *goals = (id)guide.page();
    check(SGEnabled(SGKeyOptimizeLowPower) == optimized, @"opening the guide does not change Optimized mode");
    check(goals.sections.count == 3 && goals.sections[1].rows.firstObject.page &&
          [goals.sections[1].rows.firstObject.page().title isEqual:SGL(@"settings.lyrics.translation_ai.title", @"Translation & AI")],
          @"the guide opens the actual translation controls");
    SGModRow *power = nil, *layout = nil, *visual = nil, *schedule = nil, *albumThemes = nil, *listening = nil;
    SGModSection *quick = page.sections[page.sections.count - 3];
    check([quick.title isEqual:SGL(@"settings.main.quick_access.header", @"Quick access")] && quick.rows.count == 2,
          @"quick access follows warnings, ahead of categories");
    SGModRow *styles = quick.rows.firstObject;
    check([styles.searchIdentifier isEqual:@"page.player.styles"] && styles.page && styles.value &&
          styles.value().length && styles.visible && styles.symbol.length, @"the first shortcut shows the current player style");
    SGModRow *discord = page.sections.lastObject.rows.firstObject;
    check(page.sections.lastObject.rows.count == 1 && [discord.searchIdentifier isEqual:@"community.discord"] &&
          discord.action && discord.subtitle.length && !discord.page, @"Discord is a single link below all settings");
    for (SGModRow *link in page.sections[page.sections.count - 2].rows) {
        check([link.searchIdentifier hasPrefix:@"category."] && link.subtitle.length, @"categories preview their settings");
        SGModPage *child = link.page ? (SGModPage *)link.page() : nil;
        check([child isKindOfClass:SGModPage.class] && [child.title isEqual:link.title] &&
              child.sections.firstObject.rows.count && child.tiles, @"each category opens a named page with its settings");
        if ([link.title isEqual:headings[2]]) {
            for (SGModRow *row in child.sections.firstObject.rows)
                if ([row.searchIdentifier isEqual:@"listening.tools"]) listening = row;
        }
        if ([link.title isEqual:headings.firstObject]) {
            for (SGModRow *row in child.sections.firstObject.rows) {
                if ([row.key isEqual:SGKeyOptimizeLowPower]) power = row;
                if ([row.searchIdentifier isEqual:SGRKeyHomeLayout]) layout = row;
                if ([row.searchIdentifier isEqual:@"appearance.schedule"]) schedule = row;
                if ([row.searchIdentifier isEqual:@"appearance.albumThemes"]) albumThemes = row;
                if ([row.searchIdentifier isEqual:@"spotifyglass.redesign.visualMode"]) {
                    visual = row;
                    NSArray *rows = child.sections.firstObject.rows;
                    check(layout && [rows indexOfObject:layout] + 1 == [rows indexOfObject:visual], @"Mode follows App layout");
                }
            }
        }
        [namedSections addObject:link.title];
    }
    check([namedSections isEqual:headings], @"six categories in navigation order");
    SGModRow *quickPower = quick.rows.lastObject;
    check(quickPower.searchShortcut && [quickPower.key isEqual:power.key] && quickPower.defaultOn == power.defaultOn &&
          [quickPower.info isEqual:power.subtitle] && quickPower.changed == power.changed,
          @"the direct Optimized mode switch shares its preference, explanation and change handler");
    SGModRow *reduce = goals.sections.lastObject.rows.firstObject;
    check([reduce.key isEqual:power.key] && reduce.defaultOn == power.defaultOn && reduce.changed == power.changed,
          @"the guide and the directory share one optimized mode switch");
    checkLayoutSettings(layout);
    check(visual.choice && visual.visible, @"the visual mode picker is searchable");
    check(listening.page && listening.page(), @"Audio & playback opens Listening tools");
    check([listening.markedNewAs isEqual:@"160.listening.tools"] &&
          [schedule.markedNewAs isEqual:@"160.listening.schedule"] &&
          [albumThemes.markedNewAs isEqual:@"160.listening.albumThemes"],
          @"new listening and appearance pages have independent New pills");
    check(schedule.page && albumThemes.page && schedule.visible && albumThemes.visible &&
          schedule.visible() == visual.visible() && albumThemes.visible() == visual.visible(),
          @"automatic mode settings follow the same layout gate as the visual picker");
    checkModeDraft(visual.page, check);
    checkSettingsHeaders();
    checkOptimizedMode(power);
    // Search the visible language, but keep the stored place independent of it. Reindex the same open
    // page after a look switch, as live search does when settings change.
    BOOL savedLook = SGRedesignedUIStored();
    for (NSNumber *look in @[@NO, @YES]) {
        SGSetEnabled(SGKeyRedesign, look.boolValue);
        check(visual.visible() == SGRedesignedUIStored(), @"Mode follows the selected UI");
        check(styles.visible() == look.boolValue, @"Player styles follows the selected look after a deferred restart");
        [index startWithRoot:page];
        check([[index.suggestedHits valueForKey:@"place"] isEqual:@[@[@"page.audioeffects"], @[@"page.playback"],
              @[@"page.lockscreen"], @[@"page.backup"]]], @"search offers common destinations before any subpage is loaded");
        check([[[index hitsForQuery:styles.title] valueForKey:@"place"] containsObject:@[@"page.player.styles"]] == look.boolValue,
              @"the Player styles destination respects the selected look in search");
        for (SGModRow *shortcut in shortcuts) {
            SGSettingsHit *hit = [index hitsForQuery:shortcut.title].firstObject;
            check(shortcut.page && hit.open == shortcut.page && hit.trail.count == 1,
                  @"a one-tap shortcut opens its canonical destination without duplicate search entries");
        }
        SGSettingsHit *audio = [index hitsForQuery:SGL(@"settings.main.audio_effects.title", @"Audio effects")].firstObject;
        check([audio.place isEqual:@[@"page.audioeffects"]] && [audio.trail isEqual:@[headings[2]]],
              @"category settings are searchable immediately and retain their original places");
        while (index.running) [index step];
        NSArray<SGSettingsHit *> *hits = [index hitsForQuery:SGL(@"settings.main.appearance.title", @"Appearance")];
        check(hits.count > 0 && hits.firstObject.place != nil, @"the main page's rows have places");
        BOOL titled = NO;
        for (SGSettingsHit *hit in [index hitsForQuery:SGL(@"settings.main.player.title", @"Player")]) {
            if (hit.place.count == 1 && [hit.place.firstObject isEqual:hit.title]) titled = YES;
        }
        check(!titled, @"no place is a row's title");
        NSArray *place = look.boolValue ? @[@"page.appearance.redesigned"] : @[@"page.appearance.native"];
        check([hits.firstObject.place isEqualToArray:place], @"the Appearance row's place names the stored look");
        NSArray *fontPlace = [place arrayByAddingObject:@"page.font"];
        NSArray *icons = [[index hitsForQuery:SGL(@"settings.appicon.title", @"App icon")] valueForKey:@"place"];
        check([icons.firstObject isEqual:place] && ![icons containsObject:fontPlace],
              @"the gallery caption finds Appearance without sending icon searches to Font");
        NSArray *fonts = [[index hitsForQuery:SGL(@"settings.font.row.title", @"Font")] valueForKey:@"place"];
        check([fonts containsObject:fontPlace], @"the font picker stays searchable inside Appearance");
        NSArray *modes = [[index hitsForQuery:@"Windows XP"] valueForKey:@"place"];
        check([modes containsObject:@[SGKeyVisualMode]] == look.boolValue, @"mode aliases follow the selected layout");
        SGSearchForgetRecents();
        [index rememberPlace:place];
        SGSettingsIndex *recent = [SGSettingsIndex new];
        [recent startWithRoot:page recentsOnly:YES];
        SGSettingsHit *gallery = recent.recentHits.firstObject;
        check([gallery.place isEqual:place] && gallery.opens && gallery.open && [gallery.open().title isEqual:gallery.title],
              @"opening the recent icon destination goes directly to the selected look's Appearance page");
        NSArray *libraryPlace = look.boolValue ? @[@"page.search.redesigned", @"spotifyglass.redesign.library.hideChips"]
                                               : @[@"page.search.native", @"spotifyglass.adblock.searchVideos"];
        NSString *libraryQuery = look.boolValue ? SGL(@"settings.library.compact.title", @"Compact library")
                                                : SGL(@"settings.privacy.hide_search_carousel.title", @"Hide the video carousel in Search");
        check([[index hitsForQuery:libraryQuery].firstObject.place isEqual:libraryPlace], @"Search & Library indexes the selected look's settings");
        SGSearchForgetRecents();
        // Seed as the previous release wrote them, without the current root's redirects.
        SGSettingsIndex *legacy = [SGSettingsIndex new];
        [legacy rememberPlace:look.boolValue ? @[@"page.library.redesigned", @"spotifyglass.redesign.library.hideChips"]
                                             : @[@"page.ads", @"spotifyglass.adblock.searchVideos"]];
        check([index.recentHits.firstObject.place isEqual:libraryPlace], @"a saved Library or carousel result now leads to its new page");
        [legacy rememberPlace:@[look.boolValue ? @"page.player.native" : @"page.player.redesigned", @"page.player.localfiles"]];
        check([index.recentHits.firstObject.place isEqual:@[@"page.playback", @"page.player.localfiles"]], @"the other look's old Player recent opens Local files in Playback");
        [legacy rememberPlace:@[look.boolValue ? @"page.lyrics.native" : @"page.lyrics.redesigned", @"page.lyrics.sing"]];
        check([index.recentHits.firstObject.place isEqual:@[@"page.sing"]], @"the other look's old Karaoke recent opens the shared destination");
        [legacy rememberPlace:@[@"page.mod", SGKeyShowCacheLimit]];
        check([index.recentHits.firstObject.place isEqual:@[@"page.mod", @"page.mod.storage", SGKeyShowCacheLimit]], @"the old cache setting resolves inside Mod Storage");
        NSArray *translation = @[look.boolValue ? @"page.lyrics.redesigned" : @"page.lyrics.native", @"page.lyrics.translation", @"spotifyglass.lyrics.translationPrompt"];
        [legacy rememberPlace:@[@"page.lyrics.redesigned", translation[1], @"page.lyrics.gemini", translation[2]]];
        check([index.recentHits.firstObject.place isEqual:translation], @"both looks resolve the shared translation prompt");

        // 1.5.2 put the provider switches directly under Artists in Redesigned.
        // Exercise the same paths in Native, where the shared artwork page is new.
        NSString *artist = look.boolValue ? @"page.artists.redesigned" : @"page.artists.native";
        NSString *otherArtist = look.boolValue ? @"page.artists.native" : @"page.artists.redesigned";
        NSString *appleKey = @"spotifyglass.redesign.artist.logo", *fanartKey = @"spotifyglass.redesign.artist.fanartLogos";
        NSArray *artwork = @[artist, @"page.artistMarks"];
        NSArray *apple = [artwork arrayByAddingObject:appleKey], *fanart = [artwork arrayByAddingObject:fanartKey];
        NSArray *otherApple = @[otherArtist, @"page.artistMarks", appleKey];
        NSString *artworkTitle = SGL(@"marks.title", @"Artist Artwork");
        check([[[index hitsForQuery:artworkTitle] valueForKey:@"place"] containsObject:artwork],
              @"Artist Artwork itself has a stable, look-specific search destination");
        [NSUserDefaults.standardUserDefaults setObject:@[@[artist, appleKey], place, @[artist, fanartKey], apple,
                                                          @[otherArtist, appleKey], @[@"page.dj"]] forKey:SGKeySearchRecents];
        [recent startWithRoot:page recentsOnly:YES];
        while (recent.running) [recent step];
        NSArray *expected = @[apple, place, fanart, @[@"page.dj"]];
        check([[recent.recentHits valueForKey:@"place"] isEqual:expected] &&
              [[index.recentHits valueForKey:@"place"] isEqual:expected],
              @"both indexes preserve recency, merge duplicate artwork paths and hide the other look");
        SGSettingsHit *provider = recent.recentHits.firstObject;
        check(provider.open && !provider.opens && [provider.open().title isEqual:artworkTitle],
              @"a migrated provider switch opens its new Artist Artwork parent");
        [recent rememberPlace:fanart];
        check([SGSearchRecents() isEqual:@[fanart, apple, place, otherApple, @[@"page.dj"]]],
              @"reopening a provider saves canonical paths once and retains the other look's history");
    }
    SGSearchForgetRecents();
    SGSetEnabled(SGKeyRedesign, savedLook);
    // One real import and one stale record. Read the parent first: visiting Imported files prunes stale records.
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray *savedImports = [store arrayForKey:SGKeyLocalAudioImported];
    [store removeObjectForKey:SGKeyLocalAudioImported];
    atexit_b(^{ [store setObject:savedImports forKey:SGKeyLocalAudioImported]; });
    NSURL *input = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    HARNESS_CHECK([NSData.data writeToURL:input atomically:YES]);
    NSArray *failed;
    NSString *copied = SGLocalAudioImport(@[input], SGLocalAudioFolder(), store, &failed).firstObject;
    HARNESS_CHECK(copied && !failed.count);
    NSArray *records = [store arrayForKey:SGKeyLocalAudioImported];
    [store setObject:[records arrayByAddingObject:@{@"name":@"missing.mp3", @"inode":@0}] forKey:SGKeyLocalAudioImported];
    SGModPage *playback = (id)SGPlaybackSettingsPage();
    SGModRow *local = nil;
    for (SGModSection *group in playback.sections) for (SGModRow *row in group.rows)
        if ([row.searchIdentifier isEqual:@"page.player.localfiles"]) local = row;
    HARNESS_CHECK(local.value && local.value() && playbackReads == 0);
    [playback loadViewIfNeeded];
    [playback beginAppearanceTransition:YES animated:NO];
    [playback endAppearanceTransition];
    HARNESS_AWAIT([local.value() isEqual:@"1"]);
    HARNESS_CHECK([store arrayForKey:SGKeyLocalAudioImported].count == 1);
    unsigned reads = playbackReads;
    for (int i = 0; i < 3; i++) {
        [playback tick];
        HARNESS_CHECK([local.value() isEqual:@"1"]);
    }
    HARNESS_CHECK(reads > 0 && playbackReads == reads);
    NSString *second = SGLocalAudioImport(@[input], SGLocalAudioFolder(), store, &failed).firstObject;
    HARNESS_CHECK(second && !failed.count);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
    HARNESS_AWAIT([local.value() isEqual:@"2"]);
    holdPlaybackResult = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(heldPlaybackResult != nil);
    holdPlaybackResult = NO;
    HARNESS_CHECK(SGLocalAudioDelete(second, SGLocalAudioFolder(), store));
    [center postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
    HARNESS_AWAIT([local.value() isEqual:@"1"]);
    heldPlaybackResult();
    heldPlaybackResult = nil;
    HARNESS_CHECK([local.value() isEqual:@"1"]);
    HARNESS_CHECK(SGLocalAudioDelete(copied, SGLocalAudioFolder(), store));
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT([local.value() isEqual:@"0"]);
    [playback beginAppearanceTransition:NO animated:NO];
    [playback endAppearanceTransition];
    fprintf(stderr, "[harness] playback: search and ticks 0 reads, worker counts 1→2→1→0, stale result ignored\n");
    [store removeObjectForKey:SGKeyLocalAudioImported];
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:input error:nil]);
    window.hidden = YES;
    fprintf(stderr, "[harness] search places checks: %lu failure(s)\n", (unsigned long)failures);
    return failures;
}

BOOL SGHarnessWarning;

@interface SGSearchDestinationCheck : NSObject <UISearchControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) UINavigationController *nav;
@property (nonatomic, strong) SGModPage *root;
@property (nonatomic) NSUInteger destination;
@property (nonatomic, weak) id<UISearchControllerDelegate> resultsDelegate;
@end

@implementation SGSearchDestinationCheck
- (void)start {
    self.root = (SGModPage *)self.nav.topViewController;
    self.nav.delegate = self;
    SGSearchForgetRecents();
    [self search];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_FAIL(@"search did not finish opening destination %lu", (unsigned long)self.destination);
    });
}
- (void)search {
    UISearchController *search = SGSettingsSearchField(self.root);
    if (search.delegate != self) self.resultsDelegate = search.delegate;
    search.delegate = self;
    search.searchBar.text = self.destination == 0
        ? SGL(@"settings.main.audio_effects.title", @"Audio effects")
        : SGL(@"settings.main.all_flags.title", @"All flags");
    search.active = YES;
}
- (void)didPresentSearchController:(UISearchController *)search {
    [search.searchResultsUpdater updateSearchResultsForSearchController:search];
    UITableView *table = ((UITableViewController *)search.searchResultsController).tableView;
    HARNESS_CHECK([table.dataSource tableView:table numberOfRowsInSection:1] > 0);
    [table.delegate tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
}
- (void)didDismissSearchController:(UISearchController *)search {
    if ([self.resultsDelegate respondsToSelector:_cmd]) [self.resultsDelegate didDismissSearchController:search];
}
- (void)navigationController:(UINavigationController *)nav didShowViewController:(UIViewController *)page animated:(BOOL)animated {
    if (page == self.root) {
        [self search];
        return;
    }
    NSString *expected = self.destination == 0 ? @"Audio effects" : @"All flags";
    if (![page.title isEqualToString:expected]) HARNESS_FAIL(@"expected %@, opened %@", expected, page.title);
    HARNESS_CHECK(![page isKindOfClass:SGModPage.class]);
    HARNESS_CHECK(!SGSettingsSearchField(self.root).active);
    if (++self.destination == 2) {
        SGSearchForgetRecents();
        NSLog(@"[harness] search destinations PASS");
        exit(0);
    }
    [nav popToViewController:self.root animated:YES];
}
@end

static void lockScreenSizeChoiceChecks(void) {
    SGModRow *size = nil;
    NSUInteger previews = 0;
    for (SGModRow *row in SGLockScreenMotionRows()) {
        if (!row.choice) continue;
        HARNESS_CHECK(row.visualPreview);
        previews++;
        if ([row.title isEqual:SGL(@"settings.lockscreen.lyrics_size.title", @"Text size")]) size = row;
    }
    HARNESS_CHECK(previews == 5 && size.value && size.page);
    NSArray *names = @[SGL(@"settings.lockscreen.lyrics_size.choice.small", @"Small"),
                       SGL(@"settings.lockscreen.lyrics_size.choice.medium", @"Medium"),
                       SGL(@"settings.lockscreen.lyrics_size.choice.large", @"Large")];
    for (NSNumber *stored in @[@(-1), @3, @0, @1, @2]) {
        SGSetInt(SGKeyLockScreenLyricsSize, stored.integerValue);
        NSInteger expected = stored.integerValue < 0 || stored.integerValue >= 3 ? 1 : stored.integerValue;
        __attribute__((objc_precise_lifetime)) UIViewController *page = size.page();
        SGVisualGallery *gallery = (id)page.view;
        HARNESS_CHECK([gallery isKindOfClass:SGVisualGallery.class]);
        gallery.frame = CGRectMake(0, 0, 390, 844);
        [gallery layoutIfNeeded];
        HARNESS_CHECK(gallery.selectedIndex == expected && gallery.savedIndex == expected && [size.value() isEqual:names[expected]]);
        for (NSInteger index = 0; index < 3; index++) {
            gallery.selectedIndex = index;
            HARNESS_CHECK(gallery.currentPreview && !gallery.currentPreview.userInteractionEnabled);
            HARNESS_CHECK(CGSizeEqualToSize(gallery.currentPreview.bounds.size, gallery.bounds.size));
        }
        gallery.onBack();
        HARNESS_CHECK(SGInt(SGKeyLockScreenLyricsSize, 1) == stored.integerValue);
    }
    __attribute__((objc_precise_lifetime)) UIViewController *picker = size.page();
    ((SGVisualGallery *)picker.view).onSet(0);
    HARNESS_CHECK(SGInt(SGKeyLockScreenLyricsSize, -1) == 0);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyLockScreenLyricsSize];
    SGPrefsChanged();
    NSLog(@"[harness] lock screen text size choice PASS");
}

static void checkHomeGradientChoices(void) {
    SGModPage *page = (id)SGHomeGradientPage();
    NSArray<SGModRow *> *rows = page.sections.firstObject.rows;
    HARNESS_CHECK(rows.count == 4 && !rows.firstObject.visualPreview);
    BOOL enabled = SGFlag(SGKeyHomeGradient, NO);
    CGSize phone = CGSizeMake(393, 852);
    for (SGHomeChoice choice = SGHomeChoiceTint; choice <= SGHomeChoiceHeight; choice++) {
        SGModRow *row = rows[choice + 1];
        HARNESS_CHECK(row.choice && row.visualPreview && row.page);
        NSInteger stored = SGHomeChoiceValue(choice);
        NSInteger count = SGHomeChoiceNames(choice).count;
        NSMutableSet *options = [NSMutableSet set];
        for (NSInteger index = 0; index < count; index++) @autoreleasepool {
            UIView *sample = row.visualPreview(index, phone);
            HARNESS_CHECK(!sample.userInteractionEnabled && CGSizeEqualToSize(sample.bounds.size, phone));
            CAGradientLayer *wash = (id)sample.layer.sublayers.firstObject;
            HARNESS_CHECK([wash isKindOfClass:CAGradientLayer.class] && wash.colors.count == 3);
            HARNESS_CHECK(fabs(wash.locations[1].doubleValue * wash.bounds.size.height - 52) < .01);
            [options addObject:@[wash.colors.firstObject, @(wash.bounds.size.height)]];
            HARNESS_CHECK(SGHomeChoiceValue(choice) == stored && SGFlag(SGKeyHomeGradient, NO) == enabled);
        }
        HARNESS_CHECK(options.count == (NSUInteger)count);
    }
}

static void refactorChecks(void) {
    checkHomeGradientChoices();
    if (@available(iOS 26.0, *)) lockScreenSizeChoiceChecks();
    UITableViewController *gestures = (id)SGGesturesSettingsPage();
    UITableView *gestureTable = gestures.tableView;
    NSIndexPath *split = [NSIndexPath indexPathForRow:0 inSection:1];
    NSIndexPath *hold = [NSIndexPath indexPathForRow:0 inSection:3];
    for (NSNumber *enabled in @[@NO, @YES]) {
        SGSetEnabled(SGKeyGestures, enabled.boolValue);
        SGSetInt(SGKeyGestureSplit, 1);
        UITableViewCell *choice = [gestures tableView:gestureTable cellForRowAtIndexPath:split];
        HARNESS_CHECK(choice.userInteractionEnabled == enabled.boolValue);
        HARNESS_CHECK([gestures tableView:gestureTable cellForRowAtIndexPath:hold].userInteractionEnabled);
        [gestures tableView:gestureTable didSelectRowAtIndexPath:split];
        HARNESS_CHECK(SGGestureSplit() == (enabled.boolValue ? 0 : 1));
    }
    // The Mod page keeps its action's symbol when row decoration is shared with Settings.
    SGModPage *about = (SGModPage *)SGAboutPage();
    SGModRow *reset = nil, *storageLink = nil;
    for (SGModSection *section in about.sections) {
        for (SGModRow *row in section.rows) {
            if ([row.title isEqualToString:SGL(@"settings.mod.reset.title", @"Reset all settings")]) reset = row;
            if ([row.searchIdentifier isEqualToString:@"page.mod.storage"]) storageLink = row;
        }
    }
    HARNESS_CHECK([reset.symbol isEqualToString:@"trash"]);

    extern NSURL *SGHarnessStorageURI;
    HARNESS_CHECK(storageLink.page);
    SGModPage *hub = (id)storageLink.page();
    SGModRow *covers = nil;
    for (SGModRow *row in hub.sections.lastObject.rows)
        if ([row.title isEqual:SGL(@"settings.mod.storage.covers", @"Custom album covers")]) covers = row;
    HARNESS_CHECK(covers.value && covers.action);
    NSString *expectedSize = [NSString stringWithFormat:SGL(@"settings.mod.storage.covers.usage", @"Albums: %lu · %@"), 2UL,
        [NSByteCountFormatter stringFromByteCount:4000 countStyle:NSByteCountFormatterCountStyleFile]];
    HARNESS_CHECK([covers.value() isEqual:expectedSize]);
    NSUInteger storage = [hub.sections indexOfObjectPassingTest:^BOOL(SGModSection *section, NSUInteger idx, BOOL *stop) {
        return [section.rows.firstObject.key isEqualToString:SGKeyShowCacheLimit];
    }];
    HARNESS_CHECK(storage != NSNotFound);
    SGModSection *group = hub.sections[storage];
    HARNESS_CHECK(group.rows.count == 2 && group.rows.firstObject.defaultOn && group.footer.length);
    UITableView *table = hub.tableView;
    table.frame = CGRectMake(0, 0, 375, 667);
    NSIndexPath *firstRow = [NSIndexPath indexPathForRow:0 inSection:storage];
    NSIndexPath *action = [NSIndexPath indexPathForRow:1 inSection:storage];
    [table reloadData];
    [table scrollToRowAtIndexPath:firstRow atScrollPosition:UITableViewScrollPositionTop animated:NO];
    [table layoutIfNeeded];
    UITableViewCell *toggleCell = [table cellForRowAtIndexPath:firstRow], *actionCell = [table cellForRowAtIndexPath:action];
    HARNESS_CHECK(toggleCell && actionCell && CGRectGetMaxY(toggleCell.frame) <= CGRectGetMinY(actionCell.frame));
    HARNESS_CHECK(CGRectGetMaxY(actionCell.frame) <= CGRectGetMinY([table rectForFooterInSection:storage]));
    [table.delegate tableView:table didSelectRowAtIndexPath:action];
    HARNESS_CHECK([SGHarnessStorageURI.absoluteString isEqualToString:@"spotify:config:storage"]);

    // A navigation controller reached through the source's parents includes itself in the search.
    UIViewController *home = [UIViewController new];
    UINavigationController *root = [[UINavigationController alloc] initWithRootViewController:home];
    SGOpenModSettings(home.view);
    HARNESS_CHECK([root.topViewController.title isEqualToString:@"Spotifix"]);

    // A deeper stack in the first child's subtree wins over a shallower later sibling.
    UIViewController *container = [UIViewController new], *wrapper = [UIViewController new];
    UINavigationController *first = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    UINavigationController *later = [[UINavigationController alloc] initWithRootViewController:[UIViewController new]];
    [container addChildViewController:wrapper];
    [wrapper didMoveToParentViewController:container];
    [wrapper addChildViewController:first];
    [first didMoveToParentViewController:wrapper];
    [container addChildViewController:later];
    [later didMoveToParentViewController:container];
    SGOpenModSettings(container.view);
    HARNESS_CHECK([first.topViewController.title isEqualToString:@"Spotifix"]);
    NSLog(@"[harness] refactor checks PASS");
}

// With `rows` on the launch line, Spotify's settings list controller and the side drawer's list by their own
// names, made before ModSettings.x's %ctor hooks them (constructor priorities hold within this binary).
static const char *const kDrawerClass = "_TtC23SideDrawer_ListPageImplP33_EC26843CE7F7B34D401C435D0D00839328SideDrawerListCollectionView";
static const char *const kSettingsClass = "_TtC21Settings_PlatformImpl26SettingsListViewController";

__attribute__((constructor(101))) static void harnessClasses(void) {
    if (![NSProcessInfo.processInfo.arguments containsObject:@"rows"]) return;
    objc_registerClassPair(objc_allocateClassPair(UICollectionView.class, kDrawerClass, 0));
    objc_registerClassPair(objc_allocateClassPair(UIViewController.class, kSettingsClass, 0));
}

// The `gated` page: a switch, ten rows of filler, then a headed and noted section whose twelve rows show only
// while the switch is on, and a row that comes by itself once `later` is played.
static BOOL sg_later;
static NSString *const kGate = @"spotifyglass.harness.gate";

static UIViewController *gatedPage(void) {
    SGSetEnabled(kGate, NO);
    NSMutableArray<SGModRow *> *filler = [NSMutableArray array], *gated = [NSMutableArray array];
    for (int i = 0; i < 10; i++) [filler addObject:SGStatRow([NSString stringWithFormat:@"Filler %d", i + 1], ^NSString *{ return @"-"; })];
    for (int i = 0; i < 12; i++) {
        SGModRow *row = SGStatRow([NSString stringWithFormat:@"Gated %d", i + 1], ^NSString *{ return @"on"; });
        row.visible = ^BOOL { return SGFlag(kGate, NO); };
        [gated addObject:row];
    }
    SGModRow *later = SGStatRow(@"Came by itself", ^NSString *{ return @"later"; });
    later.visible = ^BOOL { return sg_later; };
    return [[SGModPage alloc] initWithTitle:@"Gated" intro:nil sections:@[
        SGSection(@"Gate", [@[SGOptionRow(@"Show the gated rows", nil, kGate)] arrayByAddingObjectsFromArray:filler]),
        SGNotedSection(@"Gated", gated, @"A note under the gated rows, which goes with them."),
        SGSection(@"Later", @[later]),
    ] footer:nil];
}

// The `alerts` page, for the alerts SGModPage itself brings up: a switch with an ⓘ (`info`) and a switch whose
// warning comes up as it is turned on (`toggle=0.1`); `lock` asks the page why a locked row will not move.
@interface SGModPage (HarnessAlerts)
- (void)explainLock;
@end

static UIViewController *alertsPage(void) {
    SGModRow *info = SGOptionRow(@"With an info button", nil, @"spotifyglass.harness.alerts.info");
    info.info = @"What the row does, read out under its title.";
    SGModRow *warned = SGOptionRow(@"Unstable", nil, @"spotifyglass.harness.alerts.warned");
    warned.warning = @"This one can misbehave.";
    SGSetEnabled(warned.key, NO);
    return [[SGModPage alloc] initWithTitle:@"Alerts" intro:nil sections:@[SGSection(nil, @[info, warned])] footer:nil];
}

static NSString *styleName(UIUserInterfaceStyle style) {
    return style == UIUserInterfaceStyleDark ? @"dark" : style == UIUserInterfaceStyleLight ? @"light" : @"unspecified";
}

@interface SGInformationPresenter : UIViewController
@property (nonatomic, strong) UIAlertController *information;
@property (nonatomic) BOOL animated;
@property (nonatomic, copy) void (^completion)(void);
@end
@implementation SGInformationPresenter
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    self.information = (UIAlertController *)controller;
    self.animated = animated;
    self.completion = completion;
}
@end

static void pageStyleChecks(void) {
    UIColor *dynamic = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.redColor : UIColor.blueColor;
    }];
    UIImage *tile = SGTileImageTinted(@"star", dynamic);
    HARNESS_CHECK(tile && tile == SGTileImageTinted(@"star", UIColor.redColor));
    HARNESS_CHECK(tile != SGTileImageTinted(@"heart", dynamic));
    HARNESS_CHECK(tile != SGTileImageTinted(@"star", UIColor.blueColor));
    HARNESS_CHECK(tile.renderingMode == UIImageRenderingModeAlwaysOriginal && CGSizeEqualToSize(tile.size, CGSizeMake(32, 32)));
    HARNESS_CHECK(!SGTileImageTinted(nil, dynamic) && !SGTileImageTinted(@"star", nil));
    SGInformationPresenter *presenter = [SGInformationPresenter new];
    SGPresentInformation(presenter, @"Information", @"Details");
    UIAlertController *alert = presenter.information;
    HARNESS_CHECK(alert.preferredStyle == UIAlertControllerStyleAlert &&
        [alert.title isEqual:@"Information"] && [alert.message isEqual:@"Details"] &&
        alert.actions.count == 1 && [alert.actions.firstObject.title isEqual:@"확인"] &&
        alert.actions.firstObject.style == UIAlertActionStyleCancel && presenter.animated && !presenter.completion);

    HARNESS_CHECK(UIContentSizeCategoryCompareToCategory(UIApplication.sharedApplication.preferredContentSizeCategory,
        UIContentSizeCategoryExtraSmall) == NSOrderedDescending);
    UIFont *capped = SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightBold, UIContentSizeCategoryExtraSmall);
    UITraitCollection *small = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryExtraSmall];
    HARNESS_CHECK(capped.pointSize == [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:small].pointSize &&
        (capped.fontDescriptor.symbolicTraits & UIFontDescriptorTraitBold));
    HARNESS_CHECK(SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightRegular, nil).pointSize ==
        [UIFont preferredFontForTextStyle:UIFontTextStyleBody].pointSize);

    UITableView *table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
    table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    table.contentSize = CGSizeMake(320, 1000);
    table.contentInset = UIEdgeInsetsMake(20, 3, 40, 5);
    table.contentOffset = CGPointMake(0, -20);
    UIView *header = [UIView new];
    [table addSubview:header];
    [table addSubview:[UIView new]];
    SGPositionPinnedPreview(table, header, 80);
    HARNESS_CHECK(table.contentOffset.y == -80 &&
        UIEdgeInsetsEqualToEdgeInsets(table.contentInset, UIEdgeInsetsMake(80, 3, 40, 5)) &&
        UIEdgeInsetsEqualToEdgeInsets(table.verticalScrollIndicatorInsets, table.contentInset) &&
        CGRectEqualToRect(header.frame, CGRectMake(0, -80, 320, 80)) && table.subviews.lastObject == header);
    table.contentOffset = CGPointMake(0, 200);
    SGPositionPinnedPreview(table, header, 100);
    HARNESS_CHECK(table.contentOffset.y == 200 && CGRectEqualToRect(header.frame, CGRectMake(0, 200, 320, 100)));
    NSLog(@"[harness] page style checks PASS");
}

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    if ([NSProcessInfo.processInfo.arguments containsObject:@"background-check"]) {
        extern void SGCheckSettingsBackground(void);
        SGCheckSettingsBackground();
        exit(0);
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"page-style-check"]) {
        pageStyleChecks();
        exit(0);
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"font-check"]) {
        UIFont *base = [UIFont systemFontOfSize:23.5 weight:UIFontWeightSemibold];
        UIFont *font = SGMonospacedDigitsFont(base);
        NSArray *features = [font.fontDescriptor objectForKey:UIFontDescriptorFeatureSettingsAttribute];
        HARNESS_CHECK(([features containsObject:@{
            UIFontFeatureTypeIdentifierKey: @(kNumberSpacingType),
            UIFontFeatureSelectorIdentifierKey: @(kMonospacedNumbersSelector)
        }]));
        HARNESS_CHECK(font.pointSize == 23.5);
        HARNESS_CHECK(SGMonospacedDigitsFont(nil) == nil);
        NSLog(@"[harness] tabular font checks PASS");
        exit(0);
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"refactor-check"]) {
        refactorChecks();
        exit(0);
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"search-controller"]) {
        NSUInteger failures = searchControllerChecks();
        NSLog(@"[harness] search controller %@", failures ? @"failed" : @"passed");
        exit(failures ? 1 : 0);
    }
    if ([NSProcessInfo.processInfo.arguments containsObject:@"search-places"]) {
        [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
            NSUInteger failures = searchPlacesChecks();
            NSLog(@"[harness] search places %@", failures ? @"failed" : @"passed");
            exit(failures ? 1 : 0);
        }];
        return YES;
    }
    NSLog(@"[harness] page protocol %@", NSStringFromProtocol(@protocol(SPTPageController)));
    NSArray<NSString *> *args = NSProcessInfo.processInfo.arguments;
    if (![args containsObject:@"keep"]) {
        SGSetEnabled(SGKeyRedesign, NO);
        SGSetEnabled(SGKeyRedesignUntested, NO);
    }
    NSMutableArray<NSString *> *actions = [NSMutableArray array];
    for (NSString *arg in [args subarrayWithRange:NSMakeRange(1, args.count - 1)]) {
        if ([arg isEqualToString:@"redesign"]) SGSetEnabled(SGKeyRedesign, YES);
        else if ([arg isEqualToString:@"warning"]) SGHarnessWarning = YES;
        else if (![arg isEqualToString:@"keep"] && ![arg isEqualToString:@"system"]) [actions addObject:arg];
    }

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *home = [UIViewController new];
    home.view.backgroundColor = UIColor.blackColor;
    self.nav = [[UINavigationController alloc] initWithRootViewController:home];
    // `system`: the window takes the system's appearance and only the navigation stack is dark, as in Spotify, whose
    // Info.plist sets no style (light-check.sh drops the harness's).
    if ([args containsObject:@"system"]) self.nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    else self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.rootViewController = self.nav;
    [self.window makeKeyAndVisible];
    if ([args containsObject:@"information-check"]) {
        extern void SGCheckInformationAlerts(void);
        dispatch_async(dispatch_get_main_queue(), ^{ SGCheckInformationAlerts(); });
        return YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ SGOpenModSettings(home.view); });

    [actions enumerateObjectsUsingBlock:^(NSString *action, NSUInteger i, BOOL *stop) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((1 + 0.9 * i) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSLog(@"[harness] %@", action);
            [self run:action];
        });
    }];
    return YES;
}

- (UITableView *)table {
    return ((UITableViewController *)self.nav.topViewController).tableView;
}

- (NSIndexPath *)pathFrom:(NSString *)text {
    NSArray<NSString *> *at = [text componentsSeparatedByString:@"."];
    return [NSIndexPath indexPathForRow:at[1].integerValue inSection:at[0].integerValue];
}

- (void)run:(NSString *)action {
    if ([action isEqualToString:@"search-destinations"]) {
        SGSearchDestinationCheck *check = [SGSearchDestinationCheck new];
        check.nav = self.nav;
        [check start];
        return;
    }
    if ([action isEqualToString:@"search-pull"]) {
        extern void SGCheckSearchPull(UINavigationController *);
        SGCheckSearchPull(self.nav);
        return;
    }
    if ([action isEqualToString:@"prompt-check"]) {
        extern void SGCheckTranslationPromptUI(UINavigationController *);
        SGCheckTranslationPromptUI(self.nav);
        return;
    }
    NSArray<NSString *> *parts = [action componentsSeparatedByString:@"="];
    NSString *verb = parts.firstObject, *value = parts.count > 1 ? parts[1] : @"";
    UITableView *table = self.table;
    if ([verb isEqualToString:@"toggle"]) {
        NSMutableArray<UIControl *> *controls = [NSMutableArray array];
        findViews([table cellForRowAtIndexPath:[self pathFrom:value]].accessoryView, UIControl.class, controls);
        UIControl *toggle = nil;
        for (UIControl *control in controls) if ([control respondsToSelector:@selector(setOn:animated:)]) toggle = control;
        if (!toggle) { NSLog(@"[harness] no switch at %@", value); return; }
        [(id)toggle setOn:![(id)toggle isOn] animated:YES];
        [toggle sendActionsForControlEvents:UIControlEventValueChanged];
    } else if ([verb isEqualToString:@"cancel"]) {
        UIAlertController *alert = (UIAlertController *)self.nav.presentedViewController;
        if (![alert isKindOfClass:UIAlertController.class]) return;
        NSLog(@"[harness] alert \"%@\": %@", alert.title, alert.message);
        [alert dismissViewControllerAnimated:YES completion:nil];
    } else if ([verb isEqualToString:@"bottom"]) {
        [table setContentOffset:CGPointMake(0, MAX(-table.adjustedContentInset.top, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom)) animated:NO];
    } else if ([verb isEqualToString:@"gated"]) {
        [self.nav pushViewController:gatedPage() animated:NO];
    } else if ([verb isEqualToString:@"alerts"]) {
        [self.nav pushViewController:alertsPage() animated:NO];
    } else if ([verb isEqualToString:@"info"]) {
        // The ⓘ beside the first row's switch, tapped.
        NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
        findViews([table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]].accessoryView, UIButton.class, buttons);
        [buttons.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
    } else if ([verb isEqualToString:@"lock"]) {
        [(SGModPage *)self.nav.topViewController explainLock];
    } else if ([verb isEqualToString:@"information"]) {
        SGPresentInformation(self.nav.topViewController, @"Information", @"An alert the mod presents through SGPresentDark.");
    } else if ([verb isEqualToString:@"look"]) {
        UIViewController *shown = self.window.rootViewController;
        while (shown.presentedViewController) shown = shown.presentedViewController;
        NSLog(@"[harness] look %@ controller %@ presentation %@ frame %@ window %.0f", NSStringFromClass(shown.class),
              styleName(shown.traitCollection.userInterfaceStyle), styleName(shown.presentationController.traitCollection.userInterfaceStyle),
              NSStringFromCGRect([shown.view convertRect:shown.view.bounds toView:nil]), self.window.bounds.size.width);
    } else if ([verb isEqualToString:@"rows"]) {
        // The row ModSettings.x adds to Spotify's settings list and to the side drawer's list, each emptied of its
        // subviews afterward as Spotify can do, then laid out again.
        NSUInteger (^count)(UIView *) = ^NSUInteger(UIView *list) {
            NSUInteger n = 0;
            for (UIView *sub in list.subviews) n += [NSStringFromClass(sub.class) isEqualToString:@"SGModSettingsRow"];
            return n;
        };
        void (^empty)(UIView *) = ^(UIView *list) {
            for (UIView *sub in [list.subviews copy]) [sub removeFromSuperview];
            [list setNeedsLayout];
            [list layoutIfNeeded];
        };
        UICollectionView *drawer = [[NSClassFromString(@(kDrawerClass)) alloc] initWithFrame:CGRectMake(0, 0, 390, 600)
                                                                         collectionViewLayout:[UICollectionViewFlowLayout new]];
        [self.window addSubview:drawer];
        [drawer layoutIfNeeded];
        HARNESS_CHECK(count(drawer) == 1 && drawer.contentInset.top == 56);
        empty(drawer);
        HARNESS_CHECK(count(drawer) == 1 && drawer.contentInset.top == 56);
        UIViewController *settings = [NSClassFromString(@(kSettingsClass)) new];
        UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 390, 600) collectionViewLayout:[UICollectionViewFlowLayout new]];
        list.contentInset = UIEdgeInsetsMake(2, 3, 17, 5);
        [settings.view addSubview:list];
        [settings viewDidLayoutSubviews];
        [list layoutIfNeeded];
        HARNESS_CHECK(count(list) == 1 && list.contentInset.bottom == 73);
        empty(list);
        HARNESS_CHECK(count(list) == 1 && list.contentInset.bottom == 73);
        UIViewController *root = [NSClassFromString(@(kSettingsClass)) new];
        UINavigationController *stack = [[UINavigationController alloc] initWithRootViewController:root];
        for (NSNumber *replacement in @[@NO, @YES]) {
            list.contentInset = UIEdgeInsetsMake(9, 3, replacement.boolValue ? 42 : 73, 5);
            stack.viewControllers = @[root, settings];
            [settings viewDidLayoutSubviews];
            [settings viewDidLayoutSubviews];
            [list layoutSubviews];
            HARNESS_CHECK(count(list) == 0);
            HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(list.contentInset, UIEdgeInsetsMake(9, 3, replacement.boolValue ? 42 : 17, 5)));
            if (replacement.boolValue) list.contentInset = UIEdgeInsetsMake(2, 3, 73, 5);
            stack.viewControllers = @[settings];
            [settings viewDidLayoutSubviews];
            [list layoutSubviews];
            HARNESS_CHECK(count(list) == 1 && list.contentInset.bottom == (replacement.boolValue ? 129 : 73));
        }
        HARNESS_CHECK(count(drawer) == 1 && drawer.contentInset.top == 56);
        [drawer removeFromSuperview];
        fprintf(stderr, "[harness] rows PASS: restored 17, preserved 42, reattached 73/129, drawer 56\n");
        if ([NSProcessInfo.processInfo.arguments.lastObject isEqual:@"rows"]) exit(0);
    } else if ([verb isEqualToString:@"needs"]) {
        [self.nav pushViewController:[[SGModPage alloc] initWithTitle:@"Lock screen" intro:nil sections:@[
            SGSection(@"Lock screen artwork", @[SGLockScreenArtworkNeedsRow()]),
        ] footer:nil] animated:NO];
    } else if ([verb isEqualToString:@"tap"]) {
        NSIndexPath *path = [self pathFrom:value];
        [table.delegate tableView:table didSelectRowAtIndexPath:path];
        UIAlertController *alert = (UIAlertController *)self.nav.presentedViewController;
        if ([alert isKindOfClass:UIAlertController.class]) NSLog(@"[harness] alert \"%@\": %@", alert.title, alert.message);
    } else if ([verb isEqualToString:@"top"]) {
        [table setContentOffset:CGPointMake(0, -table.adjustedContentInset.top) animated:NO];
    } else if ([verb isEqualToString:@"later"]) {
        sg_later = YES;
    } else if ([verb isEqualToString:@"layout"]) {
        UIEdgeInsets inset = table.adjustedContentInset;
        NSLog(@"[harness] offset %.0f of room %.0f", table.contentOffset.y + inset.top, table.bounds.size.height - inset.top - inset.bottom);
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            NSLog(@"[harness] section %ld: %ld rows, heading %.0f pt, note %.0f pt", (long)section, (long)[table numberOfRowsInSection:section],
                  [table rectForHeaderInSection:section].size.height, [table rectForFooterInSection:section].size.height);
        }
    } else if ([verb isEqualToString:@"dump"]) {
        NSLog(@"[harness] Redesigned UI stored %d", SGRedesignedUIStored());
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
                NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
                UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
                NSMutableArray<UILabel *> *labels = [NSMutableArray array];
                findViews(cell.accessoryView, UILabel.class, labels);
                NSString *text = [(UIListContentConfiguration *)cell.contentConfiguration text];
                [rows addObject:labels.count ? [NSString stringWithFormat:@"%@ [%@]", text, labels.firstObject.text] : text];
            }
            NSLog(@"[harness] section %ld: %@", (long)section, [rows componentsJoinedByString:@", "]);
        }
    }
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
    }
}
