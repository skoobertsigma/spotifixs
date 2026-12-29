#import "HistoryPage.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SongBookmarks/BookmarkPlayback.h"
#import "Shared/SongBookmarks/BookmarkStore.h"

NSString *SGHistorySongURI(SGPlay *play) {
    NSString *uri = SGSongMenuCanonicalURI(play.uri);
    return SGBookmarkSongURI(uri) && [NSURL URLWithString:uri] ? uri : nil;
}

NSString *SGHistorySummary(NSUInteger count, int64_t ms) {
    return [NSString stringWithFormat:SGL(@"settings.stats.chart.counts", @"%@ · %@"), SGStatsPlays(count), SGStatsDuration(ms)];
}

NSString *SGHistoryNoLink(void) {
    return SGL(@"history.no_link", @"No track link");
}

NSString *SGHistoryPlaybackError(void) {
    return SGL(@"history.playback_error", @"Check that you’re signed in, the track is available and playback is on this device.");
}

@implementation SGHistoryPage {
    NSString *_explanation;
    NSOperationQueue *_work;
    NSUInteger _revision;
    BOOL _visible, _expired;
}

- (instancetype)initWithTitle:(NSString *)title explanation:(NSString *)intro {
    if (!(self = [super initWithTitle:title intro:intro sections:@[] footer:nil])) return nil;
    _explanation = [intro copy];
    _account = SGAccountScope.current;
    self.tiles = YES;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _work = [NSOperationQueue new];
    _work.qualityOfService = NSQualityOfServiceUserInitiated;
    _work.maxConcurrentOperationCount = 1;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
    [center addObserver:self selector:@selector(erased) name:SGPlayLogDidEraseNotification object:SGListeningLog()];
    for (NSString *name in @[SGPlayLogDidChangeNotification, UIApplicationSignificantTimeChangeNotification,
                             UIApplicationWillEnterForegroundNotification]) {
        [center addObserver:self selector:@selector(reloadHistory) name:name object:nil];
    }
    [self loading];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    if (self.current) [self reloadHistory];
    else [self accountChanged];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO;
    ++_revision;
    [_work cancelAllOperations];
}

- (BOOL)current { return !_expired && _account == SGAccountScope.current; }

- (void)accountChanged {
    if (self.current) return;
    _expired = YES;
    ++_revision;
    [_work cancelAllOperations];
    [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    [self display:@[SGSection(nil, @[SGStatRow(SGL(@"history.reopen", @"Account changed. Reopen this page."), nil)])]];
}

- (void)erased {
    if (!self.current) return;
    ++_revision;
    [_work cancelAllOperations];
    [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    [self loading];
}

- (void)loading {
    [self display:@[SGSection(nil, @[SGStatRow(SGL(@"settings.stats.status.loading", @"Loading…"), nil)])]];
}

- (void)display:(NSArray<SGModSection *> *)sections {
    [self updateIntro:_explanation sections:sections];
}

- (SGModSection *)historyLink {
    SGModRow *row = SGPageRow(SGL(@"settings.main.listening_stats.title", @"Listening stats"), ^{ return SGListeningStatsPage(); });
    row.subtitle = SGL(@"history.import", @"Record plays or import your Spotify history here.");
    return SGSection(nil, @[SGWithSymbol(row, @"chart.bar.fill")]);
}

- (void)message:(NSString *)message {
    if (!self.current || !self.viewIfLoaded.window || self.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (SGModRow *)song:(SGPlay *)play detail:(NSString *)detail {
    NSString *uri = SGHistorySongURI(play);
    NSString *subtitle = [@[play.artist, detail] componentsJoinedByString:@" · "];
    if (!uri) return SGActionRow(play.title, [subtitle stringByAppendingFormat:@" · %@", SGHistoryNoLink()], nil);
    __weak typeof(self) weakSelf = self;
    return SGWithSymbol(SGActionRow(play.title, subtitle, ^{
        SGHistoryPage *page = weakSelf;
        if (!page.current) return;
        SGPlayBookmark(@{@"uri": uri, @"seconds": @0}, page.account, ^{
            [weakSelf message:SGHistoryPlaybackError()];
        });
    }), @"play.fill");
}

- (SGHistoryCalculation)calculation { return nil; }
- (void)showResult:(id)result {}

- (void)reloadHistory {
    if (!_visible || !self.current) return;
    NSUInteger revision = ++_revision;
    [_work cancelAllOperations];
    SGPlayLog *log = SGListeningLog();
    __weak typeof(self) weakSelf = self;
    void (^loaded)(void) = ^{
        SGHistoryPage *page = weakSelf;
        if (!page.current || page->_revision != revision) return;
        if (!log || log.loadError) {
            [page display:@[SGSection(nil, @[SGActionRow(SGL(@"settings.stats.error.load", @"Could not load history"),
                SGL(@"settings.stats.error.try_again", @"Please try again."), ^{ [weakSelf reloadHistory]; })])]];
            return;
        }
        NSCalendar *calendar = [NSCalendar.currentCalendar copy];
        NSDate *now = NSDate.date;
        NSArray<SGPlay *> *snapshot = log.plays;
        SGHistoryCalculation calculate = [page calculation];
        [page->_work addOperationWithBlock:^{
            id result = calculate(snapshot, calendar, now);
            dispatch_async(dispatch_get_main_queue(), ^{
                SGHistoryPage *owner = weakSelf;
                if (!owner.current || owner->_revision != revision) return;
                owner->_calendar = calendar;
                [owner showResult:result];
            });
        }];
    };
    if (log) [log loadWithCompletion:loaded];
    else loaded();
}
@end
