#import "RootHeader.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/MixDJ/MixDJ.h"

static const CGFloat kTop = 10, kBottom = 8;

typedef struct {
    CGRect word, sentence, mark;
    CGFloat height;
} SGRootHeaderFrames;

@implementation SGRootHeader {
    UIImageView *_mark;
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

- (instancetype)initWithLook:(NSString *)look {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _look = [look copy];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _mark = [UIImageView new];
    _mark.contentMode = UIViewContentModeScaleAspectFit;
    _mark.isAccessibilityElement = NO;
    _word = [UILabel new];
    _word.text = @"Spotifix";
    _word.textColor = UIColor.whiteColor;
    // One line at any size: on a narrow phone at the largest sizes the word is set smaller, never cut short.
    _word.adjustsFontSizeToFitWidth = YES;
    _word.minimumScaleFactor = 0.5;
    _word.baselineAdjustment = UIBaselineAdjustmentAlignBaselines;
    _sentence = [UILabel new];
    _sentence.textColor = SGQuietText();
    _sentence.numberOfLines = 0;
    _measure = [UILabel new];
    _measure.numberOfLines = 0;
    for (UIView *view in @[_mark, _word, _sentence]) [self addSubview:view];
    // VoiceOver reads the playback state carried by the two halves of the mark.
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText | UIAccessibilityTraitHeader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(djChanged) name:SGMixDJChangedNotification object:nil];
    [self refresh];
    return self;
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
// The vibe is not named here: it is the DJ row's value below, and a sentence that grew by its name wrapped.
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
    BOOL live = djOn || autoMixOn;
    UIImage *image = SGBrandStatusMark(djOn, autoMixOn);
    if (_read && self.window && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView transitionWithView:_mark duration:0.22
            options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState
            animations:^{ self->_mark.image = image; } completion:nil];
    } else _mark.image = image;
    _read = YES;
    _djOn = djOn;
    _autoMixOn = autoMixOn;
    if (_look) {
        self.accessibilityValue = statusSentence(djOn, autoMixOn);
        if (_sentence.text) return;
    }
    _sentence.textColor = _look || live ? SGBrandMirror() : SGQuietText();
    _sentence.text = _look ?: statusSentence(djOn, autoMixOn);
    self.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", _word.text, _sentence.text];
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

// At larger text sizes let the status run under the mark, across the whole width.
- (SGRootHeaderFrames)framesAt:(CGFloat)width side:(CGFloat)side {
    _word.font = SGBrandDisplayFont(34, UIFontTextStyleLargeTitle);
    _sentence.font = SGStatusFont();
    CGFloat full = MAX(1, width - 2 * side);
    CGFloat titleH = ceil(_word.font.lineHeight);
    BOOL stacked = SGAccessibilityTextSize() || titleH > 49 || full < 310;
    CGFloat mark = MIN(full * 0.2, stacked ? MAX(36, titleH) : 64);
    CGFloat titleW = MAX(1, full - mark - 14);
    CGFloat lineW = stacked ? full : titleW;
    CGFloat sentenceH = ceil([_sentence sizeThatFits:CGSizeMake(lineW, CGFLOAT_MAX)].height);
    CGFloat lineH = _look ? sentenceH : [self tallestSentenceAt:lineW];
    CGFloat statusY = kTop + (stacked ? MAX(titleH, mark) + 6 : titleH + 4);
    CGFloat height = MAX(statusY + lineH, kTop + mark);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _word.textAlignment = _sentence.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    SGRootHeaderFrames frames;
    frames.word = CGRectMake(rtl ? width - side - titleW : side, kTop, titleW, titleH);
    frames.mark = CGRectMake(rtl ? side : width - side - mark,
        stacked ? kTop : kTop + floor((height - kTop - mark) / 2), mark, mark);
    frames.sentence = CGRectMake(rtl ? width - side - lineW : side, statusY, lineW, sentenceH);
    frames.height = height + kBottom;
    return frames;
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
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (![previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) [self measureAgain];
}

@end
