#import "Schedule.h"
#import "Shared/Player/SleepTimer.h"

#define SGKeySongTrims @"spotifyglass.playback.trims"

static NSDictionary *trims(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return nil;
    id table = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeySongTrims][account.key];
    return [table isKindOfClass:NSDictionary.class] ? table : nil;
}

NSArray<NSNumber *> *SGTrimForURI(NSString *uri) {
    if (!uri.length) return nil;
    id item = trims(SGAccountScope.current)[uri];
    if (![item isKindOfClass:NSDictionary.class]) return nil;
    NSArray *cut = item[@"cut"];
    if (![cut isKindOfClass:NSArray.class] || cut.count != 2 ||
        ![cut[0] isKindOfClass:NSNumber.class] || ![cut[1] isKindOfClass:NSNumber.class]) return nil;
    return cut;
}

static NSArray *keyFor(SPTPlayerState *state) {
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGPresetTrackURI(track);
    if (![uri hasPrefix:@"spotify:track:"] && ![uri hasPrefix:@"spotify:local:"]) return nil;
    NSString *uid = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    id playback = [state respondsToSelector:@selector(playbackId)] ? [state valueForKey:@"playbackId"] : nil;
    return @[uri, uid ?: @"", playback ?: @"", SGURIString(state.contextURI) ?: @""];
}

@interface SGTrimObserver : NSObject <SGPlayerStateObserver>
- (void)reset:(NSNotification *)note;
@end
static SGTrimObserver *observer;

@implementation SGTrimObserver {
    SGAccountScope *_owner;
    uint64_t _epoch;
    NSArray *_key, *_cut;
    BOOL _started, _ended;
    NSTimer *_timer;
    double _deadline;
}

- (void)reset:(NSNotification *)note {
    [_timer invalidate];
    _timer = nil;
    _key = _cut = nil;
    _owner = nil;
    _started = _ended = NO;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (state != SGPlayerState()) return;
    SGAccountScope *owner = SGAccountScope.current;
    id<SPTPlayer> player = SGPublishedPlayer();
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    if (!owner || !player || !epoch || SGPlayerPlaybackIsRemote() || !state.track) { [self reset:nil]; return; }
    NSArray *key = keyFor(state);
    if (_owner != owner || _epoch != epoch || ![key isEqual:_key]) {
        [self reset:nil];
        if (!key) return;
        _key = key;
        _owner = owner;
        _epoch = epoch;
        _cut = SGTrimForURI(key.firstObject);
    }
    if (!_cut) return;
    double duration = state.duration;
    double intro = [_cut.firstObject doubleValue], outro = [_cut.lastObject doubleValue];
    double position = SGPlayerClockPositionMs(state) / 1000.0;
    double rate = SGPlayerClockRate(state);
    if (_ended && state.options.repeatingTrack && position >= 0 && position < duration - outro - .5)
        _ended = NO;
    SGTrimStep step = SGTrimDecision(position, duration, intro, outro, rate, _started, _ended);
    if (step == SGTrimWait) {
        _started = YES;
        double interval = fmax(.025, (duration - outro - position) / rate);
        double next = NSProcessInfo.processInfo.systemUptime + interval;
        if (_timer.valid && fabs(next - _deadline) < .075) return;
        [_timer invalidate];
        _deadline = next;
        _timer = [NSTimer timerWithTimeInterval:interval repeats:NO block:^(NSTimer *timer) {
            if (timer == self->_timer && [self->_key isEqual:keyFor(SGPlayerState())])
                [self playerStateDidReport:SGPlayerState()];
        }];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
        return;
    }
    [_timer invalidate];
    _timer = nil;
    if (step == SGTrimHold) {
        if (rate > 0 && position >= intro && duration > 0) _started = YES;
        return;
    }
    if (![player respondsToSelector:@selector(state)] || ![key isEqual:keyFor(player.state)] ||
        !(SGPlayerClockRate(player.state) > 0) || SGIsDJSession(state)) return;
    _started = YES;
    if (step == SGTrimSeek) {
        if ([player respondsToSelector:@selector(seekTo:)]) [player seekTo:intro];
        return;
    }
    _ended = YES;
    if (state.options.repeatingTrack && [player respondsToSelector:@selector(seekTo:)]) {
        [player seekTo:intro];
    } else if ([SGPlayerFuture(state) count] && !SGSleepTimerIsFading() &&
               SGSleepTimerCurrentMode() != SGSleepTimerEndOfTrack &&
               [player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) {
        [player skipToNextTrackWithOptions:nil];
    } else if ([player respondsToSelector:@selector(pause:)]) [player pause:nil];
}
@end

static void save(SGAccountScope *account, NSString *uri, NSString *title, NSArray *cut) {
    if (!account.key.length || account != SGAccountScope.current || !uri.length) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *all = [[defaults dictionaryForKey:SGKeySongTrims] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *items = [trims(account) mutableCopy] ?: [NSMutableDictionary dictionary];
    if (cut) items[uri] = @{@"title":title, @"cut":cut};
    else [items removeObjectForKey:uri];
    if (items.count) all[account.key] = items;
    else [all removeObjectForKey:account.key];
    if (all.count) [defaults setObject:all forKey:SGKeySongTrims];
    else [defaults removeObjectForKey:SGKeySongTrims];
    [observer reset:nil];
    [observer playerStateDidReport:SGPlayerState()];
}

@interface SGTrimController : SGPlaybackTool
@property (nonatomic) double start, end;
@end

@implementation SGTrimController
- (void)render:(SPTPlayerState *)state {
    NSString *intro = SGL(@"playtools.trim_help", @"Set where this song starts and ends on this device. Saved points apply to future plays without changing the audio file.");
    __weak typeof(self) page = self;
    NSMutableArray *sections = [NSMutableArray array];
    NSString *uri = [keyFor(state) firstObject];
    double duration = state.duration;
    if (self.account && uri && !SGPlayerPlaybackIsRemote() && isfinite(duration) && duration >= 2 && !state.isLoading) {
        NSArray *cut = SGTrimForURI(uri);
        self.start = [cut.firstObject doubleValue];
        self.end = duration - [cut.lastObject doubleValue];
        if (!SGTrimRange(duration, self.start, duration - self.end)) { self.start = 0; self.end = duration; }
        NSString *(^format)(double) = ^(double value) { return SGPlaybackDuration(value); };
        SGModRow *start = SGSliderRow(SGL(@"playtools.start_at", @"Start at"), nil, 0, floor(duration - 1), 1,
            ^double { return page.start; }, ^(double seconds) { page.start = seconds; }, format);
        SGModRow *end = SGSliderRow(SGL(@"playtools.end_at", @"End at"), nil, 1, ceil(duration), 1,
            ^double { return page.end; }, ^(double seconds) { page.end = fmin(seconds, duration); }, format);
        NSString *title = SGPlaybackLabel(state.track);
        SGModRow *apply = SGActionRow(SGL(@"common.save", @"Save"), nil, ^{
            if (page.account != SGAccountScope.current || ![uri isEqual:[keyFor(SGPlayerState()) firstObject]] ||
                SGPlayerPlaybackIsRemote() || fabs(SGPlayerState().duration - duration) > .5) { [page failed]; return; }
            if (!SGTrimRange(duration, page.start, duration - page.end)) {
                SGPresentInformation(page, page.title, SGL(@"playtools.range", @"Leave at least one second between the start and end points."));
                return;
            }
            NSArray *points = page.start > 0 || page.end < duration ? @[@(page.start), @(duration - page.end)] : nil;
            save(page.account, uri, title, points);
            [page refresh];
        });
        [sections addObject:SGSection(title, @[start, end, SGWithSymbol(apply, @"checkmark.circle")])];
    }
    NSDictionary *items = trims(self.account);
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *key in [items.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSArray *cut = SGTrimForURI(key);
        NSString *title = cut ? items[key][@"title"] : nil;
        if (![title isKindOfClass:NSString.class]) continue;
        NSString *note = [NSString stringWithFormat:SGL(@"playtools.cut", @"Skip %@ at the start and %@ at the end"), SGPlaybackDuration([cut.firstObject doubleValue]), SGPlaybackDuration([cut.lastObject doubleValue])];
        [rows addObject:SGActionRow(title, note, ^{
            NSString *action = SGL(@"playtools.clear", @"Remove trim points");
            SGAccountScope *account = page.account;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:note preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDestructive handler:^(UIAlertAction *choice) {
                if (account == SGAccountScope.current && [cut isEqual:SGTrimForURI(key)]) save(account, key, nil, nil);
                [page refresh];
            }]];
            SGPresentDark(alert);
            [page presentViewController:alert animated:YES completion:nil];
        })];
    }
    if (rows.count) [sections addObject:SGSection(SGL(@"playtools.clear", @"Remove trim points"), rows)];
    if (!sections.count) intro = [NSString stringWithFormat:@"%@\n\n%@", intro, SGL(@"playtools.failed", @"Check the queue and play on this iPhone, then try again.")];
    [self updateIntro:intro sections:sections];
}
@end

UIViewController *SGTrimPage(void) {
    return [[SGTrimController alloc] initWithTitle:SGL(@"playtools.trim", @"Custom Song Trimming") intro:nil sections:@[] footer:nil];
}

%ctor {
    observer = [SGTrimObserver new];
    SGAddPlayerStateObserver(observer);
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(reset:) name:name object:nil];
}
