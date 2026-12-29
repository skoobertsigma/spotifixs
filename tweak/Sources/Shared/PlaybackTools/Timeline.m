#import "Schedule.h"

@interface SGTimelineController : SGQueueSchedule
@property (nonatomic) NSTimeInterval last;
@property (nonatomic) double rate, previousPosition;
@end

@implementation SGTimelineController
- (void)showSchedule {
    NSString *intro = SGL(@"playtools.timeline_help", @"See when each song should start and when the reported queue will end. Estimates assume continuous playback from now, with no repeats or crossfades.");
    if (![self valid]) {
        [self updateIntro:[NSString stringWithFormat:@"%@\n\n%@", intro, SGL(@"playtools.failed", @"Check the queue and play on this iPhone, then try again.")] sections:@[]];
        return;
    }
    SPTPlayerState *state = SGPlayerState();
    self.last = NSDate.timeIntervalSinceReferenceDate;
    self.rate = SGPlayerClockRate(state);
    self.previousPosition = SGPlayerClockPositionMs(state) / 1000.0;
    double elapsed = [self remaining:state.track current:YES];
    NSDate *now = NSDate.date;
    NSString *left = SGPlaybackDuration(elapsed);
    SGModRow *current = SGStatRow(SGPlaybackLabel(state.track), ^{ return left; });
    NSMutableArray *rows = [NSMutableArray array];
    for (SPTPlayerTrack *track in SGPlayerFuture(state)) {
        NSString *uri = SGPresetTrackURI(track);
        if ([uri isEqual:@"spotify:delimiter"]) continue;
        if (!uri.length) { elapsed = NAN; continue; }
        NSString *start = isfinite(elapsed) ? SGPlaybackTime([now dateByAddingTimeInterval:elapsed]) : @"—";
        [rows addObject:SGStatRow(SGPlaybackLabel(track), ^{ return start; })];
        elapsed += [self remaining:track current:NO];
    }
    NSString *end = isfinite(elapsed) ?
        [NSString stringWithFormat:SGL(@"playtools.ends", @"Estimated finish · %@"), SGPlaybackTime([now dateByAddingTimeInterval:elapsed])] :
        SGL(@"playtools.unknown", @"A missing duration prevents later estimates.");
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGNotedSection(SGL(@"playtools.remaining", @"Remaining in this song"), @[current], end)];
    if (rows.count) [sections addObject:SGSection(SGL(@"settings.player.queue.menu", @"Playing Next"), rows)];
    [self updateIntro:intro sections:sections];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    __weak typeof(self) weak = self;
    self.ticked = ^{
        SGTimelineController *page = weak;
        if (!page) return;
        SPTPlayerState *state = SGPlayerState();
        if (![page valid]) {
            if (SGPlaybackReady(state) && (page.source != SGPlayerPublishedSourceEpoch() ||
                !SGListeningQueueStillCurrent(page.snapshot))) [page refresh];
            return;
        }
        if (!page.last) return;
        double dt = NSDate.timeIntervalSinceReferenceDate - page.last;
        double position = SGPlayerClockPositionMs(state) / 1000.0;
        if (dt >= 30 || dt < 0 || page.rate != SGPlayerClockRate(state) ||
            fabs(page.previousPosition + dt * page.rate - position) > 2) [page showSchedule];
    };
}

- (void)refresh {
    self.last = 0;
    [super refresh];
}
@end

UIViewController *SGTimelinePage(void) {
    return [[SGTimelineController alloc] initWithTitle:SGL(@"playtools.timeline", @"Queue Timeline") intro:nil sections:@[] footer:nil];
}
