#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "Onboarding.h"
#import "App/About/About.h"

// This build's section of CHANGELOG.md, written by scripts/whats-new.sh when tweak/Makefile runs.
#if __has_include("SGWhatsNewNotes.h")
#import "SGWhatsNewNotes.h"
#else
static NSString *const SGWhatsNewNotes = @"";
#endif

NSArray<SGUpdateChange *> *SGWhatsNewChanges(void) {
    static NSArray<SGUpdateChange *> *changes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ changes = SGUpdateChangesIn(SGWhatsNewNotes); });
    return changes;
}

// Use a single tile per section, matching the Settings directory.
static NSString *symbolFor(NSString *kind) {
    NSDictionary<NSString *, NSString *> *symbols = @{
        @"Features": @"sparkles",
        @"Fixes": @"wrench.and.screwdriver",
        @"Performance": @"gauge.with.dots.needle.67percent",
        @"Reverts": @"arrow.uturn.backward",
    };
    return symbols[kind] ?: @"circle.fill";
}

static NSString *titleFor(NSString *kind) {
    NSDictionary<NSString *, NSString *> *titles = @{
        @"Features": SGL(@"settings.whatsnew.kind.features", @"Features"),
        @"Fixes": SGL(@"settings.whatsnew.kind.fixes", @"Fixes"),
        @"Performance": SGL(@"settings.whatsnew.kind.performance", @"Performance"),
        @"Reverts": SGL(@"settings.whatsnew.kind.reverts", @"Reverts"),
    };
    return titles[kind] ?: kind;
}

static UILabel *label(NSString *text, UIFontTextStyle style, UIFontWeight weight, UIColor *color) {
    UILabel *view = [UILabel new];
    view.text = text;
    UITraitCollection *large = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryLarge];
    UIFont *font = [UIFont systemFontOfSize:[UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:large].pointSize weight:weight];
    view.font = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:font];
    view.adjustsFontForContentSizeCategory = YES;
    view.textColor = color;
    view.numberOfLines = 0;
    return view;
}

#pragma mark - the sheet

// A page sheet with a pinned Done button. Long notes scroll within a readable column even on iPad.
@interface SGWhatsNewController : UIViewController
@end

@implementation SGWhatsNewController

- (instancetype)init {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    self.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(self);
    self.sheetPresentationController.prefersGrabberVisible = YES;
    return self;
}

- (UIView *)headingFor:(NSString *)kind {
    UIColor *tint = [kind isEqualToString:@"Fixes"] ? UIColor.systemTealColor
        : [kind isEqualToString:@"Performance"] ? UIColor.systemOrangeColor : SGBrandUltraviolet();
    UIImageView *icon = [[UIImageView alloc] initWithImage:SGTileImageTinted(symbolFor(kind), tint)];
    icon.isAccessibilityElement = NO;
    UILabel *heading = label(titleFor(kind), UIFontTextStyleTitle3, UIFontWeightSemibold, UIColor.whiteColor);
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    [heading setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, heading]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    [NSLayoutConstraint activateConstraints:@[[icon.widthAnchor constraintEqualToConstant:SGTileSide],
                                            [icon.heightAnchor constraintEqualToConstant:SGTileSide]]];
    return row;
}

- (UIView *)rowFor:(SGUpdateChange *)change {
    // Commit titles start in lower case; a sentence on a sheet does not.
    NSString *line = change.text ?: @"";
    if (line.length) {
        NSRange first = [line rangeOfComposedCharacterSequenceAtIndex:0];
        line = [[line substringWithRange:first].uppercaseString stringByAppendingString:[line substringFromIndex:NSMaxRange(first)]];
    }
    UILabel *dot = label(@"•", UIFontTextStyleBody, UIFontWeightBold, UIColor.secondaryLabelColor);
    dot.isAccessibilityElement = NO;
    // Two wrapping labels can split a horizontal stack evenly. Let only
    // the note wrap and keep the marker at its Dynamic Type glyph width.
    dot.numberOfLines = 1;
    [dot setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [dot setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UILabel *text = label(line, UIFontTextStyleBody, UIFontWeightRegular, UIColor.whiteColor);
    [text setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[dot, text]];
    row.alignment = UIStackViewAlignmentFirstBaseline;
    row.spacing = 10;
    return row;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // iOS 26 gives a sheet its own material; before it the sheet takes the mod's page color.
    if (@available(iOS 26.0, *)) {} else self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UILabel *title = label(SGL(@"settings.whatsnew.title", @"What's new in Spotifix"), UIFontTextStyleLargeTitle, UIFontWeightBold, UIColor.whiteColor);
    // The sheet's title carries the name, so it is set wide (Core/SGBrand.h); it grows with the text size as before.
    title.font = SGBrandDisplayFont(28, UIFontTextStyleLargeTitle);
    title.textAlignment = NSTextAlignmentCenter;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    UILabel *version = label([NSString stringWithFormat:SGL(@"settings.whatsnew.version", @"Version %s"), SG_VERSION], UIFontTextStyleSubheadline, UIFontWeightRegular, UIColor.secondaryLabelColor);
    version.textAlignment = NSTextAlignmentCenter;

    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[title, version]];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 6;
    [column setCustomSpacing:32 afterView:version];
    NSString *kind = nil;
    for (SGUpdateChange *change in SGWhatsNewChanges()) {
        if (![change.kind isEqualToString:kind]) {
            kind = change.kind;
            UIView *heading = [self headingFor:kind];
            if (column.arrangedSubviews.count > 2) [column setCustomSpacing:28 afterView:column.arrangedSubviews.lastObject];
            [column addArrangedSubview:heading];
            [column setCustomSpacing:14 afterView:heading];
        }
        UIView *row = [self rowFor:change];
        [column addArrangedSubview:row];
        [column setCustomSpacing:16 afterView:row];
    }
    column.translatesAutoresizingMaskIntoConstraints = NO;

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.clipsToBounds = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:column];
    [self.view addSubview:scroll];

    UIButton *done = SGOnboardingButton(SGL(@"common.done", @"Done"));
    __weak typeof(self) weakSelf = self;
    [done addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    }] forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:done];

    const CGFloat margin = 24;
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *frame = scroll.frameLayoutGuide, *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *width = [column.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-2 * margin];
    width.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:done.topAnchor constant:-16],
        [column.topAnchor constraintEqualToAnchor:content.topAnchor constant:40],
        [column.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [content.widthAnchor constraintEqualToAnchor:frame.widthAnchor],
        [column.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        width, [column.widthAnchor constraintLessThanOrEqualToConstant:560],
        [done.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [done.widthAnchor constraintEqualToAnchor:column.widthAnchor],
        [done.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-16],
    ]];
}

// Done and a swipe down both end here; the signing sheet waits for whatever held the screen.
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed) SGShowSigningFixIfPending();
}

@end

#pragma mark - entry

static __weak SGWhatsNewController *sg_sheet;

BOOL SGWhatsNewShowing(void) {
    return sg_sheet != nil;
}

void SGShowWhatsNew(void) {
    if (sg_sheet || !SGWhatsNewChanges().count) return;
    UIViewController *top = SGTopController();
    // Presenting from an alert lands nowhere; the sheet waits for it to go.
    if (!top || [top isKindOfClass:UIAlertController.class]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGShowWhatsNew(); });
        return;
    }
    SGWhatsNewController *sheet = [SGWhatsNewController new];
    sg_sheet = sheet;
    [top presentViewController:sheet animated:YES completion:nil];
}
