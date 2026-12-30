// The real library controller and grid, with navigation and the settings palette supplied
// by the harness. Keep these checks in the regular Mac run as well as the simulator preview.
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/LocalFiles/LocalMusicListing.h"
#import "Shared/LocalFiles/LocalMusicShelf.h"
#import "Settings/SGPageStyle.h"

@implementation SGPage
@end
id<SGPageTheme> SGPageColors;
UIColor *SGGreen(void) { return UIColor.greenColor; }
UIColor *SGOnAccent(void) { return UIColor.blackColor; }
UIColor *SGCardBackground(void) { return UIColor.darkGrayColor; }
UIColor *SGGrey(void) { return UIColor.grayColor; }
UIColor *SGQuietText(void) { return UIColor.lightGrayColor; }
UIFont *SGTitleFont(void) { return [UIFont systemFontOfSize:13]; }
UIFont *SGSectionHeaderFont(void) { return [UIFont boldSystemFontOfSize:14]; }
UIFont *SGStatusFont(void) { return [UIFont systemFontOfSize:15]; }
BOOL SGAccessibilityTextSize(void) { return NO; }
void SGInsetForBars(UITableView *table) {}
void SGPresentDark(UIViewController *page) {}
void SGLocalAudioPresentPicker(UIViewController *page, SGLocalAudioImportMode mode) { HARNESS_FAIL(@"Unexpected picker"); }
void SGLocalAudioPaste(UIViewController *page) { HARNESS_FAIL(@"Unexpected paste"); }
void SGLocalAudioEnableDrop(UITableViewController *page) {}
void SGLocalFilePresentEditor(UIViewController *page, NSString *uri) { HARNESS_FAIL(@"Unexpected editor"); }
void SGPresentInformation(UIViewController *page, NSString *title, NSString *message) { HARNESS_FAIL(@"Unexpected alert"); }
static SGLocalMusicPage *opened;
void SGShowPage(UIViewController *owner, UIViewController *page) {
    HARNESS_CHECK([page isKindOfClass:SGLocalMusicPage.class]);
    opened = (SGLocalMusicPage *)page;
    [opened loadViewIfNeeded];
    opened.tableView.frame = owner.view.bounds;
}

static UIControl *findControl(UIView *view, NSString *identifier) {
    if ([view isKindOfClass:UIControl.class] && ([view.accessibilityIdentifier isEqual:identifier] ||
        [view.accessibilityLabel isEqual:identifier] || (!identifier && [view isKindOfClass:UISearchTextField.class]))) return (id)view;
    for (UIView *subview in view.subviews) {
        UIControl *found = findControl(subview, identifier);
        if (found) return found;
    }
    return nil;
}

// A command-line Catalyst process has no UIApplication to route control events.
// Exercise the actual handlers registered on the field, tile and tab.
static SEL registeredAction(UIControl *control, id target, UIControlEvents event) {
    NSArray *names = [control actionsForTarget:target forControlEvent:event];
    HARNESS_CHECK(names.count == 1);
    return NSSelectorFromString(names.firstObject);
}

static void checkLibrary(void) {
    SGLocalMusicSong *intro = song(@"intro.mp3", @{@"album": @"Lines", @"artist": @"Band", @"track": @1}, nil);
    SGLocalMusicSong *next = song(@"next.mp3", @{@"album": @"Lines", @"artist": @"Guest", @"albumArtist": @"Band", @"disc": @2, @"track": @1}, nil);
    SGLocalMusicSong *live = song(@"live.m4a", @{@"album": @"Lines (Live)", @"artist": @"Band"}, nil);
    SGLocalMusicSong *demo = song(@"demo.m4a", @{@"album": @"Demo", @"artist": @"Solo"}, nil);
    SGLocalMusicSong *loose = song(@"voice memo.wav", @{}, nil);
    intro.playbackURI = @"spotify:local:::intro:1";
    next.playbackURI = @"spotify:local:::next:1";
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[next, live, demo, loose, intro]];
    SGLocalMusicListing *all = [[SGLocalMusicListing alloc] initWithIndex:index kind:@"song" key:nil query:@"memo.wav" sort:SGLocalMusicSortTitle];
    HARNESS_CHECK([all.songs isEqual:@[loose]] && !loose.playbackURI);
    SGLocalMusicListing *grid = [[SGLocalMusicListing alloc] initWithIndex:index kind:@"album" key:nil query:@"Lines" sort:SGLocalMusicSortRecent];
    HARNESS_CHECK(grid.groups.count == 2);
    HARNESS_CHECK(([grid.songs isEqual:@[intro, next, live]] && !live.playbackURI));
    SGLocalMusicListing *detail = [[SGLocalMusicListing alloc] initWithIndex:index kind:@"album" key:grid.groups.firstObject.key query:nil sort:SGLocalMusicSortTitle];
    HARNESS_CHECK(([detail.discs isEqual:@[@[intro], @[next]]] && [detail.songs isEqual:@[intro, next]]));

    SGLocalMusicPage *page = [[SGLocalMusicPage alloc] initWithIndex:index kind:@"library" key:nil];
    UITableView *table = page.tableView;
    table.frame = CGRectMake(0, 0, 390, 844);
    HARNESS_AWAIT([page tableView:table numberOfRowsInSection:0] == 2);
    UISearchTextField *search = (id)findControl(table.tableHeaderView, nil);
    HARNESS_CHECK(search);
    SEL changed = registeredAction(search, page, UIControlEventEditingChanged);
    void (*edit)(id, SEL) = (void *)[page methodForSelector:changed];
    for (NSString *term in @[@"Missing", @"Guest"]) {
        search.text = term;
        HARNESS_CHECK([search.text isEqual:term]);
        edit(page, changed);
    }
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    HARNESS_AWAIT([page tableView:table numberOfRowsInSection:0] == 1);
    SGLocalMusicAlbumRow *row = (id)[page tableView:table cellForRowAtIndexPath:first];
    HARNESS_CHECK([row isKindOfClass:SGLocalMusicAlbumRow.class]);
    UIControl *album = findControl(row, @"Lines, Band");
    HARNESS_CHECK(album && !findControl(row, @"Lines (Live), Band"));
    SEL open = registeredAction(album, row, UIControlEventTouchUpInside);
    void (*tap)(id, SEL, id) = (void *)[row methodForSelector:open];
    tap(row, open, album);
    HARNESS_CHECK(opened);
    HARNESS_AWAIT([opened numberOfSectionsInTableView:opened.tableView] == 2);
    HARNESS_CHECK([opened.title isEqual:@"Lines"]);
    HARNESS_CHECK([opened tableView:opened.tableView numberOfRowsInSection:1] == 1);
    HARNESS_CHECK([findControl(opened.tableView.tableHeaderView, @"local.shuffle") isKindOfClass:UIButton.class]);
    opened = nil;
    UIControl *tab = findControl(table.tableHeaderView, @"local.tab.song");
    __block UIAction *selectTab;
    [tab enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        if (action && (events & UIControlEventTouchUpInside)) selectTab = action;
    }];
    HARNESS_CHECK(selectTab);
    [selectTab performWithSender:tab target:nil];
    HARNESS_AWAIT([page tableView:table numberOfRowsInSection:0] == 5);
    NSLog(@"[harness] PASS album grid, latest search, disc sections, playback order, All Songs and loose files");
}
