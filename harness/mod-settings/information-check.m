// Real settings actions, with only UIKit presentation and icon-changing replaced.
#import <objc/runtime.h>
#import "Core/SGPrefs.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AppIcon/AppIcon.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "../harness-fail.h"

static UIAlertController *shown;
static UIViewController *expectedPresenter;

static void checkAlert(NSString *title, NSString *message) {
    if (![shown.title isEqualToString:title]) HARNESS_FAIL(@"alert title: expected %@, got %@", title, shown.title);
    HARNESS_CHECK([shown.message isEqualToString:message]);
    HARNESS_CHECK(shown.preferredStyle == UIAlertControllerStyleAlert);
    HARNESS_CHECK(shown.actions.count == 1 && [shown.actions.firstObject.title isEqualToString:@"OK"] &&
                  shown.actions.firstObject.style == UIAlertActionStyleCancel);
    shown = nil;
}

static void checkIcons(UITableView *table, NSArray<NSString *> *labels, NSString *selected) {
    [table layoutIfNeeded];
    HARNESS_CHECK([table numberOfRowsInSection:0] == (NSInteger)labels.count);
    [labels enumerateObjectsUsingBlock:^(NSString *label, NSUInteger index, BOOL *stop) {
        UITableViewCell *cell = [table.dataSource tableView:table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:index inSection:0]];
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        if (![content.text isEqualToString:label]) HARNESS_FAIL(@"icon %lu: expected %@, got %@", (unsigned long)index, label, content.text);
        HARNESS_CHECK(content.image && (!cell.accessibilityLabel.length || [cell.accessibilityLabel isEqualToString:label]));
        BOOL active = [label isEqualToString:selected];
        HARNESS_CHECK((cell.accessoryView != nil) == active);
        HARNESS_CHECK(cell.accessibilityTraits == (UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0)));
    }];
}

static void searchIcons(UISearchBar *bar, NSString *query) {
    bar.text = query;
    [bar.delegate searchBar:bar textDidChange:query];
}

static void selectIcon(UITableViewController *page, NSInteger row) {
    [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
}

void SGCheckInformationAlerts(void) {
    Method presentation = class_getInstanceMethod(UIViewController.class, @selector(presentViewController:animated:completion:));
    IMP originalPresentation = method_setImplementation(presentation, imp_implementationWithBlock(
        ^(UIViewController *presenter, UIViewController *controller, BOOL animated, void (^completion)(void)) {
            HARNESS_CHECK(NSThread.isMainThread && presenter == expectedPresenter && animated && !completion);
            HARNESS_CHECK([controller isKindOfClass:UIAlertController.class]);
            shown = (UIAlertController *)controller;
        }));

    UITableViewController *artists = (UITableViewController *)SGArtistBlockSettingsPage();
    expectedPresenter = artists;
    NSIndexPath *add = [NSIndexPath indexPathForRow:0 inSection:2];
    SGSetEnabled(SGKeyArtistBlock, NO);
    [artists tableView:artists.tableView didSelectRowAtIndexPath:add];
    HARNESS_CHECK(!shown && ![artists tableView:artists.tableView cellForRowAtIndexPath:add].userInteractionEnabled);
    SGSetEnabled(SGKeyArtistBlock, YES);
    [artists tableView:artists.tableView didSelectRowAtIndexPath:add];
    checkAlert(@"Nothing playing", @"Play a track by the artist first, then come back here.");

    expectedPresenter = SGTopController();
    HARNESS_CHECK(expectedPresenter != nil);
    SGModRow *artwork;
    if (@available(iOS 26.0, *)) {
        SGModRow *picker = SGLockScreenMotionRows().firstObject;
        HARNESS_CHECK(picker.choice && picker.page && picker.choiceNotes.count > SGLockArtworkMotion);
        HARNESS_CHECK([picker.choiceNotes[SGLockArtworkMotion] containsString:@"stays still without a clip"]);
        // Also exercise the older system's row on a current simulator.
        artwork = SGLockScreenArtworkNeedsRow();
    } else {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        id saved = [defaults objectForKey:SGKeyLockScreenArtwork];
        SGSetInt(SGKeyLockScreenArtwork, SGLockArtworkMotion);
        NSArray *rows = SGLockScreenMotionRows();
        HARNESS_CHECK(rows.count == 1 && SGLockScreenArtwork() == SGLockArtworkOff);
        HARNESS_CHECK(SGInt(SGKeyLockScreenArtwork, SGLockArtworkOff) == SGLockArtworkMotion);
        artwork = rows.firstObject;
        if (saved) [defaults setObject:saved forKey:SGKeyLockScreenArtwork];
        else [defaults removeObjectForKey:SGKeyLockScreenArtwork];
        SGPrefsChanged();
    }
    HARNESS_CHECK(artwork.action && !artwork.page && !artwork.key && !artwork.readSwitch);
    HARNESS_CHECK(artwork.value && [artwork.value() isEqualToString:@"Still only"]);
    HARNESS_CHECK([artwork.subtitle isEqualToString:@"Animated artwork requires iOS 26 or later"]);
    artwork.action();
    checkAlert(artwork.subtitle, [NSString stringWithFormat:
        @"On iOS %@, the Lock Screen shows a still cover even when Canvas plays in Spotify. "
        @"To show the current line instead of the artist, turn on Lock screen lyrics and restart Spotify.",
        UIDevice.currentDevice.systemVersion]);

    Method supports = class_getInstanceMethod(UIApplication.class, @selector(supportsAlternateIcons));
    IMP originalSupports = method_setImplementation(supports, imp_implementationWithBlock(^BOOL(id application) { return YES; }));
    Method change = class_getInstanceMethod(UIApplication.class, @selector(setAlternateIconName:completionHandler:));
    IMP originalChange = method_getImplementation(change);
    __block NSString *active = @"Moon_Café";
    __block BOOL refuse = NO;
    Method current = class_getInstanceMethod(UIApplication.class, @selector(alternateIconName));
    IMP originalCurrent = method_setImplementation(current, imp_implementationWithBlock(^NSString *(id application) { return active; }));
    method_setImplementation(change, imp_implementationWithBlock(^(id application, NSString *name, void (^completion)(NSError *)) {
        if (!refuse) {
            active = name;
            completion(nil);
            return;
        }
        HARNESS_CHECK([name isEqualToString:@"Fixture"]);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            completion([NSError errorWithDomain:@"Harness" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Icon change refused"}]);
            // The product queues presentation on main before this assertion is queued.
            dispatch_async(dispatch_get_main_queue(), ^{
                checkAlert(@"The icon did not change", @"Icon change refused");
                method_setImplementation(current, originalCurrent);
                method_setImplementation(change, originalChange);
                method_setImplementation(supports, originalSupports);
                method_setImplementation(presentation, originalPresentation);
                NSLog(@"[harness] information alerts PASS");
                exit(0);
            });
        });
    }));
    // Existing iOS alternate IDs stay in their collections alongside the new art.
    NSArray<NSArray<NSString *> *> *collections = SGAppIconCollections(@[
        @"SGIcon_Spotifix_Ribbon", @"Spotifix_Tide", @"Spotifix_Garnet", @"SGIcon_Finishes_Chrome",
        @"Chrome", @"Custom_My_Icon", @"Disco_Gold", @"SGIcon_Anniversary_Chroma_Prism", @"Fixture"
    ]);
    HARNESS_CHECK(collections.count == 5);
    HARNESS_CHECK([SGAppIconCollectionTitle(collections.firstObject) isEqual:@"Spotifix"]);
    HARNESS_CHECK(([collections.firstObject isEqual:@[@"Spotifix_Garnet", @"SGIcon_Spotifix_Ribbon", @"Spotifix_Tide"]]));
    HARNESS_CHECK([collections[1].firstObject isEqual:@"Custom_My_Icon"]);
    HARNESS_CHECK(collections[2].count == 2 && collections[3].count == 2);
    HARNESS_CHECK([collections.lastObject.firstObject isEqual:@"Fixture"]);
    HARNESS_CHECK([SGAppIconLabel(@"SGIcon_Anniversary_Chroma_Prism") isEqual:@"Chroma Prism"]);
    HARNESS_CHECK(![SGAppIconLabel(@"Chrome") isEqual:SGAppIconLabel(@"SGIcon_Finishes_Chrome")]);
    SGModRow *row = SGAppIconRow();
    HARNESS_CHECK(row.page != nil);
    UITableViewController *icons = (UITableViewController *)row.page();
    UISearchBar *bar = (UISearchBar *)icons.tableView.tableHeaderView;
    HARNESS_CHECK([bar isKindOfClass:UISearchBar.class]);
    searchIcons(bar, @"no_such_icon");
    HARNESS_CHECK([icons numberOfSectionsInTableView:icons.tableView] == 0 && icons.tableView.tableFooterView);
    searchIcons(bar, @"  ");
    checkIcons(icons.tableView, @[@"Default", @"Fixture", @"Moon Café", @"Night Café"], @"Moon Café");
    HARNESS_CHECK(!icons.tableView.tableFooterView);
    searchIcons(bar, @"cafe");
    checkIcons(icons.tableView, @[@"Moon Café", @"Night Café"], @"Moon Café");
    UITableViewController *hidden = (UITableViewController *)SGAppIconSearchPage([NSSet setWithObject:@"Fixture"]);
    UISearchBar *filtered = (UISearchBar *)hidden.tableView.tableHeaderView;
    checkIcons(hidden.tableView, @[@"Default", @"Moon Café", @"Night Café"], @"Moon Café");
    searchIcons(filtered, @"Fixture");
    HARNESS_CHECK([hidden numberOfSectionsInTableView:hidden.tableView] == 0);
    NSString *group = SGAppIconCollectionTitle(collections.lastObject);
    searchIcons(bar, [@"FIXture_" stringByAppendingString:group]);
    checkIcons(icons.tableView, @[@"Fixture"], nil);
    // Row zero must now point at Fixture instead of Default.
    refuse = YES;
    selectIcon(icons, 0);
}
