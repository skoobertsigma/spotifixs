#import "SongBookmarks.h"
#import "BookmarkStore.h"
#import "BookmarkPlayback.h"
#import "Core/SGDataRoot.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SongMenuURI.h"
#include <math.h>

static NSNotificationName const bookmarksChanged = @"SGSongBookmarksChanged";
static NSString *pageTitle(void) { return SGL(@"settings.listening.bookmarks", @"Song Bookmarks"); }
static NSString *addTitle(void) { return SGL(@"bookmarks.add", @"Bookmark this moment"); }
static NSString *signIn(void) { return SGL(@"bookmarks.account", @"Sign in to Spotify to use bookmarks."); }
static NSString *storageError(void) { return SGL(@"bookmarks.storage", @"Couldn’t access your bookmarks. Try again."); }

static dispatch_queue_t bookmarkQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.bookmarks", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSURL *bookmarkFile(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return nil;
    NSURL *root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"SongBookmarks" isDirectory:YES];
    return [root URLByAppendingPathComponent:[account.key stringByAppendingPathExtension:@"plist"]];
}

static NSString *detail(NSDictionary *record) {
    int total = [record[@"seconds"] intValue];
    NSString *time = total >= 3600 ? [NSString stringWithFormat:@"%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60]
                                 : [NSString stringWithFormat:@"%d:%02d", total / 60, total % 60];
    NSMutableArray *parts = [NSMutableArray arrayWithObject:time];
    if ([record[@"name"] length]) [parts addObject:record[@"title"]];
    if ([record[@"artist"] length]) [parts addObject:record[@"artist"]];
    return [parts componentsJoinedByString:@" · "];
}

static void change(SGAccountScope *account, NSDictionary *record, BOOL remove) {
    NSURL *file = bookmarkFile(account);
    dispatch_async(bookmarkQueue(), ^{
        BOOL success = account == SGAccountScope.current && SGChangeBookmark(file, record, remove);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (account != SGAccountScope.current) return;
            if (success) [NSNotificationCenter.defaultCenter postNotificationName:bookmarksChanged object:account];
            else SGPresentInformation(SGTopController(), pageTitle(), storageError());
        });
    });
}

static NSString *trim(NSString *text) {
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

static void prompt(SGAccountScope *account, NSDictionary *draft) {
    if (account != SGAccountScope.current) return;
    NSString *message = [NSString stringWithFormat:@"%@ · %@", draft[@"title"], detail(draft)];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:addTitle() message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"bookmarks.name", @"Bookmark name (optional)");
        field.keyboardAppearance = SGPageKeyboard();
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak UITextField *field = alert.textFields.firstObject;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            if (account != SGAccountScope.current) return;
            NSMutableDictionary *record = [draft mutableCopy];
            record[@"name"] = trim(field.text);
            change(account, record, NO);
        }];
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
        save.enabled = trim(field.text).length <= 120;
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:save];
    static __weak UIAlertController *currentPrompt;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:SGAccountDidChange object:nil queue:nil
            usingBlock:^(NSNotification *note) { [currentPrompt dismissViewControllerAnimated:NO completion:nil]; }];
    });
    currentPrompt = alert;
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

void SGBookmarkNow(void) {
    SGAccountScope *account = SGAccountScope.current;
    if (!account) { SGPresentInformation(SGTopController(), pageTitle(), signIn()); return; }
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGSongMenuCanonicalURI(SGURIString(state.track.URI));
    NSString *title = [state.track respondsToSelector:@selector(trackTitle)] ? state.track.trackTitle : nil;
    NSString *artist = [state.track respondsToSelector:@selector(artistName)] ? state.track.artistName : nil;
    double time = state.position;
    if (!SGBookmarkSongURI(uri) || !title.length || !isfinite(time) || time < 0 ||
        !isfinite(state.duration) || time >= state.duration) {
        SGPresentInformation(SGTopController(), pageTitle(), SGL(@"bookmarks.need_song", @"Play a song before adding a bookmark."));
        return;
    }
    NSDictionary *draft = @{@"id":NSUUID.UUID.UUIDString, @"title":title, @"artist":artist ?: @"",
                            @"uri":uri, @"seconds":@(time)};
    // Allow a player menu to dismiss without letting the timestamp advance.
    dispatch_async(dispatch_get_main_queue(), ^{ prompt(account, draft); });
}

@interface SGSongBookmarksPageController : SGPage
@end

@implementation SGSongBookmarksPageController {
    SGAccountScope *_account;
    NSArray<NSDictionary *> *_rows;
    NSString *_message;
    NSUInteger _revision;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    for (NSString *name in @[SGAccountDidChange, bookmarksChanged]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadBookmarks) name:name object:nil];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadBookmarks];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)reloadBookmarks {
    NSUInteger revision = ++_revision;
    SGAccountScope *account = SGAccountScope.current;
    if (account != _account || !account) {
        _account = account;
        _rows = nil;
        _message = account ? SGL(@"settings.stats.status.loading", @"Loading…") : signIn();
        [self.tableView reloadData];
    }
    if (!account) return;
    NSURL *file = bookmarkFile(account);
    dispatch_async(bookmarkQueue(), ^{
        NSArray *rows = SGReadBookmarks(file);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_revision != revision || account != SGAccountScope.current) return;
            self->_rows = rows;
            self->_message = rows ? SGL(@"bookmarks.empty", @"No bookmarks yet.") : storageError();
            [self.tableView reloadData];
        });
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _account ? 2 : 1; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section ? MAX(_rows.count, 1UL) : 1;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"bookmark");
    BOOL enabled = _account && (!path.section || _rows.count);
    if (!enabled) SGFillCell(cell, _message, nil, SGGrey(), nil);
    else if (!path.section) SGFillCell(cell, addTitle(), SGL(@"bookmarks.hint", @"Tap a bookmark to jump to it. Swipe left to delete."), SGAccentText(), @"bookmark");
    else {
        NSDictionary *record = _rows[path.row];
        SGFillCell(cell, [record[@"name"] length] ? record[@"name"] : record[@"title"], detail(record), nil, @"bookmark.fill");
    }
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = enabled ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!_account || _account != SGAccountScope.current) return;
    if (!path.section) { SGBookmarkNow(); return; }
    if ((NSUInteger)path.row >= _rows.count) return;
    __weak typeof(self) weakSelf = self;
    SGPlayBookmark(_rows[path.row], _account, ^{
        if (weakSelf.viewIfLoaded.window && !weakSelf.presentedViewController)
            SGPresentInformation(weakSelf, pageTitle(), SGL(@"bookmarks.play_error", @"Couldn’t jump to this bookmark. Check that the song is available on this iPhone."));
    });
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    return path.section && (NSUInteger)path.row < _rows.count;
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style == UITableViewCellEditingStyleDelete && _account == SGAccountScope.current &&
        [self tableView:table canEditRowAtIndexPath:path]) change(_account, _rows[path.row], YES);
}
@end

UIViewController *SGSongBookmarksPage(void) {
    SGPage *page = [[SGSongBookmarksPageController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = pageTitle();
    return page;
}
