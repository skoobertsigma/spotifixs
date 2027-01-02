#import "RootHeader.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/MixDJ/MixDJ.h"

static const CGFloat kGap = 8;

typedef struct {
    CGRect word, sentence, mark, guide;
    CGFloat gridY, cellWidth, cellHeight, height;
    NSUInteger columns;
} SGRootHeaderFrames;

// One accessible control per destination. The icon matches the canonical row.
@interface SGRootShortcut : UIControl
@property (nonatomic, readonly) SGModRow *row;
@property (nonatomic, readonly) UILabel *label;
- (instancetype)initWithRow:(SGModRow *)row;
@end

@implementation SGRootShortcut {
    UIImageView *_icon;
}

- (instancetype)initWithRow:(SGModRow *)row {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _row = row;
    _icon = [[UIImageView alloc] initWithImage:row.tileGlyph ? SGTileImageWithGlyph(row.tileGlyph, row.tint)
                                                             : SGTileImageTinted(row.symbol, row.tint)];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _label = [UILabel new];
    _label.text = row.title;
    _label.numberOfLines = 0;
    [self addSubview:_icon];
    [self addSubview:_label];
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.cornerRadius = 15;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = row.title;
    self.accessibilityIdentifier = row.searchIdentifier;
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? .62 : 1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    if (SGAccessibilityTextSize()) {
        BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        _icon.frame = CGRectMake(rtl ? width - 40 : 12, floor((height - 28) / 2), 28, 28);
        _label.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
        _label.frame = CGRectMake(rtl ? 12 : 52, 0, MAX(1, width - 64), height);
    } else {
        _icon.frame = CGRectMake(floor((width - 26) / 2), 10, 26, 26);
        _label.textAlignment = NSTextAlignmentCenter;
        _label.frame = CGRectMake(5, 40, MAX(1, width - 10), height - 48);
    }
}
@end

@implementation SGRootHeader {
    UIImageView *_mark;
    NSArray<SGRootShortcut *> *_buttons;
    UIButton *_guide;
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
                       guide:(SGModRow *)guide owner:(UIViewController *)owner {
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
    NSMutableArray *buttons = [NSMutableArray arrayWithCapacity:rows.count];
    for (SGModRow *row in rows) {
        SGRootShortcut *button = [[SGRootShortcut alloc] initWithRow:row];
        [button addTarget:self action:@selector(open:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addObject:button];
        [self addSubview:button];
    }
    _buttons = buttons.copy;
    [self applyColors];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applyColors) name:SGPageThemeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(djChanged) name:SGMixDJChangedNotification object:nil];
    [self refresh];
    return self;
}

- (void)open:(UIControl *)sender {
    UIViewController *owner = _owner;
    if (!owner || owner.presentedViewController) return;
    SGModRow *row = sender == _guide ? _guideRow : ((SGRootShortcut *)sender).row;
    if (row.page && (!row.visible || row.visible())) SGShowPage(owner, row.page());
}

- (void)applyColors {
    _word.textColor = SGPagePrimary();
    _sentence.textColor = SGGrey();
    _guide.tintColor = SGAccentText();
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
        NSString *identifier = button.row.searchIdentifier;
        BOOL dj = [identifier isEqualToString:@"page.dj"];
        if (!dj && ![identifier isEqualToString:@"page.automix"]) continue;
        BOOL on = dj ? djOn : autoMixOn;
        button.accessibilityValue = on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        button.layer.borderWidth = on ? 1.5 : 0;
        button.layer.borderColor = button.row.tint.CGColor;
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
    BOOL separate = large || full < guide.width + 174;
    CGFloat mark = MIN(34, full * .16);
    CGFloat titleW = MAX(1, full - mark - 9 - (separate ? 0 : guide.width + 6));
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
    f.guide = separate ? CGRectMake(side, 11 + height, full, guide.height)
                       : CGRectMake(rtl ? side : width - side - guide.width, 5 + floor((height - guide.height) / 2), guide.width, guide.height);
    f.gridY = (separate ? CGRectGetMaxY(f.guide) : 5 + height) + 10;
    UIFont *font = SGSectionHeaderFont();
    f.columns = large ? 1 : full >= 320 && font.pointSize <= 17 ? 3 : 2;
    f.cellWidth = (full - (f.columns - 1) * kGap) / f.columns;
    CGFloat textHeight = 0;
    for (SGRootShortcut *button in _buttons) {
        button.label.font = font;
        CGFloat available = MAX(1, f.cellWidth - (large ? 64 : 10));
        textHeight = MAX(textHeight, ceil([button.label sizeThatFits:CGSizeMake(available, CGFLOAT_MAX)].height));
        [button setNeedsLayout];
    }
    f.cellHeight = large ? MAX(48, textHeight + 20) : textHeight + 48;
    NSUInteger lines = (_buttons.count + f.columns - 1) / f.columns;
    f.height = f.gridY + lines * (f.cellHeight + kGap) - kGap;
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
    NSUInteger i = 0;
    for (SGRootShortcut *button in _buttons) {
        NSUInteger col = i % _frames.columns;
        if (_fitRTL) col = _frames.columns - 1 - col;
        button.frame = CGRectMake(_fitSide + col * (_frames.cellWidth + kGap),
            _frames.gridY + (i / _frames.columns) * (_frames.cellHeight + kGap), _frames.cellWidth, _frames.cellHeight);
        i++;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self measureAgain];
}

@end
