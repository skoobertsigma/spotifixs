// The real settings picker, registered surfaces and preferences on Catalyst.
// There is no Spotify instance here. Searching must not ask for a sample.
#define SGR_STYLE_SURFACES_ONLY 1
#import "Redesigned/Player/PlayerStyles.m"
#import "Redesigned/Player/PlayerStylesSettings.inc"
#import "Settings/SGSettingsIndex.h"
#import "../harness-fail.h"

static NSInteger artworkReads;
UIImage *SGRNowPlayingArtwork(NSString **uri, NSString **identity) { artworkReads++; return nil; }
NSString *SGURIString(id uri) { return nil; }
SPTPlayerState *SGPlayerState(void) { return nil; }
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
SGRMotionMode SGRCurrentMotion(void) { return SGRMotionStandard; }

static SGVisualGallery *loadedGallery(UIViewController *page) {
    HARNESS_CHECK([page conformsToProtocol:@protocol(SGStandaloneSettingsPage)]);
    HARNESS_CHECK(!page.isViewLoaded);
    SGVisualGallery *gallery = (id)page.view;
    HARNESS_CHECK([gallery isKindOfClass:SGVisualGallery.class]);
    gallery.frame = CGRectMake(0, 0, 393, 852);
    [gallery layoutIfNeeded];
    return gallery;
}

static void checkStagedChoice(void) {
    NSString *key = @"harness.staged.choice";
    SGSetInt(key, 1);
    SGModRow *row = SGChoiceRow(@"Layout", nil, key, @[@"One", @"Two", @"Three"], 0);
    __block NSInteger commits = 0, builds = 0;
    row.chosen = ^(NSInteger index) {
        HARNESS_CHECK(SGInt(key, -1) == index);
        commits++;
    };
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) {
        builds++;
        UIView *candidate = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        candidate.tag = 10 + index;
        return candidate;
    };
    __attribute__((objc_precise_lifetime)) UIViewController *picker = row.page();
    HARNESS_CHECK(!builds);
    SGVisualGallery *gallery = loadedGallery(picker);
    HARNESS_CHECK(gallery.currentPreview.tag == 11 && gallery.savedIndex == 1 && builds == 3);
    gallery.selectedIndex = 2;
    HARNESS_CHECK(gallery.currentPreview.tag == 12 && SGInt(key, -1) == 1);
    gallery.onBack();
    gallery.onSet(2);
    HARNESS_CHECK(!commits && SGInt(key, -1) == 1);
    picker = row.page();
    gallery = loadedGallery(picker);
    gallery.selectedIndex = 0;
    gallery.onSet(0);
    gallery.onSet(1);
    HARNESS_CHECK(commits == 1 && SGInt(key, -1) == 0);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    SGPrefsChanged();
}

#import "App/RootHeader.h"
#import "App/RootShortcutLayout.h"
#import "Shared/MixDJ/MixDJ.h"

NSNotificationName const SGMixDJChangedNotification = @"test.mix.changed";
BOOL SGMixDJOn(void) { return NO; }

// Capture the real editor without covering the search harness's active window.
@interface ShortcutHarnessOwner : UIViewController
@property (nonatomic, strong) UIViewController *sheet;
@end
@implementation ShortcutHarnessOwner
- (void)presentViewController:(UIViewController *)page animated:(BOOL)animated completion:(void (^)(void))completion {
    self.sheet = page;
    if (completion) completion();
}
@end

@interface ShortcutHarnessHold : UILongPressGestureRecognizer
@property (nonatomic) CGPoint point;
@property (nonatomic) UIGestureRecognizerState phase;
@end
@implementation ShortcutHarnessHold
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)locationInView:(UIView *)view { return self.point; }
@end

@interface SGRootHeader (ShortcutHarness)
- (void)holdShortcuts:(UILongPressGestureRecognizer *)hold;
@end

@interface ShortcutHarnessPan : UIPanGestureRecognizer
@property (nonatomic) UIGestureRecognizerState phase;
@property (nonatomic) CGPoint point;
@end
@implementation ShortcutHarnessPan
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)locationInView:(UIView *)view { return self.point; }
- (CGPoint)translationInView:(UIView *)view { return CGPointZero; }
@end

@protocol ShortcutHarnessDragging
- (void)drag:(UIGestureRecognizer *)gesture;
@end

static NSArray<SGModRow *> *shortcutRows(SGShortcutLayout *layout) {
    return [layout.visibleItems valueForKey:@"row"];
}

static void checkShortcutLayout(NSArray<SGModRow *> *rows, NSArray<SGModRow *> *catalog,
                                SGModRow *audio, SGModRow *styles) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    SGShortcutLayout *(^load)(id) = ^SGShortcutLayout *(id saved) {
        return [[SGShortcutLayout alloc] initWithDefaults:rows catalog:catalog saved:saved];
    };
    SGShortcutLayout *base = load(nil);
    HARNESS_CHECK(base.columns == 2 && [shortcutRows(base) isEqual:rows]);
    HARNESS_CHECK([base.availableRows isEqual:@[audio]]);
    for (SGShortcutItem *item in base.visibleItems) HARNESS_CHECK(!item.width && item.height == 1);
    NSDictionary *original = base.representation;
    HARNESS_CHECK([original[@"items"][0][@"id"] isEqual:@"page.player"]);
    HARNESS_CHECK([original[@"items"][5][@"id"] isEqual:@"spotifyglass.shaderport"]);

    SGShortcutLayout *draft = base.draft;
    draft.columns = 3;
    SGShortcutItem *first = draft.visibleItems.firstObject;
    first.width = 2;
    first.height = 2;
    HARNESS_CHECK([base.representation isEqual:original]);
    [draft addRow:styles replacing:nil]; // unavailable in this look
    [draft addRow:audio replacing:first];
    [draft addRow:audio replacing:nil]; // already present
    HARNESS_CHECK(draft.visibleItems.count == rows.count && draft.visibleItems.firstObject.row == audio);
    HARNESS_CHECK(draft.visibleItems.firstObject.width == 2 && draft.visibleItems.firstObject.height == 2);
    HARNESS_CHECK([draft.availableRows isEqual:@[rows[0]]]);
    [draft removeItem:draft.visibleItems.lastObject];
    HARNESS_CHECK(draft.visibleItems.count == rows.count - 1 && [draft.availableRows containsObject:rows.lastObject]);
    [draft addRow:rows[0] replacing:nil];
    HARNESS_CHECK(draft.visibleItems.lastObject.row == rows[0] && !draft.visibleItems.lastObject.width);
    HARNESS_CHECK([base.representation isEqual:original] && ![prefs objectForKey:SGKeyRootShortcuts]);
    [draft save];
    NSDictionary *saved = [prefs dictionaryForKey:SGKeyRootShortcuts];
    HARNESS_CHECK([saved isEqual:draft.representation]);
    rows[0].searchIdentifier = @"page.player.native";
    SGShortcutLayout *restored = load(saved);
    HARNESS_CHECK([restored.representation isEqual:saved] && restored.visibleItems.lastObject.row == rows[0]);
    rows[0].searchIdentifier = @"page.player.redesigned";
    [restored reset];
    HARNESS_CHECK([restored.representation isEqual:original] && [[prefs objectForKey:SGKeyRootShortcuts] isEqual:saved]);
    [restored save];
    HARNESS_CHECK(![prefs objectForKey:SGKeyRootShortcuts]);

    // Reordering visible pages must leave hidden pins in their original slots.
    NSDictionary *pins = @{@"columns": @2, @"items": @[
        @{@"id": @"page.dj"}, @{@"id": @"page.player.styles", @"height": @2},
        @{@"id": @"page.lyrics"}, @{@"id": @"page.automix"}]};
    SGShortcutLayout *look = load(pins);
    HARNESS_CHECK(([shortcutRows(look) isEqual:@[rows[3], rows[1], rows[4]]]));
    [look moveItem:look.visibleItems.lastObject toIndex:0];
    HARNESS_CHECK(([shortcutRows(look) isEqual:@[rows[4], rows[3], rows[1]]]));
    [look moveItem:look.visibleItems[1] toIndex:2];
    [look save];
    styles.visible = ^BOOL{ return YES; };
    look = load([prefs objectForKey:SGKeyRootShortcuts]);
    HARNESS_CHECK(([shortcutRows(look) isEqual:@[rows[4], styles, rows[1], rows[3]]]));
    HARNESS_CHECK(look.visibleItems[1].height == 2);
    styles.visible = ^BOOL{ return NO; };

    // Invalid backups fall back safely. A deliberately empty grid stays empty.
    for (id bad in @[@1, @{@"items": @"broken"}, @{@"items": @[@3, @{@"id": @"missing"}]}])
        HARNESS_CHECK([load(bad).representation isEqual:original]);
    SGShortcutLayout *repaired = load(@{@"columns": @-1, @"items": @[
        @{@"id": @7}, @{@"id": @"page.dj", @"width": @"bad", @"height": @-1},
        @{@"id": @"page.dj"}, @{@"id": @"missing"}]});
    HARNESS_CHECK(repaired.columns == 2 && [shortcutRows(repaired) isEqual:@[rows[3]]]);
    HARNESS_CHECK(!repaired.visibleItems.firstObject.width && repaired.visibleItems.firstObject.height == 1);
    [repaired removeItem:repaired.visibleItems.firstObject];
    [repaired save];
    SGShortcutLayout *empty = load([prefs objectForKey:SGKeyRootShortcuts]);
    HARNESS_CHECK(!empty.visibleItems.count && empty.availableRows.count == rows.count + 1);
    [empty addRow:audio replacing:nil];
    HARNESS_CHECK([shortcutRows(empty) isEqual:@[audio]]);
    HARNESS_CHECK(!load([prefs objectForKey:SGKeyRootShortcuts]).visibleItems.count);
}

static UIViewController *openShortcutEditor(SGRootHeader *head, ShortcutHarnessOwner *owner) {
    [[head valueForKey:@"edit"] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK([owner.sheet isKindOfClass:UINavigationController.class]);
    UIViewController *editor = ((UINavigationController *)owner.sheet).topViewController;
    editor.view.frame = CGRectMake(0, 0, 390, 844);
    [editor viewDidLayoutSubviews];
    return editor;
}

static void tapShortcutAction(UIBarButtonItem *button) {
    HARNESS_CHECK(button.enabled && button.target && button.action);
    HARNESS_CHECK([UIApplication.sharedApplication sendAction:button.action to:button.target from:button forEvent:nil]);
}

static void checkShortcutEditor(NSArray<SGModRow *> *rows, NSArray<SGModRow *> *catalog, SGModRow *guide, SGModRow *audio) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id previous = [prefs objectForKey:SGKeyRootShortcuts];
    [prefs removeObjectForKey:SGKeyRootShortcuts];
    SGPrefsChanged();
    ShortcutHarnessOwner *owner = [ShortcutHarnessOwner new];
    SGRootHeader *head = [[SGRootHeader alloc] initWithLook:nil shortcuts:rows catalog:catalog guide:guide owner:owner];
    UIViewController *editor = openShortcutEditor(head, owner);
    SGShortcutLayout *draft = [editor valueForKey:@"draft"];
    NSDictionary *original = draft.representation;

    // Audio effects is the only page that is both visible and unpinned.
    tapShortcutAction(editor.toolbarItems.lastObject);
    UITableViewController *picker = (id)editor.navigationController.topViewController;
    HARNESS_CHECK([picker isKindOfClass:UITableViewController.class]);
    UITableView *table = picker.tableView;
    HARNESS_CHECK([picker tableView:table numberOfRowsInSection:0] == 1);
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    UITableViewCell *cell = [picker tableView:table cellForRowAtIndexPath:first];
    HARNESS_CHECK([cell.accessibilityIdentifier isEqual:audio.searchIdentifier]);
    [picker tableView:table didSelectRowAtIndexPath:first];
    HARNESS_CHECK(!editor.toolbarItems.lastObject.enabled && draft.visibleItems.lastObject.row == audio);
    NSArray<UIControl *> *tiles = [editor valueForKey:@"tiles"];
    HARNESS_CHECK(tiles.count == rows.count + 1);
    [[tiles[rows.count - 1] valueForKey:@"minus"] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(editor.toolbarItems.lastObject.enabled && [draft.availableRows isEqual:@[rows.lastObject]]);

    [editor viewDidLayoutSubviews];
    UISegmentedControl *columns = [editor valueForKey:@"columns"];
    if (!SGAccessibilityTextSize()) {
        HARNESS_CHECK(columns.enabled && columns.numberOfSegments >= 3 && columns.selectedSegmentIndex == 1);
        columns.selectedSegmentIndex = (NSInteger)columns.numberOfSegments - 1;
        [columns sendActionsForControlEvents:UIControlEventValueChanged];
        UIControl *picked = tiles.firstObject;
        [picked layoutIfNeeded];
        CGRect box = picked.bounds;
        CGPoint middle = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));
        HARNESS_CHECK([picked hitTest:middle withEvent:nil] == picked);
        CGPoint corner = CGPointMake([[picked valueForKey:@"gripOnLeft"] boolValue] ? 7 : box.size.width - 7, box.size.height - 7);
        HARNESS_CHECK([picked hitTest:corner withEvent:nil] == [picked valueForKey:@"grip"]);

        // Use the real reorder path, cancel it and verify both orders.
        ShortcutHarnessHold *hold = [ShortcutHarnessHold new];
        [picked addGestureRecognizer:hold];
        id<ShortcutHarnessDragging> driver = (id)editor;
        NSArray *order = shortcutRows(draft);
        hold.point = picked.center;
        hold.phase = UIGestureRecognizerStateBegan;
        [driver drag:hold];
        hold.point = tiles[1].center;
        hold.phase = UIGestureRecognizerStateChanged;
        [driver drag:hold];
        HARNESS_CHECK(tiles[1] == picked && draft.visibleItems[1].row == order[0]);
        hold.phase = UIGestureRecognizerStateCancelled;
        [driver drag:hold];
        [picked removeGestureRecognizer:hold];
        HARNESS_CHECK(tiles.firstObject == picked && [shortcutRows(draft) isEqual:order]);
        columns.selectedSegmentIndex = 2;
        [columns sendActionsForControlEvents:UIControlEventValueChanged];
        HARNESS_CHECK(draft.columns == 3);
        // Move a corner exactly one column and one row using the actual grid pitches.
        UIView *grip = [tiles.firstObject valueForKey:@"grip"];
        ShortcutHarnessPan *pan = [ShortcutHarnessPan new];
        [grip addGestureRecognizer:pan];
        pan.point = tiles[0].center;
        pan.phase = UIGestureRecognizerStateBegan;
        [driver drag:pan];
        HARNESS_CHECK(!columns.enabled);
        pan.point = CGPointMake(tiles[1].center.x, tiles[3].center.y);
        pan.phase = UIGestureRecognizerStateChanged;
        [driver drag:pan];
        pan.phase = UIGestureRecognizerStateEnded;
        [driver drag:pan];
        [grip removeGestureRecognizer:pan];
        HARNESS_CHECK(columns.enabled && draft.visibleItems.firstObject.width == 2 && draft.visibleItems.firstObject.height == 2);
    }
    HARNESS_CHECK(![prefs objectForKey:SGKeyRootShortcuts]);
    HARNESS_CHECK([[[head valueForKey:@"shortcuts"] representation] isEqual:original]);
    tapShortcutAction(editor.navigationItem.rightBarButtonItem);
    NSDictionary *saved = [prefs dictionaryForKey:SGKeyRootShortcuts];
    HARNESS_CHECK([saved isEqual:draft.representation] && ![saved isEqual:original]);
    HARNESS_CHECK([[[head valueForKey:@"shortcuts"] representation] isEqual:saved]);

    // A new root must restore the saved grid. Cancelling a reset leaves it intact.
    head = [[SGRootHeader alloc] initWithLook:nil shortcuts:rows catalog:catalog guide:guide owner:owner];
    editor = openShortcutEditor(head, owner);
    SGShortcutLayout *second = [editor valueForKey:@"draft"];
    HARNESS_CHECK(second != draft && [second.representation isEqual:saved]);
    tapShortcutAction(editor.toolbarItems.firstObject);
    HARNESS_CHECK([second.representation isEqual:original]);
    tapShortcutAction(editor.navigationItem.leftBarButtonItem);
    HARNESS_CHECK([[prefs objectForKey:SGKeyRootShortcuts] isEqual:saved]);
    HARNESS_CHECK([[[head valueForKey:@"shortcuts"] representation] isEqual:saved]);
    if (previous) [prefs setObject:previous forKey:SGKeyRootShortcuts];
    else [prefs removeObjectForKey:SGKeyRootShortcuts];
    SGPrefsChanged();
}

static void checkRootHeader(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id previous = [prefs objectForKey:SGKeyRootShortcuts];
    [prefs removeObjectForKey:SGKeyRootShortcuts];
    SGPrefsChanged();
    NSMutableArray *opened = [NSMutableArray array];
    SGModRow *(^destination)(NSString *, NSString *) = ^SGModRow *(NSString *name, NSString *identifier) {
        SGModRow *row = SGPageRow(name, ^UIViewController *{ [opened addObject:name]; return nil; });
        return SGSearchIdentified(SGWithTile(row, @"heart.fill", UIColor.systemPinkColor), identifier);
    };
    NSArray<SGModRow *> *rows = @[
        destination(@"Player", @"page.player.redesigned"), destination(@"Lyrics", @"page.lyrics.redesigned"),
        destination(@"Appearance", @"page.appearance.redesigned"), destination(@"DJ", @"page.dj"),
        destination(@"AutoMix", @"page.automix"), destination(@"Clover", @"spotifyglass.shaderport")];
    SGModRow *audio = destination(@"Audio effects", @"page.audioeffects");
    SGModRow *styles = destination(@"Player styles", @"page.player.styles");
    styles.visible = ^BOOL{ return NO; };
    NSArray *catalog = [rows arrayByAddingObjectsFromArray:@[audio, styles, audio]];
    SGModRow *guide = destination(@"What can I change?", @"guide");
    checkShortcutLayout(rows, catalog, audio, styles);

    NSDictionary *mixed = @{@"columns": @2, @"items": @[
        @{@"id": @"page.audioeffects", @"width": @1, @"height": @2},
        @{@"id": @"page.player.styles"}, @{@"id": @"page.dj"}, @{@"id": @"page.player"},
        @{@"id": @"page.lyrics", @"width": @2}, @{@"id": @"spotifyglass.shaderport", @"width": @0}]};
    NSDictionary *empty = [prefs dictionaryForKey:SGKeyRootShortcuts];
    HARNESS_CHECK(empty && ![empty[@"items"] count]);
    ShortcutHarnessOwner *owner = [ShortcutHarnessOwner new];
    for (id saved in @[NSNull.null, mixed, empty]) {
        if (saved == NSNull.null) [prefs removeObjectForKey:SGKeyRootShortcuts];
        else [prefs setObject:saved forKey:SGKeyRootShortcuts];
        SGPrefsChanged();
        NSArray *expected = saved == mixed ? @[audio, rows[3], rows[0], rows[1], rows[5]] : saved == empty ? @[] : rows;
        for (NSString *name in @[@"", @"Classic · The city at night"]) {
            SGRootHeader *head = [[SGRootHeader alloc] initWithLook:name.length ? name : nil shortcuts:rows
                                                            catalog:catalog guide:guide owner:owner];
            HARNESS_CHECK(!head.isAccessibilityElement);
            NSArray<UIControl *> *buttons = [head valueForKey:@"buttons"];
            UIButton *help = [head valueForKey:@"guide"];
            UIControl *edit = [head valueForKey:@"edit"];
            HARNESS_CHECK(buttons.count == expected.count && [help.accessibilityLabel isEqual:guide.title]);
            HARNESS_CHECK(edit.enabled && !edit.hidden && edit.userInteractionEnabled);
            NSUInteger holds = 0;
            for (UIGestureRecognizer *g in head.gestureRecognizers)
                if ([g isKindOfClass:UILongPressGestureRecognizer.class] && g.enabled) holds++;
            HARNESS_CHECK(holds == 1);
            for (NSNumber *size in @[@320, @390, @768, @428, @320]) for (NSNumber *rtl in @[@NO, @YES]) {
                head.semanticContentAttribute = rtl.boolValue ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
                CGSize fit = [head sizeThatFits:CGSizeMake(size.doubleValue, CGFLOAT_MAX)];
                head.frame = (CGRect){CGPointZero, fit};
                [head setNeedsLayout];
                [head layoutIfNeeded];
                NSMutableArray *placed = [NSMutableArray array];
                for (UIControl *button in [buttons arrayByAddingObjectsFromArray:@[help, edit]]) {
                    if (!button.isAccessibilityElement || !button.accessibilityLabel.length)
                        HARNESS_FAIL(@"Missing accessible button %@ (%@)", button.class, button.accessibilityLabel);
                    HARNESS_CHECK(button.bounds.size.width >= 44 && button.bounds.size.height >= 44);
                    HARNESS_CHECK(CGRectContainsRect(CGRectInset(head.bounds, -.01, -.01), button.frame));
                    for (UIView *other in placed) HARNESS_CHECK(!CGRectIntersectsRect(button.frame, other.frame));
                    [placed addObject:button];
                }
                if (buttons.count && !SGAccessibilityTextSize()) {
                    HARNESS_CHECK((buttons.firstObject.center.x > buttons[1].center.x) == rtl.boolValue);
                    if (saved == mixed && size.integerValue == 768) {
                        HARNESS_CHECK(buttons[0].bounds.size.height > buttons[1].bounds.size.height);
                        HARNESS_CHECK(buttons[3].bounds.size.width > buttons[1].bounds.size.width);
                        HARNESS_CHECK(fabs(buttons[4].bounds.size.width - buttons[3].bounds.size.width) < 1);
                    }
                }
            }
            HARNESS_CHECK(!opened.count);
            if (!name.length) {
                id before = [prefs objectForKey:SGKeyRootShortcuts];
                if (buttons.count) {
                    ShortcutHarnessHold *hold = [ShortcutHarnessHold new];
                    hold.phase = UIGestureRecognizerStateBegan;
                    hold.point = help.center;
                    [head holdShortcuts:hold];
                    HARNESS_CHECK(!owner.sheet);
                    hold.point = buttons.firstObject.center;
                    [head holdShortcuts:hold];
                } else {
                    [edit sendActionsForControlEvents:UIControlEventTouchUpInside];
                }
                HARNESS_CHECK([owner.sheet isKindOfClass:UINavigationController.class]);
                UIViewController *editor = ((UINavigationController *)owner.sheet).topViewController;
                HARNESS_CHECK(editor);
                [editor loadViewIfNeeded];
                owner.sheet = nil;
                id after = [prefs objectForKey:SGKeyRootShortcuts];
                HARNESS_CHECK((before == after || [before isEqual:after]) && !opened.count);
            }
            for (UIControl *button in [buttons arrayByAddingObject:help])
                [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK([opened isEqual:[[expected valueForKey:@"title"] arrayByAddingObject:guide.title]]);
            [opened removeAllObjects];
        }
    }
    if (previous) [prefs setObject:previous forKey:SGKeyRootShortcuts];
    else [prefs removeObjectForKey:SGKeyRootShortcuts];
    SGPrefsChanged();
    checkShortcutEditor(rows, catalog, guide, audio);
    HARNESS_CHECK(!opened.count);
    puts("PASS Settings shortcuts, draft edits, persistence, recovery, sizing and RTL");
}

extern void checkShortcutGrid(void);

void checkPlayerStyleSettings(void) {
    checkShortcutGrid();
    checkRootHeader();
    SGModRow *row = SGRPlayerStylesSettingsRow();
    SGModPage *root = [[SGModPage alloc] initWithTitle:@"Root" intro:nil sections:@[SGSection(nil, @[row])] footer:nil];
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while ([index step]) {}
    SGSettingsHit *result = [index hitsForQuery:@"vinyl"].firstObject;
    HARNESS_CHECK([result.place.firstObject isEqual:row.searchIdentifier]);
    HARNESS_CHECK(!artworkReads);
    [index stop];
    SGRStyleOptionsPage *page = (id)row.page();
    HARNESS_CHECK(!page.isViewLoaded && !artworkReads && page.sections.count == 2);
    SGModRow *layout = page.sections.firstObject.rows.firstObject;
    SGModRow *open = page.sections.firstObject.rows.lastObject;
    HARNESS_CHECK([open.key isEqual:SGRKeyStyleAutoOpen] && !open.defaultOn);
    HARNESS_CHECK([page.sections.lastObject.rows.firstObject.key isEqual:SGRKeyStyleMotion]);
    HARNESS_CHECK([page.sections.lastObject.rows.lastObject.key isEqual:SGRKeyStyleWords]);
    HARNESS_CHECK(layout.menu.count == 7);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id saved = [prefs objectForKey:SGRKeyPlayerStyle];
    SGSetInt(SGRKeyPlayerStyle, -3);
    HARNESS_CHECK(SGRSelectedPlayerStyle() == SGRStyleArc);
    [page loadViewIfNeeded];
    HARNESS_CHECK(artworkReads == 1 && page.banner);
    SGRStyleSample *banner = (id)page.banner;
    for (NSInteger i = 0; i < SGRStyleCount(); ++i) {
        layout.chosen(i);
        HARNESS_CHECK(SGRSelectedPlayerStyle() == i && [row.value() isEqual:layout.menu[i]]);
        SGRStyleSurface *sample = (id)banner.subviews.lastObject.subviews.firstObject;
        HARNESS_CHECK(sample.preview && sample.paused && !sample.moving && !sample.userInteractionEnabled);
        HARNESS_CHECK(banner.subviews.count == 3);
    }
    __block NSInteger proposed = NSNotFound;
    banner.choose = ^(NSInteger index) { proposed = index; };
    [banner step:[banner valueForKey:@"next"]];
    NSInteger last = SGRStyleCount() - 1;
    HARNESS_CHECK(proposed == 0 && SGRSelectedPlayerStyle() == last);
    __attribute__((objc_precise_lifetime)) UIViewController *picker = SGVisualChoicePage(layout, proposed);
    SGVisualGallery *gallery = loadedGallery(picker);
    HARNESS_CHECK(gallery.savedIndex == last && !gallery.selectedIndex);
    for (NSInteger i = 0; i <= last; i++) {
        gallery.selectedIndex = i;
        SGRStyleSurface *sample = (id)gallery.currentPreview.subviews.firstObject;
        HARNESS_CHECK(sample.preview && !sample.moving && !sample.userInteractionEnabled);
        HARNESS_CHECK(SGRSelectedPlayerStyle() == last);
    }
    gallery.onBack();
    [banner step:[banner valueForKey:@"previous"]];
    HARNESS_CHECK(proposed == last - 1 && SGRSelectedPlayerStyle() == last);
    picker = SGVisualChoicePage(layout, proposed);
    gallery = loadedGallery(picker);
    gallery.onSet(gallery.selectedIndex);
    HARNESS_CHECK(SGRSelectedPlayerStyle() == last - 1 && [layout.value() isEqual:layout.menu[last - 1]]);
    checkStagedChoice();
    if (saved) [prefs setObject:saved forKey:SGRKeyPlayerStyle];
    else [prefs removeObjectForKey:SGRKeyPlayerStyle];
    SGPrefsChanged();
    puts("PASS Player styles search, saved choice, Cancel, single Set and passive previews");
}
