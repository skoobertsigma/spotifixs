#import "Podcast.h"
#import "Episode.h"
#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Shared/Player/SpeedPitch.h"

@interface SGREpisodeSheet : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, SGPlayerStateObserver>
@property (nonatomic) SGREpisode *episode;
@end

typedef NS_ENUM(NSUInteger, SGREpisodeSheetPhase) {
    SGREpisodeSheetPreparing,
    SGREpisodeSheetVisible,
    SGREpisodeSheetDisappeared,
};

@implementation SGREpisodeSheet {
    NSURLSessionDataTask *_request;
    SGREpisodeTimeline *_timeline;
    NSArray<SGREpisodeCue *> *_results;
    SGREpisodeCue *_active, *_next;
    UITableView *_list;
    UISegmentedControl *_sections;
    UISearchBar *_search;
    UIStackView *_transport;
    UIButton *_speed;
    UILabel *_empty;
    UIActivityIndicatorView *_spinner;
    NSTimer *_clock;
    CFTimeInterval _due;
    SGREpisodeSheetPhase _phase;
    BOOL _appPaused, _centerOnNextSync;
    __weak UIScene *_pausedScene;
}

- (UIButton *)skipButton:(BOOL)forward {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    NSString *symbol = forward ? @"goforward.15" : @"gobackward.15";
    button.accessibilityIdentifier = symbol;
    button.accessibilityLabel = forward ? SGL(@"podcast.forward", @"Forward 15 seconds") : SGL(@"podcast.back", @"Back 15 seconds");
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleTitle2]]
            forState:UIControlStateNormal];
    SGREpisode *episode = _episode;
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [episode skipForward:forward];
    }] forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)updateSpeed:(double)rate {
    if (!isfinite(rate) || rate <= 0) {
        if (_speed.currentTitle.length) return;
        rate = 1;
    }
    // Match presets at the same precision as the two-decimal display.
    rate = round(rate * 100) / 100;
    NSString *title = [NSString stringWithFormat:@"%g×", rate];
    if ([title isEqual:_speed.currentTitle]) return;
    [_speed setTitle:title forState:UIControlStateNormal];
    _speed.accessibilityValue = title;
    SGREpisode *episode = _episode;
    NSMutableArray *items = [NSMutableArray array];
    for (NSNumber *speed in episode.speeds) {
        UIAction *action = [UIAction actionWithTitle:[speed.stringValue stringByAppendingString:@"×"]
                    image:nil identifier:nil handler:^(UIAction *selected) { [episode selectSpeed:speed]; }];
        action.state = speed.doubleValue == rate ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:action];
    }
    _speed.enabled = items.count > 0;
    _speed.menu = [UIMenu menuWithTitle:SGL(@"podcast.speed", @"Playback speed") children:items];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.player.transcript", @"Transcript");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    UIBarButtonItem *native = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.forward.app"]
        style:UIBarButtonItemStylePlain target:self action:@selector(openNative)];
    native.accessibilityLabel = SGL(@"podcast.native", @"Open Spotify transcript");
    self.navigationItem.leftBarButtonItem = native;
    _sections = [[UISegmentedControl alloc] initWithItems:@[self.title, SGL(@"menu.chapters", @"Chapters")]];
    _sections.selectedSegmentIndex = 0;
    [_sections addTarget:self action:@selector(filter) forControlEvents:UIControlEventValueChanged];
    _search = [UISearchBar new];
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.placeholder = SGL(@"settings.search.placeholder", @"Search");
    _search.delegate = self;
    _list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _list.backgroundColor = UIColor.clearColor;
    _list.separatorStyle = UITableViewCellSeparatorStyleNone;
    _list.dataSource = self;
    _list.delegate = self;
    _list.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [_list registerClass:UITableViewCell.class forCellReuseIdentifier:@"cue"];
    _empty = [UILabel new];
    _empty.textAlignment = NSTextAlignmentCenter;
    _empty.numberOfLines = 0;
    _empty.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _empty.adjustsFontForContentSizeCategory = YES;
    _empty.textColor = UIColor.secondaryLabelColor;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [_spinner startAnimating];
    _list.backgroundView = _spinner;
    _speed = [UIButton buttonWithType:UIButtonTypeSystem];
    _speed.showsMenuAsPrimaryAction = YES;
    _speed.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightSemibold];
    _speed.titleLabel.adjustsFontSizeToFitWidth = YES;
    _speed.accessibilityLabel = SGL(@"podcast.speed", @"Playback speed");
    _transport = [[UIStackView alloc] initWithArrangedSubviews:@[[self skipButton:NO], _speed, [self skipButton:YES]]];
    _transport.distribution = UIStackViewDistributionFillEqually;
    _transport.tintColor = UIColor.labelColor;
    UILayoutGuide *area = self.view.safeAreaLayoutGuide;
    for (UIView *child in @[_search, _list, _transport]) {
        [self.view addSubview:child];
        child.translatesAutoresizingMaskIntoConstraints = NO;
    }
    [NSLayoutConstraint activateConstraints:@[
        [_search.topAnchor constraintEqualToAnchor:area.topAnchor],
        [_search.leadingAnchor constraintEqualToAnchor:area.leadingAnchor constant:8],
        [_search.trailingAnchor constraintEqualToAnchor:area.trailingAnchor constant:-8],
        [_list.topAnchor constraintEqualToAnchor:_search.bottomAnchor],
        [_list.leadingAnchor constraintEqualToAnchor:area.leadingAnchor],
        [_list.trailingAnchor constraintEqualToAnchor:area.trailingAnchor],
        [_list.bottomAnchor constraintEqualToAnchor:_transport.topAnchor constant:-8],
        [_transport.heightAnchor constraintEqualToConstant:52],
        [_transport.widthAnchor constraintLessThanOrEqualToAnchor:area.widthAnchor constant:-16],
        [_transport.centerXAnchor constraintEqualToAnchor:area.centerXAnchor],
        [_transport.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
    ]];
    NSLayoutConstraint *preferredWidth = [_transport.widthAnchor constraintEqualToConstant:240];
    preferredWidth.priority = UILayoutPriorityDefaultHigh;
    preferredWidth.active = YES;
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(speedChanged:) name:SGPlayerSpeedDidChangeNotification object:nil];
    for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                             UIApplicationDidBecomeActiveNotification, UISceneWillDeactivateNotification,
                             UISceneDidEnterBackgroundNotification, UISceneDidActivateNotification])
        [center addObserver:self selector:@selector(activityChanged:) name:name object:nil];
    __weak SGREpisodeSheet *weak = self;
    _request = [_episode loadTimeline:^(SGREpisodeTimeline *timeline) {
        SGREpisodeSheet *sheet = weak;
        if (!sheet) return;
        sheet->_timeline = timeline;
        if (timeline.chapters.count) {
            sheet.navigationItem.titleView = sheet->_sections;
            if (!timeline.transcript.count) sheet->_sections.selectedSegmentIndex = 1;
        }
        [sheet->_spinner stopAnimating];
        [sheet filter];
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGRSurfaceIn(self.view, 0);
    static char pill;
    SGRGlassGroupPillInside(_transport, _transport.arrangedSubviews, &pill, _transport.bounds.size);
}

- (void)close {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)openNative {
    SGREpisode *episode = _episode;
    [self.navigationController dismissViewControllerAnimated:YES completion:^{
        if (episode.live) SGOpenSpotifyURI([NSURL URLWithString:[episode.uri stringByReplacingOccurrencesOfString:@"spotify:episode:" withString:@"spotify:readalong:"]]);
    }];
}

- (NSArray<SGREpisodeCue *> *)cues {
    return _sections.selectedSegmentIndex == 1 ? _timeline.chapters : _timeline.transcript;
}

- (void)filter {
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSArray *cues = self.cues;
    _results = query.length ? [cues filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGREpisodeCue *cue, NSDictionary *bindings) {
        return [cue.text localizedStandardContainsString:query];
    }]] : cues;
    _empty.text = cues.count ? SGL(@"podcast.no_matches", @"No matches.") :
        SGL(@"podcast.unavailable", @"No transcript is available for this episode.");
    _list.backgroundView = _results.count ? nil : _empty;
    _active = nil;
    [_list reloadData];
    [_list setContentOffset:CGPointZero animated:NO];
    [self sync];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _results.count; }

- (void)style:(UITableViewCell *)cell cue:(SGREpisodeCue *)cue {
    BOOL playing = cue == _active;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = cue.text;
    content.textProperties.numberOfLines = 0;
    content.textProperties.color = playing ? UIColor.labelColor : UIColor.secondaryLabelColor;
    content.secondaryText = SGREpisodeTime(cue.seconds);
    content.secondaryTextProperties.color = playing ? UIColor.labelColor : UIColor.secondaryLabelColor;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 20, 10, 20);
    cell.contentConfiguration = content;
    UIBackgroundConfiguration *background = [UIBackgroundConfiguration clearConfiguration];
    background.backgroundInsets = NSDirectionalEdgeInsetsMake(2, 8, 2, 8);
    background.cornerRadius = 12;
    background.backgroundColor = playing ? UIColor.tertiarySystemFillColor : UIColor.clearColor;
    cell.backgroundConfiguration = background;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (playing ? UIAccessibilityTraitSelected : 0);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"cue" forIndexPath:path];
    [self style:cell cue:_results[path.row]];
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    [_episode seek:_results[path.row]];
}

- (void)stopClock {
    [_clock invalidate];
    _clock = nil;
}

// The transcript has no continuously moving UI. Aim at the next cue using the effective playback
// rate (including Speed and pitch), while the speed menu continues to show the native rate.
- (NSTimeInterval)delayFor:(SPTPlayerState *)state position:(double)position {
    if (!_next || !isfinite(position)) return 0;
    // A stalled clock can sit just before a cue. The first advancing report re-arms it.
    double rate = SGPlayerClockRate(state);
    return rate > 0 ? MAX(.05, (_next.seconds - position) / rate) : 0;
}

- (void)sync {
    UIWindow *window = self.viewIfLoaded.window;
    UIScene *scene = window.windowScene;
    if (_phase == SGREpisodeSheetDisappeared || (!window && _phase != SGREpisodeSheetPreparing) ||
        window.hidden || self.view.hidden || self.isBeingDismissed ||
        self.navigationController.isBeingDismissed || _appPaused ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        (scene && (_pausedScene == scene || scene.activationState != UISceneActivationStateForegroundActive))) {
        [self stopClock];
        return;
    }
    SPTPlayerState *state = _episode.live;
    if (!state) {
        [self stopClock];
        self.view.hidden = YES;
        [self.navigationController dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    [self updateSpeed:SGPlayerNativePlaybackSpeed(state)];
    NSArray<SGREpisodeCue *> *cues = self.cues;
    double position = state.position;
    NSUInteger next = [SGREpisodeTimeline nextIndexIn:cues position:position];
    SGREpisodeCue *cue = next ? cues[next - 1] : nil;
    _next = next < cues.count ? cues[next] : nil;
    if (_results != cues) {
        // Search results still end at the next spoken line. Between matches
        // there is no visible highlight to update until the next result.
        NSUInteger match = [SGREpisodeTimeline nextIndexIn:_results position:position];
        if (!match || _results[match - 1] != cue)
            _next = match < _results.count ? _results[match] : nil;
    }
    [self stopClock];
    NSTimeInterval delay = [self delayFor:state position:position];
    if (_phase == SGREpisodeSheetVisible && _results.count && delay > 0 && isfinite(delay)) {
        _due = CACurrentMediaTime() + delay;
        __weak SGREpisodeSheet *weak = self;
        _clock = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) { [weak sync]; }];
        _clock.tolerance = MIN(.04, delay * .05);
    }
    if (_active == cue && !_centerOnNextSync) return;
    _centerOnNextSync = NO;
    SGREpisodeCue *previous = _active;
    _active = cue;
    for (NSIndexPath *path in _list.indexPathsForVisibleRows) {
        if (path.row >= _results.count) continue;
        SGREpisodeCue *line = _results[path.row];
        if (line == previous || line == cue) [self style:[_list cellForRowAtIndexPath:path] cue:line];
    }
    if (cue && _results == cues && !_list.tracking && !_list.decelerating && _list.window && !UIAccessibilityIsVoiceOverRunning()) {
        [_list scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:next - 1 inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (self.viewIfLoaded.window) [self sync];
}

// Speed and pitch can change the live clock without a new Spotify report.
- (void)speedChanged:(NSNotification *)notification {
    if (_phase == SGREpisodeSheetVisible) [self sync];
}

// A seek need not change the player's identity. Ignore ordinary reports between cue boundaries
// unless they move the expected fire time substantially (for example, a seek inside a chapter).
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (_phase != SGREpisodeSheetVisible || _appPaused || _pausedScene || !self.viewIfLoaded.window || self.view.hidden) return;
    // A new player can report the identical episode and transport without a change
    // callback. Even an empty search or the final chapter must retire the old sheet.
    if (![_episode belongsToPlayer:SGPlayer()]) {
        [self sync];
        return;
    }
    if (!_results.count) return;
    double position = state.position;
    NSTimeInterval delay = [self delayFor:state position:position];
    if ((_active && position < _active.seconds) || (_next && position >= _next.seconds) ||
        (delay > 0) != (_clock != nil) || (_clock && fabs(_due - CACurrentMediaTime() - delay) > .1)) {
        [self sync];
    }
}

- (void)activityChanged:(NSNotification *)notification {
    NSString *name = notification.name;
    BOOL active = [name isEqual:UIApplicationDidBecomeActiveNotification] || [name isEqual:UISceneDidActivateNotification];
    if ([notification.object isKindOfClass:UIScene.class]) {
        if (active && notification.object == _pausedScene) _pausedScene = nil;
        if (notification.object != self.viewIfLoaded.window.windowScene) return;
        if (!active) _pausedScene = notification.object;
    } else {
        _appPaused = !active;
    }
    if (active && _phase == SGREpisodeSheetVisible) [self sync];
    else [self stopClock];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _phase = SGREpisodeSheetVisible;
    _centerOnNextSync = YES;
    [self sync];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _phase = SGREpisodeSheetDisappeared;
    [self stopClock];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self stopClock];
    [_request cancel];
}
@end

BOOL SGRPresentPodcastSheet(UIView *source) {
    UIWindow *window = source.window;
    if (!window || SGRPlayerLandscapeCovers(window) || CGRectGetWidth(window.bounds) > CGRectGetHeight(window.bounds)) return NO;
    SGREpisode *episode = SGREpisode.current;
    if (!episode) return NO;
    UIViewController *owner = SGTopControllerInWindow(window, nil, nil);
    if (!owner || owner.presentedViewController || [owner isKindOfClass:SGREpisodeSheet.class]) return NO;
    SGREpisodeSheet *sheet = [SGREpisodeSheet new];
    sheet.episode = episode;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:sheet];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    navigation.sheetPresentationController.prefersGrabberVisible = YES;
    SGPresentDark(navigation);
    [owner presentViewController:navigation animated:YES completion:nil];
    return YES;
}
