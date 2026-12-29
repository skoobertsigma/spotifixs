#import "LyricsPractice.h"
#import "PracticeClock.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGModPage.h"
#import "Core/SGPrefs.h"
#import "Shared/PlayerExtras/PlayerExtras.h"
#import "Shared/PlayerExtras/TrainingRules.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/Sing.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import <AVFoundation/AVFoundation.h>

static NSString *practiceTitle(void) { return SGL(@"practice.title", @"Practice lyrics"); }
static NSString *stopTitle(void) { return SGL(@"practice.stop", @"Stop practice"); }

static NSArray<NSString *> *outputIDs(void) {
    NSMutableArray *ids = [NSMutableArray array];
    for (AVAudioSessionPortDescription *port in AVAudioSession.sharedInstance.currentRoute.outputs)
        if (port.UID) [ids addObject:port.UID];
    return ids;
}

@interface SGLyricPracticeLoop : NSObject <SGPlayerStateObserver>
@property (nonatomic, copy) NSString *track, *uri, *context;
@property (nonatomic, copy) NSArray<NSString *> *outputs;
@property (nonatomic, weak) id<SPTPlayer> player;
@property (nonatomic) uint64_t epoch;
@property (nonatomic) NSInteger first, last;
@property (nonatomic) unsigned passes;
- (BOOL)current;
- (BOOL)start;
- (void)stop;
@end

static SGLyricPracticeLoop *active;

@implementation SGLyricPracticeLoop {
    NSTimer *_timer;
    id _routeObserver;
    BOOL _seeking;
    bool _awaiting;
    NSTimeInterval _sentAt;
    double _savedSpeed, _speed;
    unsigned _pass;
    BOOL _training;
}

- (instancetype)init {
    if ((self = [super init])) {
        _track = [SGKaraokePlayingTrack() copy];
        _uri = [SGURIString(SGPlayerState().track.URI) copy];
        _context = [SGURIString(SGPlayerState().contextURI) copy] ?: @"";
        _epoch = SGPlayerPublishedSourceEpoch();
        _player = SGKaraokePlayer();
        _outputs = outputIDs();
    }
    return self;
}

- (BOOL)current {
    return _player && _player == SGKaraokePlayer() && _epoch == SGPlayerPublishedSourceEpoch() &&
        [_uri isEqual:SGURIString(SGPlayerState().track.URI)] &&
        [_track isEqual:SGKaraokePlayingTrack()] && [_context isEqual:SGURIString(SGPlayerState().contextURI) ?: @""] &&
        !SGPlayerPlaybackIsRemote();
}

- (void)stop {
    [_timer invalidate];
    _timer = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_routeObserver) [NSNotificationCenter.defaultCenter removeObserver:_routeObserver];
    _routeObserver = nil;
    if (self == active) active = nil;
    if (_training) {
        _training = NO;
        SGSetSingPracticeLevel(-1);
        if (fabs(SGPlayerSpeed() - _speed) < .001) SGTrySetPlayerSpeed(_savedSpeed);
    }
}

- (SGPracticeRange)bounds {
    return SGPracticeBounds(_first, _last, SGKaraokeDelayMs(), SGPlayerState().duration * 1000.);
}

- (void)wakeAfter:(NSTimeInterval)seconds {
    if (_timer.valid && fabs(_timer.fireDate.timeIntervalSinceNow - seconds) < .015) return;
    [_timer invalidate];
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer) {
        [weakSelf update];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)jump:(SGPracticeRange)bounds {
    if (![self current] || ![_outputs isEqual:outputIDs()]) { [self stop]; return; }
    if ([_player respondsToSelector:@selector(state)] && ![_uri isEqual:SGURIString(_player.state.track.URI)]) {
        [self stop];
        return;
    }
    _awaiting = true;
    _sentAt = NSProcessInfo.processInfo.systemUptime;
    _seeking = YES;
    if (_passes) {
        if (!_training) _savedSpeed = SGPlayerSpeed();
        else if (!SGSingOn() || fabs(SGPlayerSpeed() - _speed) > .001 ||
                 fabsf(SGSingLevel() - SGTrainingVoice(_pass, _passes)) > .001) {
            [self stop];
            return;
        } else if (_pass < _passes - 1) _pass++;
        double next = SGTrainingSpeed(_pass, _passes);
        if ((!_training || _speed != next) && !SGTrySetPlayerSpeed(next)) { [self stop]; return; }
        _speed = next;
        _training = YES;
        SGSetSingPracticeLevel(SGTrainingVoice(_pass, _passes));
    }
    SGKaraokeSeek((NSInteger)bounds.start);
    _seeking = NO;
    [self wakeAfter:.06];
}

- (void)update {
    if (active != self || _seeking) return;
    if (![self current]) { [self stop]; return; }
    double rate = SGPlayerClockRate(SGPlayerState());
    if (rate <= 0) {
        [_timer invalidate];
        _timer = nil;
        return;
    }
    SGPracticeRange bounds = self.bounds;
    double wake = 0;
    SGPracticeStep step = SGPracticeNext(bounds, SGKaraokePositionMs(), rate,
                                         &_awaiting, NSProcessInfo.processInfo.systemUptime - _sentAt, &wake);
    switch (step) {
        case SGPracticeIdle: [_timer invalidate]; _timer = nil; break;
        case SGPracticeSchedule: [self wakeAfter:wake]; break;
        case SGPracticeRepeat: [self jump:bounds]; break;
        case SGPracticeGiveUp: [self stop]; break;
    }
}

- (void)playerStateDidReport:(SPTPlayerState *)state { [self update]; }
- (void)playerStateDidChange:(SPTPlayerState *)state { [self update]; }

- (BOOL)start {
    SGPracticeRange bounds = self.bounds;
    if (_passes && (!SGSingOn() || SGSingMissing() || !SGPlayerSpeedAllowed())) return NO;
    if (![self current] || ![_outputs isEqual:outputIDs()] || ![_player respondsToSelector:@selector(seekTo:)] ||
        bounds.end <= bounds.start) return NO;
    [active stop];
    active = self;
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(update) name:SGLyricsOffsetsDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(stop) name:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    __weak typeof(self) weakSelf = self;
    _routeObserver = [center addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGLyricPracticeLoop *loop = weakSelf;
                if (loop && ![loop.outputs isEqual:outputIDs()]) [loop stop];
            });
        }];
    [self jump:bounds];
    if (active == self && SGPlayerState().isPaused && [_player respondsToSelector:@selector(resume:)]) [_player resume:nil];
    return active == self;
}
@end

@interface SGPracticePage : SGPage
@property (nonatomic, copy) NSArray<SGKaraokeLine *> *lines;
@property (nonatomic, strong) SGLyricPracticeLoop *loop;
@end

@implementation SGPracticePage {
    NSUInteger _anchor, _last;
    BOOL _choosingEnd;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _loop.passes ? SGTrainingTitle() : practiceTitle();
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:SGL(@"practice.loop", @"Loop") style:UIBarButtonItemStyleDone target:self action:@selector(beginLoop)];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
    NSInteger now = SGKaraokePositionMs() - SGKaraokeDelayMs();
    NSInteger current = SGKaraokeLeadLine(_lines, now);
    _anchor = _last = (NSUInteger)MAX(0, current);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:_anchor inSection:0]
        atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)beginLoop {
    NSUInteger from = MIN(_anchor, _last), through = MAX(_anchor, _last);
    _loop.first = _lines[from].start;
    NSInteger end = 0;
    for (NSUInteger i = from; i <= through; i++) end = MAX(end, SGKaraokeSungEnd(_lines[i]));
    if (end <= _lines[through].start) {
        end = through + 1 < _lines.count ? _lines[through + 1].start : SGKaraokeMaxTimeMs;
    }
    _loop.last = MIN(end, SGKaraokeMaxTimeMs);
    if ([_loop start]) [self close];
    else SGPresentInformation(self, practiceTitle(),
        SGL(@"practice.unavailable", @"Play this song on this iPhone and select a timed line to begin."));
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return SGL(@"practice.hint", @"Tap one line to repeat it. Tap a second line to include everything in between.");
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _lines.count; }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"practice");
    NSUInteger index = path.row;
    SGKaraokeLine *line = _lines[index];
    NSInteger seconds = line.start / 1000;
    NSString *time = [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
    SGFillCell(cell, SGKaraokeLineText(line), time, nil, nil);
    BOOL selected = index >= MIN(_anchor, _last) && index <= MAX(_anchor, _last);
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (_choosingEnd) _last = path.row;
    else _anchor = _last = path.row;
    _choosingEnd = !_choosingEnd;
    [table reloadData];
}
@end

static void chooseLines(NSArray<SGKaraokeLine *> *lines, unsigned passes) {
    NSMutableArray *timed = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) {
        if (line.timing == SGKaraokeTimingNone || line.start < 0 || line.start >= SGKaraokeMaxTimeMs) continue;
        if ([SGKaraokeLineText(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length)
            [timed addObject:line];
    }
    if (!timed.count) {
        SGPresentInformation(SGTopController(), practiceTitle(),
            SGL(@"practice.unavailable", @"Play this song on this iPhone and select a timed line to begin."));
        return;
    }
    SGPracticePage *page = [[SGPracticePage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.lines = SGKaraokeInTimeOrder(timed);
    page.loop = [SGLyricPracticeLoop new];
    page.loop.passes = passes;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    SGPresentDark(navigation);
    [SGTopController() presentViewController:navigation animated:YES completion:nil];
}

NSString *SGTrainingTitle(void) { return SGL(@"extras.training.title", @"Karaoke training"); }

UIViewController *SGTrainingPage(void) {
    NSString *key = @"spotifyglass.training.passes";
    SGModRow *count = SGChoiceRow(SGL(@"extras.training.passes", @"Loops to full speed"), nil, key, @[@"3", @"5", @"8"], 1);
    SGModRow *karaoke = SGPageRow(SGL(@"settings.karaoke.title", @"Karaoke"), ^UIViewController *{ return SGSingSettingsPage(); });
    __weak SGModPage *weakPage;
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGTrainingTitle() intro:nil sections:@[] footer:nil];
    weakPage = page;
    SGModRow *select = SGActionRow(SGL(@"extras.training.start", @"Choose lines to practise"), nil, ^{
        NSString *missing = SGSingMissing();
        if (!SGSingOn() || missing.length || !SGPlayerSpeedAllowed()) {
            SGPresentInformation(SGTopController(), SGTrainingTitle(), missing ?:
                SGL(@"extras.training.mic", @"Turn on Karaoke and play a song with timed lyrics on this iPhone."));
            return;
        }
        NSString *track = SGKaraokePlayingTrack();
        NSInteger choice = SGInt(key, 1);
        chooseLines(track ? SGKaraokeLinesForTrack(track) : nil, choice == 0 ? 3 : choice == 2 ? 8 : 5);
    });
    SGModRow *stop = SGActionRow(stopTitle(), nil, ^{ [active stop]; [weakPage refreshVisibility]; });
    stop.visible = ^BOOL{ return active != nil; };
    [page updateIntro:SGL(@"extras.training.intro", @"Loop a verse from 75% speed to full speed as the vocals fade. Stop practice to restore your usual speed and vocals.")
        sections:@[SGSection(nil, @[karaoke, count]), SGSection(nil, @[select, stop])]];
    return page;
}

UIMenuElement *SGLyricsPracticeMenu(NSString *track, NSArray<SGKaraokeLine *> *lines) {
    if (active && ![active current]) [active stop];
    if (active) {
        __weak SGLyricPracticeLoop *shown = active;
        return [UIAction actionWithTitle:stopTitle() image:[UIImage systemImageNamed:@"stop.circle"] identifier:nil
            handler:^(UIAction *action) { [shown stop]; }];
    }
    if (!track.length || SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone) return nil;
    return [UIAction actionWithTitle:practiceTitle() image:[UIImage systemImageNamed:@"repeat"] identifier:nil
        handler:^(UIAction *action) {
            if (![track isEqual:SGKaraokePlayingTrack()]) return;
            chooseLines(lines, 0);
        }];
}
