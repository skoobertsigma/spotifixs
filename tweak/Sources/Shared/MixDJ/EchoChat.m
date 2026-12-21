#import "EchoChat.h"
#import "EchoSpotify.h"
#import "EchoPlaylist.h"
#import "MixDJSources.h"
#import "MixDJTaste.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/PlayerState.h"
#import "Headers/SPTPlayer.h"
#import "MixDJ.h"
#import "MixDJBadge.h"
#import "MixDJClaude.h"
#import "Core/SGBrand.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import <objc/message.h>

static UILabel *label(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *view = [UILabel new];
    view.text = text;
    view.textColor = color;
    view.font = [UIFont preferredFontForTextStyle:style];
    view.adjustsFontForContentSizeCategory = YES;
    view.numberOfLines = 0;
    return view;
}

static UIStackView *column(CGFloat spacing) {
    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    return stack;
}

// Use the chosen hue even for a very dark theme. Small marks need more light than fills.
static UIColor *highlight(void) {
    CGFloat r = 0, g = 0, b = 0;
    [SGGreen() getRed:&r green:&g blue:&b alpha:NULL];
    CGFloat white = UIAccessibilityDarkerSystemColorsEnabled() ? 0.72 : 0.52;
    return [UIColor colorWithRed:white + r * (1 - white) green:white + g * (1 - white)
                            blue:white + b * (1 - white) alpha:1];
}

// A single static waveform. The existing DJ mark stays at its natural size
// as the tail picks up the extra width on larger screens.
@interface SGEchoWave : UIView
@end

@implementation SGEchoWave
- (void)drawRect:(CGRect)rect {
    [[SGMixDJBadge(YES, 42) imageWithTintColor:highlight() renderingMode:UIImageRenderingModeAlwaysOriginal] drawAtPoint:CGPointMake(0, 4)];
    static const CGFloat levels[] = {5,10,15,9,5,12,22,34,19,9,6,10,16,8,5,4,9,17,27,39,29,15,
                                      9,5,7,13,19,12,7,4,7,10,14,10,5,4,5,8,6,4,3,2,2};
    CGFloat width = MIN(312, CGRectGetWidth(self.bounds) - 68);
    if (width < 120) return;
    UIBezierPath *wave = [UIBezierPath bezierPath];
    wave.lineWidth = MIN(4, width / 65);
    for (NSUInteger i = 0; i < sizeof(levels) / sizeof(levels[0]); i++) {
        CGFloat x = 68 + i * width / (sizeof(levels) / sizeof(levels[0]) - 1);
        [wave moveToPoint:CGPointMake(x, 25 - levels[i] / 2)];
        [wave addLineToPoint:CGPointMake(x, 25 + levels[i] / 2)];
    }
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextAddPath(ctx, wave.CGPath);
    CGContextSetLineWidth(ctx, wave.lineWidth);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextReplacePathWithStrokedPath(ctx);
    CGContextClip(ctx);
    UIColor *light = highlight();
    NSArray *colors = @[(id)SGAccentMark().CGColor, (id)light.CGColor, (id)[light colorWithAlphaComponent:0.12].CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(65, 0), CGPointMake(72 + width, 0), 0);
    CGGradientRelease(gradient);
}
@end

static UIFont *secondaryButtonFont(void) {
    UIFont *font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:font];
}

static UIButton *button(NSString *title, NSString *symbol, BOOL filled) {
    UIButtonConfiguration *c = nil;
    if (@available(iOS 26.0, *)) {
        SEL glass = NSSelectorFromString(filled ? @"prominentGlassButtonConfiguration" : @"glassButtonConfiguration");
        if ([UIButtonConfiguration respondsToSelector:glass])
            c = ((UIButtonConfiguration *(*)(id, SEL))objc_msgSend)(UIButtonConfiguration.class, glass);
    }
    if (!c) c = filled ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.grayButtonConfiguration;
    c.title = title;
    c.image = symbol ? [UIImage systemImageNamed:symbol] : nil;
    c.imagePadding = 8;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    if (filled) c.baseBackgroundColor = SGGreen();
    c.baseForegroundColor = filled ? SGOnAccent() : UIColor.whiteColor;
    c.titleLineBreakMode = NSLineBreakByWordWrapping;
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attrs) {
        NSMutableDictionary *adjusted = attrs.mutableCopy;
        adjusted[NSFontAttributeName] = filled ? [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline] : secondaryButtonFont();
        return adjusted;
    };
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    NSLayoutConstraint *minimum = [b.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    minimum.priority = 999;  // A hidden stack item collapses to zero.
    minimum.active = YES;
    return b;
}

// Keep each glass suggestion as wide as its own single line, even at larger text sizes.
// The rail scrolls for overflow. Full-width actions still use the wrapping button title.
static UIButton *suggestionButton(NSString *title) {
    UIButton *chip = button(nil, nil, NO);
    chip.accessibilityLabel = title;
    UILabel *caption = label(title, UIFontTextStyleSubheadline, UIColor.whiteColor);
    caption.font = secondaryButtonFont();
    caption.numberOfLines = 1;
    caption.isAccessibilityElement = NO;
    caption.translatesAutoresizingMaskIntoConstraints = NO;
    [caption setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [caption setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [chip addSubview:caption];
    [NSLayoutConstraint activateConstraints:@[
        [caption.leadingAnchor constraintEqualToAnchor:chip.leadingAnchor constant:12],
        [caption.trailingAnchor constraintEqualToAnchor:chip.trailingAnchor constant:-12],
        [caption.centerYAnchor constraintEqualToAnchor:chip.centerYAnchor],
        [chip.heightAnchor constraintGreaterThanOrEqualToAnchor:caption.heightAnchor constant:16],
    ]];
    return chip;
}

static UIView *messageBubble(NSString *text) {
    UIView *line = [UIView new];
    UIStackView *bubble = column(0);
    bubble.translatesAutoresizingMaskIntoConstraints = NO;
    bubble.backgroundColor = [SGGreen() colorWithAlphaComponent:0.23];
    bubble.layer.cornerCurve = kCACornerCurveContinuous;
    bubble.layer.cornerRadius = 18;
    bubble.layoutMarginsRelativeArrangement = YES;
    bubble.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(11, 15, 11, 15);
    [bubble addArrangedSubview:label(text, UIFontTextStyleCallout, UIColor.labelColor)];
    [line addSubview:bubble];
    [NSLayoutConstraint activateConstraints:@[
        [bubble.topAnchor constraintEqualToAnchor:line.topAnchor],
        [bubble.bottomAnchor constraintEqualToAnchor:line.bottomAnchor],
        [bubble.trailingAnchor constraintEqualToAnchor:line.trailingAnchor],
        [bubble.widthAnchor constraintLessThanOrEqualToAnchor:line.widthAnchor multiplier:0.82],
    ]];
    return line;
}

static UIView *replyLine(NSString *text) {
    UIImageView *icon = [[UIImageView alloc] initWithImage:SGMixDJBadge(YES, 20)];
    icon.tintColor = highlight();
    [icon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[icon, label(text, UIFontTextStyleCallout, UIColor.labelColor)]];
    line.alignment = UIStackViewAlignmentTop;
    line.spacing = 10;
    return line;
}

// Only the bounded, newest-first list touches the main-queue DJ caches.
static void matchHistory(NSArray<SGPlay *> *plays, void (^done)(NSArray<NSDictionary *> *tracks)) {
    NSSet *banned = [NSSet setWithArray:[SGMixDJTasteBans() valueForKey:@"name"]];
    NSMutableArray *rows = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableDictionary *> *byURI = [NSMutableDictionary dictionary];
    for (SGPlay *play in plays) {
        if ([banned containsObject:play.artist]) continue;
        NSMutableDictionary *row = byURI[play.uri];
        if (row) {
            row[@"plays"] = @([row[@"plays"] integerValue]+1);
            continue;
        }
        if (rows.count >= 400) continue;
        row = [@{@"uri":play.uri, @"artist":play.artist, @"title":play.title, @"album":play.album ?: @"",
                 @"tempo":SGMixDJSoundKnown(play.uri)[@"tempo"] ?: @0, @"plays":@1} mutableCopy];
        byURI[play.uri] = row;
        [rows addObject:row];
    }
    if (rows.count >= 15) { done(rows); return; }
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *seed = [track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] ? SGURIString(track.URI) : nil;
    if (!SGMixDJIsTrackURI(seed)) { done(rows); return; }
    // The only network seed is the song playing now, never the typed prompt.
    SGMixDJSongMix(seed, ^(NSString *mix) {
        if (!mix.length) { done(rows); return; }
        SGMixDJPlaylistTracks(mix, 24, ^(NSArray<NSString *> *tracks, __unused NSString *name) {
            if (!tracks.count) { done(rows); return; }
            SGMixDJTrackInfo(tracks, ^(NSDictionary *info) {
                for (NSString *uri in tracks) {
                    NSDictionary *song = info[uri];
                    NSString *artist = [song[@"artists"] firstObject];
                    if (!artist.length || ![song[@"title"] length] || byURI[uri] ||
                        [banned containsObject:artist] || SGMixDJTasteBanned(song[@"artistIDs"])) continue;
                    [rows addObject:@{@"uri":uri, @"artist":artist, @"title":song[@"title"],
                                      @"tempo":SGMixDJSoundKnown(uri)[@"tempo"] ?: @0}];
                }
                done(rows);
            });
        });
    });
}

@interface SGEchoChat : UIViewController <UITextViewDelegate, UIAdaptivePresentationControllerDelegate>
@end

@implementation SGEchoChat {
    SGEchoSpotify *_spotify;
    NSArray<SGPlay *> *_recent;
    NSUInteger _historyGeneration, _historyCount;
    SGEchoRevision *_current;
    NSMutableArray<SGEchoRevision *> *_earlier;
    UILabel *_draftName;
    __weak UIAlertAction *_renameSave;
    NSURL *_link;
    UIScrollView *_scroll, *_examples;
    UIStackView *_body, *_dock, *_composer, *_card;
    CAGradientLayer *_glow, *_shade;
    UITextView *_input;
    NSLayoutConstraint *_inputHeight;
    UIButton *_send, *_route, *_setup, *_action;
    UILabel *_placeholder, *_notice;
    UIBarButtonItem *_share, *_undo;
    NSString *_privacy;
    BOOL _busy, _ready, _focusedOnce, _historyMode;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _spotify = [SGEchoSpotify new];
    _earlier = [NSMutableArray array];
    self.title = SGL(@"settings.echo.chat", @"Ask Echo");
    UIColor *base = [UIColor colorWithRed:0.035 green:0.035 blue:0.047 alpha:1];
    self.view.backgroundColor = base;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:self action:@selector(close)];
    _share = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share)];
    _share.tintColor = UIColor.whiteColor;
    _undo = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"]
        style:UIBarButtonItemStylePlain target:self action:@selector(undoRevision)];
    _undo.tintColor = UIColor.whiteColor;
    _undo.accessibilityLabel = SGL(@"settings.echo.undo", @"Undo last revision");
    _share.accessibilityLabel = SGL(@"settings.echo.share_draft", @"Share draft");
    _glow = [CAGradientLayer layer];
    _glow.type = kCAGradientLayerRadial;
    _glow.startPoint = CGPointMake(0.45, 0.90);
    _glow.endPoint = CGPointMake(1.45, 0.25);
    _glow.colors = @[(id)[SGGreen() colorWithAlphaComponent:0.14].CGColor, (id)[SGGreen() colorWithAlphaComponent:0].CGColor];
    [self.view.layer addSublayer:_glow];

    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scroll.delaysContentTouches = NO;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _body = column(18);
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_body];
    _shade = [CAGradientLayer layer];
    _shade.colors = @[(id)[base colorWithAlphaComponent:0].CGColor, (id)base.CGColor, (id)base.CGColor];
    _shade.locations = @[@0, @0.28, @1];
    [self.view.layer addSublayer:_shade];

    _dock = column(10);
    _dock.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_dock];
    _examples = [self makeExamples];
    [_dock addArrangedSubview:_examples];
    UIStackView *controls = column(12);
    controls.layoutMarginsRelativeArrangement = YES;
    controls.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 16, 0, 16);
    [_dock addArrangedSubview:controls];
    _setup = button(SGMixDJKeyTitle(), @"key", NO);
    [_setup addTarget:self action:@selector(configureBrain) forControlEvents:UIControlEventTouchUpInside];
    [controls addArrangedSubview:_setup];
    _action = button(nil, @"music.note.list", YES);
    [_action addTarget:self action:@selector(primary) forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *height = [_action.heightAnchor constraintGreaterThanOrEqualToConstant:50];
    height.priority = 999;
    height.active = YES;
    [controls addArrangedSubview:_action];
    [self makeComposer];
    [controls addArrangedSubview:_composer];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = _scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_dock.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_dock.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_dock.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],
        [_scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],
        [_body.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [_body.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [_body.topAnchor constraintEqualToAnchor:content.topAnchor constant:16],
        [_body.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
        [_body.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-40],
    ]];
    [self render:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationController.presentationController.delegate = self;
    if (!_focusedOnce && !UIAccessibilityIsVoiceOverRunning()) [_input becomeFirstResponder];
    _focusedOnce = YES;
}

- (UIScrollView *)makeExamples {
    // The whole row is buttons. Let a swipe start on any of them.
    UIScrollView *rail = [SGMixDJScrollView new];
    rail.canCancelContentTouches = YES;
    rail.delaysContentTouches = NO;
    rail.showsHorizontalScrollIndicator = NO;
    rail.alwaysBounceHorizontal = YES;
    rail.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    UIStackView *items = [UIStackView new];
    items.axis = UILayoutConstraintAxisHorizontal;
    items.spacing = 8;
    items.translatesAutoresizingMaskIntoConstraints = NO;
    [rail addSubview:items];
    UIButton *history = suggestionButton(SGL(@"settings.echo.history", @"Listening history"));
    [history addTarget:self action:@selector(useHistory) forControlEvents:UIControlEventTouchUpInside];
    [items addArrangedSubview:history];
    NSArray *examples = @[
        @[SGL(@"settings.echo.focus_chip", @"PinkPantheress to focus"), SGL(@"settings.echo.focus", @"Help me lock in with lots of PinkPantheress")],
        @[SGL(@"settings.echo.drive_chip", @"Late-night R&B"), SGL(@"settings.echo.drive", @"Late-night R&B for the drive home")],
        @[SGL(@"settings.echo.soul_chip", @"Sunday soul"), SGL(@"settings.echo.soul", @"Slow Sunday soul with lots of Sade")],
    ];
    for (NSArray *entry in examples) {
        UIButton *chip = suggestionButton(entry.firstObject);
        chip.accessibilityHint = entry.lastObject;
        __weak typeof(self) weakSelf = self;
        [chip addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
            SGEchoChat *chat = weakSelf;
            if (!chat || chat->_busy) return;
            chat->_input.text = entry.lastObject;
            [chat textChanged];
            [chat->_input becomeFirstResponder];
        }] forControlEvents:UIControlEventTouchUpInside];
        [items addArrangedSubview:chip];
    }
    UILayoutGuide *content = rail.contentLayoutGuide;
    NSLayoutConstraint *fit = [rail.heightAnchor constraintEqualToAnchor:items.heightAnchor];
    fit.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [items.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [items.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [items.topAnchor constraintEqualToAnchor:content.topAnchor],
        [items.bottomAnchor constraintEqualToAnchor:content.bottomAnchor], fit,
    ]];
    return rail;
}

- (void)makeComposer {
    _route = [UIButton buttonWithType:UIButtonTypeSystem];
    _route.tintColor = highlight();
    [_route addTarget:self action:@selector(showRoute) forControlEvents:UIControlEventTouchUpInside];
    [_route.widthAnchor constraintEqualToConstant:44].active = YES;
    [_route.heightAnchor constraintEqualToConstant:44].active = YES;
    _input = [UITextView new];
    _input.backgroundColor = UIColor.clearColor;
    _input.returnKeyType = UIReturnKeySend;
    _input.enablesReturnKeyAutomatically = YES;
    _input.delegate = self;
    _input.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _input.adjustsFontForContentSizeCategory = YES;
    _input.textColor = UIColor.labelColor;
    _input.tintColor = highlight();
    _input.textContainer.lineFragmentPadding = 0;
    _input.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _inputHeight = [_input.heightAnchor constraintEqualToConstant:44];
    _inputHeight.active = YES;
    _placeholder = label(SGL(@"settings.echo.prompt", @"Describe a playlist…"), UIFontTextStyleBody, SGQuietText());
    _placeholder.numberOfLines = 1;
    _placeholder.isAccessibilityElement = NO;
    [_input addSubview:_placeholder];
    _send = button(nil, @"arrow.up", YES);
    _send.accessibilityLabel = SGL(@"settings.echo.send", @"Send");
    UIButtonConfiguration *sendConfig = _send.configuration;
    sendConfig.contentInsets = NSDirectionalEdgeInsetsZero;
    _send.configuration = sendConfig;
    NSLayoutConstraint *side = [_send.widthAnchor constraintEqualToConstant:44];
    side.priority = 999;
    side.active = YES;
    [_send.heightAnchor constraintEqualToConstant:44].active = YES;
    [_send addTarget:self action:@selector(send) forControlEvents:UIControlEventTouchUpInside];
    _composer = [[UIStackView alloc] initWithArrangedSubviews:@[_route, _input, _send]];
    _composer.alignment = UIStackViewAlignmentBottom;
    _composer.layoutMarginsRelativeArrangement = YES;
    _composer.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(4, 4, 4, 4);
    _composer.spacing = 3;
    _composer.layer.cornerCurve = kCACornerCurveContinuous;
    _composer.layer.cornerRadius = 26;
    _composer.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat line = ceil(_input.font.lineHeight);
    CGFloat pad = MAX(6, floor((44 - line) / 2));
    UIEdgeInsets insets = UIEdgeInsetsMake(pad, 0, pad, 6);
    if (!UIEdgeInsetsEqualToEdgeInsets(_input.textContainerInset, insets)) _input.textContainerInset = insets;
    CGFloat width = CGRectGetWidth(_input.bounds);
    if (width > 0) {
        CGFloat needed = ceil([_input sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
        CGFloat maximum = MAX(line + 2 * pad, MIN(4 * line + 2 * pad, CGRectGetHeight(_scroll.bounds) * 0.32));
        CGFloat h = MAX(44, MIN(needed, maximum));
        if (_inputHeight.constant != h) _inputHeight.constant = h;
        _placeholder.frame = _input.bounds;
    }
    UIView *glass = SGGlassFor(_composer, @selector(makeComposer));
    glass.frame = _composer.bounds;
    SGShapeGlass(glass, 26, NO);
    CGFloat top = CGRectGetMinY(_dock.frame);
    CGFloat clearance = MAX(0, CGRectGetMaxY(_scroll.frame) - top) + 12;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _glow.frame = CGRectMake(0, 0, CGRectGetWidth(self.view.bounds), CGRectGetMaxY(_dock.frame));
    _shade.frame = CGRectMake(0, top - 30, CGRectGetWidth(self.view.bounds), CGRectGetHeight(self.view.bounds) - top + 30);
    [CATransaction commit];
    // The conversation can pass behind the controls, but the final song must
    // scroll completely above them. Centre the welcome only in the free space.
    CGFloat room = _scroll.bounds.size.height - clearance - _scroll.contentSize.height;
    CGFloat start = _current.draft ? 0 : MAX(0, floor(room * 0.52));
    UIEdgeInsets inset = UIEdgeInsetsMake(start, 0, clearance, 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(_scroll.contentInset, inset)) {
        _scroll.contentInset = inset;
        _scroll.verticalScrollIndicatorInsets = UIEdgeInsetsMake(0, 0, clearance, 0);
        if (!_current.draft && !_scroll.dragging) _scroll.contentOffset = CGPointMake(0, -start);
    }
}

- (void)close {
    if (self.presentedViewController || !self.navigationItem.leftBarButtonItem.enabled) return;
    if (!_current.draft || _link) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.echo.discard_title", @"Discard this playlist draft?")
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.edit_info.keep_editing", @"Keep editing")
        style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.echo.discard", @"Discard draft")
        style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
            [weakSelf dismissViewControllerAnimated:YES completion:nil];
        }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentationControllerDidAttemptToDismiss:(UIPresentationController *)presentationController {
    [self close];
}

- (void)undoRevision {
    if (_busy || _link || !_earlier.count || self.presentedViewController) return;
    _current = _earlier.lastObject;
    [_earlier removeLastObject];
    [self render:nil];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, _draftName);
}

- (void)nameChanged:(UITextField *)field {
    NSString *name = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    _renameSave.enabled = name.length > 0 && name.length <= 80;
}

- (void)renameDraft {
    if (_busy || _link || !_current || self.presentedViewController) return;
    [self.view endEditing:YES];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.echo.rename", @"Rename playlist")
        message:SGL(@"settings.echo.name_limit", @"Use up to 80 characters.") preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = self->_current.name;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        [field addTarget:self action:@selector(nameChanged:) forControlEvents:UIControlEventEditingChanged];
    }];
    __weak typeof(self) weakSelf = self;
    __weak UITextField *text = alert.textFields.firstObject;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGEchoChat *chat = weakSelf;
        NSString *name = [text.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!chat || !name.length || name.length > 80) return;
        chat->_current.customName = name;
        chat->_draftName.text = name;
    }];
    [alert addAction:save];
    alert.preferredAction = save;
    _renameSave = save;
    [self nameChanged:text];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)share {
    if (_busy || !_current.draft) return;
    NSString *text = _current.shareText;
    if (text.length) [self shareItem:text];
}

- (void)shareItem:(id)item {
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[item] applicationActivities:nil];
    sheet.popoverPresentationController.barButtonItem = _share;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)updateRoute {
    _ready = SGMixDJHasBrain();
    // Never switch routes underneath an existing conversation. A history
    // draft and its follow-ups must never become input to a cloud provider.
    if (!_ready && !_current) _historyMode = YES;
    SGMixDJBrain brain = SGMixDJBrainSetting();
    BOOL cloud = !_historyMode && brain != SGMixDJBrainDevice && SGMixDJHasKey();
    if (_historyMode) {
        _privacy = SGL(@"settings.echo.history_privacy", @"Matches artists, songs and albums on this iPhone. With little history, Echo can fetch the current song’s radio from Spotify. Your request stays here.");
    } else if (!_ready) {
        // The selected model became unavailable during a model-backed draft.
        _privacy = brain == SGMixDJBrainClaude ? SGL(@"settings.echo.claude_setup", @"Add your Claude API key to draft a playlist.") :
            brain == SGMixDJBrainOpenAI ? SGL(@"settings.echo.openai_setup", @"Add your OpenAI API key to draft a playlist.") :
            brain == SGMixDJBrainDevice ? SGL(@"settings.echo.device_setup", @"Turn on Apple Intelligence or change the brain in DJ settings.") :
            SGL(@"settings.echo.setup", @"Enable Apple Intelligence or add a Claude key in DJ settings to draft a playlist.");
    } else if (brain == SGMixDJBrainOpenAI) {
        _privacy = SGL(@"settings.echo.openai_privacy", @"Echo sends your requests and drafts to OpenAI.");
    } else {
        _privacy = cloud ? SGL(@"settings.echo.privacy", @"Echo may send your requests and drafts to Claude.") :
            SGL(@"settings.echo.local", @"Apple Intelligence writes your draft on this iPhone.");
    }
    [_route setImage:[UIImage systemImageNamed:cloud ? @"cloud" : @"iphone"] forState:UIControlStateNormal];
    _route.accessibilityLabel = SGL(@"settings.mixdj.brain", @"Brain");
    _route.accessibilityValue = _privacy;
}

- (void)useHistory {
    if (_current || _busy) return;
    _historyMode = YES;
    [self render:nil];
}

- (void)showRoute {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.brain", @"Brain")
        message:_privacy preferredStyle:UIAlertControllerStyleAlert];
    if (!_current && _ready && !_busy) {
        NSString *choice = _historyMode ? SGL(@"settings.mixdj.brain", @"Brain") :
            SGL(@"settings.echo.history", @"Listening history");
        [alert addAction:[UIAlertAction actionWithTitle:choice style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
            self->_historyMode = !self->_historyMode;
            [self render:nil];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleDefault handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSString *)requestText {
    return [_input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

- (void)textChanged {
    BOOL typing = self.requestText.length > 0;
    _placeholder.hidden = _input.text.length > 0;
    _send.hidden = !typing || _busy;
    _examples.hidden = typing || _current.draft || _historyMode || _busy;
    _setup.hidden = _ready || _busy || _current || typing || SGMixDJBrainSetting() == SGMixDJBrainDevice;
    _action.hidden = !_busy && (!_current.draft || typing);
    [self.view setNeedsLayout];
}

- (void)textViewDidChange:(UITextView *)textView { [self textChanged]; }

- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
    if (![text isEqualToString:@"\n"] || textView.markedTextRange) return YES;
    [self send];
    return NO;
}

- (void)setBusy:(BOOL)busy message:(NSString *)message {
    _busy = busy;
    _input.userInteractionEnabled = !busy;
    _share.enabled = _undo.enabled = !busy;
    _card.userInteractionEnabled = !busy;
    _action.userInteractionEnabled = !busy;
    _action.accessibilityTraits = busy ? UIAccessibilityTraitStaticText : UIAccessibilityTraitButton;
    [self textChanged];
    if (busy) {
        UIButtonConfiguration *c = _action.configuration;
        c.showsActivityIndicator = YES;
        c.title = message;
        c.image = nil;
        _action.enabled = YES;
        _action.configuration = c;
        _notice.hidden = YES;
    } else {
        [self updateAction];
    }
}

- (void)addWelcome {
    SGEchoWave *wave = [SGEchoWave new];
    wave.backgroundColor = UIColor.clearColor;
    wave.contentMode = UIViewContentModeRedraw;
    wave.isAccessibilityElement = NO;
    [wave.heightAnchor constraintEqualToConstant:50].active = YES;
    [_body addArrangedSubview:wave];
    UILabel *title = label(_historyMode ? SGL(@"settings.echo.history", @"Listening history") : SGL(@"settings.echo.title", @"What’s the mood?"), UIFontTextStyleTitle1, UIColor.labelColor);
    title.font = SGBrandDisplayFont(30, UIFontTextStyleTitle1);
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [_body addArrangedSubview:title];
    [_body setCustomSpacing:8 afterView:title];
    if (!_historyMode) [_body addArrangedSubview:label(SGL(@"settings.echo.hint", @"Start with an artist, a mood or an activity."), UIFontTextStyleCallout, SGQuietText())];
    [_body addArrangedSubview:label(_privacy, UIFontTextStyleFootnote, UIColor.secondaryLabelColor)];
}

- (void)render:(NSString *)note {
    for (UIView *view in _body.arrangedSubviews) [view removeFromSuperview];
    [self updateRoute];
    _glow.hidden = _current.draft != nil;
    _shade.hidden = !_current.draft;
    self.navigationItem.rightBarButtonItems = !_current ? nil : _earlier.count ? @[_share, _undo] : @[_share];
    self.navigationController.modalInPresentation = _current.draft && !_link;
    _placeholder.text = _historyMode ? SGL(@"settings.echo.history_hint", @"Artist, song or album…") :
        _current.draft ? SGL(@"settings.echo.refine", @"More like this? Fewer vocals?") : SGL(@"settings.echo.prompt", @"Describe a playlist…");
    _input.accessibilityLabel = _placeholder.text;
    UIView *latest = nil;
    if (!_current.draft) [self addWelcome];
    for (NSUInteger i = 0; i < _current.messages.count; i++) {
        latest = messageBubble(_current.messages[i]);
        [_body addArrangedSubview:latest];
        if (_current.replies[i].length) [_body addArrangedSubview:replyLine(_current.replies[i])];
    }
    _notice = label(note, UIFontTextStyleSubheadline, highlight());
    _notice.hidden = !note.length;
    // Match instructions belong with the checklist. Other status messages,
    // especially failures, stay visible above the draft.
    BOOL reviewing = _current.uris && !_link && !note.length;
    [_body addArrangedSubview:_notice];
    if (_current.draft) [self addTracksWithReview:reviewing];
    [self setBusy:NO message:nil];
    [self.view layoutIfNeeded];
    if (self.view.window && !UIAccessibilityIsReduceMotionEnabled() && !note.length) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = 0.22;
        [_body.layer addAnimation:fade forKey:@"echo.draft"];
    }
    CGFloat minimum = -_scroll.contentInset.top;
    CGFloat limit = MAX(minimum, _scroll.contentSize.height + _scroll.contentInset.bottom - _scroll.bounds.size.height);
    CGFloat y = latest ? CGRectGetMinY([latest convertRect:latest.bounds toView:_scroll]) - 12 : minimum;
    if (note.length) y = CGRectGetMinY([_notice convertRect:_notice.bounds toView:_scroll]) - 16;
    [_scroll setContentOffset:CGPointMake(0, MAX(minimum, MIN(y, limit))) animated:NO];
    if (note.length) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, note);
}

- (void)addTracksWithReview:(BOOL)reviewing {
    _card = column(0);
    _card.backgroundColor = SGCardBackground();
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.layer.cornerRadius = 24;
    _card.layoutMarginsRelativeArrangement = YES;
    _card.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(18, 16, 8, 16);
    _draftName = label(_current.name, UIFontTextStyleTitle2, UIColor.labelColor);
    _draftName.font = SGBrandDisplayFont(22, UIFontTextStyleTitle2);
    _draftName.accessibilityTraits = UIAccessibilityTraitHeader;
    UIStackView *heading = [[UIStackView alloc] initWithArrangedSubviews:@[_draftName]];
    heading.alignment = UIStackViewAlignmentCenter;
    heading.spacing = 8;
    if (!_link && !_historyMode) {
        UIButton *rename = [UIButton buttonWithType:UIButtonTypeSystem];
        [rename setImage:[UIImage systemImageNamed:@"pencil"] forState:UIControlStateNormal];
        rename.tintColor = highlight();
        rename.accessibilityLabel = SGL(@"settings.echo.rename", @"Rename playlist");
        [rename addTarget:self action:@selector(renameDraft) forControlEvents:UIControlEventTouchUpInside];
        [rename.widthAnchor constraintEqualToConstant:44].active = YES;
        [rename.heightAnchor constraintEqualToConstant:44].active = YES;
        [heading addArrangedSubview:rename];
    }
    [_card addArrangedSubview:heading];
    [_card setCustomSpacing:8 afterView:heading];
    if (reviewing) {
        UILabel *hint = label(_historyMode ? SGL(@"settings.echo.history_review", @"Check the songs you want, then choose or create a playlist in Spotify.") :
                              SGL(@"settings.echo.review", @"Tap a matched song to include or skip it. Only checked tracks will be saved."),
                              UIFontTextStyleFootnote, SGQuietText());
        [_card addArrangedSubview:hint];
        [_card setCustomSpacing:8 afterView:hint];
    }
    NSArray *songs = _current.draft[@"songs"];
    for (NSUInteger index = 0; index < songs.count; index++) {
        NSArray *song = songs[index];
        if (index) {
            UIView *line = [UIView new];
            line.backgroundColor = UIColor.separatorColor;
            [line.heightAnchor constraintEqualToConstant:1 / MAX(self.traitCollection.displayScale, 1)].active = YES;
            [_card addArrangedSubview:line];
        }
        UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
        c.title = song.lastObject;
        c.subtitle = song.firstObject;
        c.titleAlignment = UIButtonConfigurationTitleAlignmentLeading;
        c.titleLineBreakMode = NSLineBreakByWordWrapping;
        c.subtitleLineBreakMode = NSLineBreakByWordWrapping;
        c.baseForegroundColor = UIColor.labelColor;
        c.imagePadding = 12;
        c.contentInsets = NSDirectionalEdgeInsetsMake(8, 0, 8, 0);
        BOOL missing = _current.uris && !_current.uris[index].length;
        if (missing) {
            c.subtitle = [NSString stringWithFormat:SGL(@"settings.echo.missing", @"%@ · No match"), song.firstObject];
            c.baseForegroundColor = UIColor.secondaryLabelColor;
        }
        if (_current.uris) c.image = [self markForTrack:index];
        UIButton *row = [UIButton buttonWithConfiguration:c primaryAction:nil];
        row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        row.tag = (NSInteger)index;
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:56].active = YES;
        if (_current.uris && !missing && !_link) {
            if ([_current.selected containsIndex:index]) row.accessibilityTraits |= UIAccessibilityTraitSelected;
            [row addTarget:self action:@selector(toggle:) forControlEvents:UIControlEventTouchUpInside];
        } else {
            row.userInteractionEnabled = NO;
            row.accessibilityTraits = UIAccessibilityTraitStaticText;
        }
        [_card addArrangedSubview:row];
    }
    [_body addArrangedSubview:_card];
}

- (UIImage *)markForTrack:(NSUInteger)i {
    BOOL missing = !_current.uris[i].length;
    BOOL checked = !missing && [_current.selected containsIndex:i];
    NSString *symbol = missing ? @"minus.circle" : checked ? @"checkmark.circle.fill" : @"circle";
    return [[UIImage systemImageNamed:symbol] imageWithTintColor:checked ? highlight() : UIColor.secondaryLabelColor
                                                  renderingMode:UIImageRenderingModeAlwaysOriginal];
}

- (void)updateAction {
    if (!_current.draft) return;
    _share.enabled = !_busy && (!_current.uris || _current.selected.count > 0);
    UIButtonConfiguration *c = _action.configuration;
    c.showsActivityIndicator = NO;
    _action.enabled = YES;
    if (_link) {
        c.title = SGL(@"settings.echo.share", @"Share playlist link");
        c.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
    } else if (_current.uris) {
        c.title = _historyMode ? [NSString stringWithFormat:@"%@ (%lu)", SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist"), (unsigned long)_current.selected.count] :
            [NSString stringWithFormat:SGL(@"settings.echo.save", @"Save privately (%ld)"), (long)_current.selected.count];
        c.image = [UIImage systemImageNamed:_historyMode ? @"text.badge.plus" : @"lock.fill"];
        _action.enabled = _current.selected.count > 0;
    } else {
        c.title = SGL(@"settings.echo.match", @"Match tracks on Spotify");
        c.image = [UIImage systemImageNamed:@"music.note.list"];
    }
    _action.configuration = c;
}

- (void)toggle:(UIButton *)row {
    NSUInteger i = row.tag;
    if (_busy || _link || row.superview != _card || i >= _current.uris.count || !_current.uris[i].length) return;
    if ([_current.selected containsIndex:i]) {
        [_current.selected removeIndex:i];
        row.accessibilityTraits &= ~UIAccessibilityTraitSelected;
    } else {
        [_current.selected addIndex:i];
        row.accessibilityTraits |= UIAccessibilityTraitSelected;
    }
    UIButtonConfiguration *c = row.configuration;
    c.image = [self markForTrack:i];
    row.configuration = c;
    [self updateAction];
}

- (void)configureBrain {
    __weak typeof(self) weakSelf = self;
    SGMixDJAskForKey(^{
        SGEchoChat *chat = weakSelf;
        if (!chat) return;
        if (!chat->_current && !chat->_busy && !chat.requestText.length && SGMixDJHasBrain()) chat->_historyMode = NO;
        [chat render:nil];
    });
}

- (void)historyCandidates:(void (^)(NSArray<NSDictionary *> *tracks))done {
    SGPlayLog *log = SGListeningLog();
    if (!log) { done(@[]); return; }
    __weak typeof(self) weakSelf = self;
    [log loadWithCompletion:^{
        SGEchoChat *chat = weakSelf;
        if (!chat) return;
        NSArray<SGPlay *> *snapshot = log.plays;
        NSUInteger generation = log.playsGeneration;
        if (chat->_recent && chat->_historyGeneration == generation && chat->_historyCount == snapshot.count) {
            matchHistory(chat->_recent, done);
            return;
        }
        // Older imports and URI-less rows can follow the freshest native play.
        // Decoding the mapped history must not block playback or scrolling.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray *recent = SGRecentPlays(snapshot, 1500, ^BOOL(SGPlay *play) {
                return SGMixDJIsTrackURI(play.uri) && play.artist.length && play.title.length;
            });
            dispatch_async(dispatch_get_main_queue(), ^{
                SGEchoChat *current = weakSelf;
                if (!current) return;
                if (log.playsGeneration != generation) { done(@[]); return; }
                current->_recent = recent;
                current->_historyCount = snapshot.count;
                current->_historyGeneration = generation;
                matchHistory(recent, done);
            });
        });
    }];
}

- (void)send {
    NSString *message = self.requestText;
    if (_busy || !message.length) return;
    if (message.length > 320) {
        [self render:SGL(@"settings.echo.long", @"Use up to 320 characters per request.")];
        return;
    }
    [_input resignFirstResponder];
    if (!_historyMode && !SGMixDJHasBrain()) {
        if (!_current) _historyMode = YES;
        else {
            [self render:nil];
            if (SGMixDJBrainSetting() != SGMixDJBrainDevice) { [self configureBrain]; return; }
            [self showRoute];
            return;
        }
    }
    NSMutableArray *history = [_current.messages mutableCopy] ?: [NSMutableArray array];
    [history addObject:message];
    if (history.count > 4) [history removeObjectAtIndex:0];
    [self setBusy:YES message:SGL(@"settings.echo.thinking", @"Putting the tracks in order…")];
    __weak typeof(self) weakSelf = self;
    void (^finish)(SGEchoRevision *) = ^(SGEchoRevision *revision) {
        SGEchoChat *chat = weakSelf;
        if (!chat) return;
        if (!revision && chat->_historyMode) {
            [chat render:SGL(@"settings.echo.history_empty", @"Play a song or add more listening history, then try again.")];
            return;
        }
        if (!revision) {
            [chat render:(SGMixDJBrainSetting() == SGMixDJBrainDevice ? nil : SGMixDJCloudTryAgain()) ?: SGL(@"settings.echo.failed", @"Echo couldn’t make a list. Try naming an artist or check your DJ brain settings.")];
            return;
        }
        // Keep only completed turns, in memory, while this sheet is open. Restoring
        // a version does not send another request or create another playlist.
        if (chat->_current && !chat->_link) {
            [chat->_earlier addObject:chat->_current];
            if (chat->_earlier.count > 4) [chat->_earlier removeObjectAtIndex:0];
        }
        chat->_current = revision;
        chat->_input.text = nil;
        chat->_link = nil;
        [chat render:nil];
    };
    SGEchoRevision *previous = _current;
    if (_historyMode) {
        [self historyCandidates:^(NSArray<NSDictionary *> *tracks) {
            if (!weakSelf) return;
            NSString *name = SGL(@"settings.echo.history", @"Listening history");
            NSString *fallback = SGL(@"settings.echo.history_fallback", @"No direct match. Here are some songs from your listening history or song radio.");
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                SGEchoRevision *next = SGEchoHistoryRevision(tracks, history, previous, name, fallback);
                dispatch_async(dispatch_get_main_queue(), ^{ finish(next); });
            });
        }];
        return;
    }
    SGMixDJAskPlaylist(history, previous.draft, ^(NSDictionary *draft) {
        finish(draft ? [[SGEchoRevision alloc] initWithDraft:draft requests:history previous:previous] : nil);
    });
}

- (void)connect {
    NSString *key = @"SGEchoSpotifyClientID";
    NSString *details = [NSString stringWithFormat:SGL(@"settings.echo.client", @"Enter your Spotify developer app’s public client ID. Register %@ as its redirect URI. Matching sends artist and track names to Spotify."), SGEchoSpotify.redirectURI];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.echo.connect", @"Connect Spotify")
        message:details preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = SGL(@"settings.echo.id", @"Client ID");
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.text = [NSUserDefaults.standardUserDefaults stringForKey:key];
    }];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.echo.connect", @"Connect Spotify") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        SGEchoChat *chat = weakSelf;
        NSString *client = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!chat || !client.length) return;
        [chat setBusy:YES message:SGL(@"settings.echo.connecting", @"Waiting for Spotify…")];
        [chat->_spotify connect:client window:chat.view.window done:^(BOOL ok) {
            if (!ok) {
                [weakSelf render:SGL(@"settings.echo.login_failed", @"Spotify wasn’t connected. Check the client ID and redirect URI or share the draft instead.")];
                return;
            }
            [NSUserDefaults.standardUserDefaults setObject:client forKey:key];
            SGEchoChat *active = weakSelf;
            if (!active) return;
            // Reconfirm a save after a new login, which may be for a different account.
            [active setBusy:NO message:nil];
            if (active->_current.uris) [active render:nil];
            else [active primary];
        }];
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSString *)failure:(NSInteger)status {
    if (status == 429) return SGL(@"settings.echo.limit", @"Spotify is limiting requests. Wait a bit and try again.");
    if (status == 403) return SGL(@"settings.echo.denied", @"Check that this account has access to your Spotify developer app.");
    return SGL(@"settings.echo.network", @"Spotify didn’t confirm the request. Check your connection and Library before retrying.");
}

- (void)primary {
    if (_busy || !_current.draft) return;
    if (_link) { [self shareItem:_link]; return; }
    if (_historyMode) {
        NSURL *picker = SGEchoPlaylistPicker(_current);
        if (!picker || !SGOpenSpotifyURI(picker)) {
            [self render:SGL(@"liked.failed", @"Couldn’t update the selected songs.")];
            return;
        }
        // Only Spotify's picker can confirm the destination and save.
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    if (!_spotify.connected) { [self connect]; return; }
    [self.view endEditing:YES];
    __weak typeof(self) weakSelf = self;
    if (!_current.uris) {
        [self setBusy:YES message:SGL(@"settings.echo.matching", @"Checking Spotify…")];
        NSArray *songs = _current.draft[@"songs"];
        [_spotify match:songs progress:^(NSUInteger count) {
            [weakSelf setBusy:YES message:[NSString stringWithFormat:SGL(@"settings.echo.progress", @"Checked %ld of %ld"), (long)count, (long)songs.count]];
        } done:^(NSArray<NSString *> *uris, NSInteger status) {
            SGEchoChat *chat = weakSelf;
            if (!chat) return;
            if (!uris) { [chat render:[chat failure:status]]; return; }
            [chat->_current reviewMatches:uris];
            [chat render:chat->_current.uris ? nil :
                SGL(@"settings.echo.none", @"No exact matches. Try another draft or share this list.")];
        }];
        return;
    }
    if (!_current.selected.count) return;
    self.navigationController.modalInPresentation = YES;
    self.navigationItem.leftBarButtonItem.enabled = NO;
    [self setBusy:YES message:SGL(@"settings.echo.saving", @"Saving to your Library…")];
    [_spotify save:_current.name uris:[_current.uris objectsAtIndexes:_current.selected] done:^(NSURL *link, BOOL added, NSInteger status) {
        SGEchoChat *chat = weakSelf;
        if (!chat) return;
        chat.navigationItem.leftBarButtonItem.enabled = YES;
        chat->_link = link;
        if (link) [chat->_earlier removeAllObjects];
        NSString *note = added ? SGL(@"settings.echo.saved", @"Saved as a private playlist in your Library.") :
            (link ? SGL(@"settings.echo.partial", @"Playlist created. Spotify didn’t confirm the tracks. Check your Library.") : [chat failure:status]);
        [chat render:note];
    }];
}
@end

void SGShowEchoChat(UIViewController *presenter) {
    if (!presenter || presenter.presentedViewController) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[SGEchoChat new]];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    nav.navigationBar.tintColor = UIColor.whiteColor;
    nav.sheetPresentationController.prefersGrabberVisible = YES;
    [presenter presentViewController:nav animated:YES completion:nil];
}
