// The DJ's sheet (SGMixDJShowSheet), from the redesigned player's ⋯ menu and Mod Settings > DJ: the switch, what it
// picked for the song playing and why, and the vibe, picked from the user's mixes as a grid of covers. The first
// tile follows the playing playlist. A separate song-only option and pins override it until changed.
// Below the mixes, the vibes Claude made from the listener's own listening (MixDJVibes.h), and the button that makes them.
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Core/SGBrand.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/AutoMixMark.h"
#import "Headers/SPTPlayer.h"
#import "MixDJ.h"
#import "MixDJBadge.h"
#import "MixDJVoice.h"
#import "MixDJVibes.h"
#import "MixDJClaude.h"
#import "EchoChat.h"
#import "EchoStageMixer.h"
#import <objc/message.h>

static const CGFloat kSide = 20, kGap = 14;
static const CGFloat kHeadset = 56, kUnderHeader = 18;

// The listener's own accent for the switch and the blend mark.
static UIColor *accent(void) {
    return SGAccentMark() ?: SGBrandLilac();
}

// A font that follows the listener's text size, as `style` does (to twice its size at most).
static UIFont *scaled(UIFont *font, UIFontTextStyle style) {
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:font maximumPointSize:font.pointSize * 2];
}

static void followTextSize(UILabel *label, UIFontTextStyle style) {
    label.font = scaled(label.font, style);
    label.adjustsFontForContentSizeCategory = YES;
}

static UILabel *label(CGFloat size, UIFontWeight weight, CGFloat alpha) {
    UILabel *label = [UILabel new];
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    return label;
}

// A caption or a status line, in the quiet white of every page of the mod (Settings/SGPageStyle.h).
static UILabel *quietLabel(CGFloat size, UIFontWeight weight) {
    UILabel *quiet = label(size, weight, 1);
    quiet.textColor = SGQuietText();
    return quiet;
}

static NSCache<NSString *, UIImage *> *sg_images;

static void loadImage(NSString *address, UIImageView *into) {
    into.image = nil;
    if (!address.length) return;
    if (!sg_images) {
        sg_images = [NSCache new];
        sg_images.countLimit = 36;
    }
    UIImage *kept = [sg_images objectForKey:address];
    if (kept) {
        into.image = kept;
        return;
    }
    __weak UIImageView *weak = into;
    NSURL *url = [NSURL URLWithString:address];
    if (!url) return;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        if (!image) return;
        // Decoded here, off main, and no larger than a tile shows it at (about 2x a 240 pt tile): a cover decoded
        // lazily on main the first time it draws costs frames while the sheet springs up.
        CGSize pixels = CGSizeMake(image.size.width * image.scale, image.size.height * image.scale);
        CGFloat fit = MIN(1, 480 / MAX(1, MAX(pixels.width, pixels.height)));
        UIImage *ready = [image imageByPreparingThumbnailOfSize:CGSizeMake(round(pixels.width * fit), round(pixels.height * fit))] ?: image;
        dispatch_async(dispatch_get_main_queue(), ^{
            [sg_images setObject:ready forKey:address];
            UIImageView *view = weak;
            if (![view.accessibilityIdentifier isEqualToString:address]) return;
            [UIView transitionWithView:view duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                            animations:^{ view.image = ready; } completion:nil];
        });
    }] resume];
}

#pragma mark - a mix's tile

// The symbol's own bounce (iOS 17 and later), asked for by name so it builds against older SDKs; nothing before 17.
static void bounceSymbol(UIImageView *view) {
    if (@available(iOS 17.0, *)) {
        Class bounce = NSClassFromString(@"NSSymbolBounceEffect");
        SEL effect = NSSelectorFromString(@"effect"), add = NSSelectorFromString(@"addSymbolEffect:");
        if (![bounce respondsToSelector:effect] || ![view respondsToSelector:add]) return;
        id made = ((id (*)(id, SEL))objc_msgSend)(bounce, effect);
        if (made) ((void (*)(id, SEL, id))objc_msgSend)(view, add, made);
    }
}

// A pressed record on a matching sleeve for mixes with no supplied artwork. Draw one per tint,
// including the run-out groove and two narrow reflection bands. The label's glyph scales separately.
static UIImage *sleeve(UIColor *tint) {
    static NSCache<UIColor *, UIImage *> *cache;
    if (!cache) cache = [NSCache new];
    UIImage *kept = [cache objectForKey:tint];
    if (kept) return kept;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(480, 480) format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        CGContextTranslateCTM(g, 240, 240);
        [tint setFill];
        UIRectFill(CGRectMake(-240, -240, 480, 480));
        [[UIColor.whiteColor colorWithAlphaComponent:0.15] setFill];
        UIRectFillUsingBlendMode(CGRectMake(-240, -240, 480, 480), kCGBlendModeNormal);
        [[UIColor.blackColor colorWithAlphaComponent:0.78] setFill];
        CGContextFillEllipseInRect(g, CGRectMake(-214, -214, 428, 428));
        for (int pass = 0; pass < 2; pass++) {
            CGFloat angle = M_PI * (pass - 0.8);
            for (int band = 0; band < 3; band++) {
                CGFloat start = angle + (band == 2 ? 0.6 : band * 0.36);
                UIBezierPath *reflection = [UIBezierPath bezierPathWithArcCenter:CGPointZero radius:155
                    startAngle:start endAngle:start + (band == 0 ? 0.34 : band == 1 ? 0.12 : 0.05) clockwise:YES];
                reflection.lineWidth = 98;
                [[UIColor.whiteColor colorWithAlphaComponent:band == 1 ? 0.16 : 0.09] setStroke];
                [reflection stroke];
            }
        }
        for (int r = 118; r <= 206; r += 8) {
            CGContextSetLineWidth(g, r == 206 ? 3 : 1.5);
            [[UIColor.whiteColor colorWithAlphaComponent:r % 24 == 22 ? 0.24 : 0.13] setStroke];
            CGContextStrokeEllipseInRect(g, CGRectMake(-r, -r, r * 2, r * 2));
        }
        [tint setFill];
        CGContextFillEllipseInRect(g, CGRectMake(-100, -100, 200, 200));
    }];
    [cache setObject:image forKey:tint];
    return image;
}

@interface SGMixDJTile : UIControl
@property (nonatomic, copy) NSString *uri, *name;
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UIImageView *glyph, *check;
@property (nonatomic, strong) UILabel *title, *detail;
@property (nonatomic) BOOL chosen;
@property (nonatomic) BOOL automatic;
@property (nonatomic) BOOL stated;   // given its state once: only a change after that animates
@end

@implementation SGMixDJTile

- (instancetype)initWithMix:(NSDictionary *)mix symbol:(NSString *)symbol {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _uri = mix[@"uri"];
    _automatic = [mix[@"automatic"] boolValue];
    _name = mix[@"name"];
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 16;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _cover.userInteractionEnabled = NO;
    [self addSubview:_cover];
    if (symbol || ![mix[@"image"] isKindOfClass:NSString.class] || ![mix[@"image"] length]) {
        symbol = symbol ?: @"music.note";
        _cover.image = sleeve([mix[@"tint"] isKindOfClass:UIColor.class] ? mix[@"tint"] : SGBrandUltraviolet());
        UIImage *labelArt = _uri || _automatic ? [UIImage systemImageNamed:symbol
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:32 weight:UIImageSymbolWeightBold]]
            : SGMixDJBadge(YES, 36);
        _glyph = [[UIImageView alloc] initWithImage:labelArt];
        _glyph.tintColor = UIColor.whiteColor;
        _glyph.contentMode = UIViewContentModeScaleAspectFit;
        [_cover addSubview:_glyph];
    } else {
        _cover.accessibilityIdentifier = mix[@"image"];
        loadImage(mix[@"image"], _cover);
    }
    // A white disc keeps the tick legible over both artwork and the vinyl sleeve.
    _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightHeavy]]];
    _check.tintColor = SGBrandUltraviolet();
    _check.backgroundColor = UIColor.whiteColor;
    _check.layer.cornerRadius = 13;
    _check.contentMode = UIViewContentModeCenter;
    _check.alpha = 0;
    _check.transform = CGAffineTransformMakeScale(0.6, 0.6);
    [self addSubview:_check];
    _title = label(14, UIFontWeightSemibold, 1);
    followTextSize(_title, UIFontTextStyleSubheadline);
    _title.text = mix[@"name"];
    _title.numberOfLines = 2;
    [self addSubview:_title];
    _detail = quietLabel(12, UIFontWeightRegular);
    followTextSize(_detail, UIFontTextStyleCaption1);
    _detail.text = mix[@"detail"];
    _detail.numberOfLines = _automatic ? 2 : 1;
    [self addSubview:_detail];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = mix[@"name"];
    self.accessibilityValue = _detail.text;
    self.accessibilityHint = SGL(@"settings.mixdj.vibe_action", @"Sets the DJ's vibe.");
    return self;
}

// The choice moves from tile to tile: the old one's ring and check fade out as the new one's ring draws in and its
// check springs up from 0.6 (and bounces on iOS 17 and later). Under Reduce Motion the check fades. A tile shown for the
// first time, or off screen, takes its state at once.
- (void)setChosen:(BOOL)chosen {
    BOOL changed = chosen != _chosen;
    _chosen = chosen;
    self.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
    if (!changed && self.stated) return;
    self.title.textColor = chosen ? SGBrandAccentText() : UIColor.whiteColor;
    self.cover.layer.borderColor = UIColor.whiteColor.CGColor;
    CGFloat width = chosen ? 3 : 0;
    BOOL animated = changed && self.stated && self.window;
    self.stated = YES;
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    if (animated && !still) {
        // A layer's border is not a view property, so Core Animation moves it.
        CABasicAnimation *ring = [CABasicAnimation animationWithKeyPath:@"borderWidth"];
        ring.fromValue = @(self.cover.layer.presentationLayer.borderWidth);
        ring.toValue = @(width);
        ring.duration = 0.22;
        ring.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [self.cover.layer addAnimation:ring forKey:@"ring"];
    }
    self.cover.layer.borderWidth = width;
    UIImageView *check = self.check;
    CGAffineTransform shown = CGAffineTransformIdentity, gone = still ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.6, 0.6);
    if (!animated) {
        check.alpha = chosen ? 1 : 0;
        check.transform = chosen ? shown : gone;
        return;
    }
    if (chosen) {
        [UIView animateWithDuration:still ? 0.2 : 0.45 delay:0 usingSpringWithDamping:still ? 1 : 0.6 initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
            check.alpha = 1;
            check.transform = shown;
        } completion:nil];
        if (!still) bounceSymbol(check);
    } else {
        [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
            check.alpha = 0;
            check.transform = gone;
        } completion:nil];
    }
}

// A press sinks the tile on a spring that can be caught from wherever it is, so a quick tap still reads; under Reduce
// Motion it dims instead of moving.
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:highlighted ? 0.2 : 0.4 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.alpha = still && highlighted ? 0.7 : 1;
        self.transform = !still && highlighted ? CGAffineTransformMakeScale(0.95, 0.95) : CGAffineTransformIdentity;
    } completion:nil];
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return width + 8 + ceil(2 * self.title.font.lineHeight) + 3 + ceil(self.detail.font.lineHeight);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    self.cover.frame = CGRectMake(0, 0, w, w);
    CGFloat side = MIN(56, ceil(w * 0.25));
    self.glyph.frame = CGRectMake((w - side) / 2, (w - side) / 2, side, side);
    self.check.bounds = CGRectMake(0, 0, 26, 26);
    self.check.center = CGPointMake(w - 21, 21);
    CGFloat titleHeight = ceil([self.title sizeThatFits:CGSizeMake(w - 4, CGFLOAT_MAX)].height);
    self.title.frame = CGRectMake(2, w + 8, w - 4, titleHeight);
    CGFloat detailY = w + 8 + titleHeight + 3;
    CGFloat detailHeight = self.automatic ? ceil([self.detail sizeThatFits:CGSizeMake(w - 4, CGFLOAT_MAX)].height) : ceil(self.detail.font.lineHeight);
    self.detail.frame = CGRectMake(2, detailY, w - 4, MIN(detailHeight, MAX(0, self.bounds.size.height - detailY)));
}

@end

#pragma mark - the close button

// The sheet's close: on iOS 26 the system's glass button, as the sheets of iOS 26 and the AutoMix editor have it; before
// 26 the small dim circle it always had. Either takes touches 44 pt around its center, whatever it draws.
@interface SGMixDJCloseButton : UIButton
@end

@implementation SGMixDJCloseButton

+ (instancetype)closeButton {
    UIImage *xmark = [UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]];
    UIButtonConfiguration *configuration = nil;
    if (@available(iOS 26.0, *)) {
        // Asked for by name, so this builds against SDKs from before 26 too (AutoMixEditor.m's buttonStyle does the same).
        SEL glass = NSSelectorFromString(@"glassButtonConfiguration");
        if ([UIButtonConfiguration respondsToSelector:glass])
            configuration = ((UIButtonConfiguration *(*)(id, SEL))objc_msgSend)(UIButtonConfiguration.class, glass);
    }
    SGMixDJCloseButton *button;
    if (configuration) {
        configuration.image = xmark;
        configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        configuration.baseForegroundColor = UIColor.whiteColor;
        configuration.contentInsets = NSDirectionalEdgeInsetsMake(8, 8, 8, 8);
        button = [self buttonWithConfiguration:configuration primaryAction:nil];
    } else {
        button = [self buttonWithType:UIButtonTypeSystem];
        [button setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold]]
                forState:UIControlStateNormal];
        button.tintColor = UIColor.whiteColor;
        button.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
        button.layer.cornerRadius = 16;
    }
    button.accessibilityLabel = SGL(@"common.close", @"Close");
    return button;
}

+ (CGFloat)side {
    if (@available(iOS 26.0, *)) return 44;
    return 32;
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGRect bounds = self.bounds;
    CGFloat dx = MAX(0, (44 - bounds.size.width) / 2), dy = MAX(0, (44 - bounds.size.height) / 2);
    return CGRectContainsPoint(CGRectInset(bounds, -dx, -dy), point);
}

@end

#pragma mark - the sheet

// Let a tile highlight immediately but give it back to the scroll view once a drag begins.
@implementation SGMixDJScrollView
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    return [view isKindOfClass:UIControl.class] || [super touchesShouldCancelInContentView:view];
}
@end

@interface SGMixDJSheet : UIViewController <UIAdaptivePresentationControllerDelegate>
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIButton *close;
@property (nonatomic, strong) UILabel *heading;
@property (nonatomic, strong) UIView *hero, *card, *bars;
// Headphones with a vinyl center. State is 0 before drawing, 1 for silver, 2 for the live colors.
@property (nonatomic, strong) UIImageView *headset;
@property (nonatomic) NSInteger headsetState;
@property (nonatomic, strong) UIButton *mixUp;
@property (nonatomic, strong) UIButton *chat, *stageMixer;
@property (nonatomic, strong) UILabel *heroTitle, *heroLine;
// The name and the line under it, as VoiceOver reads them: one stop (describeHeader).
@property (nonatomic, strong) UIAccessibilityElement *heroWords;
// On air, shown while the DJ talks: the meter's bars, the words and the red dot beside them.
@property (nonatomic, strong) UIView *onAir, *onAirDot;
@property (nonatomic, strong) UILabel *onAirWord;
@property (nonatomic, strong) UISwitch *toggle;
@property (nonatomic, strong) UILabel *cardCaption, *cardTitle, *cardArtist, *cardLine, *cardBy, *cardAhead, *cardBlend, *cardSay;
@property (nonatomic, strong) UIButton *playNext;
@property (nonatomic, strong) NSObject *suggestion;
// Only a committed pick can have a blend countdown.
@property (nonatomic) BOOL cardShowsPick;
@property (nonatomic, strong) NSTimer *clock;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *vibeHeading, *vibeNote;
@property (nonatomic, strong) UIButton *refresh, *talk;
@property (nonatomic, strong) UIButton *settingsRow;
@property (nonatomic, strong) UILabel *settingsTitle, *settingsDetail;
@property (nonatomic, strong) NSArray<SGMixDJTile *> *tiles;
@property (nonatomic, strong) UILabel *madeHeading, *madeNote;
@property (nonatomic, strong) UIButton *make;
@property (nonatomic, strong) NSArray<SGMixDJTile *> *madeTiles;
@property (nonatomic, copy) NSString *makeError;
@property (nonatomic, copy) NSString *signature;
@property (nonatomic) BOOL loading;
@property (nonatomic, strong) UIActivityIndicatorView *refreshing;
@property (nonatomic, copy) NSString *loadError;
// Steering, under the card: what is in force, and More energy, Calmer, More like this and Not <artist> two by two.
@property (nonatomic, strong) UILabel *steerNote;
@property (nonatomic, strong) NSArray<UIButton *> *steerButtons;
// Undo, beside the note, for a moment after Not this artist (SGMixDJUndoableBan).
@property (nonatomic, strong) UIButton *undo;
// When Undo was last tapped, and whether VoiceOver goes to the card once "Undone…" has been heard (each wait numbered,
// so only the latest one's 4 s fallback acts).
@property (nonatomic) CFAbsoluteTime undoneAt;
@property (nonatomic) BOOL cardAfterAnnouncement;
@property (nonatomic) NSUInteger cardWait;
// The button showing a tick until its nudge has taken effect (SGMixDJSteersApplied reaches `tickUntil`), and how it
// looked before.
@property (nonatomic, weak) UIButton *ticked;
@property (nonatomic, strong) UIButtonConfiguration *tickedWas;
@property (nonatomic) NSUInteger tickUntil;
@property (nonatomic) CFAbsoluteTime tickedAt;
// Counted in sg_sheetsShowing: from appearing to gone, once each way (a dismissal let go of appears again unseen).
@property (nonatomic) BOOL counted;
@end

// Sheets on screen now (one at most in practice).
static NSInteger sg_sheetsShowing;

BOOL SGMixDJSheetShowing(void) {
    return sg_sheetsShowing > 0;
}

@implementation SGMixDJSheet

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if (@available(iOS 26.0, *)) self.view.backgroundColor = UIColor.clearColor;
    else self.view.backgroundColor = UIColor.blackColor;

    self.close = [SGMixDJCloseButton closeButton];
    [self.close addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.close];

    self.heading = label(17, UIFontWeightSemibold, 1);
    self.heading.text = SGL(@"menu.dj", @"DJ");
    self.heading.textAlignment = NSTextAlignmentCenter;
    self.heading.accessibilityTraits = UIAccessibilityTraitHeader;
    [self.view addSubview:self.heading];
    // The DJ's switch, on the heading's line, which names it: it stays in reach however far the sheet is scrolled, and
    // leaves the header under it to the headset and the name.
    self.toggle = [UISwitch new];
    self.toggle.onTintColor = accent();
    self.toggle.accessibilityLabel = SGL(@"menu.dj", @"DJ");
    [self.toggle addTarget:self action:@selector(toggled) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.toggle];

    self.scroll = [SGMixDJScrollView new];
    self.scroll.delaysContentTouches = NO;
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scroll];

    // Keep the headset and name together. The fixed bar can show the live meter even after scrolling.
    self.hero = [UIView new];
    [self.scroll addSubview:self.hero];
    // Seen only: the name beside it says who it is, so VoiceOver does not stop on it.
    self.headset = [UIImageView new];
    self.headset.contentMode = UIViewContentModeCenter;
    self.headset.isAccessibilityElement = NO;
    [self.hero addSubview:self.headset];
    // On air replaces the fixed heading only while speaking. VoiceOver hears the DJ directly.
    self.onAir = [UIView new];
    self.onAir.alpha = 0;
    self.onAir.userInteractionEnabled = NO;
    self.onAir.accessibilityElementsHidden = YES;
    // Three bars, a level meter that moves only while the DJ talks.
    self.bars = [UIView new];
    for (int i = 0; i < 3; i++) {
        UIView *bar = [UIView new];
        bar.backgroundColor = SGBrandLilac();
        bar.layer.cornerRadius = 1.5;
        bar.layer.anchorPoint = CGPointMake(0.5, 1);
        [self.bars addSubview:bar];
    }
    [self.onAir addSubview:self.bars];
    self.onAirWord = label(13, UIFontWeightSemibold, 0.92);
    followTextSize(self.onAirWord, UIFontTextStyleFootnote);
    self.onAirWord.adjustsFontSizeToFitWidth = YES;
    self.onAirWord.minimumScaleFactor = 0.68;
    self.onAirWord.text = SGL(@"settings.mixdj.on_air", @"On air");
    [self.onAir addSubview:self.onAirWord];
    self.onAirDot = [UIView new];
    self.onAirDot.backgroundColor = SGBrandOnAir();
    self.onAirDot.layer.cornerRadius = 3.5;
    [self.onAir addSubview:self.onAirDot];
    [self.view addSubview:self.onAir];
    self.heroTitle = [UILabel new];
    self.heroTitle.font = SGBrandDisplayFont(24, UIFontTextStyleTitle2);
    self.heroTitle.adjustsFontForContentSizeCategory = YES;
    self.heroTitle.textColor = UIColor.whiteColor;
    self.heroTitle.adjustsFontSizeToFitWidth = YES;
    self.heroTitle.minimumScaleFactor = 0.7;
    [self.hero addSubview:self.heroTitle];
    // It follows the listener's text size, as the card under the header does; showHeroLine sets its font the same way.
    self.heroLine = quietLabel(15, UIFontWeightRegular);
    followTextSize(self.heroLine, UIFontTextStyleSubheadline);
    self.heroLine.numberOfLines = 2;
    [self.hero addSubview:self.heroLine];
    UIButtonConfiguration *mix = [UIButtonConfiguration filledButtonConfiguration];
    mix.title = SGL(@"settings.mixdj.shuffle", @"Mix it up");
    mix.image = [UIImage systemImageNamed:@"shuffle" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]];
    mix.imagePadding = 7;
    mix.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    mix.baseBackgroundColor = SGBrandMirror();
    mix.baseForegroundColor = UIColor.blackColor;
    mix.contentInsets = NSDirectionalEdgeInsetsMake(11, 12, 11, 12);
    mix.titleLineBreakMode = NSLineBreakByWordWrapping;
    mix.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = [attributes mutableCopy];
        styled[NSFontAttributeName] = scaled([UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], UIFontTextStyleSubheadline);
        return styled;
    };
    self.mixUp = [UIButton buttonWithConfiguration:mix primaryAction:nil];
    self.mixUp.accessibilityHint = SGL(@"settings.mixdj.shuffle_hint", @"Switches to another of your mixes at random.");
    [self.mixUp addTarget:self action:@selector(mixItUp) forControlEvents:UIControlEventTouchUpInside];
    [self.hero addSubview:self.mixUp];
    // How often the DJ talks, beside Mix it up, so quieting it is a tap from the player rather than a trip to Settings.
    UIButtonConfiguration *talk = [UIButtonConfiguration filledButtonConfiguration];
    talk.imagePadding = 6;
    talk.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    talk.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    talk.contentInsets = mix.contentInsets;
    talk.baseForegroundColor = UIColor.whiteColor;
    talk.titleLineBreakMode = NSLineBreakByWordWrapping;
    talk.titleTextAttributesTransformer = mix.titleTextAttributesTransformer;
    self.talk = [UIButton buttonWithConfiguration:talk primaryAction:nil];
    self.talk.showsMenuAsPrimaryAction = YES;
    self.talk.accessibilityHint = SGL(@"settings.mixdj.talk_action", @"Chooses how often the DJ talks over the music.");
    [self.hero addSubview:self.talk];
    UIButtonConfiguration *chat = [talk copy];
    chat.image = [UIImage systemImageNamed:@"bubble.left.and.bubble.right"];
    chat.title = SGL(@"settings.echo.make", @"Ask Echo for a playlist");
    self.chat = [UIButton buttonWithConfiguration:chat primaryAction:nil];
    [self.chat addTarget:self action:@selector(openChat) forControlEvents:UIControlEventTouchUpInside];
    [self.hero addSubview:self.chat];
    UIButtonConfiguration *stage = [talk copy];
    stage.image = [UIImage systemImageNamed:@"person.spatialaudio.fill"];
    stage.title = SGL(@"settings.echostage.title", @"Echo Stage");
    self.stageMixer = [UIButton buttonWithConfiguration:stage primaryAction:nil];
    [self.stageMixer addTarget:self action:@selector(openStage) forControlEvents:UIControlEventTouchUpInside];
    [self.hero addSubview:self.stageMixer];
    self.heroWords = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:self.hero];
    self.heroWords.accessibilityTraits = UIAccessibilityTraitHeader;
    self.hero.accessibilityElements = @[self.heroWords, self.mixUp, self.talk, self.chat, self.stageMixer];

    // What it picked for the song playing.
    self.card = [self cardView];
    self.cardCaption = quietLabel(13, UIFontWeightSemibold);
    self.cardTitle = [UILabel new];
    self.cardTitle.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    self.cardTitle.numberOfLines = 2;
    self.cardCaption.textColor = SGBrandAccentText();
    self.cardCaption.numberOfLines = 0;
    self.cardTitle.textColor = UIColor.whiteColor;
    self.cardArtist = label(15, UIFontWeightRegular, 0.7);
    self.cardArtist.numberOfLines = 2;
    self.cardLine = label(14, UIFontWeightRegular, 0.9);
    self.cardLine.numberOfLines = 0;
    self.cardBy = quietLabel(13, UIFontWeightRegular);
    self.cardBy.numberOfLines = 0;
    self.cardAhead = label(13, UIFontWeightRegular, 0.7);
    self.cardAhead.numberOfLines = 0;
    // The card's words follow the listener's text size; the layout measures them (viewDidLayoutSubviews).
    followTextSize(self.cardCaption, UIFontTextStyleFootnote);
    followTextSize(self.cardTitle, UIFontTextStyleTitle3);
    followTextSize(self.cardArtist, UIFontTextStyleSubheadline);
    followTextSize(self.cardLine, UIFontTextStyleSubheadline);
    followTextSize(self.cardBy, UIFontTextStyleCaption1);
    [self.card addSubview:self.cardAhead];
    // When AutoMix brings the pick in, and what the DJ has ready to say over it.
    self.cardBlend = label(13, UIFontWeightMedium, 0.8);
    self.cardBlend.numberOfLines = 0;
    [self.card addSubview:self.cardBlend];
    self.cardSay = label(13, UIFontWeightRegular, 0.85);
    self.cardSay.numberOfLines = 0;
    [self.card addSubview:self.cardSay];
    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = UIColor.whiteColor;
    for (UIView *view in @[self.cardCaption, self.cardTitle, self.cardArtist, self.cardLine, self.cardBy, self.spinner]) [self.card addSubview:view];
    UIButtonConfiguration *playNext = [UIButtonConfiguration filledButtonConfiguration];
    playNext.title = SGL(@"settings.mixdj.play_next", @"Play next");
    playNext.image = [UIImage systemImageNamed:@"text.insert"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]]
        ?: [UIImage systemImageNamed:@"play.fill"];
    playNext.imagePadding = 8;
    playNext.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    playNext.baseBackgroundColor = SGBrandUltraviolet();
    playNext.baseForegroundColor = UIColor.whiteColor;
    playNext.titleLineBreakMode = NSLineBreakByWordWrapping;
    self.playNext = [UIButton buttonWithConfiguration:playNext primaryAction:nil];
    self.playNext.hidden = YES;
    [self.playNext addTarget:self action:@selector(acceptSuggestion) forControlEvents:UIControlEventTouchUpInside];
    [self.card addSubview:self.playNext];

    // Steering the next songs (MixDJ.h), in the tag of each button.
    self.steerNote = quietLabel(14, UIFontWeightSemibold);
    followTextSize(self.steerNote, UIFontTextStyleFootnote);
    self.steerNote.numberOfLines = 0;
    [self.scroll addSubview:self.steerNote];
    UIButtonConfiguration *undo = [UIButtonConfiguration plainButtonConfiguration];
    undo.title = SGL(@"settings.mixdj.undo", @"Undo");
    undo.baseForegroundColor = SGBrandAccentText();
    undo.contentInsets = NSDirectionalEdgeInsetsMake(4, 8, 4, 4);
    undo.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = [attributes mutableCopy];
        styled[NSFontAttributeName] = scaled([UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], UIFontTextStyleFootnote);
        return styled;
    };
    self.undo = [UIButton buttonWithConfiguration:undo primaryAction:nil];
    self.undo.hidden = YES;
    [self.undo addTarget:self action:@selector(undoBan) forControlEvents:UIControlEventTouchUpInside];
    [self.scroll addSubview:self.undo];
    // In sentence case, as every label of the sheet is; a quiet capsule each, outlined in lilac while its tick shows.
    NSArray<NSArray<NSString *> *> *steers = @[
        @[SGL(@"settings.mixdj.energy", @"More energy"), @"bolt.fill", SGL(@"settings.mixdj.energy_hint", @"Favors louder, faster songs for the next 10 picks.")],
        @[SGL(@"settings.mixdj.calmer", @"Calmer"), @"leaf.fill", SGL(@"settings.mixdj.calmer_hint", @"Favors quieter, slower songs for the next 10 picks.")],
        @[SGL(@"settings.mixdj.similar", @"More like this"), @"sparkles", SGL(@"settings.mixdj.similar_hint", @"Favors similar songs for the next 6 picks.")],
        @[SGL(@"settings.mixdj.exclude", @"Not this artist"), @"hand.thumbsdown.fill", SGL(@"settings.mixdj.exclude_hint", @"Keeps this artist out of the DJ's picks for about a month.")],
    ];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < steers.count; i++) {
        UIButtonConfiguration *steer = [UIButtonConfiguration filledButtonConfiguration];
        steer.title = steers[i][0];
        steer.image = [UIImage systemImageNamed:steers[i][1] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightBold]];
        steer.imagePadding = 6;
        steer.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        steer.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
        steer.baseForegroundColor = UIColor.whiteColor;
        // A long name (Not Florence + The Machine) goes on to a second line; the text follows the listener's text size.
        steer.titleLineBreakMode = NSLineBreakByWordWrapping;
        steer.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
            NSMutableDictionary *styled = [attributes mutableCopy];
            styled[NSFontAttributeName] = scaled([UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], UIFontTextStyleSubheadline);
            return styled;
        };
        UIButton *button = [UIButton buttonWithConfiguration:steer primaryAction:nil];
        button.tag = (NSInteger)i;
        button.accessibilityHint = steers[i][2];
        [button addTarget:self action:@selector(steer:) forControlEvents:UIControlEventTouchUpInside];
        [self.scroll addSubview:button];
        [buttons addObject:button];
    }
    self.steerButtons = buttons;

    // The sections' headings stay under the DJ's name in size, so the header is the one thing set large.
    self.vibeHeading = [UILabel new];
    self.vibeHeading.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    self.vibeHeading.textColor = UIColor.whiteColor;
    self.vibeHeading.numberOfLines = 0;
    followTextSize(self.vibeHeading, UIFontTextStyleHeadline);
    self.vibeHeading.text = SGL(@"settings.mixdj.pick", @"Pick a vibe");
    self.vibeHeading.accessibilityTraits = UIAccessibilityTraitHeader;
    [self.scroll addSubview:self.vibeHeading];
    self.refresh = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.refresh setImage:[UIImage systemImageNamed:@"arrow.clockwise" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    self.refresh.tintColor = SGBrandAccentText();
    self.refresh.accessibilityLabel = SGL(@"settings.mixdj.reload", @"Reload your mixes");
    [self.refresh addTarget:self action:@selector(reload) forControlEvents:UIControlEventTouchUpInside];
    [self.scroll addSubview:self.refresh];
    // While the mixes load, the reload button turns into a spinner; the list from last time stays as it is.
    self.refreshing = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.refreshing.color = SGBrandAccentText();
    self.refreshing.hidesWhenStopped = YES;
    [self.scroll addSubview:self.refreshing];
    self.vibeNote = quietLabel(13, UIFontWeightRegular);
    self.vibeNote.numberOfLines = 0;
    followTextSize(self.vibeNote, UIFontTextStyleFootnote);
    [self.scroll addSubview:self.vibeNote];

    // The vibes Claude makes from the listener's listening.
    self.madeHeading = [UILabel new];
    self.madeHeading.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    self.madeHeading.textColor = UIColor.whiteColor;
    self.madeHeading.numberOfLines = 0;
    followTextSize(self.madeHeading, UIFontTextStyleHeadline);
    self.madeHeading.text = SGL(@"settings.mixdj.listening", @"From your listening");
    self.madeHeading.accessibilityTraits = UIAccessibilityTraitHeader;
    [self.scroll addSubview:self.madeHeading];
    self.madeNote = quietLabel(13, UIFontWeightRegular);
    self.madeNote.numberOfLines = 0;
    followTextSize(self.madeNote, UIFontTextStyleFootnote);
    [self.scroll addSubview:self.madeNote];
    UIButtonConfiguration *make = [UIButtonConfiguration filledButtonConfiguration];
    make.image = [UIImage systemImageNamed:@"wand.and.stars" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]];
    make.imagePadding = 7;
    make.titleLineBreakMode = NSLineBreakByWordWrapping;
    make.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    make.baseBackgroundColor = SGBrandUltraviolet();
    make.baseForegroundColor = UIColor.whiteColor;
    make.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *attributes) {
        NSMutableDictionary *styled = [attributes mutableCopy];
        styled[NSFontAttributeName] = scaled([UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], UIFontTextStyleSubheadline);
        return styled;
    };
    self.make = [UIButton buttonWithConfiguration:make primaryAction:nil];
    self.make.accessibilityHint = SGL(@"settings.mixdj.create_hint", @"Echo can make vibes from your listening history with an API key.");
    [self.make addTarget:self action:@selector(makeVibes) forControlEvents:UIControlEventTouchUpInside];
    [self.scroll addSubview:self.make];

    // The DJ's settings, one row at the foot: who picks and the voice, and everything else a tap away. The key, when
    // there is none, is asked for once, by the button above.
    self.settingsRow = [UIButton buttonWithType:UIButtonTypeCustom];
    self.settingsRow.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.settingsRow.layer.cornerRadius = 20;
    self.settingsRow.layer.cornerCurve = kCACornerCurveContinuous;
    [self.settingsRow addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    [self.settingsRow addTarget:self action:@selector(settingsPressed:) forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
    [self.settingsRow addTarget:self action:@selector(settingsReleased:)
               forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchDragExit | UIControlEventTouchCancel];
    self.settingsTitle = label(16, UIFontWeightSemibold, 1);
    self.settingsTitle.text = SGL(@"settings.mixdj.settings", @"DJ settings");
    self.settingsDetail = quietLabel(13, UIFontWeightRegular);
    self.settingsTitle.numberOfLines = 0;
    self.settingsDetail.numberOfLines = 0;
    followTextSize(self.settingsTitle, UIFontTextStyleBody);
    followTextSize(self.settingsDetail, UIFontTextStyleFootnote);
    UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]];
    chevron.tintColor = [UIColor colorWithWhite:1 alpha:0.35];
    chevron.contentMode = UIViewContentModeCenter;
    chevron.tag = 1;
    for (UIView *view in @[self.settingsTitle, self.settingsDetail, chevron]) {
        view.userInteractionEnabled = NO;
        [self.settingsRow addSubview:view];
    }
    self.settingsRow.isAccessibilityElement = YES;
    self.settingsRow.accessibilityTraits = UIAccessibilityTraitButton;
    self.settingsRow.accessibilityHint = SGL(@"settings.mixdj.settings_hint", @"Voice, brain and other DJ settings.");
    [self.scroll addSubview:self.settingsRow];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:SGMixDJChangedNotification object:nil];
    // Both posted on main (MixDJ.h, MixDJVoice.h), so a selector observer runs on main.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(speakingChanged) name:SGMixDJSpeakingNotification object:nil];
    // Reduce Motion turned on or off with the sheet up: the meter stops or starts at once.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(speakingChanged) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    // "Undone…" heard in full: VoiceOver goes on to the card (showUndo).
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(announcementDone:) name:UIAccessibilityAnnouncementDidFinishNotification object:nil];
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshClock) name:name object:nil];
    // The vibes made on this iPhone from what is played, made again once a day (with a key, only while Claude has made none).
    SGMixDJMakeLocalVibes();
    [self buildTiles];
    // Reload starts with an update, including the mixes kept from the previous visit.
    [self reload];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_clock invalidate];
}

// Spotify may keep playing in the background. Only count down on a visible sheet with a pick or Undo.
- (void)refreshClock {
    BOOL visible = self.counted && !self.presentedViewController &&
        UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
    if (visible) {
        [self showBlend];
        [self showUndo];
    }
    if (!visible || (!self.cardShowsPick && self.undo.hidden)) {
        [self.clock invalidate];
        self.clock = nil;
        return;
    }
    if (self.clock) return;
    __weak typeof(self) weak = self;
    self.clock = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        [weak refreshClock];
    }];
    self.clock.tolerance = 0.2;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.counted) {
        self.counted = YES;
        sg_sheetsShowing++;
    }
    [self refreshClock];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.counted) {
        self.counted = NO;
        sg_sheetsShowing = MAX(0, sg_sheetsShowing - 1);
    }
    [self refreshClock];
}

- (UIView *)cardView {
    UIView *card = [UIView new];
    card.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    card.layer.cornerRadius = 20;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    [self.scroll addSubview:card];
    return card;
}

- (void)dismiss {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)acceptSuggestion {
    if (!self.suggestion || self.suggestion != SGMixDJSuggestion()) return;
    SGMixDJPlayNext(self.suggestion);
    // A queue attempt posts its new stage synchronously. Announce the actual result, including a hand-queued song.
    NSString *status = nil;
    SGMixDJStage stage = SGMixDJCurrent(NULL, NULL, NULL, &status, NULL);
    if (stage == SGMixDJStageReady) return;
    BOOL queued = stage == SGMixDJStageQueued;
    [[UINotificationFeedbackGenerator new] notificationOccurred:queued ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeWarning];
    if (UIAccessibilityIsVoiceOverRunning())
        UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, queued ? self.cardCaption : status.length ? self.cardLine : self.cardTitle);
}

// Another of the user's mixes, at random: the DJ says the mood changed, as a tap on its tile would. The pick is
// SGMixDJMixItUp's, which the player's DJ menu uses too; the sheet then brings its tile into view.
- (void)openChat { SGShowEchoChat(self); }

- (void)mixItUp {
    NSString *uri = SGMixDJMixItUp();
    if (!uri) return;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    [self update];
    for (SGMixDJTile *tile in [self.tiles arrayByAddingObjectsFromArray:self.madeTiles ?: @[]]) {
        if (![tile.uri isEqualToString:uri]) continue;
        [self.scroll scrollRectToVisible:CGRectInset(tile.frame, 0, -20) animated:!UIAccessibilityIsReduceMotionEnabled()];
        if (UIAccessibilityIsVoiceOverRunning()) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, tile.name);
        break;
    }
}

// A nudge (MixDJ.h, which gives the tap): the button shows a tick until the nudge has taken effect (a song's details or
// mix may be fetched first, or a brain's answer awaited), and the card and the note above the buttons say what changed.
// The tick stays a moment at least, and goes after ten seconds whatever happens.
- (void)steer:(UIButton *)button {
    if (!SGMixDJCanSteer()) return;
    NSUInteger before = SGMixDJSteersApplied();
    if (!SGMixDJSteerTo((SGMixDJSteer)button.tag)) return;
    [self untick];
    UIButtonConfiguration *was = button.configuration, *done = [was copy];
    done.image = [UIImage systemImageNamed:@"checkmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightBold]];
    // The capsule keeps its quiet fill; a 1 pt lilac outline and the tick say the nudge is taken.
    UIBackgroundConfiguration *outlined = [done.background copy];
    outlined.strokeColor = SGBrandAccentText();
    outlined.strokeWidth = 1;
    done.background = outlined;
    button.configuration = done;
    self.ticked = button;
    self.tickedWas = was;
    self.tickUntil = before + 1;
    self.tickedAt = CFAbsoluteTimeGetCurrent();
    __weak typeof(self) weak = self;
    __weak UIButton *weakButton = button;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weak update]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (weak.ticked == weakButton && weakButton) [weak untick];
    });
    [self update];
}

// A new text size: the steering buttons take it (their titles' font is made as they are drawn) and everything is laid
// out again.
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous && [previous.preferredContentSizeCategory isEqualToString:self.traitCollection.preferredContentSizeCategory]) return;
    if (!self.isViewLoaded) return;
    for (UIButton *button in self.steerButtons) [button setNeedsUpdateConfiguration];
    [self.mixUp setNeedsUpdateConfiguration];
    [self.talk setNeedsUpdateConfiguration];
    [self.make setNeedsUpdateConfiguration];
    [self.undo setNeedsUpdateConfiguration];
    // The card's lines with fonts of their own (the blend, what the DJ will say, the set ahead) are made again at the new size.
    self.cardBlend.attributedText = nil;
    [self showBlend];
    [self update];
    [self.view setNeedsLayout];
}

- (void)undoBan {
    self.undoneAt = CFAbsoluteTimeGetCurrent();
    SGMixDJUndoBan();
    [self update];
}

- (void)announcementDone:(NSNotification *)note {
    // Only "Undone…" itself: the announcement Undo cut short also ends here, and moving on then would cut "Undone…".
    NSString *said = note.userInfo[UIAccessibilityAnnouncementKeyStringValue];
    if (![said isKindOfClass:NSString.class] || ![said hasPrefix:@"Undone"]) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self focusCardAfterAnnouncement]; });
}

- (void)focusCardAfterAnnouncement {
    if (!self.cardAfterAnnouncement) return;
    self.cardAfterAnnouncement = NO;
    if (self.isViewLoaded && self.view.window) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.card);
}

// Undo shows while the ban just given can be taken back, and goes once it can't.
- (void)showUndo {
    NSString *banned = SGMixDJOn() ? SGMixDJUndoableBan() : nil;
    BOOL shown = banned != nil;
    if (shown) self.undo.accessibilityLabel = [NSString stringWithFormat:@"Undo “Not %@”", banned];
    if (self.undo.hidden != !shown) {
        // VoiceOver on Undo as it goes is not left on nothing: it moves to the card, which says what is up next.
        BOOL focused = !shown && UIAccessibilityIsVoiceOverRunning() && self.undo.accessibilityElementIsFocused;
        self.undo.hidden = !shown;
        [self.view setNeedsLayout];
        // Undo just tapped: "Undone…" is announced first and heard in full, then VoiceOver goes to the card (or after 4 s
        // at most), so neither cuts the other off.
        if (focused && CFAbsoluteTimeGetCurrent() - self.undoneAt < 1) {
            self.cardAfterAnnouncement = YES;
            NSUInteger wait = ++self.cardWait;
            __weak typeof(self) weak = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weak.cardWait == wait) [weak focusCardAfterAnnouncement];
            });
        } else if (focused) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, self.card);
    }
}

// The ticked button as it was, its title kept (Not <artist> follows the song playing).
- (void)untick {
    UIButton *button = self.ticked;
    if (button && self.tickedWas) {
        UIButtonConfiguration *back = button.configuration;
        back.image = self.tickedWas.image;
        back.baseBackgroundColor = self.tickedWas.baseBackgroundColor;
        // Its outline goes with the tick.
        back.background = [self.tickedWas.background copy];
        button.configuration = back;
    }
    self.ticked = nil;
    self.tickedWas = nil;
}

// The bars bounce while the DJ talks and rest low while it is quiet, dimmer while it is off. Under Reduce Motion they
// stand at a talking level instead of bouncing. Core Animation runs the bounce, so no display link is involved.
- (void)animateBars {
    BOOL on = SGMixDJOn(), talking = SGMixDJSpeaking();
    BOOL still = UIAccessibilityIsReduceMotionEnabled();
    NSArray<NSNumber *> *speeds = @[@0.42, @0.31, @0.5], *standing = @[@0.55, @0.95, @0.7];
    self.bars.alpha = on || talking ? 1 : 0.45;
    for (NSUInteger i = 0; i < self.bars.subviews.count; i++) {
        UIView *bar = self.bars.subviews[i];
        if (!talking || still) {
            [bar.layer removeAnimationForKey:@"level"];
            CGAffineTransform rest = CGAffineTransformMakeScale(1, talking ? standing[i].doubleValue : 0.3);
            // Every layout pass comes through here: only a change moves the bar.
            if (CGAffineTransformEqualToTransform(bar.transform, rest)) continue;
            [UIView animateWithDuration:still ? 0 : 0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
                bar.transform = rest;
            } completion:nil];
            continue;
        }
        if ([bar.layer animationForKey:@"level"]) continue;
        bar.transform = CGAffineTransformIdentity;
        CABasicAnimation *level = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
        level.fromValue = @0.25;
        level.toValue = @1;
        level.duration = speeds[i].doubleValue;
        level.autoreverses = YES;
        level.repeatCount = HUGE_VALF;
        level.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        level.beginTime = CACurrentMediaTime() + 0.1 * i;
        // Held at its first level through the stagger, rather than standing full height until it starts.
        level.fillMode = kCAFillModeBackwards;
        [bar.layer addAnimation:level forKey:@"level"];
    }
}

// The DJ started or stopped talking, or moved to its next sentence: the meter, On air and the line under its name.
- (void)speakingChanged {
    if (!self.isViewLoaded) return;
    [self animateBars];
    [self showOnAir:YES];
    [self showHeroLine:YES];
}

// On air shows while the DJ talks, and only then.
- (void)showOnAir:(BOOL)animated {
    BOOL talking = SGMixDJSpeaking();
    void (^show)(void) = ^{
        self.onAir.alpha = talking ? 1 : 0;
        self.heading.alpha = talking ? 0 : 1;
    };
    if (animated) [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:show completion:nil];
    else show();
}

// What VoiceOver reads for the header: the DJ's name, then the line under it, as one stop.
- (void)describeHeader {
    NSString *name = self.heroTitle.text ?: @"", *line = self.heroLine.text;
    self.heroWords.accessibilityLabel = line.length ? [NSString stringWithFormat:@"%@. %@", name, line] : name;
}

// Under the DJ's name: what it is saying while it talks, in quotes, else what it plays. At the listener's text size.
- (void)showHeroLine:(BOOL)animated {
    NSString *spoken = SGMixDJSpokenLine();
    NSString *text;
    UIFont *font;
    if (spoken.length) {
        text = [NSString stringWithFormat:@"“%@”", spoken];
        UIFont *base = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
        UIFontDescriptor *italic = [base.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic];
        font = scaled(italic ? [UIFont fontWithDescriptor:italic size:15] : base, UIFontTextStyleSubheadline);
    } else {
        BOOL on = SGMixDJOn();
        NSString *vibeName = SGMixDJVibeName();
        text = !on ? SGL(@"settings.mixdj.off_hint", @"Turn on the DJ to get song suggestions.")
             : SGMixDJSuggestionsOnly() ? SGL(@"settings.mixdj.suggestions_only", @"Suggestions only")
             : vibeName ? [NSString stringWithFormat:SGL(@"settings.mixdj.from_vibe", @"Picking from %@"), vibeName]
                        : SGL(@"settings.mixdj.following", @"Following the songs wherever they go");
        font = scaled([UIFont systemFontOfSize:15 weight:UIFontWeightRegular], UIFontTextStyleSubheadline);
    }
    if ([self.heroLine.text isEqualToString:text] && [self.heroLine.font isEqual:font]) return;
    void (^apply)(void) = ^{
        self.heroLine.text = text;
        self.heroLine.font = font;
        self.heroLine.textColor = spoken.length ? [UIColor colorWithWhite:1 alpha:0.95] : SGQuietText();
    };
    if (animated && self.heroLine.window) [UIView transitionWithView:self.heroLine duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil];
    else apply();
    [self describeHeader];
    [self.view setNeedsLayout];
}

- (void)settingsPressed:(UIButton *)row {
    [UIView animateWithDuration:0.1 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
    } completion:nil];
}

- (void)settingsReleased:(UIButton *)row {
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        row.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    } completion:nil];
}

// Mod Settings > DJ over the sheet, in a navigation controller of its own with a close button, dark like the sheet;
// the sheet shows what changed there once it goes.
- (void)openSettings { [self openPage:SGMixDJSettingsPage()]; }
- (void)openStage { [self openPage:SGEchoStageMixer()]; }

- (void)openPage:(UIViewController *)page {
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    navigation.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    __weak typeof(self) weak = self;
    __weak UINavigationController *weakNavigation = navigation;
    page.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        primaryAction:[UIAction actionWithHandler:^(UIAction *action) {
            [weakNavigation dismissViewControllerAnimated:YES completion:^{ [weak update]; }];
        }]];
    SGPresentDark(navigation);
    navigation.presentationController.delegate = self;
    [self presentViewController:navigation animated:YES completion:^{ [weak refreshClock]; }];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    [self update];
}

// Talk's choices, short enough for the hero's button; the menu says them in full (SGMixDJTalkChoices).
static NSString *talkShort(SGMixDJTalk mode) {
    switch (mode) {
        case SGMixDJTalkOff: return SGL(@"common.off", @"Off");
        case SGMixDJTalkMoods: return SGL(@"settings.mixdj.moods_short", @"Moods");
        case SGMixDJTalkSometimes: return SGL(@"settings.mixdj.few_short", @"Every few");
        case SGMixDJTalkEverySong: return SGL(@"settings.mixdj.every", @"Every song");
    }
    return @"";
}

- (void)showTalk {
    SGMixDJTalk mode = SGMixDJTalkMode();
    NSArray<NSString *> *choices = SGMixDJTalkChoices();
    UIButtonConfiguration *talk = self.talk.configuration;
    NSString *symbol = mode == SGMixDJTalkOff ? @"speaker.slash.fill" : @"waveform";
    talk.image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]];
    talk.title = [NSString stringWithFormat:SGL(@"settings.mixdj.talk_mode", @"Talk: %@"), talkShort(mode)];
    self.talk.configuration = talk;
    self.talk.accessibilityLabel = SGL(@"settings.mixdj.talk", @"Talk");
    self.talk.accessibilityValue = (NSUInteger)mode < choices.count ? choices[mode] : nil;
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    __weak typeof(self) weak = self;
    for (NSUInteger i = 0; i < choices.count; i++) {
        UIAction *choice = [UIAction actionWithTitle:choices[i] image:nil identifier:nil handler:^(UIAction *action) {
            SGSetInt(SGKeyMixDJTalk, (NSInteger)i);
            // Apply changes immediately, including stopping a line when switched off.
            SGMixDJVoiceSettingsChanged();
            [[UISelectionFeedbackGenerator new] selectionChanged];
            [weak showTalk];
        }];
        choice.state = i == (NSUInteger)mode ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:choice];
    }
    self.talk.menu = [UIMenu menuWithTitle:SGL(@"settings.mixdj.frequency", @"How often the DJ talks") children:items];
    [self.view setNeedsLayout];
}

- (void)toggled {
    SGMixDJSetOn(self.toggle.on);
}

// Why no vibes were made, for the note under the heading. What comes as a sentence is said as it is; a bare reason
// from the request (a status, "the answer was cut off") is put in one that says what happened and what to do.
static NSString *makeErrorText(NSString *error) {
    if (!error.length || [error hasSuffix:@"."] || [error hasSuffix:@"…"]) return error;
    return [NSString stringWithFormat:@"Echo couldn't make vibes (%@). Try again in a moment.", error];
}

// Ask for the selected provider’s key before making vibes.
- (void)makeVibes {
    if (!SGMixDJHasKey()) {
        [self askKey];
        return;
    }
    if (SGMixDJMakingVibes()) return;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    self.makeError = nil;
    __weak typeof(self) weak = self;
    SGMixDJMakeVibes(^(NSString *error) {
        // A request the hold stopped is not news: the note says the hold itself.
        weak.makeError = SGMixDJCloudHeldError(error) ? nil : makeErrorText(error);
        // Claude made none (out of credits, a refused key) and none are kept: the phone's own stand in.
        if (error && !SGMixDJMadeVibes().count) SGMixDJMakeLocalVibesAgain();
        [weak buildTiles];
        [weak update];
    });
    [self update];
}

- (void)askKey {
    __weak typeof(self) weak = self;
    SGMixDJAskForKey(^{ [weak update]; });
}

- (void)reload {
    if (self.loading) return;
    self.loading = YES;
    self.loadError = nil;
    [self update];
    __weak typeof(self) weak = self;
    SGMixDJLoadMixes(^(NSArray<NSDictionary *> *mixes, NSString *error) {
        weak.loading = NO;
        weak.loadError = error;
        // update rebuilds the tiles only when what they show changed: most opens bring the same mixes back.
        [weak update];
    });
}

// The playlist playing, when it is not a mix offered already.
- (NSDictionary *)playingPlaylist:(NSArray<NSDictionary *> *)mixes {
    NSString *context = SGMixDJPlayingPlaylist();
    if (!context) return nil;
    for (NSDictionary *mix in mixes) if ([mix[@"uri"] isEqualToString:context]) return nil;
    BOOL chosen = [SGMixDJVibeURI() isEqualToString:context];
    return @{@"uri": context, @"name": chosen ? SGMixDJVibeName() : SGL(@"settings.mixdj.current_playlist", @"Current playlist"),
             @"detail": @"The playlist playing now"};
}

- (void)buildTiles {
    for (SGMixDJTile *tile in self.tiles) [tile removeFromSuperview];
    NSMutableArray<SGMixDJTile *> *tiles = [NSMutableArray array];
    [tiles addObject:[[SGMixDJTile alloc] initWithMix:@{@"name": SGL(@"settings.mixdj.auto_vibe", @"Follow playlist"), @"automatic": @YES,
                                                        @"detail": SGL(@"settings.mixdj.auto_vibe_detail", @"Otherwise follow the song")}
                                                symbol:@"music.note.list"]];
    [tiles addObject:[[SGMixDJTile alloc] initWithMix:@{@"name": SGL(@"settings.mixdj.follow", @"Follow the song"), @"detail": @"No vibe, just flow"} symbol:@"arrow.triangle.branch"]];
    NSArray<NSDictionary *> *mixes = SGMixDJKnownMixes();
    NSDictionary *playing = [self playingPlaylist:mixes];
    if (playing) [tiles addObject:[[SGMixDJTile alloc] initWithMix:playing symbol:@"play.circle.fill"]];
    // A vibe chosen from a playlist that is neither offered nor playing still shows, so it can be seen and changed.
    NSString *vibe = SGMixDJVibeURI();
    BOOL listed = !vibe || [playing[@"uri"] isEqualToString:vibe];
    for (NSDictionary *mix in [mixes arrayByAddingObjectsFromArray:SGMixDJMadeVibes()]) if ([mix[@"uri"] isEqualToString:vibe]) listed = YES;
    if (!listed) [tiles addObject:[[SGMixDJTile alloc] initWithMix:@{@"uri": vibe, @"name": SGMixDJVibeName(), @"detail": @"Your vibe"} symbol:@"music.note.list"]];
    for (NSDictionary *mix in mixes) [tiles addObject:[[SGMixDJTile alloc] initWithMix:mix symbol:nil]];
    for (SGMixDJTile *tile in tiles) {
        [tile addTarget:self action:@selector(chose:) forControlEvents:UIControlEventTouchUpInside];
        [self.scroll addSubview:tile];
    }
    self.tiles = tiles;
    for (SGMixDJTile *tile in self.madeTiles) [tile removeFromSuperview];
    // Each made vibe on a color of its own, so the grid reads as several moods, not one. The one purple among them is
    // the DJ's ultraviolet, and none is near On air's red (Core/SGBrand.h). Teal, orange, blue, green and brown at one
    // weight with it: the white symbol reads at 5:1 or better on each (the system's own run from 2.0 to 3.7).
    NSArray<UIColor *> *tints = @[SGBrandUltraviolet(), SGColorRGB(0x0E7C86), SGColorRGB(0xC2410C),
                                  SGColorRGB(0x2563EB), SGColorRGB(0x15803D), SGColorRGB(0x8A5A2B)];
    NSArray<NSString *> *symbols = @[@"dot.radiowaves.left.and.right", @"sparkles", @"music.quarternote.3", @"waveform",
                                     @"headphones", @"music.mic"];
    NSMutableArray<SGMixDJTile *> *made = [NSMutableArray array];
    NSArray<NSDictionary *> *vibes = SGMixDJMadeVibes();
    for (NSUInteger i = 0; i < vibes.count; i++) {
        NSMutableDictionary *shown = [vibes[i] mutableCopy];
        shown[@"tint"] = tints[i % tints.count];
        SGMixDJTile *tile = [[SGMixDJTile alloc] initWithMix:shown symbol:symbols[i % symbols.count]];
        [tile addTarget:self action:@selector(chose:) forControlEvents:UIControlEventTouchUpInside];
        [self.scroll addSubview:tile];
        [made addObject:tile];
    }
    self.madeTiles = made;
    self.signature = [self tilesSignature];
    [self.view setNeedsLayout];
}

- (void)chose:(SGMixDJTile *)tile {
    [[UISelectionFeedbackGenerator new] selectionChanged];
    if (tile.automatic) {
        SGMixDJFollowPlaylist();
    } else if (!tile.uri) {
        SGMixDJSetVibe(nil, nil);
    } else {
        SGMixDJSetVibe(tile.uri, tile.name);
    }
    if (!SGMixDJOn()) SGMixDJSetOn(YES);
    [self update];
}

static NSString *clockTime(NSTimeInterval seconds) {
    long whole = lround(MAX(0, seconds));
    return [NSString stringWithFormat:@"%ld:%02ld", whole / 60, whole % 60];
}

// Under the pick: when AutoMix brings it in, from AutoMix's plan (read only, as the Live Activity reads it). The time is
// the song's own, the one on the player's scrubber; once Spotify has moved on to the pick, or the blend has begun, it
// says so instead. Empty without a plan for this pick.
- (void)showBlend {
    if (!self.isViewLoaded) return;
    NSString *text;
    NSDate *start, *end;
    NSString *into;
    NSString *pick = self.cardShowsPick ? self.cardTitle.text : nil;
    if (pick.length && SGAutoMixUpcoming(&start, &end, &into) && (!into.length || [into caseInsensitiveCompare:pick] == NSOrderedSame)) {
        NSTimeInterval until = start.timeIntervalSinceNow, length = [end timeIntervalSinceDate:start];
        SPTPlayerState *state = SGPlayerState();
        BOOL onOld = state && !state.isPaused && [state.track.trackTitle caseInsensitiveCompare:pick] != NSOrderedSame;
        NSString *span = [NSString stringWithFormat:@"%.0f s", MAX(1, length)];
        if (until <= 0) text = [NSString stringWithFormat:@"Blending in now, over %@", span];
        else if (onOld) text = [NSString stringWithFormat:@"Blends in at %@, over %@", clockTime(state.position + until), span];
        else text = [NSString stringWithFormat:@"Blend starts in %@, over %@", until < 60 ? [NSString stringWithFormat:@"%.0f s", ceil(until)] : clockTime(until), span];
    }
    if (self.cardBlend.attributedText.length && [self.cardBlend.accessibilityLabel isEqualToString:text]) return;
    if (!text && !self.cardBlend.attributedText.length) return;
    NSAttributedString *shown = nil;
    if (text) {
        UIFont *font = scaled([UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium], UIFontTextStyleFootnote);
        NSMutableAttributedString *line = [NSMutableAttributedString new];
        // AutoMix's own mark, as on its page and pill (Shared/AutoMix/AutoMixMark.h): its two rings about as tall as
        // the line's capitals and centered on them, in the listener's accent as the symbol before it was.
        UIImage *rings = [SGAutoMixMark(ceil(font.capHeight) + 2) imageWithTintColor:accent() renderingMode:UIImageRenderingModeAlwaysOriginal];
        if (rings) {
            NSTextAttachment *attachment = [NSTextAttachment textAttachmentWithImage:rings];
            attachment.bounds = CGRectMake(0, (font.capHeight - rings.size.height) / 2, rings.size.width, rings.size.height);
            [line appendAttributedString:[NSAttributedString attributedStringWithAttachment:attachment]];
            [line appendAttributedString:[[NSAttributedString alloc] initWithString:@"  "]];
        }
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:text]];
        [line addAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.8]}
                      range:NSMakeRange(0, line.length)];
        shown = line;
    }
    BOOL was = self.cardBlend.attributedText.length > 0;
    self.cardBlend.attributedText = shown;
    self.cardBlend.accessibilityLabel = text;
    if (was != (shown != nil)) [self.view setNeedsLayout];
}

// The rest of Claude's set as a list: the number in tabular digits, the title, and its artist quieter.
static NSAttributedString *aheadList(NSArray<NSString *> *ahead) {
    if (!ahead.count) return nil;
    NSMutableAttributedString *list = [NSMutableAttributedString new];
    // Its caption, as the card's own (Up next) is written.
    [list appendAttributedString:[[NSAttributedString alloc] initWithString:@"Then" attributes:@{
        NSFontAttributeName: scaled([UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], UIFontTextStyleFootnote),
        NSForegroundColorAttributeName: SGQuietText()}]];
    NSMutableParagraphStyle *rows = [NSMutableParagraphStyle new];
    rows.paragraphSpacingBefore = 5;
    // A row a line, cut at its end; the title starts at the tab, past the number, so the titles line up.
    rows.lineBreakMode = NSLineBreakByTruncatingTail;
    // The numbers' column widens with the text size, as they do.
    CGFloat column = MIN([[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote] scaledValueForValue:22], 44);
    rows.tabStops = @[[[NSTextTab alloc] initWithTextAlignment:NSTextAlignmentLeft location:column options:@{}]];
    NSDictionary *number = @{NSFontAttributeName: scaled([UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium], UIFontTextStyleFootnote),
                             NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.45], NSParagraphStyleAttributeName: rows};
    NSDictionary *title = @{NSFontAttributeName: scaled([UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], UIFontTextStyleSubheadline),
                            NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.92], NSParagraphStyleAttributeName: rows};
    NSDictionary *artist = @{NSFontAttributeName: scaled([UIFont systemFontOfSize:14 weight:UIFontWeightRegular], UIFontTextStyleSubheadline),
                             NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.6], NSParagraphStyleAttributeName: rows};
    NSUInteger shown = MIN(ahead.count, (NSUInteger)6);
    for (NSUInteger i = 0; i < shown; i++) {
        // "Title · Artist" (SGMixDJSetAhead); the last separator, as a title can hold one of its own. Shown in words:
        // the title, then "by" and the artist, quieter.
        NSString *row = ahead[i];
        NSRange cut = [row rangeOfString:@" · " options:NSBackwardsSearch];
        NSString *songTitle = cut.location == NSNotFound ? row : [row substringToIndex:cut.location];
        NSString *artistName = cut.location == NSNotFound ? nil : [row substringFromIndex:NSMaxRange(cut)];
        NSString *by = artistName.length ? [@" by " stringByAppendingString:artistName] : nil;
        [list appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"\n%lu\t", (unsigned long)i + 1] attributes:number]];
        [list appendAttributedString:[[NSAttributedString alloc] initWithString:songTitle attributes:title]];
        if (by.length) [list appendAttributedString:[[NSAttributedString alloc] initWithString:by attributes:artist]];
    }
    if (ahead.count > shown)
        [list appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"\n\tand %lu more", (unsigned long)(ahead.count - shown)] attributes:artist]];
    return list;
}

// The DJ's line ready for the pick's transition, decided as it went in the queue (SGMixDJPreparedLine).
static NSAttributedString *sayLine(NSString *line) {
    if (!line.length) return nil;
    NSMutableAttributedString *said = [[NSMutableAttributedString alloc] initWithString:@"The DJ will say  " attributes:@{
        NSFontAttributeName: scaled([UIFont systemFontOfSize:13 weight:UIFontWeightRegular], UIFontTextStyleFootnote),
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.55]}];
    UIFont *base = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    UIFontDescriptor *italic = [base.fontDescriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic];
    [said appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"“%@”", line] attributes:@{
        NSFontAttributeName: scaled(italic ? [UIFont fontWithDescriptor:italic size:14] : base, UIFontTextStyleSubheadline),
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.88]}]];
    return said;
}

// The mixes as the tiles show them: names and covers filled in later redraw the tiles, and so do the tiles that come and
// go with the current playlist and with a vibe chosen from elsewhere. Which tile is chosen is not part of it, so a
// pick animates on the tiles there are rather than building them again.
- (NSString *)tilesSignature {
    NSMutableString *signature = [NSMutableString string];
    NSArray<NSDictionary *> *mixes = SGMixDJKnownMixes();
    for (NSDictionary *mix in mixes) [signature appendFormat:@"%@|%@|%@;", mix[@"uri"], mix[@"name"], mix[@"image"] ?: @""];
    [signature appendFormat:@"made %@;", SGMixDJMadeVibesAt()];
    NSDictionary *playing = [self playingPlaylist:mixes];
    if (playing) [signature appendFormat:@"playing %@|%@;", playing[@"uri"], playing[@"name"]];
    NSString *vibe = SGMixDJVibeURI();
    BOOL listed = !vibe || [playing[@"uri"] isEqualToString:vibe];
    for (NSDictionary *mix in [mixes arrayByAddingObjectsFromArray:SGMixDJMadeVibes()]) if ([mix[@"uri"] isEqualToString:vibe]) listed = YES;
    if (!listed) [signature appendFormat:@"vibe %@|%@;", vibe, SGMixDJVibeName()];
    return signature;
}

- (void)update {
    if (!self.isViewLoaded) return;
    if (self.tiles && ![[self tilesSignature] isEqualToString:self.signature]) [self buildTiles];
    BOOL on = SGMixDJOn();
    BOOL key = SGMixDJHasKey();
    BOOL visible = self.headsetState && self.view.window;
    BOOL switchChanged = visible && (self.headsetState == 2) != on;
    BOOL motion = visible && !UIAccessibilityIsReduceMotionEnabled();
    if (self.toggle.on != on) [self.toggle setOn:on animated:motion];
    // The vibe's own DJ, by name.
    NSString *dj = SGMixDJPersonaName();
    self.heroTitle.text = [@"DJ " stringByAppendingString:dj];
    [self describeHeader];
    // The headset is lit while the DJ is on; drawn again only when that changes.
    NSInteger lit = on ? 2 : 1;
    if (self.headsetState != lit) {
        self.headsetState = lit;
        UIImage *headset = SGMixDJBall(on, kHeadset);
        if (switchChanged) {
            [UIView transitionWithView:self.headset duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState
                             animations:^{ self.headset.image = headset; } completion:nil];
        } else self.headset.image = headset;
    }
    [self showHeroLine:switchChanged];
    [self animateBars];
    [self showOnAir:NO];
    NSString *title, *artist, *line, *status;
    BOOL byBrain = NO;
    SGMixDJStage stage = SGMixDJCurrent(&title, &artist, &line, &status, &byBrain);
    BOOL picked = title && (stage == SGMixDJStageReady || stage == SGMixDJStageQueued);
    NSObject *suggestion = SGMixDJSuggestion();
    BOOL suggestionChanged = self.suggestion != suggestion;
    if (suggestionChanged) {
        // A track or vibe can change between touch down and touch up.
        [self.playNext cancelTrackingWithEvent:nil];
        self.suggestion = suggestion;
    }
    // The header already explains how to turn on the DJ. Give the space below it to the covers while off.
    self.card.hidden = !on;
    NSString *cardTitle = picked ? title : SGL(@"settings.mixdj.listening_now", @"Listening…");
    BOOL newPick = visible && on && !switchChanged && (suggestionChanged || ![self.cardTitle.text isEqualToString:cardTitle]);
    void (^fill)(void) = ^{
        self.cardShowsPick = picked && !suggestion;
        self.cardCaption.text = suggestion ? SGL(@"settings.mixdj.suggestion", @"DJ suggestion")
                              : picked ? SGL(@"settings.mixdj.up_next", @"Up next") : SGL(@"settings.mixdj.the_dj", @"The DJ");
        self.playNext.hidden = !suggestion;
        self.playNext.accessibilityHint = suggestion ? [NSString stringWithFormat:SGL(@"settings.mixdj.play_hint", @"Queue %@ after the current song."), title] : nil;
        self.cardTitle.text = cardTitle;
        self.cardArtist.text = picked ? artist : nil;
        // The line when there is one, else the status; the status goes under it only when the line took its place, so
        // it is never said twice.
        BOOL hasLine = picked && line.length;
        self.cardLine.text = hasLine ? line : [status isEqualToString:cardTitle] ? nil : status;
        NSString *who = byBrain ? [NSString stringWithFormat:SGL(@"settings.mixdj.picked_by", @"Picked by %@."), SGMixDJPickedBy() ?: SGMixDJModelName()]
                                 : SGMixDJPickWhy() ? [NSString stringWithFormat:SGL(@"settings.mixdj.picked_reason", @"Picked by DJ %@: %@."), dj, SGMixDJPickWhy()]
                                                    : [NSString stringWithFormat:SGL(@"settings.mixdj.picked_dj", @"Picked by DJ %@."), dj];
        NSString *by = picked ? (hasLine && status.length ? [NSString stringWithFormat:@"%@ %@", who, status] : who) : nil;
        // Claude held (out of credits, a refused key, a model the key may not use): said once, here, with who carries on
        // meanwhile; a pick Claude made before the hold says only the hold. A short busy hold clears itself unsaid.
        NSString *held = key && !SGMixDJCloudBriefHold() ? SGMixDJCloudProblem() : nil;
        if (held) {
            NSString *note = byBrain ? [held stringByAppendingString:@"."] : [NSString stringWithFormat:@"%@. DJ %@ carries on meanwhile.", held, dj];
            by = by ? [NSString stringWithFormat:@"%@ %@", by, note] : note;
        }
        NSString *details = picked ? SGMixDJPickDetails() : nil;
        self.cardBy.text = details.length ? [by stringByAppendingFormat:@"\n\n%@", details] : by;
        // The rest of Claude's set, the next few in order.
        self.cardAhead.attributedText = aheadList(picked && !SGMixDJSuggestionsOnly() ? SGMixDJSetAhead() : @[]);
        // Prepared only once the pick is in Spotify's queue.
        self.cardSay.attributedText = stage == SGMixDJStageQueued && title ? sayLine(SGMixDJPreparedLine()) : nil;
    };
    if (newPick) {
        [UIView transitionWithView:self.card duration:0.2 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                        animations:fill completion:nil];
    } else fill();
    if (stage == SGMixDJStagePicking) [self.spinner startAnimating];
    else [self.spinner stopAnimating];

    // Steering shows while the DJ is on, dimmed with no song to steer from; Not this artist names the artist playing.
    BOOL canSteer = SGMixDJCanSteer();
    NSString *playingArtist = SGMixDJPlayingArtist();
    UIButton *notArtist = self.steerButtons.lastObject;
    UIButtonConfiguration *notConfiguration = notArtist.configuration;
    NSString *notTitle = playingArtist ? [NSString stringWithFormat:SGL(@"settings.mixdj.exclude_named", @"Not %@"), playingArtist]
                                       : SGL(@"settings.mixdj.exclude", @"Not this artist");
    if (notConfiguration && ![notConfiguration.title isEqualToString:notTitle]) {
        notConfiguration.title = notTitle;
        notArtist.configuration = notConfiguration;
    }
    for (UIButton *button in self.steerButtons) {
        button.hidden = !on;
        // Disabled, the filled style dims it already.
        button.enabled = canSteer;
    }
    // The tick goes once the nudge has taken effect, and not before it has shown a moment.
    if (self.ticked && SGMixDJSteersApplied() >= self.tickUntil && CFAbsoluteTimeGetCurrent() - self.tickedAt >= 0.75) [self untick];
    NSString *steering = SGMixDJSteering();
    self.steerNote.hidden = !on;
    self.steerNote.text = steering ? [NSString stringWithFormat:@"Steering: %@.", steering]
                        : SGMixDJSteerJustReset() ? @"New vibe, so steering starts over." : @"Steer the next songs";
    [self refreshClock];

    NSString *vibe = SGMixDJVibeURI();
    BOOL automatic = SGMixDJFollowsPlaylist();
    for (SGMixDJTile *tile in self.tiles) {
        if (tile.automatic) {
            tile.detail.text = automatic && vibe ? SGMixDJVibeName() : SGL(@"settings.mixdj.auto_vibe_detail", @"Otherwise follow the song");
            tile.accessibilityValue = tile.detail.text;
            tile.chosen = automatic;
        } else tile.chosen = !automatic && (vibe ? [tile.uri isEqualToString:vibe] : !tile.uri);
    }
    for (SGMixDJTile *tile in self.madeTiles) tile.chosen = vibe && [tile.uri isEqualToString:vibe];
    BOOL making = SGMixDJMakingVibes(), madeAny = self.madeTiles.count > 0;
    // Claude on hold makes none: the button waits, and the note says why and what to do (wait, or check the key or model).
    BOOL held = key && SGMixDJCloudPaused();
    NSString *tryAgain = held ? SGMixDJCloudTryAgain() : nil;
    if (making) self.madeNote.text = SGL(@"settings.mixdj.reviewing", @"Echo is reviewing your recent songs…");
    else if (self.makeError) self.madeNote.text = self.makeError;
    else if (tryAgain)
        self.madeNote.text = madeAny && SGMixDJMadeVibesLocal() ? [@"Made on this iPhone from what you play. " stringByAppendingString:tryAgain]
                                                                 : tryAgain;
    else if (madeAny && SGMixDJMadeVibesLocal())
        self.madeNote.text = key ? @"Made on this iPhone from what you play. Echo can make new ones."
                                 : @"Made on this iPhone from what you play. Updated daily.";
    else if (!key) self.madeNote.text = SGL(@"settings.mixdj.created", @"Made from your listening history. Add an API key to make new ones.");
    else if (!madeAny) self.madeNote.text = SGL(@"settings.mixdj.suggestions", @"Echo uses your favourite songs to make new vibes. The first follows what’s playing now.");
    else {
        NSDate *at = SGMixDJMadeVibesAt();
        NSString *when = at ? [NSDateFormatter localizedStringFromDate:at dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle] : nil;
        self.madeNote.text = when ? [NSString stringWithFormat:@"Made on %@. The first follows the song that was playing.", when]
                                  : @"The first follows the song that was playing.";
    }
    // Without a key the section shows only when it has vibes made on this iPhone, and the key is a quiet grey button:
    // Claude is an extra, not something missing. Nothing at all shows while there are none.
    BOOL showMade = key || madeAny;
    self.madeHeading.hidden = self.madeNote.hidden = self.make.hidden = !showMade;
    UIButtonConfiguration *make = self.make.configuration;
    make.title = making ? @"Making your vibes…" : !key ? SGMixDJKeyTitle() : madeAny ? @"Make new ones" : @"Make my vibes";
    make.showsActivityIndicator = making;
    make.baseBackgroundColor = key ? SGBrandUltraviolet() : [UIColor colorWithWhite:1 alpha:0.16];
    self.make.configuration = make;
    self.make.enabled = !making && !tryAgain;
    // Loading over a list from last time keeps that list's note; the spinner in the reload button says it is loading.
    BOOL cached = SGMixDJKnownMixes().count > 0;
    if (self.loading && !cached) self.vibeNote.text = SGL(@"settings.mixdj.loading", @"Loading your mixes…");
    else if (self.loadError && SGMixDJKnownMixes().count) self.vibeNote.text = [self.loadError stringByAppendingString:@" These are the mixes from last time."];
    else if (self.loadError) self.vibeNote.text = [self.loadError stringByAppendingString:@" Play one of your mixes and it shows up here."];
    else self.vibeNote.text = SGL(@"settings.mixdj.pick_hint", @"Pick one of your Spotify mixes. The DJ leans every pick toward it.");
    self.refresh.enabled = !self.loading;
    self.refresh.alpha = self.loading ? 0 : 1;
    if (self.loading) [self.refreshing startAnimating];
    else [self.refreshing stopAnimating];

    SGMixDJBrain brain = SGMixDJBrainSetting();
    NSString *picks = key && brain != SGMixDJBrainDevice ? [NSString stringWithFormat:@"%@ picks", SGMixDJModelName()]
                    : !SGMixDJCloudOnly() && !SGMixDJOnDeviceUnavailable() ? @"Apple Intelligence picks"
                    : [NSString stringWithFormat:@"DJ %@ picks", dj];
    self.settingsDetail.text = SGMixDJTalkMode() == SGMixDJTalkOff ? [picks stringByAppendingString:@", talk off"]
                                                                   : [NSString stringWithFormat:@"%@, voice %@", picks, SGMixDJVoiceName()];
    self.settingsRow.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", self.settingsTitle.text, self.settingsDetail.text];
    // Nothing to switch to (no mix known and no vibe made): Mix it up is dimmed, as it is in the player's menu.
    BOOL canMix = SGMixDJCanMixItUp();
    self.mixUp.enabled = canMix;
    self.mixUp.alpha = canMix ? 1 : 0.5;
    [self showTalk];
    [self.view setNeedsLayout];
    // Reveal the controls as the covers move out of their way. A quick reversal can interrupt this fade.
    if (switchChanged && on) {
        NSArray<UIView *> *revealed = [@[self.card, self.steerNote] arrayByAddingObjectsFromArray:self.steerButtons];
        for (UIView *view in revealed) view.alpha = 0;
        [UIView animateWithDuration:0.2 delay:motion ? 0.08 : 0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ for (UIView *view in revealed) view.alpha = 1; } completion:nil];
    }
    // Move the covers once, after the card and all steering controls have their final visibility and size.
    if (motion && (switchChanged || newPick)) {
        [UIView animateWithDuration:0.35 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ [self.view layoutIfNeeded]; } completion:nil];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    CGFloat w = bounds.size.width, top = 16;
    // On the leading edge, where a sheet's Close goes (and where the AutoMix editor, opened from the same menu, has it),
    // centered on the heading's line.
    CGFloat side = [SGMixDJCloseButton side];
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    self.close.frame = CGRectMake(rtl ? w - 16 - side : 16, top + 16 - side / 2, side, side);
    // The switch across from Close, centered on the same line; the heading between them.
    CGSize switchSize = self.toggle.intrinsicContentSize;
    self.toggle.frame = CGRectMake(rtl ? 16 : w - 16 - switchSize.width, top + 16 - switchSize.height / 2, switchSize.width, switchSize.height);
    CGFloat headingSide = 16 + MAX(side, switchSize.width) + 10;
    self.heading.frame = CGRectMake(headingSide, top, w - 2 * headingSide, 32);
    CGFloat scrollTop = top + 32 + 10;
    self.scroll.frame = CGRectMake(0, scrollTop, w, bounds.size.height - scrollTop);
    CGFloat inner = w - 2 * kSide, y = 6;

    // The live meter occupies the heading's slot. A translated title stays between Close and the switch.
    CGSize wordSize = [self.onAirWord sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGFloat wordW = MIN(ceil(wordSize.width), MAX(0, self.heading.bounds.size.width - 33));
    CGFloat airH = MAX(ceil(wordSize.height), 14), airW = 13 + 7 + wordW + 6 + 7;
    self.onAir.frame = CGRectMake((w - airW) / 2, self.heading.center.y - airH / 2, airW, airH);
    self.bars.frame = CGRectMake(0, (airH - 14) / 2, 13, 14);
    for (NSUInteger i = 0; i < self.bars.subviews.count; i++) {
        UIView *bar = self.bars.subviews[i];
        // Bounds and center hold under the bar's scale; animateBars owns the transform.
        bar.bounds = CGRectMake(0, 0, 3, 14);
        bar.center = CGPointMake(1.5 + i * 5, 14);
    }
    self.onAirWord.frame = CGRectMake(13 + 7, 0, wordW, airH);
    self.onAirDot.frame = CGRectMake(airW - 7, (airH - 7) / 2, 7, 7);
    [self animateBars];
    // Two lines reserved under the name, so speaking never shifts the controls. At accessibility sizes
    // the status moves below the headset and can use the full width of the sheet.
    BOOL accessible = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    CGSize mark = self.headset.image.size;
    CGFloat nameH = ceil(self.heroTitle.font.lineHeight), textX = mark.width + 12, textW = MAX(0, inner - textX);
    CGFloat lineW = accessible ? inner : textW;
    CGFloat lineSlot = ceil(2 * self.heroLine.font.lineHeight) + 1;
    CGFloat heroLineH = MIN(lineSlot, ceil([self.heroLine sizeThatFits:CGSizeMake(lineW, CGFLOAT_MAX)].height));
    CGFloat rowH = MAX(mark.height, nameH + (accessible ? 0 : 4 + lineSlot));
    CGFloat titleY = accessible ? (rowH - nameH) / 2 : (rowH - nameH - 4 - lineSlot) / 2;
    self.headset.frame = CGRectMake(rtl ? inner - mark.width : 0, (rowH - mark.height) / 2, mark.width, mark.height);
    self.heroTitle.frame = CGRectMake(rtl ? 0 : textX, titleY, textW, nameH);
    self.heroLine.frame = CGRectMake(rtl || accessible ? 0 : textX, (accessible ? rowH : titleY + nameH) + 4, lineW, heroLineH);
    CGFloat buttonsY = rowH + (accessible ? 4 + lineSlot : 0) + 16;
    self.heroWords.accessibilityFrameInContainerSpace = CGRectUnion(self.heroTitle.frame, self.heroLine.frame);

    // Balance the two controls, lending space to a longer translation before switching to two rows.
    CGFloat available = inner - 10;
    CGSize mixSize = [self.mixUp sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGSize talkSize = [self.talk sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    BOOL stack = accessible || ceil(mixSize.width) + ceil(talkSize.width) > available;
    CGFloat mixW = stack ? inner : MAX(ceil(mixSize.width), MIN(floor(available / 2), available - ceil(talkSize.width)));
    CGFloat talkW = stack ? inner : available - mixW;
    CGFloat buttonH = MAX(46, ceil(MAX([self.mixUp sizeThatFits:CGSizeMake(mixW, CGFLOAT_MAX)].height,
                                       [self.talk sizeThatFits:CGSizeMake(talkW, CGFLOAT_MAX)].height)));
    self.mixUp.frame = CGRectMake(rtl ? inner - mixW : 0, buttonsY, mixW, buttonH);
    self.talk.frame = CGRectMake(rtl || stack ? 0 : mixW + 10, buttonsY + (stack ? buttonH + 8 : 0), talkW, buttonH);
    CGFloat askHeight = MAX(44, ceil([self.chat sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height));
    self.chat.frame = CGRectMake(0, CGRectGetMaxY(self.talk.frame) + 8, inner, askHeight);
    CGFloat stageHeight = MAX(44, ceil([self.stageMixer sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height));
    self.stageMixer.frame = CGRectMake(0, CGRectGetMaxY(self.chat.frame) + 8, inner, stageHeight);
    CGFloat heroHeight = CGRectGetMaxY(self.stageMixer.frame);
    self.hero.frame = CGRectMake(kSide, y, inner, heroHeight);
    y += heroHeight + kUnderHeader;

    // What comes next.
    CGFloat cardInner = inner - 32, cy = 16;
    CGFloat captionW = cardInner - (self.spinner.isAnimating ? 30 : 0);
    CGFloat captionH = MAX(16, ceil([self.cardCaption sizeThatFits:CGSizeMake(captionW, CGFLOAT_MAX)].height));
    self.cardCaption.frame = CGRectMake(16, cy, captionW, captionH);
    self.spinner.center = CGPointMake(inner - 26, cy + captionH / 2);
    cy += captionH + 6;
    CGFloat titleHeight = [self.cardTitle sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height;
    self.cardTitle.frame = CGRectMake(16, cy, cardInner, titleHeight);
    cy += titleHeight;
    if (self.cardArtist.text.length) {
        CGFloat artistH = MAX(20, ceil([self.cardArtist sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height));
        self.cardArtist.frame = CGRectMake(16, cy + 2, cardInner, artistH);
        cy += artistH + 2;
    } else self.cardArtist.frame = CGRectMake(16, cy + 2, cardInner, 0);
    if (!self.playNext.hidden) {
        CGFloat buttonHeight = MAX(44, ceil([self.playNext sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height));
        self.playNext.frame = CGRectMake(16, cy + 12, cardInner, buttonHeight);
        cy += buttonHeight + 12;
    } else self.playNext.frame = CGRectMake(16, cy + 12, cardInner, 44);
    if (self.cardBlend.attributedText.length) {
        CGFloat blendH = MAX(18, ceil([self.cardBlend sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height));
        self.cardBlend.frame = CGRectMake(16, cy + 6, cardInner, blendH);
        cy += blendH + 6;
    } else self.cardBlend.frame = CGRectMake(16, cy + 6, cardInner, 0);
    CGFloat lineH = self.cardLine.text.length ? [self.cardLine sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height : 0;
    self.cardLine.frame = CGRectMake(16, cy + 8, cardInner, lineH);
    cy += lineH ? lineH + 8 : 0;
    CGFloat sayH = self.cardSay.attributedText.length ? [self.cardSay sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height : 0;
    self.cardSay.frame = CGRectMake(16, cy + 10, cardInner, sayH);
    cy += sayH ? sayH + 10 : 0;
    CGFloat byH = self.cardBy.text.length ? [self.cardBy sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height : 0;
    self.cardBy.frame = CGRectMake(16, cy + 8, cardInner, byH);
    cy += byH ? byH + 8 : 0;
    CGFloat aheadH = self.cardAhead.attributedText.length ? [self.cardAhead sizeThatFits:CGSizeMake(cardInner, CGFLOAT_MAX)].height : 0;
    self.cardAhead.frame = CGRectMake(16, cy + 14, cardInner, aheadH);
    cy += aheadH ? aheadH + 14 : 0;
    self.card.frame = CGRectMake(kSide, y, inner, cy + 16);
    // Lay out the controls even when hidden so they appear in place, never sliding in from the origin.
    CGFloat coversY = y;
    {
        y = CGRectGetMaxY(self.card.frame) + 14;
        CGSize undoSize = self.undo.hidden ? CGSizeZero : [self.undo sizeThatFits:CGSizeMake(inner / 2, CGFLOAT_MAX)];
        if (!self.undo.hidden) {
            undoSize.width = MIN(MAX(44, undoSize.width), inner / 2);
            undoSize.height = MAX(44, undoSize.height);
        }
        CGFloat noteW = inner - (undoSize.width ? undoSize.width + 8 : 0);
        CGFloat steerNoteH = [self.steerNote sizeThatFits:CGSizeMake(noteW, CGFLOAT_MAX)].height;
        CGFloat noteRowH = MAX(steerNoteH, undoSize.height);
        self.steerNote.frame = CGRectMake(kSide, y + (noteRowH - steerNoteH) / 2, noteW, steerNoteH);
        if (!self.undo.hidden) self.undo.frame = CGRectMake(kSide + inner - undoSize.width, y + (noteRowH - undoSize.height) / 2,
                                                           undoSize.width, undoSize.height);
        y += noteRowH + 8;
        // Two by two, one under another at the largest text sizes; each row as tall as its tallest title needs.
        NSUInteger columns = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ? 1 : 2;
        CGFloat steerW = columns == 2 ? floor((inner - 10) / 2) : inner;
        for (NSUInteger row = 0; row * columns < self.steerButtons.count; row++) {
            CGFloat rowH = 44;
            for (NSUInteger i = row * columns; i < MIN((row + 1) * columns, self.steerButtons.count); i++)
                rowH = MAX(rowH, ceil([self.steerButtons[i] sizeThatFits:CGSizeMake(steerW, CGFLOAT_MAX)].height));
            for (NSUInteger i = row * columns; i < MIN((row + 1) * columns, self.steerButtons.count); i++)
                self.steerButtons[i].frame = CGRectMake(kSide + (i % columns) * (steerW + 10), y, steerW, rowH);
            y += rowH + 10;
        }
        y += 16;
    }
    if (self.card.hidden) y = coversY;

    // The vibe.
    CGFloat vibeH = MAX(28, ceil([self.vibeHeading sizeThatFits:CGSizeMake(inner - 44, CGFLOAT_MAX)].height));
    self.vibeHeading.frame = CGRectMake(kSide, y, inner - 44, vibeH);
    self.refresh.frame = CGRectMake(w - kSide - 44, y + (vibeH - 44) / 2, 44, 44);
    self.refreshing.center = self.refresh.center;
    y += vibeH + 4;
    CGFloat noteH = [self.vibeNote sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
    self.vibeNote.frame = CGRectMake(kSide, y, inner, noteH);
    y += noteH + 14;
    NSInteger columns = MAX(accessible ? 1 : 2, (NSInteger)floor((inner + kGap) / (accessible ? 250 : 166)));
    CGFloat tileW = floor((inner - (columns - 1) * kGap) / columns), tileH = [self.tiles.firstObject heightForWidth:tileW];
    for (NSUInteger i = 0; i < self.tiles.count; i++) {
        NSInteger column = i % columns, row = i / columns;
        // A finger may still be pressing a cover as the DJ switches on. Keep its scale out of the layout.
        self.tiles[i].bounds = CGRectMake(0, 0, tileW, tileH);
        self.tiles[i].center = CGPointMake(kSide + column * (tileW + kGap) + tileW / 2, y + row * (tileH + kGap) + tileH / 2);
    }
    NSUInteger rows = (self.tiles.count + columns - 1) / columns;
    y += rows * tileH + (rows ? (rows - 1) * kGap : 0) + 24;

    // From the listener's listening, when it shows (update).
    if (!self.madeHeading.hidden) {
        CGFloat madeH = MAX(28, ceil([self.madeHeading sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height));
        self.madeHeading.frame = CGRectMake(kSide, y, inner, madeH);
        y += madeH + 4;
        CGFloat madeNoteH = [self.madeNote sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
        self.madeNote.frame = CGRectMake(kSide, y, inner, madeNoteH);
        y += madeNoteH + 12;
        CGSize makeSize = [self.make sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)];
        self.make.frame = CGRectMake(kSide, y, MIN(MAX(makeSize.width, 160), inner), MAX(44, ceil(makeSize.height)));
        y = CGRectGetMaxY(self.make.frame) + 16;
    }
    for (NSUInteger i = 0; i < self.madeTiles.count; i++) {
        NSInteger column = i % columns, row = i / columns;
        self.madeTiles[i].bounds = CGRectMake(0, 0, tileW, tileH);
        self.madeTiles[i].center = CGPointMake(kSide + column * (tileW + kGap) + tileW / 2, y + row * (tileH + kGap) + tileH / 2);
    }
    NSUInteger madeRows = (self.madeTiles.count + columns - 1) / columns;
    y += madeRows ? madeRows * tileH + (madeRows - 1) * kGap + 24 : 8;

    // The DJ's settings.
    CGFloat settingsW = inner - 56;
    CGFloat settingsTitleH = ceil([self.settingsTitle sizeThatFits:CGSizeMake(settingsW, CGFLOAT_MAX)].height);
    CGFloat settingsDetailH = ceil([self.settingsDetail sizeThatFits:CGSizeMake(settingsW, CGFLOAT_MAX)].height);
    CGFloat settingsH = 30 + settingsTitleH + settingsDetailH;
    self.settingsRow.frame = CGRectMake(kSide, y, inner, settingsH);
    self.settingsTitle.frame = CGRectMake(16, 14, settingsW, settingsTitleH);
    self.settingsDetail.frame = CGRectMake(16, 16 + settingsTitleH, settingsW, settingsDetailH);
    [self.settingsRow viewWithTag:1].frame = CGRectMake(inner - 30, 0, 14, settingsH);
    y += settingsH + 24;
    self.scroll.contentSize = CGSizeMake(w, y + self.view.safeAreaInsets.bottom);
}

@end

void SGMixDJShowSheet(void) {
    SGMixDJSheet *sheet = [SGMixDJSheet new];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *presentation = sheet.sheetPresentationController;
    presentation.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    presentation.prefersGrabberVisible = YES;
    SGPresentDark(sheet);
    // Picked from the player's menu, which is still going away: presented once nothing is on its way in or out.
    __block int tries = 0;
    __block void (^present)(void);
    present = ^{
        UIViewController *top = SGTopController();
        if ((top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator) && ++tries < 20) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), present);
            return;
        }
        present = nil;
        [top presentViewController:sheet animated:YES completion:nil];
    };
    dispatch_async(dispatch_get_main_queue(), present);
}
