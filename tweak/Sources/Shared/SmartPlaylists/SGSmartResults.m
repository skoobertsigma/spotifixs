#import "SGSmartPages.h"
#import "SGSmartLikes.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/ListeningStatsStyle.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

static id<SGPlaybackCommand> playSongs(NSArray<SGSmartSong *> *songs, NSUInteger index) {
    id<SGContextPlayer> player = SGPlayer();
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    if (index >= songs.count || ![player respondsToSelector:@selector(playContext:options:)] ||
        ![trackClass instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) return nil;
    NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:songs.count];
    for (SGSmartSong *song in songs) {
        SPTPlayerTrack *track = [[trackClass alloc] initWithURI:[NSURL URLWithString:song.uri]
            albumURI:nil artistURI:nil andUID:nil];
        if (!track) return nil;
        [tracks addObject:track];
    }
    SPTPlayerContext *context = SGTrackContext(tracks, [NSURL URLWithString:@"spotify:internal:spotifyglass"]);
    SPTPlayOptions *options = SGTrackPlayOptions([NSURL URLWithString:songs[index].uri], NO);
    return context && options ? [player playContext:context options:options] : nil;
}

@interface SGSmartResultsPage : SGPage
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) SGSmartRule *rule;
@end

@implementation SGSmartResultsPage {
    SGSmartLikes *_fetch;
    NSArray<SGSmartSong *> *_likes, *_songs;
    NSDateFormatter *_date;
    NSString *_message;
    BOOL _visible, _retry, _waitingForAccess;
    NSUInteger _revision;
    NSOperationQueue *_filter;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(refreshSongs) forControlEvents:UIControlEventValueChanged];
    _filter = [NSOperationQueue new];
    _filter.qualityOfService = NSQualityOfServiceUserInitiated;
    _filter.maxConcurrentOperationCount = 1;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
    [center addObserver:self selector:@selector(headersReady) name:SGScopedHeadersDidChange object:self.account];
    [center addObserver:self selector:@selector(historyChanged) name:SGPlayLogDidChangeNotification object:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self refreshSongs];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO;
    [self cancelRefresh];
}

- (void)cancelRefresh {
    ++_revision;
    [_filter cancelAllOperations];
    _fetch = nil;
    _likes = nil;
    _waitingForAccess = NO;
    [self.refreshControl endRefreshing];
}

- (void)accountChanged {
    if (self.account == SGAccountScope.current) return;
    [self cancelRefresh];
    [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    self.rule = nil;
    self.title = SGSmartTitle();
    [self showMessage:SGSmartAccountMessage() retry:NO];
}

- (void)showMessage:(NSString *)message retry:(BOOL)retry {
    _songs = nil;
    _message = message;
    _retry = retry;
    [self.tableView reloadData];
}

- (void)headersReady {
    if (_visible && _waitingForAccess) [self refreshSongs];
}

- (void)refreshSongs {
    [self cancelRefresh];
    if (self.account != SGAccountScope.current) { [self accountChanged]; return; }
    self.title = self.rule[@"name"];
    [self showMessage:SGL(@"settings.stats.status.loading", @"Loading…") retry:NO];
    if ([self.rule[@"source"] isEqual:@"history"]) {
        [self generate];
        return;
    }
    __weak typeof(self) weakSelf = self;
    _fetch = [SGSmartLikes new];
    [_fetch load:self.account progress:^(NSUInteger scanned, NSUInteger total) {
        NSString *message = [NSString stringWithFormat:SGL(@"smart.scanning", @"Checking Liked Songs · %lu of %lu"),
            (unsigned long)scanned, (unsigned long)total];
        [weakSelf showMessage:message retry:NO];
    } done:^(NSArray<SGSmartSong *> *likes, NSInteger status) {
        SGSmartResultsPage *page = weakSelf;
        if (!page) return;
        page->_fetch = nil;
        if (!likes) {
            page->_waitingForAccess = status == 401;
            NSString *message = status == 401 || status == 403
                ? SGL(@"smart.access", @"Can’t access Liked Songs. Open Liked Songs in Spotify, then try again.")
                : status == 429 ? SGL(@"smart.limit", @"Spotify is limiting requests. Try again later.")
                : SGL(@"smart.network", @"Couldn’t load all your Liked Songs. Check your connection and try again.");
            [page showMessage:message retry:YES];
            return;
        }
        page->_likes = likes;
        [page generate];
    }];
}

- (void)historyChanged {
    if (!_visible || _fetch || !SGSmartUsesHistory(self.rule) || self.account != SGAccountScope.current) return;
    if (!_likes && [self.rule[@"source"] isEqual:@"likes"]) return;
    [self generate];
}

- (void)generate {
    NSUInteger revision = ++_revision;
    [_filter cancelAllOperations];
    SGSmartRule *rule = self.rule;
    NSArray *likes = _likes;
    BOOL needsHistory = SGSmartUsesHistory(rule);
    SGPlayLog *log = needsHistory ? SGListeningLog() : nil;
    __weak typeof(self) weakSelf = self;
    void (^loaded)(void) = ^{
        SGSmartResultsPage *page = weakSelf;
        if (!page || revision != page->_revision || page.account != SGAccountScope.current) return;
        if (needsHistory && (!log || log.loadError)) {
            [page showMessage:SGL(@"smart.history.error", @"Couldn’t read this device’s listening history.") retry:YES];
            return;
        }
        NSArray *snapshot = log.plays;
        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        calendar.timeZone = NSTimeZone.localTimeZone;
        [page->_filter addOperationWithBlock:^{
            NSArray *songs = SGSmartMatches(rule, likes, snapshot, (int64_t)NSDate.date.timeIntervalSince1970, calendar);
            dispatch_async(dispatch_get_main_queue(), ^{
                SGSmartResultsPage *owner = weakSelf;
                if (!owner || revision != owner->_revision || owner.account != SGAccountScope.current) return;
                owner->_date = SGStatsDateFormatter(calendar, @"yMMMd");
                owner->_retry = NO;
                owner->_songs = songs;
                owner->_message = [rule[@"source"] isEqual:@"history"] && !songs.count
                    ? SGL(@"smart.history.empty", @"No matching Spotify tracks. Record plays or import history with track IDs in Listening stats.")
                    : SGL(@"smart.empty", @"No matching songs. Try changing the filters.");
                [owner.tableView reloadData];
            });
        }];
    };
    if (log) [log loadWithCompletion:loaded];
    else loaded();
}

- (void)play:(NSUInteger)index {
    __weak typeof(self) weakSelf = self;
    void (^failed)(NSError *) = ^(NSError *error) {
        SGSmartResultsPage *page = weakSelf;
        if (page.viewIfLoaded.window && page.account == SGAccountScope.current && !page.presentedViewController)
            SGPresentInformation(page, SGSmartTitle(), SGL(@"smart.play.error", @"Spotify couldn’t start playback. Try another song."));
    };
    id<SGPlaybackCommand> command = playSongs(_songs, index);
    if (!command) failed(nil);
    else if ([command respondsToSelector:@selector(addErrorCallback:on:)])
        [command addErrorCallback:failed on:dispatch_get_main_queue()];
}

- (void)confirmDelete {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"smart.delete", @"Delete this smart playlist?")
        message:self.rule[@"name"] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) {
            SGSmartResultsPage *page = weakSelf;
            if (!page || page.account != SGAccountScope.current) return;
            if (SGSmartWrite(SGSmartFile(page.account), page.rule, nil))
                [page.navigationController popViewControllerAnimated:YES];
            else SGPresentInformation(page, SGSmartTitle(), SGSmartStorageMessage());
        }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return self.rule ? 2 : 1; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return !section && self.rule ? 3 : (NSInteger)MAX(_songs.count, 1UL);
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return section && _songs.count ? SGSectionHeaderHeight() : SGSectionGap;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    if (!section || !_songs.count) return nil;
    NSString *count = [NSString stringWithFormat:SGL(@"smart.count", @"Songs · %lu"), (unsigned long)_songs.count];
    return SGSectionHeader(table, count);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"smart");
    BOOL enabled = YES;
    if (!path.section && self.rule) {
        if (!path.row) {
            enabled = _songs.count > 0;
            SGFillCell(cell, SGL(@"smart.play", @"Play all"), nil, enabled ? SGAccentText() : SGGrey(), @"play.fill");
        } else if (path.row == 1) {
            SGFillCell(cell, SGL(@"smart.edit", @"Edit playlist"), SGSmartSummary(self.rule), nil, @"pencil");
            cell.accessoryView = SGChevronView();
        } else {
            SGFillCell(cell, SGL(@"common.delete", @"Delete"), nil, SGRed(), @"trash");
        }
    } else if (!_songs.count) {
        enabled = _retry;
        if (_retry) SGFillCell(cell, SGL(@"settings.lyrics.retry", @"Retry"), _message, SGAccentText(), @"arrow.clockwise");
        else SGFillCell(cell, _message, nil, SGGrey(), nil);
    } else {
        SGSmartSong *song = _songs[path.row];
        NSString *extra = song.liked ? [_date stringFromDate:song.liked] : song.plays.count ? SGStatsPlays(song.plays.count) : nil;
        NSString *detail = extra.length ? [NSString stringWithFormat:@"%@ · %@", song.artist ?: @"", extra] : song.artist;
        SGFillCell(cell, song.title, detail, nil, nil);
    }
    cell.accessibilityTraits = enabled ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!self.rule || self.account != SGAccountScope.current) return;
    if (path.section) {
        if (_retry) [self refreshSongs];
        else if ((NSUInteger)path.row < _songs.count) [self play:path.row];
    } else if (!path.row) {
        if (_songs.count) [self play:0];
    } else if (path.row == 1) {
        __weak typeof(self) weakSelf = self;
        SGShowPage(self, SGSmartEditor(self.account, self.rule, ^(SGSmartRule *rule) { weakSelf.rule = rule; }));
    } else [self confirmDelete];
}
@end

UIViewController *SGSmartResults(SGAccountScope *account, SGSmartRule *rule) {
    if (!account || account != SGAccountScope.current) return nil;
    SGSmartResultsPage *page = [[SGSmartResultsPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.account = account;
    page.rule = rule;
    page.title = rule[@"name"];
    return page;
}
