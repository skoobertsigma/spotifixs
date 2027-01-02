// Studio.h says what this is.
#import <QuartzCore/QuartzCore.h>
#import "Core/SGCore.h"
#import "Core/SGAccentWash.h"
#import "Core/SGBrand.h"
#import "Core/SGPowerMode.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Native/Appearance/Appearance.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Player/PlayerTransport.h"
#import "Shared/AppIcon/AppIcon.h"
#import "Studio.h"

#pragma mark - the accent

typedef struct {
    const char *name;    // shown beside the swatches while it is the one picked
    const char *spoken;  // what VoiceOver calls the swatch: the name with its color, where the name alone does not say it
    NSInteger rgb;       // -1 is Spotify's own green, kept as it is
} SGStudioAccent;

// Spotifix's violet leads: it is the accent the redesign starts with (SGRDefaultAccent).
static const SGStudioAccent kAccents[] = {
    {"Spotifix", "Spotifix violet", SGRDefaultAccent},
    {"Spotify", "Spotify green", -1},
    {"Burgundy", "Burgundy", SGRBurgundyAccent},
    {"Lime", "Lime green", 0x37F200},
    {"Apple Music", "Apple Music red", SGAppleMusicRed},
    {"Ocean", "Ocean blue", 0x3AA0FF},
    {"Aqua", "Aqua", 0x2EE6D6},
    {"Sunset", "Sunset orange", 0xFF8A3D},
    {"Rose", "Rose pink", 0xFF5C8A},
    {"Gold", "Gold", 0xFFC94A},
    {"Ice", "Ice blue", 0xBFE3FF},
};
static const NSInteger kAccentCount = sizeof(kAccents) / sizeof(kAccents[0]);

static BOOL redesign(void) { return SGRedesignedUIStored(); }
static NSString *accentKey(void) { return redesign() ? SGRKeyAccent : SGKeyAccent; }
static NSString *customKey(void) { return redesign() ? SGRKeyAccentCustom : SGKeyAccentCustom; }

// What is stored for the stored look, -1 for Spotify's green: the redesign's own colour while nothing is.
static NSInteger storedAccent(void) {
    NSInteger rgb = SGInt(accentKey(), redesign() ? SGRDefaultAccent : -1);
    return rgb < 0 || rgb > 0xFFFFFF ? -1 : rgb;
}

static NSInteger shownRGB(void) {
    NSInteger rgb = storedAccent();
    return rgb < 0 ? SGSpotifyGreen : rgb;
}

static NSInteger presetForRGB(NSInteger rgb) {
    for (NSInteger i = 0; i < kAccentCount; i++) if (kAccents[i].rgb == rgb) return i;
    return -1;
}

static NSInteger presetIndex(void) { return presetForRGB(storedAccent()); }

static NSInteger customRGB(void) {
    NSInteger rgb = SGInt(customKey(), -1);
    return rgb < 0 || rgb > 0xFFFFFF ? -1 : rgb;
}

// A custom colour is put aside before a preset takes its place, so Custom brings it back, as the old menu did.
static void storeAccent(NSInteger rgb, BOOL custom) {
    if (presetIndex() < 0 && storedAccent() >= 0) SGSetInt(customKey(), storedAccent());
    // A deliberate choice of the Burgundy palette should not be hidden by a temporary cover accent.
    if (redesign() && rgb == SGRBurgundyAccent && SGFlag(SGRKeyAccentAuto, NO)) SGSetEnabled(SGRKeyAccentAuto, NO);
    SGSetInt(accentKey(), rgb);
    if (custom) SGSetInt(customKey(), rgb);
    SGRefreshAccentWash();
}

static UIColor *inkOn(UIColor *color) {
    return SGColorReadsOn(UIColor.blackColor, color, 4.5) ? UIColor.blackColor : UIColor.whiteColor;
}

static BOOL studioMotion(void) { return !UIAccessibilityIsReduceMotionEnabled() && !SGOptimizedModeActive(); }

// SGColorRGB preserves the original components, but both looks also recolour green
// layer backgrounds. Render the sample once and let its view clip it to shape.
static UIImage *colorSample(UIColor *color) {
    if (!color) return nil;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)];
    UIImage *sample = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetFillColorWithColor(context.CGContext, color.CGColor);
        CGContextFillRect(context.CGContext, CGRectMake(0, 0, 1, 1));
    }];
    return [sample imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static void tick(void) {
    UISelectionFeedbackGenerator *feedback = [UISelectionFeedbackGenerator new];
    [feedback selectionChanged];
}

static UIImage *symbol(NSString *name, CGFloat size, UIImageSymbolWeight weight) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}

// What a row of swatches or icons is, over its leading end: sentence case, in the face and color of the headers of
// the sections under it (Settings/SGPageStyle.h). The header is laid out at fixed sizes, so the font stops at 15pt.
static UILabel *caption(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGCappedFont(SGSectionHeaderFont(), 15);
    label.textColor = SGQuietText();
    return label;
}

#pragma mark - a swatch

@interface SGStudioSwatch : UIControl
@property (nonatomic) NSInteger index;   // into kAccents, or -1 for Custom
@property (nonatomic, strong) UIColor *color;
@property (nonatomic) BOOL chosen;
- (void)makeBurgundy;
- (void)makeCustom;   // a colour wheel with a plus, for a colour of one's own
@end

@implementation SGStudioSwatch {
    UIImageView *_dot;
    CAGradientLayer *_wheel;
    UIImageView *_plus;
    CAShapeLayer *_ring;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _dot = [UIImageView new];
    _dot.userInteractionEnabled = NO;
    [self addSubview:_dot];
    _ring = [CAShapeLayer layer];
    _ring.fillColor = UIColor.clearColor.CGColor;
    _ring.lineWidth = 2.5;
    [self.layer addSublayer:_ring];
    // A bare control is not something VoiceOver stops on; the header names each one by its color.
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}

- (void)makeBurgundy {
    _wheel = [CAGradientLayer layer];
    _wheel.startPoint = CGPointMake(0.15, 0);
    _wheel.endPoint = CGPointMake(0.85, 1);
    _wheel.colors = @[(id)SGColorRGB(SGRBurgundyAccent).CGColor, (id)SGColorRGB(0xB3244C).CGColor,
                      (id)SGColorRGB(SGRBurgundySurface).CGColor];
    [_dot.layer addSublayer:_wheel];
}

- (void)makeCustom {
    _wheel = [CAGradientLayer layer];
    _wheel.type = kCAGradientLayerConic;
    _wheel.startPoint = CGPointMake(0.5, 0.5);
    _wheel.endPoint = CGPointMake(0.5, 0);
    NSMutableArray *colors = [NSMutableArray array];
    for (NSInteger i = 0; i <= 6; i++) [colors addObject:(id)[UIColor colorWithHue:i / 6.0 saturation:0.85 brightness:1 alpha:1].CGColor];
    _wheel.colors = colors;
    [_dot.layer addSublayer:_wheel];
    _plus = [[UIImageView alloc] initWithImage:symbol(@"plus", 15, UIImageSymbolWeightBold)];
    _plus.tintColor = UIColor.whiteColor;
    _plus.layer.shadowColor = UIColor.blackColor.CGColor;
    _plus.layer.shadowOpacity = 0.45;
    _plus.layer.shadowRadius = 2;
    _plus.layer.shadowOffset = CGSizeZero;
    [self addSubview:_plus];
}

- (void)setColor:(UIColor *)color {
    if (_color == color || [_color isEqual:color]) return;
    _color = color;
    _dot.image = colorSample(color);
    if (_plus) _wheel.hidden = color != nil;
    _plus.tintColor = color ? inkOn(color) : UIColor.whiteColor;
    [self setNeedsLayout];
}

- (void)setChosen:(BOOL)chosen {
    _chosen = chosen;
    _ring.strokeColor = chosen ? SGPagePrimary().CGColor : UIColor.clearColor.CGColor;
    self.accessibilityTraits = chosen ? UIAccessibilityTraitButton | UIAccessibilityTraitSelected : UIAccessibilityTraitButton;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat inner = 6;
    _dot.frame = CGRectInset(bounds, inner, inner);
    _dot.layer.cornerRadius = _dot.bounds.size.width / 2;
    _dot.clipsToBounds = YES;
    _wheel.frame = _dot.bounds;
    _plus.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    _ring.frame = bounds;
    _ring.path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(bounds, 1.5, 1.5)].CGPath;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (!studioMotion()) { self.alpha = highlighted ? 0.72 : 1; self.transform = CGAffineTransformIdentity; return; }
    self.alpha = 1;
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
        animations:^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.9, 0.9) : CGAffineTransformIdentity; } completion:nil];
}
@end

#pragma mark - an icon in the gallery

@interface SGStudioIconTile : UIControl
@property (nonatomic, copy) NSString *name;   // nil for the app's own icon
@property (nonatomic, readonly) BOOL chosen;
- (void)loadPictureIfNeeded;
- (void)showSelection:(BOOL)chosen accent:(UIColor *)accent;
@end

@implementation SGStudioIconTile {
    UIImageView *_image;
    UILabel *_label;
    UIView *_ring;
    UIImageView *_check;
}

- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _name = [name copy];
    _ring = [UIView new];
    _ring.userInteractionEnabled = NO;
    _ring.layer.cornerCurve = kCACornerCurveContinuous;
    _ring.layer.borderWidth = 2.5;
    [self addSubview:_ring];
    _image = [UIImageView new];
    _image.userInteractionEnabled = NO;
    _image.contentMode = UIViewContentModeScaleAspectFill;
    _image.clipsToBounds = YES;
    _image.layer.cornerCurve = kCACornerCurveContinuous;
    _image.backgroundColor = SGCardBackground();
    [self addSubview:_image];
    _label = [UILabel new];
    _label.text = SGAppIconLabel(name);
    _label.numberOfLines = 2;
    _label.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    _label.textAlignment = NSTextAlignmentCenter;
    _label.adjustsFontSizeToFitWidth = YES;
    _label.minimumScaleFactor = 0.8;
    [self addSubview:_label];
    _check = [[UIImageView alloc] initWithImage:symbol(@"checkmark.circle.fill", 18, UIImageSymbolWeightBold)];
    _check.userInteractionEnabled = NO;
    _check.clipsToBounds = YES;   // its black backing is a circle under the tick, not a square
    [self addSubview:_check];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", SGL(@"settings.appicon.title", @"App icon"), _label.text];
    return self;
}

- (void)loadPictureIfNeeded {
    if (_image.image) return;
    _image.image = SGAppIconImage(_name);
    if (_image.image) return;
    _image.image = symbol(@"app.dashed", 26, UIImageSymbolWeightRegular);
    _image.contentMode = UIViewContentModeCenter;
    _image.tintColor = SGGrey();
}

- (void)showSelection:(BOOL)chosen accent:(UIColor *)accent {
    _chosen = chosen;
    _ring.layer.borderColor = chosen ? accent.CGColor : UIColor.clearColor.CGColor;
    _check.hidden = !chosen;
    _check.tintColor = accent;
    if (chosen) _check.backgroundColor = inkOn(accent);
    _label.textColor = chosen ? SGPagePrimary() : SGGrey();
    self.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0) |
        (self.enabled ? 0 : UIAccessibilityTraitNotEnabled);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = 62, top = 5;
    CGFloat x = (self.bounds.size.width - side) / 2;
    _image.frame = CGRectMake(x, top, side, side);
    _image.layer.cornerRadius = side * 0.225;
    _ring.frame = CGRectInset(_image.frame, -4.5, -4.5);
    _ring.layer.cornerRadius = _image.layer.cornerRadius + 4.5;
    CGFloat labelWidth = self.bounds.size.width - 4;
    CGFloat height = MIN(28, ceil([_label sizeThatFits:CGSizeMake(labelWidth, CGFLOAT_MAX)].height));
    _label.frame = CGRectMake(2, CGRectGetMaxY(_ring.frame) + 4, labelWidth, height);
    CGSize check = _check.image.size;
    _check.frame = CGRectMake(CGRectGetMaxX(_image.frame) - check.width + 4, top - 4, check.width, check.height);
    _check.layer.cornerRadius = check.width / 2;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (!studioMotion()) { _image.alpha = highlighted ? 0.72 : 1; _image.transform = CGAffineTransformIdentity; return; }
    _image.alpha = 1;
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
        animations:^{ self->_image.transform = highlighted ? CGAffineTransformMakeScale(0.92, 0.92) : CGAffineTransformIdentity; } completion:nil];
}
@end

#pragma mark - the preview

// Follow the live Focus bar's Create placement, including an explicitly hidden action.
static NSUInteger previewCreateGroup(void) {
    if (!redesign() || !SGRLayoutWithFilters(SGInt(SGRKeyHomeLayout, SGRLayoutClassic)) ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return 0;
    NSArray *stock = SGRCurrentNavbarStock(NO);
    if (!SGRNavbarHasCreateAction(stock, SGRNavbarStockURIs())) return NSNotFound;
    SGRNavbarGroups *groups = SGRReadNavbarGroupsForLayout(NSUserDefaults.standardUserDefaults, stock, YES);
    NSArray *visible = SGRVisibleNavbarGroups(groups, stock, SGEnabled(SGRKeyNavbar), NULL);
    for (NSUInteger i = 0; i < visible.count; i++)
        for (NSDictionary *entry in visible[i])
            if ([entry[SGRNavbarID] isEqual:stock.lastObject]) return i;
    return NSNotFound;
}

// A small player in the accent: the Spotifix cover, a progress bar, the play button and a tab bar, so a pick is seen
// on what it changes before any screen of Spotify's draws again. Burgundy also previews its wine field.
@interface SGStudioPreview : UIControl
- (instancetype)initWithFrame:(CGRect)frame expanded:(BOOL)expanded createGroup:(NSUInteger)create;
- (void)showAccent:(UIColor *)accent rgb:(NSInteger)rgb;
@end

@implementation SGStudioPreview {
    UIColor *_sampleColor;
    CAGradientLayer *_wash;
    UIImageView *_cover, *_paint;
    UILabel *_title, *_subtitle;
    UIView *_track;
    UIImageView *_fill, *_back, *_forward, *_heart, *_play, *_playGlyph;
    UIVisualEffectView *_tabs, *_create;
    NSArray<UIImageView *> *_tabIcons;
}

- (instancetype)initWithFrame:(CGRect)frame expanded:(BOOL)expanded createGroup:(NSUInteger)create {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGCardBackground();
    self.layer.cornerRadius = expanded ? 0 : 26;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = !expanded;
    self.isAccessibilityElement = !expanded;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = SGL(@"settings.appearance.accent_preview", @"Preview of the accent color");

    _wash = [CAGradientLayer layer];
    [self.layer addSublayer:_wash];

    if (expanded) {
        // Reuse the progress fill's original-color image for the large swatch.
        _paint = [UIImageView new];
        _paint.layer.cornerCurve = kCACornerCurveContinuous;
        _paint.clipsToBounds = YES;
        [self addSubview:_paint];
    }
    _cover = [[UIImageView alloc] initWithImage:SGBrandLogo(76)];
    _cover.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_cover];

    _title = [UILabel new];
    _title.text = @"Spotifix";
    // The name, set wide. It grows with the text size, and shrinks rather than lose its end beside the cover.
    _title.font = SGCappedFont(SGBrandDisplayFont(20, UIFontTextStyleTitle3), 28);
    _title.adjustsFontSizeToFitWidth = YES;
    _title.minimumScaleFactor = 0.6;
    [self addSubview:_title];
    _subtitle = [UILabel new];
    _subtitle.text = SGL(@"settings.appearance.preview_note", @"Changes show here as you make them.");
    _subtitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
    _subtitle.textColor = SGQuietText();
    _subtitle.numberOfLines = 3;
    [self addSubview:_subtitle];
    _heart = [[UIImageView alloc] initWithImage:symbol(expanded ? @"checkmark.circle.fill" : @"rectangle.stack.fill",
                                                      22, UIImageSymbolWeightSemibold)];
    _heart.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:_heart];

    _track = [UIView new];
    _track.layer.cornerRadius = 2;
    [self addSubview:_track];
    _fill = [UIImageView new];
    _fill.layer.cornerRadius = 2;
    _fill.clipsToBounds = YES;
    [_track addSubview:_fill];

    _back = [[UIImageView alloc] initWithImage:symbol(SGRTransportSkipSymbol(NO), 22, UIImageSymbolWeightSemibold)];
    _forward = [[UIImageView alloc] initWithImage:symbol(SGRTransportSkipSymbol(YES), 22, UIImageSymbolWeightSemibold)];
    [self addSubview:_back];
    [self addSubview:_forward];
    _play = [UIImageView new];
    _play.layer.cornerRadius = 27;
    _play.clipsToBounds = YES;
    [self addSubview:_play];
    _playGlyph = [[UIImageView alloc] initWithImage:symbol(SGRTransportPlaySymbol(YES), redesign() ? 34 : 22, UIImageSymbolWeightBold)];
    [_play addSubview:_playGlyph];

    _tabs = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    _tabs.clipsToBounds = YES;
    [self addSubview:_tabs];
    NSMutableArray<UIImageView *> *icons = [NSMutableArray array];
    NSArray *names = @[@"house.fill", @"magnifyingglass", @"books.vertical.fill"];
    if (create == 0) names = [names arrayByAddingObject:@"plus"];
    if (create == 1) {
        _create = [[UIVisualEffectView alloc] initWithEffect:_tabs.effect];
        _create.clipsToBounds = YES;
        _create.layer.cornerRadius = 21;
        UIImageView *plus = [[UIImageView alloc] initWithImage:symbol(@"plus", 19, UIImageSymbolWeightSemibold)];
        plus.tintColor = UIColor.whiteColor;
        plus.center = CGPointMake(21, 21);
        [_create.contentView addSubview:plus];
        [self addSubview:_create];
    }
    for (NSString *name in names) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:symbol(name, 19, UIImageSymbolWeightSemibold)];
        icon.contentMode = UIViewContentModeCenter;
        [_tabs.contentView addSubview:icon];
        [icons addObject:icon];
    }
    _tabIcons = icons;
    // The whole sample, including the tab bar and progress rail, opens the picker.
    for (UIView *part in self.subviews) part.userInteractionEnabled = NO;
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) return;
    _title.font = SGCappedFont(SGBrandDisplayFont(20, UIFontTextStyleTitle3), 28);
    [self setNeedsLayout];
}

- (void)showAccent:(UIColor *)accent rgb:(NSInteger)rgb {
    UIColor *wash = SGAccentWashForRGB(rgb, 0.14);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wash.colors = wash ? @[(id)wash.CGColor, (id)[wash colorWithAlphaComponent:0].CGColor] : nil;
    [CATransaction commit];
    if (![_sampleColor isEqual:accent]) {
        _sampleColor = accent;
        _fill.image = colorSample(accent);
        _paint.image = _fill.image;
    }
    if (_paint) _subtitle.text = [NSString stringWithFormat:@"#%06lX", (long)rgb];
    BOOL redesigned = redesign(), burgundy = redesigned && rgb == SGRBurgundyAccent;
    _play.image = redesigned ? nil : _fill.image;
    UIColor *primary = burgundy ? UIColor.whiteColor : SGPagePrimary();
    [UIView animateWithDuration:self.window && studioMotion() ? 0.22 : 0 delay:0
        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.backgroundColor = burgundy ? SGColorRGB(SGRBurgundySurface) : SGCardBackground();
        self->_title.textColor = primary;
        self->_subtitle.textColor = burgundy ? [UIColor colorWithWhite:1 alpha:0.72] : SGQuietText();
        self->_track.backgroundColor = burgundy ? [UIColor colorWithWhite:1 alpha:0.18] : SGPageTrack();
        self->_back.tintColor = self->_forward.tintColor = primary;
        self->_playGlyph.tintColor = redesigned ? primary : inkOn(accent);
        self->_heart.tintColor = self->_paint || SGColorReadsOn(accent, self.backgroundColor, 3) ? accent : primary;
        for (NSUInteger i = 0; i < self->_tabIcons.count; i++) self->_tabIcons[i].tintColor = i == 0 ? accent : [UIColor colorWithWhite:1 alpha:0.7];
    } completion:nil];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, pad = 18;
    _wash.frame = self.bounds;
    if (_paint) {
        [self layoutExpandedSample];
        return;
    }
    CGFloat art = w < 330 ? 60 : 76;
    _cover.frame = CGRectMake(pad, pad + (76 - art) / 2, art, art);
    CGFloat textX = CGRectGetMaxX(_cover.frame) + 14;
    _heart.frame = CGRectMake(w - pad - 24, pad + 26, 24, 24);
    // The name over its line, the pair centered beside the cover whatever the text size makes the name.
    CGFloat textWidth = MAX(0, CGRectGetMinX(_heart.frame) - textX - 8);
    CGFloat titleHeight = ceil(_title.font.lineHeight);
    CGFloat lineHeight = ceil([_subtitle sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height);
    CGFloat textY = pad + MAX(0, floor((76 - titleHeight - 2 - lineHeight) / 2));
    _title.frame = CGRectMake(textX, textY, textWidth, titleHeight);
    _subtitle.frame = CGRectMake(textX, textY + titleHeight + 2, textWidth, lineHeight);
    [self layoutControlsAt:pad width:w - 2 * pad track:116 row:158 tabs:202];
}

- (void)layoutExpandedSample {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    BOOL wide = w > h;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat pad = MIN(36, MIN(w, h) * .075);
    CGFloat title = ceil(_title.font.lineHeight), sub = ceil(_subtitle.font.lineHeight);
    CGFloat labels = title + 2 + sub;
    CGFloat controls = 4 + 54 + 42; // progress, transport and tab bar
    CGFloat side = wide ? MIN(h - 2 * pad, w * .4) : MIN(w - 2 * pad, h - 2 * pad - labels - controls - 4 * 23);
    side = MAX(0, side);
    CGFloat x = wide && !rtl ? side + 2 * pad : pad;
    CGFloat width = MAX(0, w - 2 * pad - (wide ? side + pad : 0));
    CGFloat gap = (h - 2 * pad - labels - controls - (wide ? 0 : side)) / (wide ? 3 : 4);
    CGFloat y = wide ? pad : pad + side + gap;
    CGFloat paintX = wide ? (rtl ? w - pad - side : pad) : (w - side) / 2;
    _paint.frame = CGRectMake(paintX, wide ? (h - side) / 2 : pad, side, side);
    _paint.layer.cornerRadius = side * .12;
    CGFloat mark = MIN(76, side * .34);
    _cover.bounds = CGRectMake(0, 0, mark, mark);
    _cover.center = _paint.center;
    CGFloat textX = rtl ? x + 32 : x;
    _title.frame = CGRectMake(textX, y, MAX(0, width - 32), title);
    _subtitle.frame = CGRectMake(textX, y + title + 2, MAX(0, width - 32), sub);
    _heart.frame = CGRectMake(rtl ? x : x + width - 24, y + labels / 2 - 12, 24, 24);
    CGFloat rail = y + labels + gap;
    [self layoutControlsAt:x width:width track:rail row:rail + 4 + gap + 27 tabs:h - pad - 42];
}

- (void)layoutControlsAt:(CGFloat)x width:(CGFloat)width track:(CGFloat)track row:(CGFloat)row tabs:(CGFloat)tabs {
    _track.frame = CGRectMake(x, track, width, 4);
    _fill.frame = CGRectMake(0, 0, round(_track.bounds.size.width * 0.62), 4);
    CGFloat mid = x + width / 2, spacing = MIN(78, width * .34);
    _play.frame = CGRectMake(mid - 27, row - 27, 54, 54);
    _playGlyph.center = CGPointMake(29, 27);
    _back.center = CGPointMake(mid - spacing, row);
    _forward.center = CGPointMake(mid + spacing, row);
    CGFloat tabsWidth = MIN(width, 300);
    _tabs.frame = CGRectMake(mid - tabsWidth / 2, tabs, MAX(0, tabsWidth - (_create ? 50 : 0)), 42);
    _create.frame = CGRectMake(CGRectGetMaxX(_tabs.frame) + 8, tabs, 42, 42);
    _tabs.layer.cornerRadius = 21;
    CGFloat slot = _tabs.bounds.size.width / _tabIcons.count;
    for (NSUInteger i = 0; i < _tabIcons.count; i++) _tabIcons[i].frame = CGRectMake(i * slot, 0, slot, 42);
}
@end

static const CGFloat kPreviewHeight = 262;

#pragma mark - the header

// A custom collection can contain 128 icons. Load only this viewport and its two neighbours.
@interface SGStudioIconScroll : UIScrollView
- (void)displayTiles:(NSArray<SGStudioIconTile *> *)tiles;
@end

@implementation SGStudioIconScroll {
    NSArray<SGStudioIconTile *> *_ordered;
    NSRange _loaded;
}

- (void)displayTiles:(NSArray<SGStudioIconTile *> *)tiles {
    _ordered = [tiles copy];
    _loaded = NSMakeRange(0, 0);
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_ordered.count) return;
    CGRect first = _ordered.firstObject.frame;
    CGFloat width = first.size.width;
    if (width <= 0 || self.bounds.size.width <= 0) return;
    NSInteger start = MAX(0, (NSInteger)floor((CGRectGetMinX(self.bounds) - first.origin.x) / width) - 1);
    NSInteger end = MIN((NSInteger)_ordered.count, (NSInteger)ceil((CGRectGetMaxX(self.bounds) - first.origin.x) / width) + 1);
    if (end <= start) return;
    NSRange next = NSMakeRange(start, end - start);
    if (NSEqualRanges(_loaded, next)) return;
    _loaded = next;
    for (NSInteger i = start; i < end; i++) [_ordered[i] loadPictureIfNeeded];
}

// Let swipes start on a thumbnail, including while editing the collection.
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    return [view isKindOfClass:SGStudioIconTile.class] || [super touchesShouldCancelInContentView:view];
}
@end

@interface SGStudioHeader : UIView
@property (nonatomic, copy) void (^changed)(void);
@property (nonatomic, weak) UIViewController *owner;
- (CGFloat)layoutForWidth:(CGFloat)width inset:(CGFloat)inset;
- (void)refresh;
- (void)refreshAccent;
@end

@implementation SGStudioHeader {
    SGStudioPreview *_preview;
    UILabel *_accentCaption, *_accentName, *_iconCaption;
    UIButton *_editIcons, *_collectionButton;
    NSArray<NSArray<NSString *> *> *_collections;
    NSUInteger _collectionIndex;
    BOOL _revealIcon;
    NSString *_lastActiveIcon;
    NSMutableSet<NSString *> *_hiddenIcons;
    BOOL _editingIcons;
    UIScrollView *_swatches;
    SGStudioIconScroll *_icons;
    NSArray<SGStudioSwatch *> *_swatchViews;
    NSArray<SGStudioIconTile *> *_tiles;
    BOOL _hasIcons;
    CGFloat _fitWidth, _fitInset, _fitHeight;
    UIColor *_selectionColor;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _preview = [[SGStudioPreview alloc] initWithFrame:CGRectZero expanded:NO createGroup:previewCreateGroup()];
    [_preview addTarget:self action:@selector(openAccentGallery) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_preview];

    _accentCaption = caption(SGL(@"settings.appearance.accent.header", @"Accent"));
    [self addSubview:_accentCaption];
    _accentName = [UILabel new];
    _accentName.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    _accentName.textAlignment = NSTextAlignmentRight;
    [self addSubview:_accentName];
    _swatches = [UIScrollView new];
    _swatches.showsHorizontalScrollIndicator = NO;
    _swatches.alwaysBounceHorizontal = YES;
    _swatches.clipsToBounds = NO;
    [self addSubview:_swatches];
    NSMutableArray<SGStudioSwatch *> *swatches = [NSMutableArray array];
    for (NSInteger i = -1; i < kAccentCount; i++) {
        SGStudioSwatch *swatch = [SGStudioSwatch new];
        swatch.index = i;
        if (i < 0) {
            [swatch makeCustom];
            swatch.accessibilityLabel = SGL(@"settings.appearance.custom_color", @"Custom color");
        } else {
            swatch.color = SGColorRGB(kAccents[i].rgb < 0 ? SGSpotifyGreen : kAccents[i].rgb);
            if (kAccents[i].rgb == SGRBurgundyAccent) [swatch makeBurgundy];
            swatch.accessibilityLabel = @(kAccents[i].spoken);
        }
        [swatch addTarget:self action:@selector(swatchTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_swatches addSubview:swatch];
        [swatches addObject:swatch];
    }
    // Custom goes last, after the presets.
    SGStudioSwatch *custom = swatches.firstObject;
    [swatches removeObjectAtIndex:0];
    [swatches addObject:custom];
    _swatchViews = swatches;

    NSArray<NSString *> *names = SGAppIconNames();
    _hasIcons = names.count && UIApplication.sharedApplication.supportsAlternateIcons;
    if (_hasIcons) {
        _iconCaption = caption(SGL(@"settings.appicon.title", @"App icon"));
        [self addSubview:_iconCaption];
        _hiddenIcons = SGAppIconHiddenNames();
        _editIcons = [UIButton buttonWithType:UIButtonTypeSystem];
        _editIcons.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _editIcons.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
        [_editIcons addTarget:self action:@selector(editIcons) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_editIcons];
        _collections = SGAppIconCollections(names);
        UIButtonConfiguration *style = UIButtonConfiguration.grayButtonConfiguration;
        style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        style.background.backgroundInsets = NSDirectionalEdgeInsetsMake(7, 0, 7, 0);
        style.baseForegroundColor = SGPagePrimary();
        style.image = symbol(@"chevron.down", 10, UIImageSymbolWeightBold);
        style.imagePlacement = NSDirectionalRectEdgeTrailing;
        style.imagePadding = 6;
        style.contentInsets = NSDirectionalEdgeInsetsMake(0, 12, 0, 12);
        style.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attrs) {
            NSMutableDictionary *text = [attrs mutableCopy];
            text[NSFontAttributeName] = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
            return text;
        };
        _collectionButton = [UIButton buttonWithConfiguration:style primaryAction:nil];
        _collectionButton.showsMenuAsPrimaryAction = YES;
        _collectionButton.titleLabel.adjustsFontSizeToFitWidth = YES;
        _collectionButton.titleLabel.minimumScaleFactor = 0.8;
        [self addSubview:_collectionButton];
        _icons = [SGStudioIconScroll new];
        _icons.showsHorizontalScrollIndicator = NO;
        _icons.alwaysBounceHorizontal = YES;
        _icons.clipsToBounds = NO;
        [self addSubview:_icons];
        NSString *current = SGAppIconCurrent();
        NSUInteger selected = 0;
        for (NSUInteger i = 0; current && i < _collections.count; i++) {
            if ([_collections[i] containsObject:current]) selected = i;
        }
        _lastActiveIcon = [current copy];
        [self loadCollection:selected];
    }
    [self refresh];
    return self;
}

// Only instantiate the selected collection. A large icon pack should not
// decode every thumbnail when the Appearance page opens.
- (void)loadCollection:(NSUInteger)index {
    _collectionIndex = index;
    _revealIcon = YES;
    [_icons displayTiles:@[]];
    for (SGStudioIconTile *tile in _tiles) [tile removeFromSuperview];
    NSMutableArray *tiles = [NSMutableArray array];
    NSArray *names = _collections[index];
    if (index == 0) names = [@[NSNull.null] arrayByAddingObjectsFromArray:names];
    for (id name in names) {
        SGStudioIconTile *tile = [[SGStudioIconTile alloc] initWithName:name == NSNull.null ? nil : name];
        [tile addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_icons addSubview:tile];
        [tiles addObject:tile];
    }
    _tiles = tiles;
    [_icons setContentOffset:CGPointZero animated:NO];
}

- (void)chooseCollection:(NSUInteger)index {
    if (index == _collectionIndex) return;
    tick();
    [self loadCollection:index];
    [self refresh];
    [self layoutForWidth:self.bounds.size.width inset:CGRectGetMinX(_preview.frame)];
}

- (void)updateCollections:(NSString *)current {
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    UIAction *selected = nil;
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < _collections.count; i++) {
        NSArray *group = _collections[i];
        NSUInteger count = i == 0 ? 1 : 0;  // Default is always available.
        for (NSString *name in group) {
            if (_editingIcons || [name isEqual:current] || ![_hiddenIcons containsObject:name]) count++;
        }
        if (!count) {
            if (_collectionIndex == i) [self loadCollection:0];
            continue;
        }
        NSString *title = [NSString stringWithFormat:@"%@ (%lu)", SGAppIconCollectionTitle(group), (unsigned long)count];
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(__unused UIAction *sender) {
            [weakSelf chooseCollection:i];
        }];
        if (_collectionIndex == i) selected = action;
        [actions addObject:action];
    }
    // The first collection is never filtered out. A fully hidden collection
    // comes back in Edit so the listener can restore any of its icons.
    (selected ?: actions.firstObject).state = UIMenuElementStateOn;
    // Keep Edit about visibility only. Search uses the same visible set as the gallery.
    UIMenu *menu;
    if (_editingIcons) menu = [UIMenu menuWithChildren:actions];
    else {
        UIAction *find = [UIAction actionWithTitle:SGL(@"settings.appicon.find", @"Search icons")
            image:[UIImage systemImageNamed:@"magnifyingglass"] identifier:nil handler:^(UIAction *sender) {
                SGStudioHeader *header = weakSelf;
                if (header.owner && !header->_editingIcons) SGShowPage(header.owner, SGAppIconSearchPage(header->_hiddenIcons));
            }];
        UIMenu *collections = [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:actions];
        menu = [UIMenu menuWithChildren:@[find, collections]];
    }
    _collectionButton.menu = menu;
    _collectionButton.hidden = actions.count < 2 && _editingIcons;
    UIButtonConfiguration *style = _collectionButton.configuration;
    style.baseForegroundColor = SGPagePrimary();
    style.title = SGAppIconCollectionTitle(_collections[_collectionIndex]);
    _collectionButton.configuration = style;
}

// Picking a colour should never rebuild the collection menu or remeasure every icon tile.
- (void)refreshAccent {
    NSInteger preset = presetIndex();
    NSInteger rgb = shownRGB();
    UIColor *accent = SGColorRGB(rgb);
    _accentCaption.textColor = _iconCaption.textColor = SGQuietText();
    for (SGStudioSwatch *swatch in _swatchViews) {
        if (swatch.index < 0) {
            NSInteger custom = preset < 0 ? storedAccent() : customRGB();
            swatch.color = custom >= 0 && preset < 0 ? SGColorRGB(custom) : nil;
            swatch.chosen = preset < 0;
        } else {
            swatch.chosen = swatch.index == preset;
        }
    }
    _accentName.text = preset >= 0 ? @(kAccents[preset].name) : [NSString stringWithFormat:@"#%06lX", (long)rgb];
    _accentName.textColor = SGColorReadsOn(accent, SGPageBackground(), 4.5) ? accent : SGPagePrimary();
    _preview.accessibilityValue = preset >= 0 ? @(kAccents[preset].spoken) : _accentName.text;
    [_preview showAccent:accent rgb:rgb];
    _selectionColor = SGColorReadsOn(accent, SGPageBackground(), 3) ? accent : SGPagePrimary();
    _editIcons.tintColor = _accentName.textColor;
    for (SGStudioIconTile *tile in _tiles) if (tile.chosen) [tile showSelection:YES accent:_selectionColor];
}

- (void)refresh {
    [self refreshAccent];
    _fitHeight = 0;
    if (!_hasIcons) return;
    NSString *current = SGAppIconCurrent();
    // A selection made on the search page can belong to a different collection.
    if (_lastActiveIcon != current && ![_lastActiveIcon isEqualToString:current]) {
        _lastActiveIcon = [current copy];
        NSUInteger target = 0;
        for (NSUInteger i = 0; current && i < _collections.count; i++)
            if ([_collections[i] containsObject:current]) { target = i; break; }
        if (target != _collectionIndex) [self loadCollection:target];
        _revealIcon = YES;
    }
    [self updateCollections:current];
    NSUInteger visible = 0;
    for (SGStudioIconTile *tile in _tiles) {
        BOOL active = tile.name ? [tile.name isEqualToString:current] : current == nil;
        BOOL required = !tile.name || active;
        BOOL included = required || ![_hiddenIcons containsObject:tile.name];
        tile.hidden = !_editingIcons && !included;
        tile.enabled = !_editingIcons || !required;
        tile.alpha = included ? 1 : 0.38;
        [tile showSelection:_editingIcons ? included : active accent:_selectionColor];
        if (included) visible++;
    }
    _iconCaption.text = _editingIcons ? SGL(@"settings.appicon.visible", @"Choose visible icons") :
        [NSString stringWithFormat:@"%@ (%ld)", SGL(@"settings.appicon.title", @"App icon"), (long)visible];
    [_editIcons setTitle:_editingIcons ? SGL(@"common.done", @"Done") : SGL(@"settings.appicon.edit", @"Edit")
               forState:UIControlStateNormal];
}

- (CGFloat)layoutForWidth:(CGFloat)width inset:(CGFloat)inset {
    if (_fitHeight > 0 && _fitWidth == width && _fitInset == inset && !_revealIcon) return _fitHeight;
    CGFloat y = 12, inner = width - 2 * inset;
    _preview.frame = CGRectMake(inset, y, inner, kPreviewHeight);
    y += kPreviewHeight + 24;

    _accentCaption.frame = CGRectMake(inset + 4, y - 3, inner / 2, 20);
    _accentName.frame = CGRectMake(inset + inner / 2, y, inner / 2 - 4, 16);
    y += 22;
    CGFloat side = 46, gap = 8;
    _swatches.frame = CGRectMake(0, y, width, side);
    for (NSUInteger i = 0; i < _swatchViews.count; i++) _swatchViews[i].frame = CGRectMake(inset + i * (side + gap), 0, side, side);
    _swatches.contentSize = CGSizeMake(2 * inset + _swatchViews.count * (side + gap) - gap, side);
    y += side + 22;

    if (_hasIcons) {
        CGFloat editWidth = MIN(inner * 0.4, MAX(56, _editIcons.intrinsicContentSize.width + 8));
        CGFloat available = inner - editWidth - 12;
        CGFloat menuWidth = _collectionButton.hidden ? 0 : MIN(available * 0.6, _collectionButton.intrinsicContentSize.width + 4);
        CGFloat captionWidth = MIN(available - menuWidth - 8, _iconCaption.intrinsicContentSize.width + 1);
        _iconCaption.frame = CGRectMake(inset + 4, y, captionWidth, 32);
        _iconCaption.adjustsFontSizeToFitWidth = YES;
        _collectionButton.frame = CGRectMake(inset + captionWidth + 12, y - 6, menuWidth, 44);
        _editIcons.frame = CGRectMake(inset + inner - editWidth, y - 6, editWidth, 44);
        y += 44;
        CGFloat tileWidth = 84, tileHeight = 108;
        _icons.frame = CGRectMake(0, y, width, tileHeight);
        CGRect selected = CGRectZero;
        NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:_tiles.count];
        for (SGStudioIconTile *tile in _tiles) {
            if (tile.hidden) continue;
            tile.frame = CGRectMake(inset - 11 + ordered.count * tileWidth, 0, tileWidth, tileHeight);
            if (tile.chosen && !_editingIcons) selected = tile.frame;
            [ordered addObject:tile];
        }
        _icons.contentSize = CGSizeMake(2 * inset - 22 + ordered.count * tileWidth, tileHeight);
        if (_revealIcon && width > 0) {
            _revealIcon = NO;
            if (!CGRectIsEmpty(selected)) [_icons scrollRectToVisible:CGRectInset(selected, -5, 0) animated:NO];
        }
        [_icons displayTiles:ordered];
        y += tileHeight + 6;
    }
    _fitWidth = width;
    _fitInset = inset;
    _fitHeight = y;
    return y;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) return;
    _fitHeight = 0;
    _accentCaption.font = _iconCaption.font = SGCappedFont(SGSectionHeaderFont(), 15);
    [self.owner.viewIfLoaded setNeedsLayout];
}

- (void)applyAccent:(NSInteger)rgb custom:(BOOL)custom {
    storeAccent(rgb, custom);
    [self refreshAccent];
    if (self.changed) self.changed();
}

// A staged choice from the same palette as the quick swatches. The custom
// picker stays independent, and its last distinct color is also previewable.
- (UIViewController *)accentGalleryPage {
    NSInteger current = storedAccent(), active = presetForRGB(current);
    NSInteger custom = active < 0 ? current : customRGB();
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:kAccentCount + 1];
    for (NSInteger i = 0; i < kAccentCount; i++) {
        [names addObject:@(kAccents[i].name)];
        if (custom == kAccents[i].rgb) custom = -1;
    }
    if (custom >= 0) [names addObject:SGL(@"settings.appearance.custom_color", @"Custom color")];
    if (active < 0) active = kAccentCount;
    SGModRow *row = SGMenuRow(SGL(@"settings.appearance.accent_color.title", @"Accent color"), names,
        ^NSString *{ return names[active]; }, ^(NSInteger index) {
            BOOL isCustom = index == kAccentCount;
            [self applyAccent:isCustom ? custom : kAccents[index].rgb custom:isCustom];
            CGRect choice = self->_swatchViews[index].frame;
            if (!CGRectIsEmpty(choice)) [self->_swatches scrollRectToVisible:CGRectInset(choice, -6, 0) animated:self.window && studioMotion()];
        });
    NSUInteger create = previewCreateGroup();
    row.previewMotion = ^BOOL { return studioMotion(); };
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) {
        NSInteger value = index == kAccentCount ? custom : kAccents[index].rgb;
        NSInteger rgb = value < 0 ? SGSpotifyGreen : value;
        SGStudioPreview *sample = [[SGStudioPreview alloc] initWithFrame:(CGRect){CGPointZero, size}
            expanded:YES createGroup:create];
        [sample showAccent:SGColorRGB(rgb) rgb:rgb];
        sample.accessibilityHint = index == kAccentCount ? [NSString stringWithFormat:@"#%06lX", (long)rgb] :
            @(kAccents[index].spoken);
        return sample;
    };
    return SGVisualChoicePage(row, NSNotFound);
}

- (void)openAccentGallery {
    if (!_owner || _owner.presentedViewController) return;
    SGShowPage(_owner, [self accentGalleryPage]);
}

- (void)swatchTapped:(SGStudioSwatch *)swatch {
    tick();
    if (swatch.index >= 0) {
        [self applyAccent:kAccents[swatch.index].rgb custom:NO];
        return;
    }
    // Custom: the colour kept from before when another preset is on, else the picker.
    NSInteger custom = customRGB();
    if (presetIndex() >= 0 && custom >= 0) {
        [self applyAccent:custom custom:YES];
        return;
    }
    [self pickCustomAccent];
}

- (void)editIcons {
    _editingIcons = !_editingIcons;
    _revealIcon = !_editingIcons;
    [self refresh];
    [self layoutForWidth:self.bounds.size.width inset:CGRectGetMinX(_preview.frame)];
}

- (void)tileTapped:(SGStudioIconTile *)tile {
    NSString *current = SGAppIconCurrent();
    if (_editingIcons) {
        if (!tile.name || [tile.name isEqualToString:current]) return;
        tick();
        if ([_hiddenIcons containsObject:tile.name]) [_hiddenIcons removeObject:tile.name];
        else [_hiddenIcons addObject:tile.name];
        [NSUserDefaults.standardUserDefaults setObject:_hiddenIcons.allObjects forKey:@"SGHiddenAppIcons"];
        [self refresh];
        return;
    }
    if (tile.name ? [tile.name isEqualToString:current] : current == nil) return;
    tick();
    __weak SGStudioHeader *weakSelf = self;
    SGAppIconSet(tile.name, ^(BOOL ok) { [weakSelf refresh]; });
}

// Long press on Custom always opens the picker, even while a kept colour would be applied by a tap.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) return;
    SGStudioSwatch *custom = _swatchViews.lastObject;
    if (custom.gestureRecognizers.count) return;
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(customHeld:)];
    [custom addGestureRecognizer:hold];
}

- (void)customHeld:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    tick();
    [self pickCustomAccent];
}

- (void)pickCustomAccent {
    SGPickColor(SGL(@"settings.appearance.accent_color.title", @"Accent color"), shownRGB(), ^(NSInteger rgb) {
        [self applyAccent:rgb custom:YES];
    });
}
@end

#pragma mark - the page

@interface SGStudioPage : SGModPage
- (void)refreshPreview;
@end

@implementation SGStudioPage {
    SGStudioHeader *_header;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _header = [SGStudioHeader new];
    _header.owner = self;
    __weak SGStudioPage *weakSelf = self;
    _header.changed = ^{ [weakSelf.tableView reloadData]; };
    self.tableView.tableHeaderView = _header;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(washChanged:)
        name:SGAccentWashDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(themeChanged:)
        name:SGPageThemeDidChange object:nil];
}

- (void)washChanged:(NSNotification *)note { [self refreshPreview]; }
- (void)themeChanged:(NSNotification *)note { [_header refresh]; }
- (void)refreshPreview { [_header refreshAccent]; }

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    UITableView *table = self.tableView;
    CGFloat width = table.bounds.size.width;
    if (width <= 0) return;
    CGFloat height = [_header layoutForWidth:width inset:MAX(16, table.layoutMargins.left)];
    if (CGSizeEqualToSize(_header.bounds.size, CGSizeMake(width, height))) return;
    _header.frame = CGRectMake(0, 0, width, height);
    table.tableHeaderView = _header;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_header refresh];
}
@end

UIViewController *SGStudioAppearancePage(NSArray<SGModSection *> *sections) {
    SGModRow *wash = SGBlockSwitchRow(SGL(@"settings.appearance.tint.title", @"Tint backgrounds"),
        SGL(@"settings.appearance.tint.detail", @"Add a soft tint to Spotify. Each colour remembers its own setting."),
        ^BOOL{ return SGAccentWashEnabled(shownRGB()); },
        ^(BOOL on) { SGSetAccentWashEnabled(shownRGB(), on); });
    SGWithSymbol(SGSearchIdentified(wash, @"appearance.tint"), @"paintbrush.pointed");
    if (sections.count) sections.firstObject.rows = [@[wash] arrayByAddingObjectsFromArray:sections.firstObject.rows];
    else sections = @[SGSection(nil, @[wash])];
    SGStudioPage *page = [[SGStudioPage alloc] initWithTitle:SGL(@"settings.main.appearance.title", @"Appearance")
        intro:nil sections:sections footer:SGRestartNote];
    // A pending change of look can edit a different colour from the one currently on screen.
    __weak SGStudioPage *weakPage = page;
    wash.changed = ^(BOOL on) { [weakPage refreshPreview]; };
    return page;
}
