#import "Schedule.h"
#import "Shared/Player/SleepTimer.h"

@interface SGFinishByController : SGQueueSchedule
@property (nonatomic, strong) UIDatePicker *clock;
@property (nonatomic) BOOL stop;
@end

@implementation SGFinishByController
// SGModPage normally replaces a page's header with its new intro. Keep
// the time picker mounted across metadata arrival and preview changes.
- (void)updateIntro:(NSString *)intro sections:(NSArray<SGModSection *> *)sections {
    UIView *header = self.isViewLoaded ? self.tableView.tableHeaderView : nil;
    if (intro.length && !sections.count)
        sections = @[SGSection(nil, @[SGStatRow(intro, ^{ return @""; })])];
    [super updateIntro:nil sections:sections];
    if (header) self.tableView.tableHeaderView = header;
}

- (NSDate *)deadline {
    NSCalendar *calendar = NSCalendar.autoupdatingCurrentCalendar;
    NSDateComponents *time = [calendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:self.clock.date];
    time.second = 0;
    return [calendar nextDateAfterDate:NSDate.date matchingComponents:time options:NSCalendarMatchNextTime];
}

- (NSArray *)selection:(NSDictionary *)original deadline:(NSDate *)deadline ends:(NSDate **)ends {
    SPTPlayerState *state = SGPlayerState();
    double now = [self remaining:state.track current:YES];
    NSTimeInterval available = deadline.timeIntervalSinceNow - now;
    if (!isfinite(available) || available < 1 || available > 90000) return nil;
    int durations[SGPresetUpcomingLimit] = {0};
    bool keep[SGPresetUpcomingLimit] = {false};
    int count = 0;
    NSArray *songs = original[@"songs"];
    for (SPTPlayerTrack *track in SGPlayerFuture(state)) {
        NSString *uri = SGPresetTrackURI(track);
        if (!uri.length || [uri isEqual:@"spotify:delimiter"]) continue;
        if (count >= SGPresetUpcomingLimit || count + 1 >= (int)songs.count || ![songs[count + 1][@"uri"] isEqual:uri]) return nil;
        double length = [self remaining:track current:NO];
        if (isfinite(length) && length > 0 && length <= 90000) durations[count] = (int)ceil(length);
        count++;
    }
    int picked = SGFitQueue(durations, count, (int)floor(available), keep);
    if (!picked) return nil;
    NSMutableArray *result = [NSMutableArray arrayWithObject:songs[0]];
    for (int i = 0; i < count; ++i) if (keep[i]) [result addObject:songs[i + 1]];
    if (ends) *ends = [NSDate dateWithTimeIntervalSinceNow:now + picked];
    return result;
}

- (void)preview {
    if (![self valid]) { [self failed]; return; }
    NSDate *deadline = [self deadline], *ends = nil;
    NSArray *selection = [self selection:SGPlaybackCapture() deadline:deadline ends:&ends];
    if (!selection) {
        SGPresentInformation(self, self.title, SGL(@"playtools.no_fit", @"No upcoming song with a known length fits after this one. Choose a later time or add shorter songs."));
        return;
    }
    __weak typeof(self) page = self;
    SGModRow *apply = SGActionRow(SGL(@"playtools.apply", @"Play this queue"), SGPlaybackTime(ends), ^{
        NSUInteger timer = SGSleepTimerRevision();
        BOOL stop = page.stop;
        NSString *message = SGL(@"playtools.replaces", @"Replace the queue with these songs and turn off shuffle and repeat?");
        if (stop) message = [NSString stringWithFormat:@"%@\n\n%@", message,
            SGL(@"playtools.pause_hint", @"The sleep timer will stop playback at the end of this mix, replacing any existing timer.")];
        [page confirm:SGL(@"playtools.apply", @"Play this queue") message:message perform:^{
            NSDictionary *original = SGPlaybackCapture();
            if (!original || (stop && timer != SGSleepTimerRevision()) ||
                ![selection isEqual:[page selection:original deadline:deadline ends:NULL]]) {
                [page failed];
                return;
            }
            NSMutableDictionary *record = original.mutableCopy;
            record[@"songs"] = selection;
            SGPresetRestore(record, page.account, ^(SGPresetOutcome outcome) {
                if (outcome != SGPresetRestored) { [page failed]; return; }
                SGRememberQueueReplacement(original);
                if (stop && timer == SGSleepTimerRevision()) SGSetSleepTimer(SGSleepTimerEndOfAlbum, 0);
                [page refresh];
            });
        }];
    });
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSDictionary *song in selection) {
        NSString *artist = song[@"artist"];
        [tracks addObject:SGStatRow(song[@"title"], ^{ return artist; })];
    }
    NSString *heading = [NSString stringWithFormat:SGL(@"playtools.ends", @"Estimated finish · %@"), SGPlaybackTime(ends)];
    [self updateIntro:nil sections:@[[self controls], SGSection(nil, @[SGWithSymbol(apply, @"play.fill")]), SGSection(heading, tracks)]];
}

- (SGModSection *)controls {
    __weak typeof(self) page = self;
    SGModRow *preview = SGActionRow(SGL(@"playtools.preview", @"Preview queue"), nil, ^{ [page preview]; });
    SGModRow *toggle = SGBlockSwitchRow(SGL(@"playtools.pause", @"Stop after the last song"), nil,
        ^BOOL { return page.stop; }, ^(BOOL on) { page.stop = on; });
    NSDate *end = [self deadline];
    NSString *summary = [NSDateFormatter localizedStringFromDate:end dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
    return SGNotedSection(summary, @[SGWithSymbol(preview, @"clock"), toggle],
        SGL(@"playtools.finish_help", @"Keep the current song and fit as many minutes of your queue as possible before the selected time. Songs stay in order. Times are estimates."));
}

- (void)showSchedule {
    if (![self valid] || !SGPlaybackCapture()) {
        __weak typeof(self) page = self;
        SGModRow *note = SGActionRow(SGL(@"settings.lyrics.retry", @"Retry"), nil, ^{ [page refresh]; });
        NSString *message = [NSString stringWithFormat:@"%@\n\n%@",
            SGL(@"playtools.finish_help", @"Keep the current song and fit as many minutes of your queue as possible before the selected time. Songs stay in order. Times are estimates."),
            SGL(@"playtools.complete", @"Use a queue of up to 100 upcoming Spotify songs on this iPhone. Local files and episodes can’t be carried over.")];
        [self updateIntro:nil sections:@[SGNotedSection(nil, @[note], message)]];
        return;
    }
    [self updateIntro:nil sections:@[[self controls]]];
}

- (void)timeChanged:(UIDatePicker *)sender { [self showSchedule]; }
@end

UIViewController *SGFinishByPage(void) {
    SGFinishByController *page = [[SGFinishByController alloc] initWithTitle:SGL(@"playtools.finish", @"Finish By") intro:nil sections:@[] footer:nil];
    UIDatePicker *picker = [UIDatePicker new];
    picker.datePickerMode = UIDatePickerModeTime;
    picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    picker.date = [NSDate dateWithTimeIntervalSinceNow:1800];
    [picker addTarget:page action:@selector(timeChanged:) forControlEvents:UIControlEventValueChanged];
    page.clock = picker;
    page.banner = picker;
    page.stop = SGSleepTimerCurrentMode() == SGSleepTimerOff;
    return page;
}
