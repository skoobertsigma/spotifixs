#import "PlaybackPage.h"

NSString *SGPlaybackDuration(double seconds) {
    if (!isfinite(seconds) || seconds < 0 || seconds > INT_MAX) return @"—";
    int s = (int)round(seconds);
    return s < 3600 ? [NSString stringWithFormat:@"%d:%02d", s / 60, s % 60] :
                      [NSString stringWithFormat:@"%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60];
}

NSString *SGPlaybackTime(NSDate *date) {
    return [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
}

NSString *SGPlaybackLabel(SPTPlayerTrack *track) {
    NSString *title = [track respondsToSelector:@selector(trackTitle)] ? track.trackTitle : nil;
    return title.length ? title : SGPresetTrackURI(track) ?: @"—";
}

BOOL SGPlaybackReady(SPTPlayerState *state) {
    return SGAccountScope.current && SGPublishedPlayer() && !SGPlayerPlaybackIsRemote() && state.track &&
        !state.isLoading && !SGIsDJSession(state) && SGPlayerFuture(state);
}

NSDictionary *SGPlaybackCapture(void) {
    SPTPlayerState *state = SGPlayerState();
    if (!SGPlaybackReady(state)) return nil;
    NSMutableDictionary *record = [SGPresetCapture(state) mutableCopy];
    if (!record || [record[@"skipped"] unsignedIntegerValue]) return nil;
    record[@"name"] = SGPlaybackLabel(state.track);
    return SGPresetValid(record) ? record : nil;
}

@implementation SGPlaybackTool
- (void)viewDidLoad {
    [super viewDidLoad];
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionChanged:) name:name object:nil];
}

- (void)sessionChanged:(NSNotification *)note {
    if (self.presentedViewController) [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    [self refresh];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)refresh {
    self.account = SGAccountScope.current;
    self.source = SGPlayerPublishedSourceEpoch();
    self.snapshot = SGPlayerState();
    [self render:self.snapshot];
}

- (void)render:(SPTPlayerState *)state {}

- (BOOL)valid {
    return self.account && self.account == SGAccountScope.current && self.source == SGPlayerPublishedSourceEpoch() &&
        SGPlaybackReady(SGPlayerState()) && SGListeningQueueStillCurrent(self.snapshot);
}

- (void)confirm:(NSString *)action message:(NSString *)message perform:(dispatch_block_t)perform {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) page = self;
    SPTPlayerState *snapshot = self.snapshot;
    [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault handler:^(UIAlertAction *choice) {
        if (snapshot == page.snapshot && [page valid]) perform();
        else [page failed];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)failed {
    [self refresh];
    if (self.viewIfLoaded.window) SGPresentInformation(self, self.title,
        SGL(@"playtools.failed", @"Check the queue and play on this iPhone, then try again."));
}
@end
