#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "Onboarding.h"
#import "App/About/About.h"
#import "App/Pages.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/MixDJ/MixDJBadge.h"
#import "Shared/AutoMix/AutoMixMark.h"
#import "Shared/SponsorBlock/SponsorBlock.h"

static const CGFloat kMargin = 24;
static const CGFloat kCardRadius = 22;
// The button and the line under it stay on screen over the scrolling page, so they grow only this far.
#define kBarLargestTextSize UIContentSizeCategoryAccessibilityMedium

// The tour's type at its size for the default text size, grown with Dynamic Type through the accessibility sizes.
static UIFont *tourFont(UIFontTextStyle style, CGFloat size, UIFontWeight weight) {
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:[UIFont systemFontOfSize:size weight:weight]];
}

#pragma mark - glass

// A view whose glass pane follows its bounds; the panes in SGGlass.m are laid out by their hosts.
@interface SGGlassView : UIView
@end

@implementation SGGlassView
static char kPaneKey;
- (void)layoutSubviews {
    [super layoutSubviews];
    UIView *pane = SGGlassFor(self, &kPaneKey);
    pane.frame = self.bounds;
    SGShapeGlass(pane, kCardRadius, NO);
}
@end

#pragma mark - the choice

// A card's row across, or at the accessibility text sizes a column, so its words have the card's whole width and its
// name may wrap; below them the name keeps to one line. Set again whenever the text size changes.
@interface SGTourRow : UIStackView
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) NSLayoutConstraint *fullWidth;   // the words as wide as the column
@property (nonatomic) BOOL centered;   // across, with an accessory: centered rather than to the top
- (void)fitTextSize;
@end

@implementation SGTourRow
- (void)fitTextSize {
    BOOL stacked = SGAccessibilityTextSize();
    self.axis = stacked ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    self.alignment = stacked ? UIStackViewAlignmentLeading : self.centered ? UIStackViewAlignmentCenter : UIStackViewAlignmentTop;
    self.fullWidth.active = stacked;
    self.name.numberOfLines = stacked ? 0 : 1;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self fitTextSize];
}
@end

// A card's row: a symbol on a dim square, a name over a line of small gray text, and an accessory at the end.
static UIStackView *cardRow(NSString *symbol, NSString *title, NSString *subtitle, UIView *accessory) {
    UIImageView *icon = SGSymbolView(symbol, 17, UIImageSymbolWeightSemibold, 36);
    icon.clipsToBounds = YES;
    icon.tintColor = UIColor.whiteColor;
    icon.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10];
    icon.layer.cornerRadius = 10;
    icon.layer.cornerCurve = kCACornerCurveContinuous;

    UILabel *name = [UILabel new];
    name.text = title;
    name.font = tourFont(UIFontTextStyleBody, 17, UIFontWeightSemibold);
    name.adjustsFontForContentSizeCategory = YES;
    name.textColor = UIColor.whiteColor;
    UILabel *line = [UILabel new];
    line.text = subtitle;
    line.font = tourFont(UIFontTextStyleFootnote, 13, UIFontWeightRegular);
    line.adjustsFontForContentSizeCategory = YES;
    line.textColor = SGGrey();
    line.numberOfLines = 0;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[name, line]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 2;

    SGTourRow *row = [[SGTourRow alloc] initWithArrangedSubviews:accessory ? @[icon, text, accessory] : @[icon, text]];
    row.name = name;
    row.centered = accessory != nil;
    row.spacing = 14;
    [text setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [text setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [NSLayoutConstraint activateConstraints:@[
        [icon.widthAnchor constraintEqualToConstant:36],
        [icon.heightAnchor constraintEqualToConstant:36],
    ]];
    row.fullWidth = [text.widthAnchor constraintEqualToAnchor:row.widthAnchor];
    [row fitTextSize];
    return row;
}

// A glass card of rows, in the look cards' shape, that only points somewhere: the tips at the end of the tour.
static UIView *tipsCard(NSArray<UIView *> *rows) {
    SGGlassView *card = [SGGlassView new];
    card.clipsToBounds = YES;
    card.layer.cornerRadius = kCardRadius;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:rows];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 16;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:column];
    [NSLayoutConstraint activateConstraints:@[
        [column.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [column.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [column.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [column.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];
    return card;
}

// One of the two looks, as a glass card: symbol, name, a line on what it brings, and a check
// when it is the one picked. With an accessory instead, the card is a row for it (the ads switch).
@interface SGLookCard : UIControl
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle;
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle accessory:(UIView *)accessory;
@end

@implementation SGLookCard {
    SGGlassView *_glass;
    UIImageView *_check;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle {
    return [self initWithSymbol:symbol title:title subtitle:subtitle accessory:nil];
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle accessory:(UIView *)accessory {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    if (!accessory) _check = SGSymbolView(@"circle", 22, UIImageSymbolWeightRegular, 26);
    UIStackView *row = cardRow(symbol, title, subtitle, accessory ?: _check);
    row.userInteractionEnabled = NO;
    row.translatesAutoresizingMaskIntoConstraints = NO;

    _glass = [SGGlassView new];
    _glass.userInteractionEnabled = NO;
    _glass.translatesAutoresizingMaskIntoConstraints = NO;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = kCardRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderColor = SGGreen().CGColor;
    [self addSubview:_glass];
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [_glass.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_glass.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_glass.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_glass.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16],
        [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16],
        [row.topAnchor constraintEqualToAnchor:self.topAnchor constant:16],
        [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-16],
    ]];
    return self;
}

- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    _check.image = [UIImage systemImageNamed:selected ? @"checkmark.circle.fill" : @"circle"
                           withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightRegular]];
    _check.tintColor = selected ? SGGreen() : SGGrey();
    self.layer.borderWidth = selected ? 2 : 0;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.6 : 1;
}

@end

#pragma mark - Spotifix

// The globe settles into place beside the name before the settings appear.
@interface SGTourLogo : UIView
- (void)prepare;
- (void)landThen:(void (^)(void))landed;
@end

static const CGFloat kLogoSide = 68;

@implementation SGTourLogo {
    UIImageView *_mark;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Spotifix";
    self.accessibilityTraits = UIAccessibilityTraitImage;

    _mark = [[UIImageView alloc] initWithImage:SGBrandLogo(kLogoSide)];
    [_mark sizeToFit];
    [self addSubview:_mark];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    // The center, not a frame, so the landing's scale stays on the mark.
    _mark.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
}

- (void)prepare {
    _mark.alpha = 0;
    if (!UIAccessibilityIsReduceMotionEnabled()) _mark.transform = CGAffineTransformMakeScale(0.86, 0.86);
}

- (void)landThen:(void (^)(void))landed {
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.3 animations:^{ self->_mark.alpha = 1; }];
        if (landed) landed();
        return;
    }
    const NSTimeInterval delay = 0.1, flight = 0.6;
    UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:flight dampingRatio:0.88 animations:^{
        self->_mark.transform = CGAffineTransformIdentity;
        self->_mark.alpha = 1;
    }];
    [animator startAnimationAfterDelay:delay];
    if (landed) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((delay + flight * 0.5) * NSEC_PER_SEC)), dispatch_get_main_queue(), landed);
    }
}

@end

#pragma mark - the tour

// One page, the two choices worth making now under Spotifix's mark and name: the redesign or Spotify's own look, and
// Spotify without its ads. Everything else waits in Mod Settings; a card of pointers names what people miss there.
@interface SGOnboardingController : UIViewController
@end

// A symbol and a line of small gray text, the note under a card.
static UIStackView *noteLine(UIImageView *icon, UILabel *text) {
    text.font = tourFont(UIFontTextStyleFootnote, 13, UIFontWeightRegular);
    text.adjustsFontForContentSizeCategory = YES;
    text.textColor = SGGrey();
    text.numberOfLines = 0;
    [text setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[icon, text]];
    line.alignment = UIStackViewAlignmentTop;
    line.spacing = 10;
    return line;
}

// The three switches at the top of the Premium, ads & privacy page, which the No ads card sets together.
static NSArray<NSString *> *adKeys(void) {
    return @[SGKeyHideAds, SGKeyHideUpsells, SGKeyFakePremium];
}

static BOOL adFree(void) {
    for (NSString *key in adKeys()) if (!SGHidden(key)) return NO;
    return YES;
}

@implementation SGOnboardingController {
    SGTourLogo *_logo;
    SGLookCard *_redesigned, *_native, *_adsCard, *_sponsorCard;
    UISwitch *_ads, *_sponsor;
    UIStackView *_column;
    UIView *_splitTip;   // the redesign's; the lyrics tip's line changes with the look too
    UILabel *_lyricsTip;
    UIView *_note;
    UIImageView *_noteIcon;
    UILabel *_noteText;
    UIButton *_report;
    UIButton *_primary;
    UILabel *_footer;
    NSArray<UIView *> *_page;   // what comes in after the mark, in order
    BOOL _landed;
}

- (instancetype)init {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    // Its text is white, and the glass under it would take the system's appearance, light in light mode.
    SGPresentDark(self);
    return self;
}

// Under the cards: what the picked look leaves out, or below iOS 26 what the redesign risks there.
- (UIView *)noteView {
    _noteIcon = SGSymbolView(@"info.circle.fill", 15, UIImageSymbolWeightSemibold, 22);
    _noteText = [UILabel new];
    UIStackView *line = noteLine(_noteIcon, _noteText);

    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.contentInsets = NSDirectionalEdgeInsetsMake(4, 32, 4, 0);
    config.baseForegroundColor = SGBrandAccentText();
    config.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"settings.onboarding.report_bug", @"Report a bug") attributes:@{NSFontAttributeName: tourFont(UIFontTextStyleFootnote, 13, UIFontWeightSemibold)}];
    _report =[UIButton buttonWithConfiguration:config primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
        SGOpenURL([SGRepoURL stringByAppendingString:@"/issues"]);
    }]];
    _report.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;

    UIStackView *note = [[UIStackView alloc] initWithArrangedSubviews:@[line, _report]];
    note.axis = UILayoutConstraintAxisVertical;
    note.alignment = UIStackViewAlignmentLeading;
    note.spacing = 2;
    note.layoutMargins = UIEdgeInsetsMake(4, 4, 0, 4);
    note.layoutMarginsRelativeArrangement = YES;
    return note;
}

// The redesign is the look Spotifix is built around, so picking it needs no note on iOS 26. Native is
// told what it goes without; below 26 the redesign is told it is untested, with the way to report it.
- (void)updateNote {
    BOOL untested = _redesigned.selected && !SGRedesignAvailable();
    if (untested) {
        _noteIcon.image = [UIImage systemImageNamed:@"exclamationmark.triangle.fill"];
        _noteIcon.tintColor = UIColor.systemYellowColor;
        _noteText.text = SGRedesignUntestedWarning();
    } else {
        _noteIcon.image = [UIImage systemImageNamed:@"info.circle.fill"];
        _noteIcon.tintColor = SGGrey();
        _noteText.text = SGL(@"settings.onboarding.look.redesigned_only", @"The new lyrics view, the redesigned player and the glass tab bar come with Redesigned only.");
    }
    _report.hidden = !untested || !SGRepoURL;
    _note.hidden = _redesigned.selected && !untested;
    // The ads card stands apart from the look's cards and its note, whichever of those comes last.
    [_column setCustomSpacing:_note.hidden ? 32 : 12 afterView:_native];
    // The tab organizer and lyrics preview belong to the redesign.
    _splitTip.hidden = !_redesigned.selected;
    _lyricsTip.text = _redesigned.selected
        ? SGL(@"settings.onboarding.tips.lyrics.redesigned", @"A live preview of the look, your choice of sources, and lyrics even where Spotify has none.\nScreens › Lyrics")
        : SGL(@"settings.onboarding.tips.lyrics.native", @"Your choice of sources, and lyrics even where Spotify has none.\nScreens › Lyrics");
}

// What people miss in Mod Settings, as pointers only: the tour has no way into a page but holding Home.
- (UIView *)tipsView {
    UIStackView *split = cardRow(@"rectangle.split.2x1", SGL(@"settings.onboarding.split_tabs.title", @"Organize your tabs"),
                                 SGL(@"settings.onboarding.split_tabs.subtitle", @"Move a tab to “Apart, on the right” to give it a separate bar.\nLook & navigation › Tab bar"), nil);
    _splitTip = split;
    UIStackView *lyrics = cardRow(@"quote.bubble", SGL(@"settings.main.lyrics.title", @"Lyrics"), @"", nil);
    // The row's text stack is its last arranged view, the gray line that stack's; updateNote writes the look's.
    _lyricsTip = (UILabel *)((UIStackView *)lyrics.arrangedSubviews.lastObject).arrangedSubviews.lastObject;
    BOOL liveActivity = NO;
    if (@available(iOS 17.0, *)) liveActivity = YES;
    UIStackView *airPods = cardRow(@"airpods.pro",
                                   liveActivity ? SGL(@"settings.onboarding.tips.airpods.title_live", @"AirPods gestures, Live Activity")
                                                : SGL(@"settings.onboarding.tips.airpods.title", @"AirPods gestures"),
                                   liveActivity ? SGL(@"settings.onboarding.tips.airpods.text_live", @"Nod twice or shake your head to control the music, with a chime, and see the song on the "
                                                                                                       @"lock screen. Works in either look.\nOutside Spotify & devices › AirPods gestures, Live Activity")
                                                : SGL(@"settings.onboarding.tips.airpods.text", @"Nod twice or shake your head to control the music, with a chime. Works in either look."
                                                                                                  @"\nOutside Spotify & devices › AirPods gestures"), nil);
    UIStackView *dj = cardRow(@"music.note.list", SGL(@"settings.main.dj.title", @"DJ"),
        SGL(@"settings.onboarding.tips.dj", @"Want to keep your playlist in order? Turn on Suggestions only in DJ, then tap Play next when you like a pick."), nil);
    UIStackView *mix = cardRow(@"waveform", SGL(@"settings.main.automix.title", @"AutoMix"),
        SGL(@"settings.onboarding.tips.blend", @"Turn on AutoMix to blend songs. Open the player’s ⋯ menu to set the transition for a pair of songs."), nil);
    for (UIStackView *row in @[dj, mix]) {
        UIImageView *icon = (UIImageView *)row.arrangedSubviews.firstObject;
        icon.image = row == dj ? SGMixDJBadge(YES, 20) : SGAutoMixMark(14);
        icon.backgroundColor = row == dj ? SGBrandUltraviolet() : UIColor.systemIndigoColor;
    }
    return tipsCard(@[dj, mix, split, lyrics, airPods]);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.85];

    _logo = [SGTourLogo new];
    // The name, set wide, beside the mark. The ball says the same word to VoiceOver, so the name stays out of its way.
    UILabel *wordmark = [UILabel new];
    wordmark.text = @"Spotifix";
    wordmark.font = SGBrandDisplayFont(34, UIFontTextStyleLargeTitle);
    wordmark.adjustsFontForContentSizeCategory = YES;
    wordmark.adjustsFontSizeToFitWidth = YES;
    wordmark.minimumScaleFactor = 0.6;
    wordmark.textColor = UIColor.whiteColor;
    wordmark.isAccessibilityElement = NO;
    [wordmark setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [wordmark setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    // The column stretches its children to its width; the mark keeps its size at the strip's leading end.
    UIStackView *strip = [[UIStackView alloc] initWithArrangedSubviews:@[_logo, wordmark]];
    strip.alignment = UIStackViewAlignmentCenter;
    strip.spacing = 10;

    BOOL glass = SGRedesignAvailable();
    UILabel *heading = [UILabel new];
    heading.text = SGL(@"settings.onboarding.look.heading", @"Pick your look.");
    // Under the name, which is the page's one large line.
    heading.font = tourFont(UIFontTextStyleTitle2, 22, UIFontWeightBold);
    heading.adjustsFontForContentSizeCategory = YES;
    heading.textColor = UIColor.whiteColor;
    heading.numberOfLines = 0;

    NSString *redesign = glass ? SGL(@"settings.onboarding.look.redesigned.subtitle", @"Spotifix's own look: a glass tab bar, a new player and a new lyrics view.")
                               : [NSString stringWithFormat:SGL(@"settings.onboarding.look.redesigned.untested", @"Spotifix's own look. Untested on iOS %@."), UIDevice.currentDevice.systemVersion];
    _redesigned = [[SGLookCard alloc] initWithSymbol:@"sparkles" title:SGL(@"settings.onboarding.look.redesigned", @"Redesigned") subtitle:redesign];
    _native = [[SGLookCard alloc] initWithSymbol:@"slider.horizontal.3" title:SGL(@"settings.onboarding.look.native", @"Native") subtitle:SGL(@"settings.onboarding.look.native.subtitle", @"Keeps Spotify's look and adds Spotifix's features to it.")];
    for (SGLookCard *card in @[_redesigned, _native]) [card addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
    // The first launch offers the redesign where it is at home; below iOS 26 it waits to be asked for.
    // The tour again from the Mod page shows the stored look.
    BOOL redesigned = SGFlag(SGKeyOnboardingSeen, NO) ? SGRedesignedUIStored() : glass;
    _redesigned.selected = redesigned;
    _native.selected = !redesigned;
    _note = [self noteView];

    // Spotify without its ads: one switch for Hide ads, Hide upsells and Spoof Premium. Off leaves each as it
    // is; the tour again shows on only while all three are. They are read at launch, so on ends in a restart.
    _ads = [UISwitch new];
    _ads.onTintColor = SGGreen();
    _ads.on = adFree();
    _adsCard = [[SGLookCard alloc] initWithSymbol:@"speaker.slash" title:SGL(@"settings.onboarding.ads.title", @"No ads")
                                         subtitle:SGL(@"settings.onboarding.ads.subtitle", @"No ads, no Premium upsells, and Premium spoofed.") accessory:_ads];
    [_adsCard addTarget:self action:@selector(toggleAds) forControlEvents:UIControlEventTouchUpInside];
    _adsCard.isAccessibilityElement = YES;
    _adsCard.accessibilityLabel = SGL(@"settings.onboarding.ads.title", @"No ads");
    _adsCard.accessibilityHint = SGL(@"settings.onboarding.ads.subtitle", @"No ads, no Premium upsells, and Premium spoofed.");
    _adsCard.accessibilityValue = _ads.on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    if (@available(iOS 17.0, *)) _adsCard.accessibilityTraits = UIAccessibilityTraitToggleButton;
    else _adsCard.accessibilityTraits = UIAccessibilityTraitButton;
    UILabel *adsText = [UILabel new];
    adsText.text = SGL(@"settings.onboarding.ads.note", @"Three switches of Premium, ads & privacy, applied at the restart; off leaves each as it is. Spoof Premium is "
                   @"untested and can end in a forced logout; a Premium account gains nothing from it. Offline, audio quality and "
                   @"sessions stay the server's.");
    UIStackView *adsNote = noteLine(SGSymbolView(@"info.circle.fill", 15, UIImageSymbolWeightSemibold, 22), adsText);
    adsNote.arrangedSubviews.firstObject.tintColor = SGGrey();
    adsNote.layoutMargins = UIEdgeInsetsMake(4, 4, 0, 4);
    adsNote.layoutMarginsRelativeArrangement = YES;

    _sponsor = [UISwitch new];
    _sponsor.onTintColor = SGGreen();
    _sponsor.on = SGHidden(SGKeySponsorBlock);
    NSString *sponsorTitle = SGL(@"settings.sponsorblock.title", @"SponsorBlock");
    NSString *sponsorHint = SGL(@"settings.onboarding.sponsorblock.subtitle", @"Skip listener-marked podcast segments. Undo plays the segment instead.");
    _sponsorCard = [[SGLookCard alloc] initWithSymbol:@"forward.end" title:sponsorTitle subtitle:sponsorHint accessory:_sponsor];
    [_sponsorCard addTarget:self action:@selector(toggleSponsor) forControlEvents:UIControlEventTouchUpInside];
    _sponsorCard.isAccessibilityElement = YES;
    _sponsorCard.accessibilityLabel = sponsorTitle;
    _sponsorCard.accessibilityHint = sponsorHint;
    _sponsorCard.accessibilityValue = _sponsor.on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    _sponsorCard.accessibilityTraits = _adsCard.accessibilityTraits;
    UILabel *sponsorText = [UILabel new];
    sponsorText.text = [NSString stringWithFormat:SGL(@"settings.onboarding.sponsorblock.note", @"Sends a five-digit episode hash prefix and selected categories to %@. Change the server and categories under Privacy, network & downloads › Premium, ads & privacy › SponsorBlock."), SGSponsorBlockServer()];
    UIStackView *sponsorNote = noteLine(SGSymbolView(@"info.circle.fill", 15, UIImageSymbolWeightSemibold, 22), sponsorText);
    sponsorNote.arrangedSubviews.firstObject.tintColor = SGGrey();

    UILabel *tipsHeading = [UILabel new];
    tipsHeading.text = SGL(@"settings.onboarding.tips.heading", @"Easy to miss");
    tipsHeading.font = tourFont(UIFontTextStyleHeadline, 17, UIFontWeightSemibold);
    tipsHeading.adjustsFontForContentSizeCategory = YES;
    tipsHeading.textColor = UIColor.whiteColor;
    tipsHeading.numberOfLines = 0;
    UIView *tips = [self tipsView];

    _column = [[UIStackView alloc] initWithArrangedSubviews:@[strip, heading, _redesigned, _native, _note, _adsCard, adsNote, _sponsorCard, sponsorNote, tipsHeading, tips]];
    UIStackView *column = _column;
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 12;
    [column setCustomSpacing:28 afterView:strip];
    [column setCustomSpacing:16 afterView:heading];
    [column setCustomSpacing:32 afterView:_note];
    [column setCustomSpacing:32 afterView:adsNote];
    [column setCustomSpacing:32 afterView:sponsorNote];
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [self updateNote];

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.showsVerticalScrollIndicator = NO;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:column];
    [self.view addSubview:scroll];

    _primary = SGOnboardingButton(SGL(@"settings.onboarding.start", @"Start listening"));
    [_primary addTarget:self action:@selector(finish) forControlEvents:UIControlEventTouchUpInside];
    UILabel *footer = [UILabel new];
    _footer = footer;
    footer.text = SGL(@"settings.onboarding.settings_hint", @"Hold Home to open Spotifix settings.");
    footer.textColor = SGGrey();
    footer.numberOfLines = 0;
    footer.textAlignment = NSTextAlignmentCenter;
    footer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_primary];
    [self.view addSubview:footer];

    // Inside the safe area on every side, so in landscape nothing goes under the sensor housing.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *frame = scroll.frameLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:_primary.topAnchor constant:-12],
        [column.topAnchor constraintEqualToAnchor:content.topAnchor constant:48],
        [column.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [column.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:kMargin],
        [column.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-kMargin],
        [column.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-2 * kMargin],
        [_logo.widthAnchor constraintEqualToConstant:kLogoSide],
        [_logo.heightAnchor constraintEqualToConstant:kLogoSide],
        [_primary.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:kMargin],
        [_primary.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-kMargin],
        [_primary.bottomAnchor constraintEqualToAnchor:footer.topAnchor constant:-12],
        [footer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:kMargin],
        [footer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-kMargin],
        [footer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8],
    ]];
    [self refresh];

    // The tour opens on the mark alone; the name and the page wait until it lands.
    _page = @[wordmark, heading, _redesigned, _native, _note, _adsCard, adsNote, _sponsorCard, sponsorNote, tipsHeading, tips, _primary, footer];
    [_logo prepare];
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    for (UIView *view in _page) {
        view.alpha = 0;
        if (!reduce) view.transform = CGAffineTransformMakeTranslation(0, 16);
    }
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_landed) return;
    _landed = YES;
    NSArray<UIView *> *page = _page;
    [_logo landThen:^{
        // A strong ease out, critically damped, 40 ms between the parts. Under Reduce Motion the page
        // only fades, as nothing was moved out of place.
        for (NSUInteger i = 0; i < page.count; i++) {
            UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:0.45 dampingRatio:1 animations:^{
                page[i].alpha = 1;
                page[i].transform = CGAffineTransformIdentity;
            }];
            [animator startAnimationAfterDelay:i * 0.04];
        }
    }];
}

- (void)picked:(SGLookCard *)card {
    _redesigned.selected = card == _redesigned;
    _native.selected = card == _native;
    [UIView animateWithDuration:0.25 animations:^{
        [self updateNote];
        self->_note.alpha = self->_note.hidden ? 0 : 1;
        [self.view layoutIfNeeded];
    }];
    [self refresh];
}

- (void)toggleAds {
    [_ads setOn:!_ads.on animated:YES];
    _adsCard.accessibilityValue = _ads.on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    [self refresh];
}

// The look and the ad switches are read at launch, so a choice that differs from the running one ends the
// tour in a restart.
- (BOOL)needsRestart {
    return _redesigned.selected != SGRedesignedUI() || (_ads.on && !adFree()) || _sponsor.on != SGHidden(SGKeySponsorBlock);
}

- (void)toggleSponsor {
    [_sponsor setOn:!_sponsor.on animated:YES];
    _sponsorCard.accessibilityValue = _sponsor.on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
    [self refresh];
}

// The button's title for the choices made, and the button's and the line's type for the text size.
- (void)refresh {
    UIButtonConfiguration *config = _primary.configuration;
    NSString *title = self.needsRestart ? SGL(@"settings.onboarding.restart", @"Restart Spotify") : SGL(@"settings.onboarding.start", @"Start listening");
    config.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightSemibold, kBarLargestTextSize)}];
    _primary.configuration = config;
    _footer.font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightRegular, kBarLargestTextSize);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self refresh];
}

// Below iOS 26 the note above the button has said what the redesign risks there, so picking it and
// going on is the warning accepted (SGSetRedesignedUI stores that).
- (void)finish {
    BOOL restart = self.needsRestart;
    SGSetEnabled(SGKeyOnboardingSeen, YES);
    SGSetRedesignedUI(_redesigned.selected);
    if (_ads.on) for (NSString *key in adKeys()) SGSetEnabled(key, YES);
    if (_sponsor.on != SGHidden(SGKeySponsorBlock)) SGSetEnabled(SGKeySponsorBlock, _sponsor.on);
    if (restart) {
        SGRestartSpotify();
        return;
    }
    [self dismissViewControllerAnimated:YES completion:^{ SGShowSigningFixIfPending(); }];
}

@end

#pragma mark - entry

static __weak SGOnboardingController *sg_tour;
static __weak UIViewController *sg_layoutChoice;

BOOL SGShowLayoutChoice(UIViewController *home) {
    if (!home.viewIfLoaded.window || home.presentedViewController || SGOnboardingShowing()) return NO;
    UIViewController *picker = SGLayoutChoicePage(YES);
    picker.modalPresentationStyle = UIModalPresentationOverFullScreen;
    picker.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    SGPresentDark(picker);
    sg_layoutChoice = picker;
    [home presentViewController:picker animated:YES completion:nil];
    return picker.presentingViewController != nil;
}

BOOL SGOnboardingShowing(void) {
    return sg_layoutChoice != nil || sg_tour != nil || SGWhatsNewShowing();
}

void SGShowOnboarding(void) {
    if (sg_tour) return;
    UIViewController *top = SGTopController();
    // Presenting from an alert lands nowhere; the tour waits for it to go.
    if (!top || [top isKindOfClass:UIAlertController.class]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGShowOnboarding(); });
        return;
    }
    SGOnboardingController *tour = [SGOnboardingController new];
    sg_tour = tour;
    [top presentViewController:tour animated:YES completion:nil];
}
