#import "RootHeader.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/MixDJ/MixDJ.h"

static const CGFloat kGap = 8;

#import "RootShortcutLayout.inc"
#import "RootShortcutTile.inc"
#import "RootShortcutEditor.inc"

typedef struct {
    CGRect word, sentence, mark, guide, edit;
    CGFloat gridY, height;
} SGRootHeaderFrames;

@implementation SGRootHeader {
    UIImageView *_mark;
    NSArray<SGRootShortcut *> *_buttons;
    UIButton *_guide, *_edit;
    SGShortcutLayout *_shortcuts;
    BOOL _redesigned;
    SGModRow *_guideRow;
    __weak UIViewController *_owner;
    NSString *_look;
    UILabel *_word, *_sentence;
    UILabel *_measure;          // never shown: measures the sentences the header is not showing
    BOOL _read;                 // the switches have been read once
    BOOL _djOn, _autoMixOn;
    // The height last measured, and what it was measured for: the page asks at every layout, a scroll's included.
    CGFloat _fitHeight, _fitWidth, _fitSide;
    UIFont *_fitFont;
    BOOL _fitRTL;
    SGRootHeaderFrames _frames;
}

- (instancetype)initWithLook:(NSString *)look shortcuts:(NSArray<SGModRow *> *)rows
                     catalog:(NSArray<SGModRow *> *)catalog guide:(SGModRow *)guide owner:(UIViewController *)owner {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _look = [look copy];
    _owner = owner;
    _mark = [UIImageView new];
    _mark.contentMode = UIViewContentModeScaleAspectFit;
    _mark.isAccessibilityElement = NO;
    _word = [UILabel new];
    _word.text = @"Spotifix";
    // One line at any size: on a narrow phone at the largest sizes the word is set smaller, never cut short.
    _word.adjustsFontSizeToFitWidth = YES;
    _word.minimumScaleFactor = 0.5;
    _word.baselineAdjustment = UIBaselineAdjustmentAlignBaselines;
    _sentence = [UILabel new];
    _sentence.numberOfLines = 0;
    _measure = [UILabel new];
    _measure.numberOfLines = 0;
    for (UIView *view in @[_mark, _word, _sentence]) [self addSubview:view];
    _word.isAccessibilityElement = YES;
    _word.accessibilityTraits = UIAccessibilityTraitStaticText | UIAccessibilityTraitHeader;
    _sentence.isAccessibilityElement = NO;
    _guideRow = guide;
    UIButtonConfiguration *config = [UIButtonConfiguration tintedButtonConfiguration];
    config.title = SGL(@"settings.guide.button", @"Guide");
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.image = [UIImage systemImageNamed:@"questionmark.circle"];
    config.imagePadding = 5;
    config.contentInsets = NSDirectionalEdgeInsetsMake(6, 11, 6, 11);
    _guide = [UIButton buttonWithConfiguration:config primaryAction:nil];
    _guide.isAccessibilityElement = YES;
    _guide.accessibilityLabel = guide.title;
    [_guide addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_guide];
    _edit = [UIButton buttonWithType:UIButtonTypeSystem];
    [_edit setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
    _edit.isAccessibilityElement = YES;
    _edit.accessibilityIdentifier = @"spotifix.shortcuts.edit";
    _edit.accessibilityLabel = SGL(@"settings.shortcuts.edit", @"Edit shortcuts");
    [_edit addTarget:self action:@selector(editShortcuts) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_edit];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(holdShortcuts:)];
    [self addGestureRecognizer:hold];
    _shortcuts = [[SGShortcutLayout alloc] initWithDefaults:rows catalog:catalog
        saved:[NSUserDefaults.standardUserDefaults objectForKey:SGKeyRootShortcuts]];
    [self rebuildShortcuts];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applyColors) name:SGPageThemeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(djChanged) name:SGMixDJChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(measureAgain) name:UIContentSizeCategoryDidChangeNotification object:nil];
    return self;
}

- (void)rebuildShortcuts {
    for (SGRootShortcut *button in _buttons) [button removeFromSuperview];
    NSMutableArray *buttons = [NSMutableArray array];
    for (SGShortcutItem *item in _shortcuts.visibleItems) {
        SGRootShortcut *button = [[SGRootShortcut alloc] initWithItem:item];
        [button addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addObject:button];
        [self addSubview:button];
    }
    _buttons = buttons.copy;
    _redesigned = SGRedesignedUIStored();
    _read = NO;
    [self applyColors];
    [self refresh];
    [self measureAgain];
}

- (void)holdShortcuts:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    CGPoint touch = [hold locationInView:self];
    if (touch.y < _frames.gridY || !_buttons.count) return;
    UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [generator impactOccurred];
    [self editShortcuts];
}

- (void)editShortcuts {
    UIViewController *owner = _owner;
    if (!owner || owner.presentedViewController) return;
    __weak typeof(self) weakSelf = self;
    SGShortcutEditor *editor = [[SGShortcutEditor alloc] initWithLayout:_shortcuts completion:^(SGShortcutLayout *updated) {
        SGRootHeader *header = weakSelf;
        if (!header) return;
        header->_shortcuts = updated;
        [header rebuildShortcuts];
        [header->_owner.viewIfLoaded setNeedsLayout];
    }];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:editor];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    if (SGPageColors) {
        nav.overrideUserInterfaceStyle = SGPageColors.style;
        if (@available(iOS 17.0, macCatalyst 17.0, *))
            nav.presentationController.traitOverrides.userInterfaceStyle = SGPageColors.style;
    }
    nav.view.tintColor = SGAccentText();
    [owner presentViewController:nav animated:YES completion:nil];
}


- (void)open:(UIControl *)sender {
    UIViewController *owner = _owner;
    if (!owner || owner.presentedViewController) return;
    SGModRow *row = sender == _guide ? _guideRow : ((SGRootShortcut *)sender).item.row;
    if (shortcutAvailable(row)) SGShowPage(owner, row.page());
}

- (void)applyColors {
    _word.textColor = SGPagePrimary();
    _sentence.textColor = SGGrey();
    _edit.tintColor = _guide.tintColor = SGAccentText();
    for (SGRootShortcut *button in _buttons) {
        button.backgroundColor = SGCardBackground();
        button.label.textColor = SGPagePrimary();
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// The DJ posts on the main queue; anything that ever posts from elsewhere is brought to it.
- (void)djChanged {
    if (NSThread.isMainThread) {
        [self refresh];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
}

#pragma mark - what it says

// Whole sentences, never phrases joined by a dot, and short enough for one line: "The DJ is on. AutoMix is off."
// The full DJ description is available in Audio & playback.
static NSString *statusSentence(BOOL djOn, BOOL autoMixOn) {
    if (djOn && autoMixOn) return SGL(@"settings.root.status.both_on", @"The DJ and AutoMix are on.");
    if (!djOn && !autoMixOn) return SGL(@"settings.root.status.both_off", @"The DJ and AutoMix are off.");
    NSString *dj = djOn ? SGL(@"settings.root.status.dj_on", @"The DJ is on.") : SGL(@"settings.root.status.dj_off", @"The DJ is off.");
    NSString *autoMix = autoMixOn ? SGL(@"settings.root.status.automix_on", @"AutoMix is on.") : SGL(@"settings.root.status.automix_off", @"AutoMix is off.");
    return [NSString stringWithFormat:@"%@ %@", dj, autoMix];
}

- (void)refresh {
    if (_redesigned != SGRedesignedUIStored()) {
        [self rebuildShortcuts];
        return;
    }
    BOOL djOn = SGMixDJOn(), autoMixOn = SGFlag(SGKeyAutoMix, NO);
    if (_read && djOn == _djOn && autoMixOn == _autoMixOn) return;
    UIImage *image = SGBrandStatusMark(djOn, autoMixOn);
    if (_read && self.window && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView transitionWithView:_mark duration:0.22
            options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState
            animations:^{ self->_mark.image = image; } completion:nil];
    } else _mark.image = image;
    _read = YES;
    _djOn = djOn;
    _autoMixOn = autoMixOn;
    for (SGRootShortcut *button in _buttons) {
        NSString *identifier = button.item.row.searchIdentifier;
        BOOL dj = [identifier isEqualToString:@"page.dj"];
        if (!dj && ![identifier isEqualToString:@"page.automix"]) continue;
        BOOL on = dj ? djOn : autoMixOn;
        button.accessibilityValue = on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        button.layer.borderWidth = on ? 1.5 : 0;
        button.layer.borderColor = button.item.row.tint.CGColor;
    }
    if (_look) {
        _word.accessibilityValue = statusSentence(djOn, autoMixOn);
        if (_sentence.text) return;
    }
    _sentence.text = _look ?: statusSentence(djOn, autoMixOn);
    _word.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", _word.text, _sentence.text];
    _fitHeight = 0;
    [self setNeedsLayout];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self refresh];
}

#pragma mark - layout

// The table the header heads, for its side margin and to have it measured again.
- (UITableView *)table {
    for (UIView *view = self.superview; view; view = view.superview) {
        if ([view isKindOfClass:UITableView.class]) return (UITableView *)view;
    }
    return nil;
}

// Align the wordmark and status mark with the cards below.
- (CGFloat)side {
    UITableView *table = [self table];
    return table ? MAX(16, table.layoutMargins.left) : 16;
}

// The height of the tallest of the four sentences at this width, in the sentence's font. The header keeps room for
// it whichever one it shows, so its height depends on the width and the text size alone: a switch flipped while the
// page is scrolled changes the words and never moves the rows under them.
- (CGFloat)tallestSentenceAt:(CGFloat)width {
    _measure.font = _sentence.font;
    CGFloat tallest = 0;
    for (int state = 0; state < 4; state++) {
        _measure.text = statusSentence((state & 1) != 0, (state & 2) != 0);
        tallest = MAX(tallest, ceil([_measure sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height));
    }
    return tallest;
}

// Fit translated labels before choosing the grid. At accessibility sizes the
// same buttons become full-width rows, retaining their order and focus.
- (SGRootHeaderFrames)framesAt:(CGFloat)width side:(CGFloat)side {
    _word.font = SGBrandDisplayFont(23, UIFontTextStyleTitle2);
    _sentence.font = SGTitleFont();
    CGFloat full = MAX(1, width - 2 * side);
    CGFloat titleH = ceil(_word.font.lineHeight);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL large = SGAccessibilityTextSize();
    CGSize guide = [_guide sizeThatFits:CGSizeMake(full, CGFLOAT_MAX)];
    guide.width = MIN(full, MAX(44, ceil(guide.width)));
    guide.height = MAX(44, ceil(guide.height));
    CGFloat controlsWidth = guide.width + 44;
    BOOL separate = large || full < controlsWidth + 162;
    CGFloat mark = MIN(34, full * .16);
    CGFloat titleW = MAX(1, full - mark - 9 - (separate ? 0 : controlsWidth + 6));
    CGFloat textX = rtl ? width - side - mark - 9 - titleW : side + mark + 9;
    CGFloat lineW = separate ? full : titleW;
    CGFloat lineH = _look ? ceil([_sentence sizeThatFits:CGSizeMake(lineW, CGFLOAT_MAX)].height) : [self tallestSentenceAt:lineW];
    CGFloat first = MAX(titleH, separate ? mark : 0);
    CGFloat headline = first + 2 + lineH;
    CGFloat height = separate ? headline : MAX(guide.height, headline);
    CGFloat y = 5 + floor((height - headline) / 2);
    _word.textAlignment = _sentence.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    SGRootHeaderFrames f;
    f.mark = CGRectMake(rtl ? width - side - mark : side, 5 + floor(((separate ? first : height) - mark) / 2), mark, mark);
    f.word = CGRectMake(textX, y, titleW, first);
    f.sentence = CGRectMake(separate ? side : textX, y + first + 2, lineW, lineH);
    CGFloat controlsY = separate ? 11 + height : 5 + floor((height - guide.height) / 2);
    f.edit = CGRectMake(rtl ? side : width - side - 44, controlsY + (guide.height - 44) / 2, 44, 44);
    CGFloat guideW = separate ? full - 44 : guide.width;
    f.guide = CGRectMake(rtl ? side + 44 : width - side - 44 - guideW, controlsY, guideW, guide.height);
    CGFloat base = separate ? CGRectGetMaxY(f.guide) : 5 + height;
    f.gridY = base + 12;
    SGShortcutMetrics grid = placeShortcuts(_buttons, _shortcuts.columns, full, CGPointMake(side, f.gridY), rtl);
    f.height = _buttons.count ? f.gridY + grid.height : base;
    return f;
}

// What the header says or the size of its text changed: the page measures it at its next layout.
- (void)measureAgain {
    _fitHeight = 0;
    [self setNeedsLayout];
    [[self table] setNeedsLayout];
}

- (void)measureWidth:(CGFloat)width {
    UIFont *font = SGTitleFont();   // made again at another text size, and once Spotify's typeface is there
    CGFloat side = [self side];
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (_fitHeight <= 0 || _fitWidth != width || _fitSide != side || ![_fitFont isEqual:font] || _fitRTL != rtl) {
        _frames = [self framesAt:width side:side];
        _fitHeight = _frames.height;
        _fitWidth = width;
        _fitSide = side;
        _fitFont = font;
        _fitRTL = rtl;
    }
}

- (CGSize)sizeThatFits:(CGSize)size {
    [self measureWidth:size.width];
    return CGSizeMake(size.width, _fitHeight);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self measureWidth:self.bounds.size.width];
    _word.frame = _frames.word;
    _sentence.frame = _frames.sentence;
    _mark.frame = _frames.mark;
    _guide.frame = _frames.guide;
    _edit.frame = _frames.edit;
    for (SGRootShortcut *button in _buttons) {
        if (!CGRectEqualToRect(button.frame, button.placement)) button.frame = button.placement;
        if (button.semanticContentAttribute != self.semanticContentAttribute)
            button.semanticContentAttribute = self.semanticContentAttribute;
    }
}

@end
