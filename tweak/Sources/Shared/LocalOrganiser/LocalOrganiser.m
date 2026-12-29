#import "LocalOrganiser.h"
#import "AlbumSuggestions.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalMusicPlayback.h"
#import "Shared/LocalFiles/LocalMusicStore.h"

static NSString *albumLabel(void) { return SGL(@"settings.edit_info.field.album", @"Album"); }
static NSString *artistLabel(void) { return SGL(@"settings.edit_info.field.artist", @"Artist"); }
static NSString *summary(SGAlbumSuggestion *item) {
    if (item.editions.count) return SGL(@"localorganiser.split", @"Possible split album");
    if (item.needsAlbum && item.needsArtist) return SGL(@"localorganiser.both", @"Missing album and artist");
    return item.needsAlbum ? SGL(@"localorganiser.album", @"Missing album") : SGL(@"localorganiser.artist", @"Missing artist");
}

@interface SGOrganiserPage : SGPage
@property (nonatomic, strong) SGLocalMusicIndex *reviewedIndex;
@end

@interface SGAlbumReviewPage : SGPage
@property (nonatomic, weak) SGOrganiserPage *owner;
@property (nonatomic, strong) SGAlbumSuggestion *item;
@end

@implementation SGOrganiserPage {
    SGAlbumSuggestions *_suggestions;
    NSUInteger _revision;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
        target:self action:@selector(refresh)];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(indexReady) name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    for (NSString *name in @[SGLocalMusicFilesDidChangeNotification, SGLocalFileEditsDidChangeNotification, SGLocalMusicPlaybackDidChangeNotification])
        [center addObserver:self selector:@selector(invalidate) name:name object:nil];
    [self refresh];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}
- (void)invalidate {
    // The store already reloads for edit, import and playback notifications.
    // Invalidate the review immediately, before that worker publishes its index.
    _revision++;
    _reviewedIndex = nil;
    if (!_suggestions) return;
    _suggestions = nil;
    [self.tableView reloadData];
}
- (void)refresh {
    [self invalidate];
    [SGLocalMusicStore.sharedStore reload];
}
- (void)indexReady {
    SGLocalMusicIndex *index = SGLocalMusicStore.sharedStore.index;
    NSUInteger revision = ++_revision;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        SGAlbumSuggestions *result = [[SGAlbumSuggestions alloc] initWithIndex:index];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGOrganiserPage *page = weakSelf;
            if (!page || revision != page->_revision || index != SGLocalMusicStore.sharedStore.index) return;
            page.reviewedIndex = index;
            page->_suggestions = result;
            [page.tableView reloadData];
        });
    });
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return 1 + _suggestions.items.count + _suggestions.skipped;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"organise");
    cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    if (!path.row) {
        NSString *title = SGL(@"settings.localmusic.loading", @"Loading local files…");
        if (_suggestions) {
            if (!_reviewedIndex.songs.count) title = SGL(@"settings.localmusic.empty", @"No imported files");
            else if (_suggestions.items.count) title = SGL(@"localorganiser.review", @"Review suggestions");
            else title = SGL(@"localorganiser.clear", @"No changes to suggest");
        }
        SGFillCell(cell, title, SGL(@"localorganiser.note", @"Check the suggested names before saving. Only Spotifix will use them. Your files stay unchanged."), nil, @"square.stack");
    } else if (path.row > _suggestions.items.count) {
        SGFillCell(cell, SGL(@"localorganiser.skipped", @"Some files could not be identified separately and were skipped."), nil, SGGrey(), @"exclamationmark.triangle");
    } else {
        SGAlbumSuggestion *item = _suggestions.items[path.row - 1];
        NSString *detail = item.editions.count ? [item.editions componentsJoinedByString:@" · "] : summary(item);
        NSString *title = item.editions.count ? summary(item) : item.songs.firstObject.title;
        NSString *artist = item.editions.count ? item.artist : item.songs.firstObject.artist;
        if (artist.length) detail = [@[artist, detail] componentsJoinedByString:@" · "];
        SGFillCell(cell, title, detail, nil, item.editions.count ? @"square.stack.3d.up" : @"music.note");
        cell.accessoryView = SGChevronView();
        cell.accessibilityTraits = UIAccessibilityTraitButton;
    }
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!path.row || path.row > _suggestions.items.count) return;
    SGAlbumReviewPage *page = [[SGAlbumReviewPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.owner = self;
    page.item = _suggestions.items[path.row - 1];
    page.title = summary(page.item);
    SGShowPage(self, page);
}
@end

@implementation SGAlbumReviewPage {
    NSString *_album, *_artist;
    NSMutableIndexSet *_selected;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    _album = _item.album;
    _artist = _item.artist;
    _selected = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, _item.songs.count)];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}
- (BOOL)canSave {
    for (SGLocalMusicSong *song in [_item.songs objectsAtIndexes:_selected])
        if ([_item wouldChange:song album:_album artist:_artist]) return YES;
    return NO;
}
- (void)save {
    if (![self canSave]) return;
    SGLocalMusicIndex *index = _owner.reviewedIndex;
    if (!index || index != SGLocalMusicStore.sharedStore.index ||
        ![_item saveInIndex:index selected:_selected album:_album artist:_artist]) {
        [_owner refresh];
        SGPresentInformation(self, self.title, SGL(@"localorganiser.failed", @"Couldn’t save all changes. Go back and review the refreshed library."));
        return;
    }
    // SGLocalFileSaveEdit has notified the library and the lyrics observer.
    if (self.navigationController.viewControllers.firstObject == self) [self dismissViewControllerAnimated:YES completion:nil];
    else [self.navigationController popViewControllerAnimated:YES];
}
- (void)editAlbum:(BOOL)album {
    NSString *field = album ? albumLabel() : artistLabel();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:field message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *input) {
        input.text = album ? self->_album : self->_artist;
        input.placeholder = field;
        input.keyboardAppearance = SGPageKeyboard();
    }];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak UITextField *input = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *value = [input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (album) self->_album = value;
        else self->_artist = value;
        [self.tableView reloadData];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 3; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return _item.needsAlbum + _item.needsArtist + _item.editions.count;
    return section == 1 ? _item.songs.count : 1;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"review");
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    cell.tintColor = SGAccentMark();
    if (path.section == 0) {
        if (path.row < _item.needsAlbum + _item.needsArtist) {
            BOOL album = !path.row && _item.needsAlbum;
            NSString *value = album ? _album : _artist;
            SGFillCell(cell, album ? albumLabel() : artistLabel(), value.length ? value : SGL(@"localorganiser.enter", @"Tap to enter a name"), SGAccentText(), @"pencil");
        } else {
            NSString *choice = _item.editions[path.row - 1];
            SGFillCell(cell, choice, nil, nil, nil);
            if ([_album isEqual:choice]) cell.accessoryType = UITableViewCellAccessoryCheckmark;
        }
    } else if (path.section == 1) {
        SGLocalMusicSong *song = _item.songs[path.row];
        NSMutableArray *detail = [NSMutableArray array];
        if (song.artist.length) [detail addObject:song.artist];
        if (song.album.length) [detail addObject:song.album];
        [detail addObject:song.name];
        SGFillCell(cell, song.title, [detail componentsJoinedByString:@" · "], nil, nil);
        if (_item.editions.count) {
            if ([_selected containsIndex:path.row]) cell.accessoryType = UITableViewCellAccessoryCheckmark;
        } else cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    } else {
        BOOL enabled = [self canSave];
        SGFillCell(cell, SGL(@"common.save", @"Save"), _item.editions.count ?
            SGL(@"localorganiser.selected", @"Only checked songs will use the chosen album name. Artist credits will stay the same.") : nil,
            enabled ? SGAccentText() : SGGrey(), @"checkmark.circle");
        if (!enabled) cell.accessibilityTraits |= UIAccessibilityTraitNotEnabled;
    }
    if (cell.accessoryType == UITableViewCellAccessoryCheckmark) cell.accessibilityTraits |= UIAccessibilityTraitSelected;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section == 0) {
        if (path.row < _item.needsAlbum + _item.needsArtist) [self editAlbum:!path.row && _item.needsAlbum];
        else { _album = _item.editions[path.row - 1]; [table reloadData]; }
    } else if (path.section == 1 && _item.editions.count) {
        if ([_selected containsIndex:path.row]) [_selected removeIndex:path.row];
        else [_selected addIndex:path.row];
        [table reloadData];
    } else if (path.section == 2) [self save];
}
@end

UIViewController *SGLocalOrganiserPage(void) {
    SGOrganiserPage *page = [[SGOrganiserPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = SGL(@"localorganiser.title", @"Organise albums");
    return page;
}
