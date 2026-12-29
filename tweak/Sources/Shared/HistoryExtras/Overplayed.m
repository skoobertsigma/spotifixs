#import "HistoryPage.h"
#import "HistoryRules.h"
#import "SkipSamples.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import "Shared/SongSnooze/SnoozeStore.h"
#import "Shared/GlassNotice/SGGlassNotice.h"

static NSString *restUntil(NSDate *date) {
    NSString *when = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
    return [NSString stringWithFormat:SGL(@"snooze.until", @"Snoozed until %@"), when];
}

@interface SGOverplayedController : SGHistoryPage
@end
@implementation SGOverplayedController

- (void)viewDidLoad {
    [super viewDidLoad];
    for (NSString *name in @[SGSkipSamplesDidChange, @"SGSongSnoozesChanged", SGBlockedSongsDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshSkips) name:name object:nil];
}

- (void)refreshSkips {
    if (NSThread.isMainThread) [self reloadHistory];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self reloadHistory]; });
}

- (SGHistoryCalculation)calculation {
    NSString *key = self.account.key;
    return ^id(NSArray *plays, NSCalendar *calendar, NSDate *now) { return SGHistorySkipSamples(key); };
}

- (void)rest:(NSDictionary *)song term:(SGSnoozeTerm)term existing:(NSDictionary *)existing {
    if (!self.current || !self.account) return;
    NSDate *now = NSDate.date;
    NSDate *until = SGSnoozeEndDate(term, now, NSCalendar.currentCalendar);
    BOOL ok = (term == SGSnoozeEnd || (until && !SGSongBlocked(song[@"uri"]))) &&
        SGChangeSnooze(NSUserDefaults.standardUserDefaults, self.account.key, song[@"uri"],
                       song[@"title"], song[@"artist"], now, until, existing);
    NSString *text = !ok ? SGL(@"snooze.failed", @"Couldn’t update this snooze. Check the current song and try again.")
        : until ? restUntil(until) : SGL(@"snooze.ended", @"Snooze ended");
    [SGGlassNotice showIn:self.view.window title:text detail:song[@"title"] symbol:ok ? @"moon.zzz" : @"exclamationmark.circle"];
    [self reloadHistory];
}

- (void)chooseRest:(NSDictionary *)song {
    if (!self.current || !self.account || self.presentedViewController) return;
    NSDictionary *existing = SGSnoozeEntry(NSUserDefaults.standardUserDefaults, self.account.key, song[@"uri"], NSDate.date);
    NSString *note = existing ? restUntil([NSDate dateWithTimeIntervalSince1970:[existing[@"until"] doubleValue]])
                              : SGL(@"settings.listening.snooze", @"Snooze this song");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:song[@"title"] message:note preferredStyle:UIAlertControllerStyleAlert];
    NSArray *options = @[SGL(@"snooze.end", @"End snooze"), SGL(@"snooze.day", @"For one day"),
                          SGL(@"snooze.week", @"For one week"), SGL(@"snooze.month", @"For one month")];
    __weak typeof(self) weakSelf = self;
    for (SGSnoozeTerm term = existing ? SGSnoozeEnd : SGSnoozeDay; term <= SGSnoozeMonth; term++) {
        [alert addAction:[UIAlertAction actionWithTitle:options[term] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf rest:song term:term existing:existing];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showResult:(NSArray<NSDictionary *> *)samples {
    NSMutableArray *rows = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    NSDate *now = NSDate.date;
    NSDictionary *active = SGSnoozeList(NSUserDefaults.standardUserDefaults, self.account.key, now);
    for (NSDictionary *song in samples) {
        SGSkipWindow window = {[song[@"count"] unsignedIntValue], [song[@"bits"] unsignedIntValue]};
        if (!SGSkipRising(window) || SGSongBlocked(song[@"uri"])) continue;
        NSString *trend = [NSString stringWithFormat:SGL(@"history.overplayed.trend", @"Early skips · %u/3 → %u/3"),
                           SGSkipThree(window.bits >> 3), SGSkipThree(window.bits)];
        NSString *detail = [song[@"artist"] length] ? [song[@"artist"] stringByAppendingFormat:@" · %@", trend] : trend;
        NSDictionary *entry = active[song[@"uri"]];
        if (entry) detail = [detail stringByAppendingFormat:@"\n%@", restUntil([NSDate dateWithTimeIntervalSince1970:[entry[@"until"] doubleValue]])];
        [rows addObject:SGWithSymbol(SGActionRow(song[@"title"], detail, ^{ [weakSelf chooseRest:song]; }),
                                     entry ? @"moon.zzz.fill" : @"forward.end.fill")];
    }
    if (!rows.count) {
        NSString *text = !self.account ? SGL(@"snooze.account", @"Sign in to Spotify to snooze songs.")
            : !samples ? SGL(@"settings.stats.status.unavailable", @"Unavailable")
            : SGL(@"history.overplayed.empty", @"No rising skip rates yet");
        NSString *note = self.account && samples ? SGL(@"history.overplayed.learn", @"This starts learning with Record plays on. Imported history has no skip samples.") : nil;
        [rows addObject:SGActionRow(text, note, nil)];
    }
    SGModRow *link = SGPageRow(SGL(@"settings.listening.snoozed", @"Snoozed songs"), ^{ return SGSongSnoozePage(); });
    NSMutableArray *sections = [NSMutableArray arrayWithObjects:SGSection(nil, rows), SGSection(nil, @[SGWithSymbol(link, @"moon.zzz")]), nil];
    if (!SGEnabled(SGKeyListeningStats)) [sections addObject:self.historyLink];
    [self display:sections];
}
@end

UIViewController *SGOverplayedPage(void) {
    return [[SGOverplayedController alloc] initWithTitle:SGL(@"history.overplayed.title", @"Overplayed Detector")
        explanation:SGL(@"history.overplayed.intro", @"A song appears when you skip it early at least twice in the last 3 listens and more often than in the previous 3. Tap a song to snooze it. Only skips confirmed on this device count.")];
}
