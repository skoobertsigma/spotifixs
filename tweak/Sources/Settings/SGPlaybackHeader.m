#import "SGPlaybackHeader.h"
#import "Core/SGBrand.h"
#import "SGPageStyle.h"

@interface SGPlaybackHeader ()
@property (nonatomic, strong) UIImageView *mark;
@property (nonatomic, strong) UILabel *name, *line;
@property (nonatomic) CGFloat inset;   // the page's side margin
@property (nonatomic) BOOL on;
@property (nonatomic, copy) UIImage *(^image)(BOOL, CGFloat);
@property (nonatomic, copy) BOOL (^enabled)(void);
- (CGFloat)heightForWidth:(CGFloat)width;
@end

static const CGFloat kHeroMark = 52, kHeroTop = 14, kHeroGap = 14, kHeroUnder = 10, kHeroBottom = 12;

@implementation SGPlaybackHeader {
    // The height last measured, and what it was measured for (heightForWidth:).
    CGFloat _fitHeight, _fitWidth, _fitInset;
    UIFont *_fitFont;
    UIContentSizeCategory _fitCategory;
}

- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail
                         mark:(UIImage *(^)(BOOL, CGFloat))mark
                      enabled:(BOOL (^)(void))enabled {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.preservesSuperviewLayoutMargins = YES;
    _inset = 16;
    _image = [mark copy];
    _enabled = [enabled copy];
    _on = enabled();
    _mark = [[UIImageView alloc] initWithImage:mark(_on, kHeroMark)];
    [self addSubview:_mark];

    _name = [UILabel new];
    _name.text = title;
    _name.textColor = UIColor.whiteColor;
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumScaleFactor = 0.6;
    [self addSubview:_name];

    _line = [UILabel new];
    _line.numberOfLines = 0;
    _line.textColor = SGQuietText();
    _line.text = detail;
    [self addSubview:_line];
    [self readFonts];

    // Read as one thing: the name, then what it does. The switch under it says whether it is on.
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitHeader;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", _name.text, _line.text];
    return self;
}

// The name in the wide face, the sentence in the page's own (Spotify's, or the app font picked) at the status size.
// Both grow with the text size, so they are read again at each layout and set only when they changed.
- (void)readFonts {
    UIFont *name = SGBrandDisplayFont(26, UIFontTextStyleTitle2), *line = SGStatusFont();
    if (![self.name.font isEqual:name]) self.name.font = name;
    if (![self.line.font isEqual:line]) self.line.font = line;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self refresh];
}

- (void)refresh {
    BOOL on = self.enabled();
    if (self.on == on) return;
    self.on = on;
    void (^update)(void) = ^{
        self.mark.image = self.image(on, kHeroMark);
    };
    if (!self.window || UIAccessibilityIsReduceMotionEnabled()) update();
    else [UIView transitionWithView:self.mark duration:0.2
                            options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState
                         animations:update completion:nil];
}

- (CGSize)sizeThatFits:(CGSize)size {
    self.inset = MAX(16, self.layoutMargins.left);
    return CGSizeMake(size.width, [self heightForWidth:size.width]);
}

// The mark and the name beside it on one row, the sentence under both across the page's width. Returns the height;
// with `apply`, also puts the views there (mirrored in a right-to-left layout).
- (CGFloat)layOutAtWidth:(CGFloat)width apply:(BOOL)apply {
    [self readFonts];
    CGFloat inset = MAX(self.inset, 16), room = MAX(width - 2 * inset, 120);
    CGSize mark = self.mark.image ? self.mark.image.size : CGSizeZero;
    CGFloat nameX = inset + (mark.width > 0 ? mark.width + kHeroGap : 0);
    CGFloat nameRoom = MAX(inset + room - nameX, 60);
    CGSize name = [self.name sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGFloat row = MAX(kHeroMark, ceil(name.height));
    CGFloat lineHeight = ceil([self.line sizeThatFits:CGSizeMake(room, CGFLOAT_MAX)].height);
    CGFloat height = kHeroTop + row + kHeroUnder + lineHeight + kHeroBottom;
    if (!apply) return height;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect (^placed)(CGFloat, CGFloat, CGFloat, CGFloat) = ^CGRect(CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
        return CGRectMake(rtl ? width - x - w : x, y, w, h);
    };
    self.mark.frame = placed(inset, kHeroTop + (row - mark.height) / 2, mark.width, mark.height);
    self.name.frame = placed(nameX, kHeroTop, MIN(ceil(name.width), nameRoom), row);
    self.line.frame = placed(inset, kHeroTop + row + kHeroUnder, room, lineHeight);
    return height;
}

// Asked at every layout pass of the page, a scrolling frame included, so measured only when what it depends on
// changed: the width, the side margin, the text size, or the page's face (made again once Spotify's typeface is there).
- (CGFloat)heightForWidth:(CGFloat)width {
    UIFont *font = SGStatusFont();
    UIContentSizeCategory category = UIApplication.sharedApplication.preferredContentSizeCategory;
    if (_fitHeight <= 0 || _fitWidth != width || _fitInset != self.inset || _fitFont != font || ![_fitCategory isEqualToString:category]) {
        _fitHeight = [self layOutAtWidth:width apply:NO];
        _fitWidth = width;
        _fitInset = self.inset;
        _fitFont = font;
        _fitCategory = [category copy];
    }
    return _fitHeight;
}

- (void)setInset:(CGFloat)inset {
    if (fabs(_inset - inset) < 0.5) return;
    _inset = inset;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self layOutAtWidth:self.bounds.size.width apply:YES];
}

// A new text size with the page open: the header is laid out again, and the page measures it again at its next layout.
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) return;
    [self setNeedsLayout];
    [self.superview setNeedsLayout];
}

@end
