#import "LocalMusicControls.h"
#import "LocalDevicePlayer.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Loading/SGLoadingView.h"

static NSString *byline(SGLocalMusicSong *song) {
    if (song.artist.length && song.album.length) return [NSString stringWithFormat:@"%@  ·  %@", song.artist, song.album];
    return song.artist.length ? song.artist : song.album;
}

static UIImage *glyph(NSString *name, CGFloat size) {
    return [UIImage systemImageNamed:name withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]];
}

static UIButton *transport(SEL action, CGFloat size) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tintColor = SGPagePrimary();
    button.semanticContentAttribute = UISemanticContentAttributePlayback;
    [button addTarget:SGLocalDevicePlayer.sharedPlayer action:action forControlEvents:UIControlEventTouchUpInside];
    if (action != @selector(toggle)) {
        BOOL next = action == @selector(skipForward);
        [button setImage:glyph(next ? @"forward.fill" : @"backward.fill", size) forState:UIControlStateNormal];
        button.accessibilityLabel = next ? SGL(@"settings.gestures.action.next", @"Next track") :
                                           SGL(@"settings.gestures.action.previous", @"Previous track");
    }
    return button;
}

static void updateTransport(UIButton *toggle, UIButton *next, CGFloat size) {
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    // Advancing past the end would discard the queue, including the current track.
    next.enabled = player.currentIndex + 1 < player.songs.count;
    toggle.enabled = !player.loading;
    [toggle setImage:glyph(player.playing ? @"pause.fill" : @"play.fill", size) forState:UIControlStateNormal];
    toggle.accessibilityLabel = player.loading ? SGL(@"settings.stats.status.loading", @"Loading…") :
        player.playing ? SGL(@"settings.player.landscape.pause", @"Pause") : SGL(@"settings.localmusic.play", @"Play");
}

@interface SGLocalPlayerCover : UIImageView
- (instancetype)initCompact:(BOOL)compact;
- (void)refresh;
@end

@implementation SGLocalPlayerCover {
    UIImageView *_placeholder;
    SGLoadingView *_loading;
    SGLocalMusicArtworkReference *_reference;
    NSOperation *_request;
    BOOL _compact;
}
- (instancetype)initCompact:(BOOL)compact {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _compact = compact;
    self.layer.cornerRadius = compact ? 6 : 18;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.contentMode = UIViewContentModeScaleAspectFill;
    _placeholder = [[UIImageView alloc] initWithImage:glyph(@"music.note", compact ? 15 : 58)];
    _placeholder.contentMode = UIViewContentModeCenter;
    [self addSubview:_placeholder];
    _loading = [SGLoadingView new];
    _loading.layer.cornerRadius = compact ? 6 : 12;
    _loading.layer.cornerCurve = kCACornerCurveContinuous;
    _loading.hidden = YES;
    [self addSubview:_loading];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _placeholder.frame = self.bounds;
    CGFloat side = _compact ? 24 : 58;
    _loading.bounds = CGRectMake(0, 0, side, side);
    _loading.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self refresh];
}
- (void)refresh {
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    self.backgroundColor = SGCardBackground();
    _placeholder.tintColor = SGGrey();
    _loading.backgroundColor = self.backgroundColor;
    _loading.tintColor = SGGreen();
    _loading.hidden = !self.window || !player.loading;
    SGLocalMusicArtworkReference *reference = self.window ? player.currentSong.artwork : nil;
    if (_reference != reference) {
        [_request cancel];
        _reference = reference;
        self.image = nil;
        __weak typeof(self) weakSelf = self;
        NSUInteger pixels = ceil((_compact ? 34 : 380) * self.traitCollection.displayScale);
        _request = [SGLocalMusicArtworkCache.sharedCache load:reference pixelSize:pixels completion:^(UIImage *image) {
            SGLocalPlayerCover *cover = weakSelf;
            if (!cover || cover->_reference != reference || !image) return;
            cover.image = image;
            cover->_placeholder.hidden = YES;
        }];
    }
    _placeholder.hidden = self.image || !_loading.hidden;
}
- (void)dealloc { [_request cancel]; }
@end

@interface SGLocalPlayerSheet : UIViewController
@end

@implementation SGLocalMusicControls {
    __weak UIViewController *_owner;
    UIControl *_open;
    SGLocalPlayerCover *_cover;
    UILabel *_title, *_artist;
    UIButton *_toggle, *_next;
}
- (instancetype)initWithOwner:(UIViewController *)owner {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 280, 44)])) return nil;
    _owner = owner;
    [self setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    _open = [UIControl new];
    _open.isAccessibilityElement = YES;
    _open.accessibilityTraits = UIAccessibilityTraitButton;
    _open.accessibilityLabel = SGL(@"settings.player.queue.now", @"Now Playing");
    _open.accessibilityIdentifier = @"local.now-playing";
    [_open addTarget:self action:@selector(expand) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_open];
    _cover = [[SGLocalPlayerCover alloc] initCompact:YES];
    [_open addSubview:_cover];
    _title = [UILabel new];
    _artist = [UILabel new];
    [_open addSubview:_title];
    [_open addSubview:_artist];
    _toggle = transport(@selector(toggle), 18);
    _next = transport(@selector(skipForward), 18);
    [self addSubview:_toggle];
    [self addSubview:_next];
    for (NSNotificationName name in @[SGLocalDevicePlayerDidChange, SGPageThemeDidChange, UIContentSizeCategoryDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:name object:nil];
    [self refresh];
    return self;
}
- (CGSize)intrinsicContentSize { return CGSizeMake(280, 44); }
- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width > 0 ? MIN(280, size.width) : 280, size.height > 0 ? MIN(44, size.height) : 44);
}
- (void)refresh {
    SGLocalMusicSong *song = SGLocalDevicePlayer.sharedPlayer.currentSong;
    _title.text = song.title;
    _artist.text = song.artist.length ? song.artist : song.album;
    _title.font = [SGSectionHeaderFont() fontWithSize:MIN(20, SGSectionHeaderFont().pointSize)];
    _artist.font = SGTitleFont();
    _title.textColor = _next.tintColor = SGPagePrimary();
    _artist.textColor = SGQuietText();
    _toggle.tintColor = SGGreen();
    _open.accessibilityValue = _artist.text.length ? [NSString stringWithFormat:@"%@, %@", song.title, _artist.text] : song.title;
    [_cover refresh];
    updateTransport(_toggle, _next, 18);
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    // Keep a way into the sheet even when a long Back label leaves only an artwork slot.
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _next.hidden = w < 172;
    _toggle.hidden = w < 84;
    CGFloat open = w - (_next.hidden ? 0 : 44) - (_toggle.hidden ? 0 : 44);
    _open.frame = CGRectMake(rtl ? w - open : 0, 0, open, h);
    _toggle.frame = CGRectMake(rtl ? w - open - 44 : open, 0, 44, h);
    _next.frame = CGRectMake(rtl ? 0 : w - 44, 0, 44, h);
    CGFloat side = MIN(34, MIN(h, open));
    CGFloat room = open - side - 12;
    _title.hidden = room < 36;
    _artist.hidden = _title.hidden || !_artist.text.length || _title.font.lineHeight + _artist.font.lineHeight > h;
    CGFloat x = _title.hidden ? (open - side) / 2 : (rtl ? open - side : 0);
    _cover.frame = CGRectMake(x, (h - side) / 2, side, side);
    if (_title.hidden) return;
    CGFloat detail = _artist.hidden ? 0 : ceil(_artist.font.lineHeight);
    CGFloat height = ceil(_title.font.lineHeight);
    _title.frame = CGRectMake(rtl ? 4 : side + 8, floor((h - height - detail) / 2), room, height);
    _artist.frame = CGRectMake(_title.frame.origin.x, CGRectGetMaxY(_title.frame), room, detail);
}
- (void)expand {
    UIViewController *owner = _owner;
    if (!owner.viewIfLoaded.window || owner.presentedViewController || !SGLocalDevicePlayer.sharedPlayer.currentSong) return;
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:[SGLocalPlayerSheet new]];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    SGPresentDark(sheet);
    [owner presentViewController:sheet animated:YES completion:nil];
}
@end

@interface SGLocalPlayerQueue : UITableViewController
@end

@implementation SGLocalPlayerQueue {
    NSArray<SGLocalMusicSong *> *_songs;
    NSUInteger _current;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.player.queue.header", @"Queue");
    self.tableView.backgroundColor = SGPageColors.canvas ?: UIColor.blackColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"song"];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:SGLocalDevicePlayerDidChange object:nil];
    [self refresh];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_current < _songs.count) [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:_current inSection:0]
        atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
}
- (void)refresh {
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    if (_songs == player.songs && _current == player.currentIndex) return;
    _songs = player.songs;
    _current = player.currentIndex;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _songs.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"song" forIndexPath:path];
    SGLocalMusicSong *song = _songs[path.row];
    BOOL current = path.row == _current;
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = song.title;
    content.textProperties.color = SGPagePrimary();
    content.secondaryText = byline(song);
    content.secondaryTextProperties.color = SGQuietText();
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 20, 12, 20);
    cell.contentConfiguration = content;
    cell.backgroundColor = current ? SGCardBackground() : UIColor.clearColor;
    cell.tintColor = SGGreen();
    cell.accessoryType = current ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (current ? UIAccessibilityTraitSelected : 0);
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    if (path.row >= _songs.count || path.row >= player.songs.count || player.songs[path.row] != _songs[path.row]) return;
    [player playIndex:path.row];
    [self.navigationController popViewControllerAnimated:YES];
}
@end

static UILabel *playerLabel(UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new];
    label.textColor = color;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 2;
    return label;
}

static NSString *clockTime(NSTimeInterval seconds) {
    long t = isfinite(seconds) && seconds > 0 ? (long)seconds : 0;
    if (t >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", t / 3600, t / 60 % 60, t % 60];
    return [NSString stringWithFormat:@"%ld:%02ld", t / 60, t % 60];
}

@implementation SGLocalPlayerSheet {
    SGLocalPlayerCover *_cover;
    UILabel *_title, *_detail, *_elapsed, *_remaining;
    UISlider *_slider;
    UIButton *_toggle, *_next, *_queue;
    SGLocalMusicSong *_scrubbing;
    NSTimer *_timer;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SGPageColors.canvas ?: UIColor.blackColor;
    self.navigationController.navigationBar.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    self.navigationController.navigationBar.tintColor = SGPagePrimary();
    self.title = SGL(@"settings.player.queue.now", @"Now Playing");
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.down"]
        style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.leftBarButtonItem.accessibilityLabel = SGL(@"common.close", @"Close");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.font.library.action.stop", @"Stop")
        style:UIBarButtonItemStylePlain target:SGLocalDevicePlayer.sharedPlayer action:@selector(stop)];

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 5;
    [scroll addSubview:stack];
    UIView *art = [UIView new];
    [stack addArrangedSubview:art];
    [stack setCustomSpacing:24 afterView:art];
    _cover = [[SGLocalPlayerCover alloc] initCompact:NO];
    _cover.translatesAutoresizingMaskIntoConstraints = NO;
    [art addSubview:_cover];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *ideal = [_cover.heightAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.heightAnchor multiplier:0.47];
    ideal.priority = UILayoutPriorityRequired - 1;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-48],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [_cover.topAnchor constraintEqualToAnchor:art.topAnchor],
        [_cover.bottomAnchor constraintEqualToAnchor:art.bottomAnchor],
        [_cover.centerXAnchor constraintEqualToAnchor:art.centerXAnchor],
        [_cover.widthAnchor constraintEqualToAnchor:_cover.heightAnchor],
        [_cover.widthAnchor constraintLessThanOrEqualToAnchor:art.widthAnchor],
        [_cover.widthAnchor constraintLessThanOrEqualToConstant:380], ideal,
    ]];
    _title = playerLabel(UIFontTextStyleTitle2, SGPagePrimary());
    _title.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:
        [UIFont systemFontOfSize:23 weight:UIFontWeightBold]];
    _title.accessibilityTraits |= UIAccessibilityTraitHeader;
    _detail = playerLabel(UIFontTextStyleBody, SGQuietText());
    [stack addArrangedSubview:_title];
    [stack addArrangedSubview:_detail];
    _slider = [UISlider new];
    _slider.semanticContentAttribute = UISemanticContentAttributePlayback;
    _slider.minimumTrackTintColor = SGGreen();
    _slider.maximumTrackTintColor = SGPageTrack();
    _slider.accessibilityLabel = SGL(@"settings.echo6.seek", @"Playback position");
    [_slider.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [_slider addTarget:self action:@selector(beginSeek) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(changeSeek) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(endSeek) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [_slider addTarget:self action:@selector(cancelSeek) forControlEvents:UIControlEventTouchCancel];
    [stack addArrangedSubview:_slider];
    [stack setCustomSpacing:0 afterView:_slider];
    _elapsed = playerLabel(UIFontTextStyleCaption1, SGQuietText());
    _remaining = playerLabel(UIFontTextStyleCaption1, SGQuietText());
    _remaining.textAlignment = NSTextAlignmentRight;
    UIStackView *times = [[UIStackView alloc] initWithArrangedSubviews:@[_elapsed, _remaining]];
    times.semanticContentAttribute = UISemanticContentAttributePlayback;
    times.distribution = UIStackViewDistributionFillEqually;
    [stack addArrangedSubview:times];
    [stack setCustomSpacing:16 afterView:times];

    _toggle = transport(@selector(toggle), 27);
    _toggle.backgroundColor = SGGreen();
    _toggle.tintColor = SGOnAccent();
    _toggle.layer.cornerRadius = 34;
    [_toggle.heightAnchor constraintEqualToConstant:68].active = YES;
    [_toggle.widthAnchor constraintEqualToConstant:68].active = YES;
    UIButton *previous = transport(@selector(skipBack), 26);
    _next = transport(@selector(skipForward), 26);
    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[previous, _toggle, _next]];
    buttons.semanticContentAttribute = UISemanticContentAttributePlayback;
    [previous.widthAnchor constraintEqualToAnchor:_next.widthAnchor].active = YES;
    [stack addArrangedSubview:buttons];
    [stack setCustomSpacing:22 afterView:buttons];
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.image = [UIImage systemImageNamed:@"list.bullet"];
    config.imagePadding = 10;
    config.baseForegroundColor = SGPagePrimary();
    config.baseBackgroundColor = SGCardBackground();
    _queue = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [_queue addTarget:self action:@selector(openQueue) forControlEvents:UIControlEventTouchUpInside];
    [_queue.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [stack addArrangedSubview:_queue];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:SGLocalDevicePlayerDidChange object:nil];
    [self refresh];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self refresh];
    if (_timer || !SGLocalDevicePlayer.sharedPlayer.currentSong) return;
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf updateTime];
    }];
    _timer.tolerance = 0.1;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}
- (void)dealloc { [_timer invalidate]; }
- (void)close { [self.navigationController dismissViewControllerAnimated:YES completion:nil]; }
- (void)openQueue { [self.navigationController pushViewController:[SGLocalPlayerQueue new] animated:YES]; }
- (void)refresh {
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    SGLocalMusicSong *song = player.currentSong;
    if (!song) { [self close]; return; }
    [_cover refresh];
    _title.text = song.title;
    _detail.text = byline(song);
    _detail.hidden = !_detail.text.length;
    updateTransport(_toggle, _next, 27);
    UIButtonConfiguration *config = _queue.configuration;
    config.title = [NSString stringWithFormat:@"%@   %lu / %lu", SGL(@"settings.player.queue.header", @"Queue"),
        (unsigned long)player.currentIndex + 1, (unsigned long)player.songs.count];
    _queue.configuration = config;
    [self updateTime];
}
- (void)displayTime {
    _elapsed.text = clockTime(_slider.value);
    _remaining.text = _slider.enabled ? [@"−" stringByAppendingString:clockTime(_slider.maximumValue - _slider.value)] : @"–:––";
    _slider.accessibilityValue = _elapsed.text;
}
- (void)updateTime {
    if (_scrubbing) return;
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    NSTimeInterval duration = player.duration, position = player.position;
    _slider.enabled = !player.loading && isfinite(duration) && duration > 0;
    _slider.maximumValue = _slider.enabled ? duration : 1;
    _slider.value = _slider.enabled && isfinite(position) ? position : 0;
    [self displayTime];
}
- (void)beginSeek { _scrubbing = SGLocalDevicePlayer.sharedPlayer.currentSong; }
- (void)changeSeek {
    [self displayTime];
    // VoiceOver adjustments have no accompanying touch-up event.
    if (!_scrubbing && !_slider.tracking) [SGLocalDevicePlayer.sharedPlayer seekTo:_slider.value];
}
- (void)endSeek {
    SGLocalDevicePlayer *player = SGLocalDevicePlayer.sharedPlayer;
    BOOL same = _scrubbing && player.currentSong == _scrubbing;
    _scrubbing = nil;
    if (same) [player seekTo:_slider.value];
    else [self updateTime];
}
- (void)cancelSeek { _scrubbing = nil; [self updateTime]; }
@end
