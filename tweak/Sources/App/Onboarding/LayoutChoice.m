#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Core/SGPowerMode.h"
#import "Settings/SGModPage.h"
#import "Settings/SGVisualGallery.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "App/About/About.h"
#import "Onboarding.h"
#import "LayoutSamples.inc"
#import "LayoutChoice.inc"

UIButton *SGOnboardingButton(NSString *title) {
    UIButtonConfiguration *config;
    if (@available(iOS 26.0, *)) config = [UIButtonConfiguration prominentGlassButtonConfiguration];
    else config = [UIButtonConfiguration filledButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.baseBackgroundColor = SGBrandUltraviolet();
    config.baseForegroundColor = UIColor.whiteColor;
    config.contentInsets = NSDirectionalEdgeInsetsMake(15, 20, 15, 20);
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightSemibold, UIContentSizeCategoryAccessibilityMedium)
    }];
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    return button;
}


NSArray<NSString *> *SGLayoutChoiceNames(void) {
    return @[SGL(@"settings.home.layout.classic", @"Classic"),
             SGL(@"settings.home.layout.showcase", @"Showcase"),
             SGL(@"settings.home.layout.focus", @"Focus"),
             SGL(@"settings.home.layout.gallery", @"Gallery")];
}

static NSArray<NSString *> *layoutChoiceNotes(void) {
    return @[SGL(@"settings.home.layout.classic_note", @"Square Top picks and two columns of shortcuts."),
             SGL(@"settings.home.layout.showcase_note", @"Wide record sleeves and four shortcuts per row."),
             SGL(@"settings.home.layout.focus_note", @"Glass controls, quick filters and shelves you can pin or hide."),
             SGL(@"settings.home.layout.gallery_note", @"Large covers, matching captions and a compact tab bar.")];
}

// A name and an underline, as in Spotify's category tabs. Keep the complete
// title tappable at large text sizes and scroll the strip when necessary.
@interface SGLayoutOption : UIControl
- (instancetype)initWithTitle:(NSString *)title note:(NSString *)note;
@end

@implementation SGLayoutOption {
    UILabel *_name;
    UIView *_line;
}

- (instancetype)initWithTitle:(NSString *)title note:(NSString *)note {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = title;
    self.accessibilityValue = note;
    _name = [UILabel new];
    _name.text = title;
    _name.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
                  scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightBold]];
    _name.adjustsFontForContentSizeCategory = YES;
    [_name setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _line = [UIView new];
    _line.userInteractionEnabled = NO;
    _line.layer.cornerRadius = 1.5;
    _line.translatesAutoresizingMaskIntoConstraints = _name.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_name];
    [self addSubview:_line];
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:48],
        [self.widthAnchor constraintGreaterThanOrEqualToConstant:44],
        [_name.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8],
        [_name.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8],
        [_name.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_name.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:10],
        [_line.leadingAnchor constraintEqualToAnchor:_name.leadingAnchor],
        [_line.trailingAnchor constraintEqualToAnchor:_name.trailingAnchor],
        [_line.heightAnchor constraintEqualToConstant:3],
        [_line.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
    return self;
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    _line.hidden = !selected;
    _line.backgroundColor = SGAccentMark();
    _name.textColor = selected ? UIColor.whiteColor : UIColor.secondaryLabelColor;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.65 : 1;
}

@end

// The same selection is reachable by swiping the image, tapping a tab or adjusting it with VoiceOver.
@interface SGLayoutPreview : UIImageView
@property (nonatomic, copy) void (^move)(NSInteger step);
@end

@implementation SGLayoutPreview
- (void)accessibilityIncrement { if (self.move) self.move(1); }
- (void)accessibilityDecrement { if (self.move) self.move(-1); }
@end

@interface SGLayoutChoiceController : UIViewController
@end

@implementation SGLayoutChoiceController {
    NSArray<SGLayoutOption *> *_cards;
    NSArray<SGLayoutSample *> *_samples;
    UIScrollView *_strip;
    SGLayoutPreview *_preview;
    NSCache<NSNumber *, UIImage *> *_previews;
    UIButton *_confirm;
    UILabel *_note, *_hint;
    SGLayoutTabs *_tabs[2];
    NSLayoutConstraint *_noteHeight;
    NSInteger _choice;
    BOOL _finished, _revealSelection;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = UIColor.blackColor;
    self.view.accessibilityViewIsModal = YES;
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];
    UIStackView *column = [UIStackView new];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 14;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:column];

    UILabel *heading = [UILabel new];
    heading.text = SGL(@"settings.onboarding.look.heading", @"Pick your look.");
    heading.font = SGCategoryCappedFont(UIFontTextStyleTitle1, UIFontWeightBold, UIContentSizeCategoryAccessibilityLarge);
    heading.adjustsFontForContentSizeCategory = YES;
    heading.numberOfLines = 0;
    heading.textAlignment = NSTextAlignmentCenter;
    heading.textColor = UIColor.whiteColor;
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    [column addArrangedSubview:heading];

    // A single snapshot stays put across all four layouts, even if Home
    // refreshes in the background. Do not write preferences while browsing.
    _samples = layoutSamples();
    _previews = [NSCache new];
    _previews.countLimit = 4;
    _previews.totalCostLimit = 16 * 1024 * 1024;
    _preview = [SGLayoutPreview new];
    _preview.contentMode = UIViewContentModeScaleAspectFit;
    _preview.isAccessibilityElement = YES;
    _preview.accessibilityLabel = SGL(@"settings.home.preview.a11y", @"Preview of Home");
    _preview.accessibilityTraits = UIAccessibilityTraitImage | UIAccessibilityTraitAdjustable;
    __weak typeof(self) weakSelf = self;
    _preview.move = ^(NSInteger step) { [weakSelf moveBy:step]; };
    _preview.userInteractionEnabled = YES;
    [_preview setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    [_preview setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [column addArrangedSubview:_preview];
    [column setCustomSpacing:2 afterView:_preview];
    for (NSInteger i = 0; i < 2; i++) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
        swipe.direction = i ? UISwipeGestureRecognizerDirectionRight : UISwipeGestureRecognizerDirectionLeft;
        [_preview addGestureRecognizer:swipe];
    }

    NSArray *names = SGLayoutChoiceNames();
    NSArray *notes = layoutChoiceNotes();
    NSMutableArray *cards = [NSMutableArray array];
    for (NSInteger i = 0; i < (NSInteger)names.count; i++) {
        SGLayoutOption *card = [[SGLayoutOption alloc] initWithTitle:names[i] note:notes[i]];
        card.tag = i;
        [card addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        [cards addObject:card];
    }
    _cards = [cards copy];
    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [column addArrangedSubview:_strip];
    UIStackView *tabs = [[UIStackView alloc] initWithArrangedSubviews:_cards];
    tabs.distribution = UIStackViewDistributionEqualSpacing;
    tabs.translatesAutoresizingMaskIntoConstraints = NO;
    [_strip addSubview:tabs];
    UILayoutGuide *row = _strip.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [tabs.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:12],
        [tabs.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [tabs.topAnchor constraintEqualToAnchor:row.topAnchor],
        [tabs.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
        [tabs.widthAnchor constraintGreaterThanOrEqualToAnchor:_strip.frameLayoutGuide.widthAnchor constant:-24],
        [tabs.heightAnchor constraintEqualToAnchor:_strip.frameLayoutGuide.heightAnchor],
    ]];

    UIStackView *copy = [UIStackView new];
    copy.axis = UILayoutConstraintAxisVertical;
    copy.spacing = 6;
    copy.layoutMarginsRelativeArrangement = YES;
    copy.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 24, 0, 24);
    [column addArrangedSubview:copy];
    _note = [UILabel new];
    _note.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCallout];
    _note.textColor = UIColor.whiteColor;
    _note.isAccessibilityElement = NO;
    _noteHeight = [_note.heightAnchor constraintGreaterThanOrEqualToConstant:0];
    _noteHeight.active = YES;
    _hint = [UILabel new];
    _hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _hint.textColor = UIColor.secondaryLabelColor;
    for (UILabel *label in @[_note, _hint]) {
        label.adjustsFontForContentSizeCategory = YES;
        label.numberOfLines = 0;
        label.textAlignment = NSTextAlignmentCenter;
        [copy addArrangedSubview:label];
    }

    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.contentInsets = NSDirectionalEdgeInsetsMake(15, 32, 15, 32);
    config.baseBackgroundColor = UIColor.whiteColor;
    config.baseForegroundColor = UIColor.blackColor;
    _confirm = [UIButton buttonWithConfiguration:config primaryAction:nil];
    _confirm.translatesAutoresizingMaskIntoConstraints = NO;
    [_confirm addTarget:self action:@selector(commitChoice) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_confirm];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *frame = scroll.frameLayoutGuide, *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *width = [column.widthAnchor constraintEqualToAnchor:frame.widthAnchor];
    width.priority = 999;
    // Leave room for the chooser on a phone. Short windows can scroll instead of shrinking the sample to a strip.
    NSLayoutConstraint *aspect = [_preview.heightAnchor constraintEqualToAnchor:_preview.widthAnchor multiplier:kPreviewHeight / kPreviewWidth];
    aspect.priority = 998;
    NSLayoutConstraint *limit = [_preview.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor multiplier:0.62];
    limit.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:_confirm.topAnchor],
        [content.widthAnchor constraintEqualToAnchor:frame.widthAnchor],
        [column.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [column.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [column.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
        width, [column.widthAnchor constraintLessThanOrEqualToConstant:490],
        aspect, limit, [_preview.heightAnchor constraintGreaterThanOrEqualToConstant:320],
        [_confirm.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_confirm.widthAnchor constraintGreaterThanOrEqualToConstant:158],
        [_confirm.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-40],
        [_confirm.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12],
    ]];
    _choice = SGRLayoutClassic;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stockDidChange:) name:SGRNavbarStockDidChange object:nil];
    [self refresh];
}

- (void)stockDidChange:(NSNotification *)note {
    if (_finished) return;
    // Spotify can finish describing its tabs after the picker has opened. Retain the Home samples and
    // the selection, but discard both grouping variants and every image that used the previous tabs.
    _tabs[0] = _tabs[1] = nil;
    [_previews removeAllObjects];
    if (self.viewIfLoaded.window) [self refresh];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_revealSelection || !_strip.bounds.size.width) return;
    _revealSelection = NO;
    SGLayoutOption *tab = _cards[_choice];
    [_strip scrollRectToVisible:[tab convertRect:tab.bounds toView:_strip] animated:NO];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_finished && !_tabs[SGRLayoutWithFilters(_choice)]) [self refresh];
    SGFinishLayoutChoice();
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.accessibilityContrast != self.traitCollection.accessibilityContrast) [_previews removeAllObjects];
    if (_cards && (![previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory] ||
                   previous.accessibilityContrast != self.traitCollection.accessibilityContrast)) [self refresh];
}

- (void)swiped:(UISwipeGestureRecognizer *)swipe {
    BOOL forward = swipe.direction == UISwipeGestureRecognizerDirectionLeft;
    if (self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) forward = !forward;
    [self moveBy:forward ? 1 : -1];
}

- (void)moveBy:(NSInteger)step {
    NSInteger next = _choice + step;
    if ((NSUInteger)next < _cards.count) [self pick:_cards[next]];
}

- (void)pick:(SGLayoutOption *)card {
    if (_finished || _choice == card.tag) return;
    _choice = card.tag;
    [self refresh];
}

- (void)refresh {
    _revealSelection = YES;
    [self.view setNeedsLayout];
    _noteHeight.constant = 2 * [UIFont preferredFontForTextStyle:UIFontTextStyleCallout compatibleWithTraitCollection:self.traitCollection].lineHeight;
    for (SGLayoutOption *card in _cards) card.selected = card.tag == _choice;
    _note.text = _cards[_choice].accessibilityValue;
    _preview.accessibilityValue = _cards[_choice].accessibilityLabel;
    SGLayoutBars bars = layoutBars(_choice);
    BOOL filters = SGRLayoutWithFilters(_choice);
    if (!_tabs[filters]) _tabs[filters] = layoutTabs(filters);
    _preview.accessibilityHint = layoutBarsDescription(bars, _tabs[filters]);
    UIImage *image = [_previews objectForKey:@(_choice)];
    if (!image) {
        image = layoutPreview(_choice, _samples, bars, _tabs[filters]);
        if (image.CGImage) [_previews setObject:image forKey:@(_choice)
            cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
    }
    if (!_preview.window || UIAccessibilityIsReduceMotionEnabled() || SGOptimizedModeActive()) _preview.image = image;
    else if (_preview.image != image) [UIView transitionWithView:_preview duration:0.18 options:UIViewAnimationOptionTransitionCrossDissolve |
          UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
          animations:^{ self->_preview.image = image; } completion:nil];

    NSString *title;
    if (_choice == SGRLayoutClassic) {
        title = SGL(@"settings.onboarding.start", @"Start listening");
        _hint.text = SGL(@"settings.layout.later", @"You can change this later in Spotifix → Look & navigation → App layout.");
    } else {
        title = SGL(@"settings.onboarding.restart", @"Restart Spotify");
        _hint.text = SGL(@"settings.layout.reopen", @"Reopen Spotify after it closes to use this layout.");
    }
    UIButtonConfiguration *config = _confirm.configuration;
    config.titleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightBold, UIContentSizeCategoryAccessibilityMedium)
    }];
    _confirm.configuration = config;
    _confirm.accessibilityHint = _hint.text;
}

- (void)commitChoice {
    if (_finished) return;
    _finished = YES;
    SGSetInt(SGRKeyHomeLayout, _choice);
    SGFinishLayoutChoice();
    if (_choice != SGRLayoutClassic) SGRestartSpotify();
    else [self dismissViewControllerAnimated:YES completion:^{ SGShowSigningFixIfPending(); }];
}

@end

// The Home illustration has its own fixed aspect ratio. Give the restart
// instruction the remaining space below it or alongside it in landscape.
@interface SGHomeLayoutSampleView : UIView
@property (nonatomic, strong) UIImageView *imageView;
@end

@implementation SGHomeLayoutSampleView {
    UILabel *_restart;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _imageView = [UIImageView new];
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_imageView];
    _restart = [UILabel new];
    _restart.text = SGRestartNote;
    _restart.font = SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightMedium, UIContentSizeCategoryAccessibilityMedium);
    _restart.adjustsFontForContentSizeCategory = YES;
    _restart.textAlignment = NSTextAlignmentCenter;
    _restart.numberOfLines = 0;
    _restart.textColor = UIColor.whiteColor;
    [self addSubview:_restart];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w > h) {
        BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat height = MAX(0, h - 24), imageWidth = height * kPreviewWidth / kPreviewHeight;
        _imageView.frame = CGRectMake(rtl ? w - imageWidth - 12 : 12, 12, imageWidth, height);
        _restart.frame = CGRectMake(rtl ? 24 : imageWidth + 32, 0, MAX(0, w - imageWidth - 56), h);
    } else {
        CGFloat textWidth = MAX(0, w - 48);
        CGFloat text = [_restart sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height;
        CGFloat height = MAX(0, MIN(w * kPreviewHeight / kPreviewWidth, h - text - 40));
        CGFloat top = (h - height - text - 16) / 2;
        _imageView.frame = CGRectMake(0, top, w, height);
        _restart.frame = CGRectMake(24, top + height + 16, textWidth, text);
    }
}
@end

// One local feed snapshot per open picker. Only visible pages are rendered,
// and a late tab update never asks Home for the same artwork again.
@interface SGHomeLayoutPreviews : NSObject
@property (nonatomic, weak) UIViewController *page;
@end

@implementation SGHomeLayoutPreviews {
    NSArray<SGLayoutSample *> *_records;
    SGLayoutTabs *_tabs[2];
}

- (void)stockDidChange:(NSNotification *)notification {
    _tabs[0] = _tabs[1] = nil;
    SGVisualGallery *gallery = (id)self.page.viewIfLoaded;
    [gallery reloadPreviews];
}

- (UIView *)preview:(NSInteger)index size:(CGSize)size {
    if (!_records) {
        _records = layoutRecords(layoutSamples());
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stockDidChange:) name:SGRNavbarStockDidChange object:nil];
    }
    BOOL filters = SGRLayoutWithFilters(index);
    if (!_tabs[filters]) _tabs[filters] = layoutTabs(filters);
    SGLayoutBars bars = layoutBars(index);
    SGHomeLayoutSampleView *view = [[SGHomeLayoutSampleView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    view.imageView.image = layoutPreview(index, _records, bars, _tabs[filters]);
    view.accessibilityHint = [NSString stringWithFormat:@"%@. %@", layoutBarsDescription(bars, _tabs[filters]), SGRestartNote];
    return view;
}
@end

static UIViewController *layoutSettingsPage(NSString *title) {
    NSArray<NSString *> *names = SGLayoutChoiceNames();
    SGModRow *row = SGMenuRow(title, names, ^NSString *{
        NSInteger index = SGInt(SGRKeyHomeLayout, SGRLayoutClassic);
        return names[(NSUInteger)index < names.count ? index : SGRLayoutClassic];
    }, ^(NSInteger index) {
        SGSetInt(SGRKeyHomeLayout, index);
        SGFinishLayoutChoice();
    });
    NSString *details = SGL(@"settings.home.layout.footer", @"Restart Spotify to apply. Turn on Home look and Top picks for all Home features. In Focus or Gallery, tap ⋯ to keep one shelf first or hide a shelf. Restore hidden shelves with the sliders.");
    NSMutableArray *captions = [NSMutableArray new];
    for (NSString *note in layoutChoiceNotes()) [captions addObject:[NSString stringWithFormat:@"%@\n\n%@", note, details]];
    row.choiceNotes = captions;
    row.previewMotion = ^BOOL { return !SGOptimizedModeActive(); };
    SGHomeLayoutPreviews *previews = [SGHomeLayoutPreviews new];
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) { return [previews preview:index size:size]; };
    UIViewController *page = SGVisualChoicePage(row, NSNotFound);
    previews.page = page;
    return page;
}

UIViewController *SGLayoutChoicePage(BOOL firstLaunch) {
    NSString *title = SGL(@"settings.home.layout.title", @"App layout");
    if (!firstLaunch) return layoutSettingsPage(title);
    SGLayoutChoiceController *picker = [SGLayoutChoiceController new];
    picker.title = title;
    return picker;
}
