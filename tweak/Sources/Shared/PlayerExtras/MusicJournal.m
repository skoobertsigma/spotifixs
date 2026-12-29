#import "PlayerExtras.h"
#import "MusicJournal.h"
#import "JournalStore.h"
#import "Core/SGDataRoot.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Core/SGViewTree.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SongBookmarks/BookmarkPlayback.h"
#import "Shared/SongBookmarks/BookmarkStore.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

NSString *SGJournalTitle(void) { return SGL(@"extras.journal.title", @"Music journal"); }

static NSString *errorText(void) {
    return SGL(@"extras.journal.error", @"Couldn’t access this journal. Open it again and retry.");
}
static NSNotificationName const changed = @"SGMusicJournalChanged";
static dispatch_queue_t journalQueue(void) {
    static dispatch_once_t once;
    static dispatch_queue_t queue;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.musicjournal", DISPATCH_QUEUE_SERIAL); });
    return queue;
}
static NSURL *journalFile(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return nil;
    NSURL *root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"MusicJournal" isDirectory:YES];
    return [root URLByAppendingPathComponent:[account.key stringByAppendingPathExtension:@"plist"]];
}
static void save(SGAccountScope *account, NSDictionary *before, NSDictionary *after, void (^done)(BOOL ok)) {
    NSURL *file = journalFile(account);
    dispatch_async(journalQueue(), ^{
        BOOL ok = account == SGAccountScope.current && SGJournalChange(file, before, after) != nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (account != SGAccountScope.current) return;
            if (ok) [NSNotificationCenter.defaultCenter postNotificationName:changed object:account];
            if (done) done(ok);
            else if (!ok) SGPresentInformation(SGTopController(), SGJournalTitle(), errorText());
        });
    });
}

@interface SPTPlayerTrack (SGJournalAlbum)
@property (nonatomic, readonly) id albumURI;
@end
static NSDictionary *draftForTrack(NSInteger type) {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *song = state.track;
    NSString *uri = SGSongMenuCanonicalURI(SGURIString(song.URI));
    if (!SGBookmarkSongURI(uri)) return nil;
    NSString *title = [song respondsToSelector:@selector(trackTitle)] ? song.trackTitle : nil;
    NSString *artist = [song respondsToSelector:@selector(artistName)] ? song.artistName : nil;
    if (type == 2) {
        uri = SGTrackAlbumURI(song);
        if (!SGSpotifyValidURI(uri, @"album") && [song respondsToSelector:@selector(albumURI)]) uri = SGURIString(song.albumURI);
        if (!SGSpotifyValidURI(uri, @"album")) return nil;
        id value = [song respondsToSelector:@selector(metadata)] ? song.metadata : nil;
        id name = [value isKindOfClass:NSDictionary.class] ? value[@"album_title"] : nil;
        title = [name isKindOfClass:NSString.class] ? name : nil;
    }
    NSMutableDictionary *entry = [@{@"id":NSUUID.UUID.UUIDString, @"uri":uri, @"title":title.length ? title : uri,
                                   @"artist":artist ?: @"", @"date":NSDate.date} mutableCopy];
    if (type == 1) {
        double now = state.position;
        if (!isfinite(now) || now < 0 || !isfinite(state.duration) || now >= state.duration) return nil;
        entry[@"seconds"] = @(now);
    }
    return [entry copy];
}

void SGJournalRate(SGAccountScope *account, NSString *uri, NSUInteger stars, void (^done)(BOOL ok)) {
    NSMutableDictionary *draft = [draftForTrack(0) mutableCopy];
    if (!stars || stars > 5 || !account || account != SGAccountScope.current || ![draft[@"uri"] isEqual:uri]) {
        if (done) done(NO);
        return;
    }
    draft[@"text"] = [@"★★★★★" substringToIndex:stars];
    save(account, nil, [draft copy], done);
}

static NSString *entryTitle(NSDictionary *entry) {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:entry[@"title"]];
    if ([entry[@"artist"] length]) [parts addObject:entry[@"artist"]];
    if (entry[@"seconds"]) {
        NSInteger seconds = [entry[@"seconds"] integerValue];
        [parts addObject:[NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)]];
    }
    return [parts componentsJoinedByString:@" · "];
}

@interface SGJournalEditor : UIViewController
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) NSDictionary *draft;
@end

@implementation SGJournalEditor {
    UITextView *_input;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.title = entryTitle(_draft);
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave
        target:self action:@selector(commit)];
    _input = [UITextView new];
    _input.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _input.adjustsFontForContentSizeCategory = YES;
    _input.text = _draft[@"text"];
    _input.accessibilityLabel = SGJournalTitle();
    _input.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_input];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_input.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [_input.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [_input.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [_input.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor]
    ]];
    SGViewSetRedactsDiagnosticText(self.view, YES);
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_account != SGAccountScope.current) [self close];
    else [_input becomeFirstResponder];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)commit {
    if (_account != SGAccountScope.current) { [self close]; return; }
    NSString *text = [_input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || text.length > 4000) {
        SGPresentInformation(self, SGJournalTitle(), SGL(@"extras.journal.length", @"Enter a note of 1–4,000 characters."));
        return;
    }
    NSMutableDictionary *after = _draft.mutableCopy;
    after[@"text"] = text;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    save(_account, _draft[@"text"] ? _draft : nil, [after copy], ^(BOOL ok) {
        self.navigationItem.rightBarButtonItem.enabled = YES;
        if (ok) [self close];
        else if (self.viewIfLoaded.window) SGPresentInformation(self, SGJournalTitle(), errorText());
    });
}
@end

@interface SGJournalController : SGPage <UISearchBarDelegate>
@end
@implementation SGJournalController {
    SGAccountScope *_owner;
    UISearchBar *_search;
    NSArray *_saved, *_shown;
    BOOL _loading;
    NSUInteger _read;
    __weak UIViewController *_detail;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGJournalTitle();
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 70;
    _search = [UISearchBar new];
    _search.delegate = self;
    [_search sizeToFit];
    self.tableView.tableHeaderView = _search;
    SGViewSetRedactsDiagnosticText(self.view, YES);
    for (NSString *name in @[SGAccountDidChange, changed])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:name object:nil];
    [self refresh:nil];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; SGInsetForBars(self.tableView); }

- (void)filter {
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    _shown = !query.length ? _saved : [_saved filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *row, NSDictionary *bindings) {
        return [row[@"text"] localizedStandardContainsString:query] || [entryTitle(row) localizedStandardContainsString:query];
    }]];
    [self.tableView reloadData];
}
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }

- (void)refresh:(NSNotification *)notification {
    SGAccountScope *account = SGAccountScope.current;
    if (account != _owner) {
        [_detail dismissViewControllerAnimated:NO completion:nil];
        _search.text = nil;
        _owner = account;
        _saved = nil;
    }
    NSUInteger generation = ++_read;
    _loading = account != nil;
    [self filter];
    if (!account) return;
    NSURL *url = journalFile(account);
    dispatch_async(journalQueue(), ^{
        NSArray *rows = SGJournalRead(url);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (account != SGAccountScope.current || generation != self->_read) return;
            self->_saved = rows;
            self->_loading = NO;
            [self filter];
        });
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _owner ? 2 : 1; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return !section ? (_owner ? 3 : 0) : _shown.count;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (section) return nil;
    return !_owner ? SGL(@"extras.journal.sign", @"Sign in to open your music journal.") :
        SGL(@"extras.journal.intro", @"Keep private notes about the current song, a moment or its album. They stay on this iPhone for this account.");
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (!section || _loading) return nil;
    return !_saved ? errorText() : !_shown.count ? SGL(@"extras.journal.empty", @"No notes to show.") : nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"journal");
    if (!path.section) {
        NSArray *labels = @[SGL(@"extras.journal.song", @"Note about this song"), SGL(@"extras.journal.moment", @"Note at this moment"),
                            SGL(@"extras.journal.album", @"Note about this album")];
        SGFillCell(cell, labels[path.row], nil, nil, (@[@"music.note", @"clock", @"square.stack"])[path.row]);
    } else {
        NSDictionary *entry = _shown[path.row];
        NSString *date = [NSDateFormatter localizedStringFromDate:entry[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
        SGFillCell(cell, entryTitle(entry), [NSString stringWithFormat:@"%@\n%@", date, entry[@"text"]], nil,
            [entry[@"uri"] hasPrefix:@"spotify:album:"] ? @"square.stack" : @"note.text");
    }
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    return cell;
}
- (void)editEntry:(NSDictionary *)entry {
    if (!_owner || _owner != SGAccountScope.current) return;
    if (!entry) {
        SGPresentInformation(self, SGJournalTitle(), SGL(@"extras.journal.unavailable", @"Play a song with the requested details first."));
        return;
    }
    SGJournalEditor *editor = [SGJournalEditor new];
    editor.account = _owner;
    editor.draft = entry;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
    _detail = nav;
    SGPresentDark(nav);
    [self presentViewController:nav animated:YES completion:nil];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    [_search resignFirstResponder];
    SGAccountScope *account = _owner;
    if (!account || account != SGAccountScope.current) return;
    if (!path.section) { [self editEntry:draftForTrack(path.row)]; return; }
    if ((NSUInteger)path.row >= _shown.count) return;
    NSDictionary *entry = _shown[path.row];
    UIAlertController *actions = [UIAlertController alertControllerWithTitle:entryTitle(entry)
        message:entry[@"text"] preferredStyle:UIAlertControllerStyleAlert];
    [actions addAction:[UIAlertAction actionWithTitle:SGL(@"extras.journal.edit", @"Edit note") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (account == SGAccountScope.current && self.viewIfLoaded.window) [self editEntry:entry];
            });
        }]];
    [actions addAction:[UIAlertAction actionWithTitle:SGL(@"extras.journal.open", @"Open in Spotify") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            if (account != SGAccountScope.current) return;
            void (^failure)(void) = ^{
                if (self.viewIfLoaded.window && account == SGAccountScope.current)
                    SGPresentInformation(self, SGJournalTitle(), SGL(@"extras.journal.play", @"This music is unavailable on this iPhone."));
            };
            if ([entry[@"uri"] hasPrefix:@"spotify:album:"]) {
                if (!SGOpenSpotifyURI([NSURL URLWithString:entry[@"uri"]])) failure();
            } else SGPlayBookmark(entry, account, failure);
        }]];
    [actions addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { save(account, entry, nil, nil); }]];
    [actions addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    _detail = actions;
    SGPresentDark(actions);
    SGViewSetRedactsDiagnosticText(actions.view, YES);
    [self presentViewController:actions animated:YES completion:nil];
}
@end

UIViewController *SGJournalPage(void) {
    return [[SGJournalController alloc] initWithStyle:UITableViewStyleInsetGrouped];
}
