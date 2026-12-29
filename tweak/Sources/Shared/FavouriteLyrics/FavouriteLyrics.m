#import "FavouriteLyrics.h"
#import "FavouriteStore.h"
#import "Core/SGDataRoot.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Core/SGViewTree.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SongBookmarks/BookmarkPlayback.h"
#import "Shared/SongBookmarks/BookmarkStore.h"

static NSString *favouritesTitle(void) { return SGL(@"settings.listening.favourite_lyrics", @"Favourite lyrics"); }
static NSString *removeTitle(void) { return SGL(@"favourites.remove", @"Remove from favourites"); }
static NSString *storageError(void) { return SGL(@"favourites.storage", @"Couldn’t access your favourite lyrics. Try again."); }
static NSNotificationName const favouritesChanged = @"SGFavouriteLyricsChanged";

// Only the main thread uses this snapshot. The serial queue reads and writes the file.
static SGAccountScope *owner;
static NSArray *saved;
static BOOL loading;
static dispatch_queue_t fileQueue;

static NSURL *favouritesFile(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return nil;
    NSURL *root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"FavouriteLyrics" isDirectory:YES];
    return [root URLByAppendingPathComponent:[account.key stringByAppendingPathExtension:@"plist"]];
}

static void publish(SGAccountScope *account, NSArray *rows) {
    if (account != SGAccountScope.current || account != owner) return;
    loading = NO;
    saved = rows;
    [NSNotificationCenter.defaultCenter postNotificationName:favouritesChanged object:account];
}

void SGPrepareFavouriteLyrics(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fileQueue = dispatch_queue_create("spotifyglass.favouriteLyrics", DISPATCH_QUEUE_SERIAL);
        [NSNotificationCenter.defaultCenter addObserverForName:SGAccountDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (owner != SGAccountScope.current) { owner = nil; saved = nil; loading = NO; }
        }];
    });
    SGAccountScope *account = SGAccountScope.current;
    if (account == owner && (loading || saved)) return;
    owner = account;
    saved = nil;
    loading = account != nil;
    if (!account) return;
    NSURL *file = favouritesFile(account);
    dispatch_async(fileQueue, ^{
        NSArray *rows = SGReadFavouriteLyrics(file);
        dispatch_async(dispatch_get_main_queue(), ^{ publish(account, rows); });
    });
}

static void changeLyric(SGAccountScope *account, NSDictionary *row, BOOL remove) {
    if (!account || account != SGAccountScope.current) return;
    NSURL *file = favouritesFile(account);
    dispatch_async(fileQueue, ^{
        NSArray *rows = account == SGAccountScope.current ? SGChangeFavouriteLyric(file, row, remove) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (account != SGAccountScope.current) return;
            if (!rows) { SGPresentInformation(SGTopController(), favouritesTitle(), storageError()); return; }
            publish(account, rows);
            SGPlayFeedback(SGFeedbackAdd);
            UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,
                remove ? SGL(@"favourites.removed", @"Line removed from favourites") : SGL(@"favourites.added", @"Line added to favourites"));
        });
    });
}

UIAccessibilityCustomAction *SGFavouriteLyricAction(NSString *track, NSString *key, NSString *text, SGKaraokeLine *line) {
    if (!key.length || !text.length || ![track isEqual:SGKaraokePlayingTrack()]) return nil;
    SGPrepareFavouriteLyrics();
    SGAccountScope *account = owner;
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGSongMenuCanonicalURI(SGURIString(state.track.URI));
    if (!account || !SGBookmarkSongURI(uri)) return nil;
    NSDictionary *existing = SGFindFavouriteLyric(saved, uri, key);
    NSString *name = existing ? removeTitle() : SGL(@"favourites.add", @"Add to favourites");
    return [[UIAccessibilityCustomAction alloc] initWithName:name actionHandler:^BOOL(UIAccessibilityCustomAction *action) {
        if (account != SGAccountScope.current || ![track isEqual:SGKaraokePlayingTrack()] ||
            ![uri isEqual:SGSongMenuCanonicalURI(SGURIString(SGPlayerState().track.URI))]) return NO;
        if (existing) { changeLyric(account, existing, YES); return YES; }
        NSString *title = [state.track respondsToSelector:@selector(trackTitle)] ? state.track.trackTitle : nil;
        NSString *artist = [state.track respondsToSelector:@selector(artistName)] ? state.track.artistName : nil;
        NSMutableDictionary *row = [@{@"key":key, @"uri":uri, @"text":text, @"title":title.length ? title : uri,
                                      @"artist":artist ?: @""} mutableCopy];
        if (line.timing != SGKaraokeTimingNone && line.start >= 0)
            row[@"seconds"] = @(MAX(0., (double)line.start + SGKaraokeDelayMs()) / 1000.);
        changeLyric(account, [row copy], NO);
        return YES;
    }];
}

static NSString *songDetail(NSDictionary *row) {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:row[@"title"]];
    if ([row[@"artist"] length]) [parts addObject:row[@"artist"]];
    if (row[@"seconds"]) {
        int seconds = [row[@"seconds"] intValue];
        [parts addObject:[NSString stringWithFormat:@"%d:%02d", seconds / 60, seconds % 60]];
    }
    return [parts componentsJoinedByString:@" · "];
}

@interface SGFavouriteLyricsController : SGPage <UISearchBarDelegate>
@end

@implementation SGFavouriteLyricsController {
    UISearchBar *_search;
    NSArray *_rows;
    __weak UIAlertController *_details;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    SGViewSetRedactsDiagnosticText(self.view, YES);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 76;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _search = [UISearchBar new];
    _search.delegate = self;
    _search.keyboardAppearance = SGPageKeyboard();
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.placeholder = SGL(@"favourites.search", @"Search lyrics, songs or artists");
    [_search sizeToFit];
    self.tableView.tableHeaderView = _search;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(filter) name:favouritesChanged object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    SGPrepareFavouriteLyrics();
    [self filter];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)accountChanged {
    [_details dismissViewControllerAnimated:NO completion:nil];
    _search.text = nil;
    SGPrepareFavouriteLyrics();
    [self filter];
}

- (void)filter {
    _rows = SGFilterFavouriteLyrics(saved, _search.text);
    [self.tableView reloadData];
}

- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX(1UL, _rows.count); }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"favouriteLyric");
    if (!_rows.count) {
        NSString *message = !owner ? SGL(@"favourites.account", @"Sign in to Spotify to save favourite lyrics.") :
            loading ? SGL(@"settings.stats.status.loading", @"Loading…") : !saved ? storageError() :
            saved.count ? SGL(@"favourites.no_matches", @"No matching lyrics.") :
            SGL(@"favourites.empty", @"Press and hold a line in full-screen lyrics to add it to your favourites.");
        SGFillCell(cell, message, nil, SGGrey(), nil);
        cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    } else {
        NSDictionary *row = _rows[path.row];
        SGFillCell(cell, row[@"text"], songDetail(row), nil, @"heart.fill");
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGAccountScope *account = owner;
    if (!account || account != SGAccountScope.current || (NSUInteger)path.row >= _rows.count) return;
    [_search resignFirstResponder];
    NSDictionary *row = _rows[path.row];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:songDetail(row)
        message:row[@"text"] preferredStyle:UIAlertControllerStyleAlert];
    if (row[@"seconds"]) {
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"favourites.jump", @"Jump to this line")
            style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                if (account != SGAccountScope.current) return;
                SGPlayBookmark(row, account, ^{
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (weakSelf.viewIfLoaded.window && account == SGAccountScope.current)
                            SGPresentInformation(weakSelf, favouritesTitle(), SGL(@"favourites.play_error", @"Couldn’t jump to this line. Check that the song is available on this iPhone."));
                    });
                });
            }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.lyrics.hold.copy.line", @"Copy line")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            if (account == SGAccountScope.current) UIPasteboard.generalPasteboard.string = row[@"text"];
        }]];
    [alert addAction:[UIAlertAction actionWithTitle:removeTitle() style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { changeLyric(account, row, YES); }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    _details = alert;
    SGPresentDark(alert);
    SGViewSetRedactsDiagnosticText(alert.view, YES);
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path {
    return (NSUInteger)path.row < _rows.count;
}

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style == UITableViewCellEditingStyleDelete && (NSUInteger)path.row < _rows.count)
        changeLyric(owner, _rows[path.row], YES);
}
@end

UIViewController *SGFavouriteLyricsPage(void) {
    SGPage *page = [[SGFavouriteLyricsController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = favouritesTitle();
    return page;
}
