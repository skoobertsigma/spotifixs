#import "PlaylistVisit.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/MixDJ/MixDJSources.h"
#import "Shared/Navigation/Links.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

@interface SGRHistorySheet : UITableViewController
@property (nonatomic, strong) SGRPlaylistVisit *visit;
@end

@implementation SGRHistorySheet {
    SGPlaylistHistory *_history;
    NSUInteger _comparison;
    NSArray<NSString *> *_added, *_removed;
    NSMutableOrderedSet<NSString *> *_selected;
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *_names;
    NSMutableSet<NSString *> *_requested;
    UIBarButtonItem *_select, *_recover;
    NSString *_failure;
    BOOL _busy, _resolving;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"timemachine.title", @"Playlist Time Machine");
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
        target:self action:@selector(refresh)];
    _select = [[UIBarButtonItem alloc] initWithTitle:nil style:UIBarButtonItemStylePlain target:self action:@selector(selectGroup)];
    _recover = [[UIBarButtonItem alloc] initWithTitle:nil style:UIBarButtonItemStyleDone target:self action:@selector(recover)];
    self.toolbarItems = @[_select, [UIBarButtonItem flexibleSpaceItem], _recover];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 58;
    self.view.tintColor = self.navigationController.view.tintColor = SGAccentText();
    _selected = [NSMutableOrderedSet orderedSet];
    _names = [NSMutableDictionary dictionary];
    _requested = [NSMutableSet set];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged:) name:SGAccountDidChange object:nil];
    [self refresh];
}

- (void)close {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)accountChanged:(NSNotification *)note {
    if (self.visit.account != SGAccountScope.current) {
        self.navigationController.view.hidden = YES;
        [self close];
    }
}

- (void)updateControls {
    self.navigationItem.rightBarButtonItem.enabled = !_busy;
    self.tableView.allowsSelection = !_busy;
    _select.title = _selected.count ? SGL(@"liked.none", @"Deselect All") : SGL(@"liked.all", @"Select All");
    _select.enabled = !_busy && (_selected.count || _removed.count <= SGPlaylistRecoveryLimit);
    _recover.title = [NSString stringWithFormat:SGL(@"timemachine.choose", @"Choose playlist (%lu)"), (unsigned long)_selected.count];
    _recover.enabled = !_busy && _selected.count && !_failure;
    [self.navigationController setToolbarHidden:!_removed.count || _failure != nil animated:NO];
}

- (void)compare:(NSUInteger)index {
    _comparison = index;
    SGPlaylistVersion *latest = _history.versions.firstObject;
    SGPlaylistVersion *previous = index ? _history.versions[index] : nil;
    _added = previous ? [latest songsMissingFrom:previous] : @[];
    _removed = previous ? [previous songsMissingFrom:latest] : @[];
    [_selected removeAllObjects];
    [self updateControls];
    [self.tableView reloadData];
}

- (void)showHistory:(SGPlaylistHistory *)history failure:(NSString *)failure {
    _busy = NO;
    _history = history;
    _failure = failure;
    if (history) [_names addEntriesFromDictionary:history.labels];
    [_requested removeAllObjects];
    [self compare:history.versions.count > 1 ? 1 : 0];
}

- (void)refresh {
    if (_busy) return;
    _busy = YES;
    [self updateControls];
    [self.tableView reloadData];
    __weak typeof(self) weak = self;
    [self.visit refresh:^(SGPlaylistHistory *history, NSString *failure) {
        [weak showHistory:history failure:failure];
    }];
}

- (void)selectGroup {
    if (_busy || _failure) return;
    if (_selected.count) [_selected removeAllObjects];
    else if (_removed.count <= SGPlaylistRecoveryLimit) [_selected addObjectsFromArray:_removed];
    [self updateControls];
    [self.tableView reloadData];
}

- (void)recover {
    if (_busy || _failure || !_selected.count || self.visit.account != SGAccountScope.current) return;
    _busy = YES;
    [self updateControls];
    [self.tableView reloadData];
    NSOrderedSet *requested = _selected.copy;
    __weak typeof(self) weak = self;
    [self.visit refresh:^(SGPlaylistHistory *history, NSString *failure) {
        SGRHistorySheet *sheet = weak;
        SGAccountScope *account = sheet.visit.account;
        if (!sheet || !account || account != SGAccountScope.current || !sheet.view.window ||
            sheet.navigationController.isBeingDismissed) return;
        if (failure || !history.versions.count) {
            [sheet showHistory:history failure:failure];
            return;
        }
        NSURL *url = SGPlaylistRecoveryURL(sheet->_removed, requested, history.versions.firstObject);
        if (!url) {
            [sheet showHistory:history failure:nil];
            SGPresentInformation(sheet, sheet.title, SGL(@"timemachine.changed", @"Some selected songs are back in this playlist. Review the updated list before choosing songs again."));
            return;
        }
        // Spotify's own picker offers writable destinations and handles
        // membership there. Opening the picker is not a successful append.
        UIWindow *window = sheet.view.window;
        [sheet.navigationController dismissViewControllerAnimated:YES completion:^{
            if (account == SGAccountScope.current && !SGOpenSpotifyURI(url))
                [SGGlassNotice showIn:window title:SGL(@"timemachine.picker_error", @"Couldn’t open the playlist picker. Try again.")
                               detail:nil symbol:@"exclamationmark.circle"];
        }];
    }];
}

static NSString *visitDate(SGPlaylistVersion *version) {
    return [NSDateFormatter localizedStringFromDate:version.date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterMediumStyle];
}

- (void)chooseComparison:(NSIndexPath *)path {
    UIAlertController *choices = [UIAlertController alertControllerWithTitle:SGL(@"timemachine.compare", @"Compare with")
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weak = self;
    for (NSUInteger i = 1; i < _history.versions.count; i++) {
        SGPlaylistVersion *version = _history.versions[i];
        [choices addAction:[UIAlertAction actionWithTitle:visitDate(version) style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) { [weak compare:i]; }]];
    }
    [choices addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    choices.popoverPresentationController.sourceView = self.tableView;
    choices.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:path];
    SGPresentDark(choices);
    [self presentViewController:choices animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _comparison ? 3 : 1; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (!section) return !_history.versions.count ? 0 : _comparison ? 2 : 1;
    return section == 1 ? _removed.count : _added.count;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (!section) return _busy ? SGL(@"bulk.loading", @"Loading tracks…") : _failure;
    return section == 1 ? [NSString stringWithFormat:SGL(@"timemachine.removed", @"Removed · %lu"), (unsigned long)_removed.count]
                        : [NSString stringWithFormat:SGL(@"timemachine.added", @"Added · %lu"), (unsigned long)_added.count];
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section || _busy) return nil;
    if (_failure) return _history.versions.count ? SGL(@"timemachine.saved", @"Showing saved visits. Refresh to check the current playlist.") : nil;
    if (!_comparison) return SGL(@"timemachine.first", @"First visit saved. Open this playlist again after its songs change to see what was added or removed.");
    if (!_removed.count && !_added.count) return SGL(@"timemachine.same", @"Both visits have the same songs.");
    return _removed.count ? SGL(@"timemachine.hint", @"Select up to 100 removed songs, then choose a playlist you can edit in Spotify.") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"playlistHistory");
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    if (!path.section) {
        SGPlaylistVersion *version = _history.versions[path.row ? _comparison : 0];
        NSString *label = path.row ? SGL(@"timemachine.compare", @"Compare with") : SGL(@"timemachine.latest", @"Latest visit");
        SGFillCell(cell, label, visitDate(version), nil, path.row ? @"clock.arrow.circlepath" : @"calendar");
        if (path.row && _history.versions.count > 2) {
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.accessibilityTraits = UIAccessibilityTraitButton;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
        return cell;
    }
    NSString *uri = (path.section == 1 ? _removed : _added)[path.row];
    NSArray *pair = _names[uri];
    BOOL selectable = path.section == 1 && !_failure;
    BOOL selected = [_selected containsObject:uri];
    SGFillCell(cell, pair.firstObject ?: uri, pair.lastObject, nil,
               selectable ? (selected ? @"checkmark.circle.fill" : @"circle") : @"music.note");
    if (selectable) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
        if (selected) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    }
    if (!pair && !_resolving && ![_requested containsObject:uri]) {
        _resolving = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ [self resolveVisibleNames]; });
    }
    return cell;
}

// Some context pages only carry IDs. Ask for visible titles in batches,
// including songs that have disappeared from the current playlist.
- (void)resolveVisibleNames {
    _resolving = NO;
    if (!self.view.window || !self.visit.account || self.visit.account != SGAccountScope.current ||
        self.visit.account != SGSpclientHeaderAccount()) return;
    NSMutableArray *batch = [NSMutableArray array];
    for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
        if (!path.section) continue;
        NSString *uri = (path.section == 1 ? _removed : _added)[path.row];
        if (!_names[uri] && ![_requested containsObject:uri]) {
            [batch addObject:uri];
            [_requested addObject:uri];
        }
    }
    if (!batch.count) return;
    _resolving = YES;
    __weak typeof(self) weak = self;
    SGMixDJTrackInfo(batch, ^(NSDictionary<NSString *, NSDictionary *> *info) {
        SGRHistorySheet *sheet = weak;
        if (!sheet || sheet.visit.account != SGAccountScope.current) return;
        for (NSString *uri in info) {
            NSDictionary *track = info[uri];
            sheet->_names[uri] = @[track[@"title"], [track[@"artists"] componentsJoinedByString:@", "]];
        }
        if (info.count) [sheet.tableView reloadData];
        [sheet resolveVisibleNames];
    });
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (_busy) return;
    if (path.section == 0 && path.row == 1 && _history.versions.count > 2) [self chooseComparison:path];
    if (path.section != 1 || _failure) return;
    NSString *uri = _removed[path.row];
    if ([_selected containsObject:uri]) [_selected removeObject:uri];
    else if (_selected.count < SGPlaylistRecoveryLimit) [_selected addObject:uri];
    else {
        SGPresentInformation(self, self.title, SGL(@"timemachine.hint", @"Select up to 100 removed songs, then choose a playlist you can edit in Spotify."));
        return;
    }
    [self updateControls];
    [table reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone];
}
@end

@implementation SGRPlaylistVisit (Presentation)
- (void)presentFrom:(UIViewController *)presenter {
    if (!presenter.viewIfLoaded.window || presenter.presentedViewController) return;
    SGRHistorySheet *sheet = [[SGRHistorySheet alloc] initWithStyle:UITableViewStyleInsetGrouped];
    sheet.visit = self;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:sheet];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    navigation.sheetPresentationController.prefersGrabberVisible = YES;
    SGPresentDark(navigation);
    [presenter presentViewController:navigation animated:YES completion:nil];
}
@end
