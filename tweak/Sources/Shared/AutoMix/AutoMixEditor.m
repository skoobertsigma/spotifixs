// The AutoMix transition editor (AutoMix.h), opened from the player's ⋯ menu: how the playing song hands over to the one
// after it, set by hand. Each song is a timeline drawn from Spotify's map of it (SGAutoMixStructure.h), its loudness as
// bars of a waveform, with a marker dragged or nudged a bar at a time: where the old song leaves and where the new one is
// heard in full, each with the tempo there. The blend before each marker (the Transition length) is shaded in the
// accent, the old song's fade or effect tail after its marker too, and what the mix leaves out is dimmed. A tick under
// each timeline marks AutoMix's own choice. Under them, how it sounds (volume, EQ, an effect; AutoMix's own by default)
// and a tip from the two tempos. Play transition plays it here and now (SGAutoMixPlayTransition), the playheads following;
// held, Hold to save keeps it (SGAutoMixPairs.h) for whenever the two play in that order.
//
// Its colors (Core/SGBrand.h): what the listener sets wears the listener's accent (the markers, the blend they shade,
// a picker moved off Automatic); what is AutoMix's own wears the brand: its mark, its tip and the links back to its
// choice in lilac (SGBrandAccentText), the fill of Hold to save in ultraviolet with white ink. A caption over a card
// is quiet white, as on every page of the mod (SGQuietText). Captions and buttons are in sentence case.
//
// A sheet, dark under either look, Liquid Glass from iOS 26. Main queue.
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Account/SGAccountScope.h"
#import "SGTransitionTemplate.h"
#import "AutoMix.h"
#import "AutoMixMark.h"
#import "SGAutoMixEngine.h"
#import "SGAutoMixPairs.h"
#import "SGAutoMixPlan.h"
#import "SGAutoMixStructure.h"

static const double kFade = 3;                 // the old song's fade past its exit (AutoMixEngine.x's kOutro)
static const CGFloat kKnob = 16, kPitch = 3.5, kBarWidth = 2.2, kTimelineHeight = 84;

static NSString *clockText(double seconds) {
    long s = lround(fmax(0, seconds));
    return [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

static double nearestBarStart(const SGAutoMixSongMap *m, double t) {
    return m->bars && m->bar ? m->bar[SGTransitionBarIndex(m, t)] : t;
}

// The bar start `steps` bars from the one at `t` (the nearest), kept within the song.
static double stepBars(const SGAutoMixSongMap *m, double t, int steps) {
    return SGTransitionOffsetCue(m, t, steps);
}

static NSString *trackIDOf(SPTPlayerTrack *track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return nil;
    return SGAutoMixTrackID(SGURIString(track.URI));
}

static NSString *titleOf(SPTPlayerTrack *track) {
    NSString *title = [track.trackTitle isKindOfClass:NSString.class] ? track.trackTitle : nil;
    id meta = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata[@"title"] : nil;
    return title.length ? title : [meta isKindOfClass:NSString.class] ? meta : @"Unknown song";
}

static NSString *artistOf(SPTPlayerTrack *track) {
    id meta = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata[@"artist_name"] : nil;
    if ([meta isKindOfClass:NSString.class] && [meta length]) return meta;
    return [track.artistName isKindOfClass:NSString.class] ? track.artistName : @"";
}

// The listener's accent, for what the listener sets here.
static UIColor *accent(void) {
    return SGAccentMark() ?: SGBrandLilac();
}

// A caption over a card's content, in sentence case.
static NSAttributedString *captionText(NSString *caption) {
    return [[NSAttributedString alloc] initWithString:caption attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: SGQuietText(),
    }];
}

static UIFont *digitsFont(CGFloat size, UIFontWeight weight) {
    return [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
}

// The system's glass button from iOS 26 (prominent: tinted), a filled or gray one before.
static UIButtonConfiguration *buttonStyle(BOOL prominent) {
    SEL glass = prominent ? NSSelectorFromString(@"prominentGlassButtonConfiguration") : NSSelectorFromString(@"glassButtonConfiguration");
    UIButtonConfiguration *configuration = nil;
    if ([UIButtonConfiguration respondsToSelector:glass]) {
        configuration = ((UIButtonConfiguration *(*)(id, SEL))objc_msgSend)(UIButtonConfiguration.class, glass);
    }
    if (!configuration) {
        configuration = prominent ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
    }
    configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    if (prominent) {
        configuration.baseBackgroundColor = SGBrandUltraviolet();
        configuration.baseForegroundColor = UIColor.whiteColor;
    } else {
        configuration.baseForegroundColor = UIColor.whiteColor;
    }
    return configuration;
}

static UIButton *symbolButton(NSString *symbol, CGFloat size) {
    UIButtonConfiguration *configuration = buttonStyle(NO);
    configuration.image = [UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]];
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(8, 8, 8, 8);
    return [UIButton buttonWithConfiguration:configuration primaryAction:nil];
}

#pragma mark - a song's timeline

@interface SGAutoMixTimeline : UIView
@property (nonatomic) SGAutoMixSongMap map;
@property (nonatomic) double value, automatic;
@property (nonatomic) double latest;                   // the last second the marker may be put at
@property (nonatomic) double shadeBefore, fadeAfter;   // seconds of blend before the marker, of fade after it
@property (nonatomic) BOOL leavesBefore;               // the new song: what comes before the blend is left out
@property (nonatomic) double playhead;                 // the second heard now, -1 while the song is not playing
@property (nonatomic, copy) void (^changed)(double value);
@property (nonatomic, strong) UILabel *bubble;
- (double)snap:(double)seconds;
@end

@implementation SGAutoMixTimeline {
    NSMutableData *_levels;
    CGFloat _levelsWidth;
    UISelectionFeedbackGenerator *_tick;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.opaque = NO;
        self.backgroundColor = UIColor.clearColor;
        self.contentMode = UIViewContentModeRedraw;
        // Wait for a tap or horizontal movement before changing a cue. A vertical swipe scrolls the sheet.
        UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)];
        drag.maximumNumberOfTouches = 1;
        [self addGestureRecognizer:drag];
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
        _bubble = [UILabel new];
        _bubble.font = digitsFont(12, UIFontWeightSemibold);
        _bubble.textColor = SGOnAccent();
        _bubble.textAlignment = NSTextAlignmentCenter;
        _bubble.backgroundColor = accent();
        _bubble.layer.cornerRadius = 10;
        _bubble.layer.cornerCurve = kCACornerCurveContinuous;
        _bubble.clipsToBounds = YES;
        _bubble.alpha = 0;
        [self addSubview:_bubble];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
        _playhead = -1;
    }
    return self;
}

- (CGFloat)xFor:(double)seconds {
    CGFloat w = self.bounds.size.width;
    return self.map.duration > 0 ? (CGFloat)(fmax(0, fmin(1, seconds / self.map.duration)) * w) : 0;
}

- (double)secondsAt:(CGFloat)x {
    CGFloat w = MAX(1, self.bounds.size.width);
    return fmax(0, fmin(1, x / w)) * self.map.duration;
}

// Each bar of the waveform: the loudest any of Spotify's segments in it peaks, against the song's own range.
- (void)measure {
    CGFloat w = self.bounds.size.width;
    if (_levels && fabs(_levelsWidth - w) < 0.5) return;
    _levelsWidth = w;
    long count = MAX(1, (long)floor(w / kPitch));
    _levels = [NSMutableData dataWithLength:sizeof(double) * count];
    double *levels = _levels.mutableBytes, most = -60;
    const SGAutoMixSongMap *m = &_map;
    for (int i = 0; i < m->segments; i++) most = fmax(most, m->segmentPeak[i]);
    double floor_ = most - 30, last = 0;
    int s = 0;
    for (long k = 0; k < count; k++) {
        double t1 = (k + 1) * m->duration / count, peak = -INFINITY;
        while (s < m->segments && m->segmentStart[s] < t1) peak = fmax(peak, m->segmentPeak[s++]);
        double level = isfinite(peak) ? pow(fmax(0.06, fmin(1, (peak - floor_) / 30)), 1.5) : last;
        levels[k] = last = level;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    if (self.map.duration <= 0) return;
    [self measure];
    CGContextRef g = UIGraphicsGetCurrentContext();
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    CGFloat top = kKnob + 6, bottom = h - 10, mid = (top + bottom) / 2, half = (bottom - top) / 2;
    UIColor *tint = accent();
    double from = self.value - self.shadeBefore, to = self.value + self.fadeAfter;

    // The blend: a soft band of the accent behind the waveform, from where the other song comes in to the marker.
    CGFloat bandFrom = [self xFor:from], bandTo = [self xFor:to];
    UIBezierPath *band = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(bandFrom, top - 2, MAX(2, bandTo - bandFrom), bottom - top + 4) cornerRadius:6];
    [[tint colorWithAlphaComponent:0.16] setFill];
    [band fill];

    const double *levels = _levels.bytes;
    long count = (long)(_levels.length / sizeof(double));
    for (long k = 0; k < count; k++) {
        double t = (k + 0.5) * self.map.duration / count;
        CGFloat x = (CGFloat)k * w / count + (w / count - kBarWidth) / 2;
        CGFloat height = MAX(2, (CGFloat)levels[k] * half * 2);
        BOOL blend = t >= from && t <= to;
        BOOL left = self.leavesBefore ? t < from : t > to;
        UIColor *color = blend ? tint : left ? [UIColor colorWithWhite:1 alpha:0.16] : [UIColor colorWithWhite:1 alpha:0.62];
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, mid - height / 2, kBarWidth, height) cornerRadius:kBarWidth / 2] fill];
    }

    // AutoMix's own choice: a small tick under the waveform.
    if (self.automatic > 0 || self.leavesBefore) {
        CGFloat ax = [self xFor:self.automatic];
        UIBezierPath *tick = [UIBezierPath bezierPath];
        [tick moveToPoint:CGPointMake(ax, h - 7)];
        [tick addLineToPoint:CGPointMake(ax - 4, h)];
        [tick addLineToPoint:CGPointMake(ax + 4, h)];
        [tick closePath];
        [[UIColor colorWithWhite:1 alpha:0.45] setFill];
        [tick fill];
    }

    // What plays now: a thin white line with a dot over it.
    if (self.playhead >= 0) {
        CGFloat px = MIN(MAX([self xFor:self.playhead], 1), w - 1);
        [[UIColor colorWithWhite:1 alpha:0.9] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(px - 0.75, top - 3, 1.5, bottom - top + 6) cornerRadius:0.75] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(px - 3, top - 6, 6, 6)] fill];
    }

    // The marker: a line of the accent through the waveform and a knob over it.
    CGFloat mx = MIN(MAX([self xFor:self.value], 1), w - 1);
    [tint setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(mx - 1, kKnob / 2, 2, bottom - kKnob / 2 + 4) cornerRadius:1] fill];
    CGRect knob = CGRectMake(mx - kKnob / 2, 0, kKnob, kKnob);
    CGContextSaveGState(g);
    CGContextSetShadowWithColor(g, CGSizeMake(0, 1), 4, [UIColor colorWithWhite:0 alpha:0.5].CGColor);
    [UIColor.whiteColor setFill];
    [[UIBezierPath bezierPathWithOvalInRect:knob] fill];
    CGContextRestoreGState(g);
    [tint setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectInset(knob, 4.5, 4.5)] fill];
}

- (void)setPlayhead:(double)playhead {
    CGFloat before = _playhead >= 0 ? [self xFor:_playhead] : -10, after = playhead >= 0 ? [self xFor:playhead] : -10;
    _playhead = playhead;
    if (fabs(after - before) >= 0.5) [self setNeedsDisplay];
}

- (void)setValue:(double)value {
    _value = value;
    self.accessibilityValue = clockText(value);
    [self setNeedsDisplay];
}

// The bar nearest `seconds`, the one before it while that is past `latest`.
- (double)snap:(double)seconds {
    double snapped = nearestBarStart(&_map, fmin(seconds, self.latest));
    for (int guard = 0; snapped > self.latest && guard < 8; guard++) snapped = stepBars(&_map, snapped, -1);
    return snapped;
}

- (void)moveTo:(double)seconds {
    double snapped = [self snap:seconds];
    if (fabs(snapped - self.value) < 0.001) return;
    self.value = snapped;
    [_tick selectionChanged];
    [_tick prepare];
    if (self.changed) self.changed(snapped);
}

- (void)showBubble {
    self.bubble.text = clockText(self.value);
    CGSize size = [self.bubble sizeThatFits:CGSizeMake(100, 20)];
    CGFloat width = size.width + 16, x = [self xFor:self.value];
    x = MIN(MAX(x, width / 2), self.bounds.size.width - width / 2);
    self.bubble.frame = CGRectMake(x - width / 2, -24, width, 20);
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) {
        CGPoint motion = [(UIPanGestureRecognizer *)gesture translationInView:self];
        return fabs(motion.x) > fabs(motion.y);
    }
    return [super gestureRecognizerShouldBegin:gesture];
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    _tick = [UISelectionFeedbackGenerator new];
    [self moveTo:[self secondsAt:[tap locationInView:self].x]];
    _tick = nil;
    [self.bubble.layer removeAllAnimations];
    [self showBubble];
    self.bubble.alpha = 1;
    [self fadeBubble];
}

- (void)fadeBubble {
    [UIView animateWithDuration:0.2 delay:0.4 options:UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self.bubble.alpha = 0; } completion:nil];
}

- (void)dragged:(UIPanGestureRecognizer *)drag {
    CGFloat x = [drag locationInView:self].x;
    if (drag.state == UIGestureRecognizerStateBegan) {
        _tick = [UISelectionFeedbackGenerator new];
        [_tick prepare];
        [self moveTo:[self secondsAt:x]];
        [self.bubble.layer removeAllAnimations];
        [self showBubble];
        [UIView animateWithDuration:0.15 animations:^{ self.bubble.alpha = 1; }];
    } else if (drag.state == UIGestureRecognizerStateChanged) {
        [self moveTo:[self secondsAt:x]];
        [self showBubble];
    } else {
        [self fadeBubble];
        _tick = nil;
    }
}

- (void)accessibilityIncrement {
    [self moveTo:stepBars(&_map, self.value, 1)];
}

- (void)accessibilityDecrement {
    [self moveTo:stepBars(&_map, self.value, -1)];
}

@end

#pragma mark - a song's card

@interface SGAutoMixSongCard : UIView
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *caption, *title, *artist, *time, *start, *end, *bpm;
@property (nonatomic, strong) SGAutoMixTimeline *timeline;
@property (nonatomic, strong) UIButton *earlier, *later;
@property (nonatomic, copy) NSString *verb;   // "Leaves at", "In full at"
@end

@implementation SGAutoMixSongCard

- (instancetype)initWithCaption:(NSString *)caption verb:(NSString *)verb {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.verb = verb;
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    self.layer.cornerRadius = 26;
    self.layer.cornerCurve = kCACornerCurveContinuous;

    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 9;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    [self addSubview:_cover];

    _caption = [UILabel new];
    _caption.attributedText = captionText(caption);
    [self addSubview:_caption];

    // The tempo where the marker is, which can differ from the song's own over its length.
    _bpm = [UILabel new];
    _bpm.font = digitsFont(11, UIFontWeightSemibold);
    _bpm.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    _bpm.textAlignment = NSTextAlignmentCenter;
    _bpm.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    _bpm.layer.cornerRadius = 9;
    _bpm.layer.cornerCurve = kCACornerCurveContinuous;
    _bpm.clipsToBounds = YES;
    [self addSubview:_bpm];

    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _title.textColor = UIColor.whiteColor;
    [self addSubview:_title];

    _artist = [UILabel new];
    _artist.font = [UIFont systemFontOfSize:14];
    _artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [self addSubview:_artist];

    _timeline = [SGAutoMixTimeline new];
    [self addSubview:_timeline];

    _start = [UILabel new];
    _end = [UILabel new];
    for (UILabel *label in @[_start, _end]) {
        label.font = digitsFont(11, UIFontWeightMedium);
        label.textColor = SGQuietText();
        [self addSubview:label];
    }

    _time = [UILabel new];
    _time.adjustsFontSizeToFitWidth = YES;
    _time.minimumScaleFactor = 0.75;
    _time.font = digitsFont(15, UIFontWeightSemibold);
    _time.textColor = UIColor.whiteColor;
    [self addSubview:_time];

    _earlier = symbolButton(@"chevron.left", 13);
    _later = symbolButton(@"chevron.right", 13);
    _earlier.accessibilityLabel = SGL(@"settings.automix.bar_earlier", @"A bar earlier");
    _later.accessibilityLabel = SGL(@"settings.automix.bar_later", @"A bar later");
    [self addSubview:_earlier];
    [self addSubview:_later];
    return self;
}

- (void)showTime {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:[self.verb stringByAppendingString:@" "] attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.6],
    }];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:clockText(self.timeline.value) attributes:@{
        NSFontAttributeName: digitsFont(15, UIFontWeightSemibold),
        NSForegroundColorAttributeName: UIColor.whiteColor,
    }]];
    self.time.attributedText = text;
    SGAutoMixSongMap map = self.timeline.map;
    double at = self.timeline.value;
    self.earlier.enabled = [self.timeline snap:stepBars(&map, at, -1)] < at - 0.001;
    self.later.enabled = [self.timeline snap:stepBars(&map, at, 1)] > at + 0.001;
    self.timeline.accessibilityLabel = [NSString stringWithFormat:@"%@ %@", self.verb, self.title.text ?: @""];
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return 16 + 52 + 26 + kTimelineHeight + 16 + 44 + 16;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, pad = 16;
    self.cover.frame = CGRectMake(pad, 16, 52, 52);
    CGFloat textX = pad + 52 + 12, textW = w - textX - pad;
    CGFloat bpmW = self.bpm.text.length ? [self.bpm sizeThatFits:CGSizeMake(120, 18)].width + 14 : 0;
    self.bpm.frame = CGRectMake(w - pad - bpmW, 13, bpmW, 18);
    self.caption.frame = CGRectMake(textX, 17, textW - bpmW - 8, 14);
    self.title.frame = CGRectMake(textX, 32, textW, 21);
    self.artist.frame = CGRectMake(textX, 53, textW, 17);
    CGFloat lineY = 16 + 52 + 26;
    self.timeline.frame = CGRectMake(pad, lineY, w - 2 * pad, kTimelineHeight);
    self.start.text = @"0:00";
    self.end.text = clockText(self.timeline.map.duration);
    [self.start sizeToFit];
    [self.end sizeToFit];
    CGFloat under = lineY + kTimelineHeight + 1;
    self.start.frame = CGRectMake(pad, under, self.start.bounds.size.width, 13);
    self.end.frame = CGRectMake(w - pad - self.end.bounds.size.width, under, self.end.bounds.size.width, 13);
    CGFloat rowY = under + 15;
    self.later.frame = CGRectMake(w - pad - 44, rowY, 44, 44);
    self.earlier.frame = CGRectMake(w - pad - 44 - 8 - 44, rowY, 44, 44);
    self.time.frame = CGRectMake(pad, rowY, CGRectGetMinX(self.earlier.frame) - pad - 8, 44);
}

@end

#pragma mark - hold to save

// A capsule that fills with the brand's ultraviolet while it is held and acts once it is full; let go early, it
// drains. VoiceOver activates it at once, so there it is named for what it does, not for the hold.
@interface SGAutoMixHoldButton : UIControl
@property (nonatomic, copy) void (^held)(void);
- (void)setTitle:(NSString *)title symbol:(NSString *)symbol;
@end

@implementation SGAutoMixHoldButton {
    UIView *_fill;
    UILabel *_label, *_filledLabel;
    UIViewPropertyAnimator *_animator;
    BOOL _full;
}

static const NSTimeInterval kHold = 0.75;

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _label = [UILabel new];
    _label.textAlignment = NSTextAlignmentCenter;
    [self addSubview:_label];
    _fill = [UIView new];
    _fill.backgroundColor = SGBrandUltraviolet();
    _fill.clipsToBounds = YES;
    _fill.userInteractionEnabled = NO;
    [self addSubview:_fill];
    _filledLabel = [UILabel new];
    _filledLabel.textAlignment = NSTextAlignmentCenter;
    [_fill addSubview:_filledLabel];
    [self setTitle:SGL(@"settings.automix.hold", @"Hold to save") symbol:@"hand.point.up.left.fill"];
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pressed:)];
    press.minimumPressDuration = 0;
    press.allowableMovement = 40;
    [self addGestureRecognizer:press];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}

static NSAttributedString *labelText(NSString *title, NSString *symbol, UIColor *color) {
    NSMutableAttributedString *text = [NSMutableAttributedString new];
    if (symbol) {
        NSTextAttachment *mark = [NSTextAttachment new];
        mark.image = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]]
                      imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
        [text appendAttributedString:[NSAttributedString attributedStringWithAttachment:mark]];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"  "]];
    }
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName: color,
    }]];
    return text;
}

- (void)setTitle:(NSString *)title symbol:(NSString *)symbol {
    _label.attributedText = labelText(title, symbol, UIColor.whiteColor);
    _filledLabel.attributedText = labelText(title, symbol, UIColor.whiteColor);
    // A double tap saves with no hold (accessibilityActivate), so VoiceOver hears the action; once saved, the title.
    self.accessibilityLabel = _full ? title : SGL(@"settings.automix.save", @"Save transition");
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    self.layer.cornerRadius = bounds.size.height / 2;
    _label.frame = bounds;
    _filledLabel.frame = bounds;
    if (!_animator) _fill.frame = CGRectMake(0, 0, _full ? bounds.size.width : 0, bounds.size.height);
}

- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.alpha = enabled ? 1 : 0.4;
}

- (void)finish {
    _full = YES;
    _animator = nil;
    [self setNeedsLayout];
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    [self setTitle:SGL(@"settings.automix.saved", @"Saved") symbol:@"checkmark"];
    if (self.held) self.held();
}

- (void)pressed:(UILongPressGestureRecognizer *)press {
    if (!self.enabled || _full) return;
    if (press.state == UIGestureRecognizerStateBegan) {
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        [self setTitle:SGL(@"settings.automix.holding", @"Keep holding") symbol:@"hand.point.up.left.fill"];
        if (_animator) {
            // Let go and pressed again while it drained: it fills on from where it is.
            [_animator pauseAnimation];
            _animator.reversed = NO;
            [_animator continueAnimationWithTimingParameters:nil durationFactor:1];
            return;
        }
        CGRect bounds = self.bounds;
        _fill.frame = CGRectMake(0, 0, 0, bounds.size.height);
        _animator = [[UIViewPropertyAnimator alloc] initWithDuration:kHold curve:UIViewAnimationCurveLinear animations:^{
            self->_fill.frame = bounds;
        }];
        __weak typeof(self) weak = self;
        [_animator addCompletion:^(UIViewAnimatingPosition position) {
            typeof(self) strong = weak;
            if (!strong) return;
            if (position == UIViewAnimatingPositionEnd) {
                [strong finish];
            } else {
                strong->_animator = nil;
                [strong setTitle:SGL(@"settings.automix.hold", @"Hold to save") symbol:@"hand.point.up.left.fill"];
                [strong setNeedsLayout];
            }
        }];
        [_animator startAnimation];
    } else if (press.state == UIGestureRecognizerStateEnded || press.state == UIGestureRecognizerStateCancelled
               || press.state == UIGestureRecognizerStateFailed) {
        if (!_animator || _animator.state != UIViewAnimatingStateActive || _animator.reversed) return;
        [_animator pauseAnimation];
        _animator.reversed = YES;
        [_animator continueAnimationWithTimingParameters:nil durationFactor:0.35];
    }
}

- (BOOL)accessibilityActivate {
    if (!self.enabled || _full) return NO;
    [self finish];
    return YES;
}

@end

#pragma mark - the sound

static NSArray<NSArray<NSString *> *> *volumeChoices(void) {
    return @[@[@"Automatic", @"AutoMix's choice, the way Spotify's Automix chooses", @"wand.and.stars"],
             @[@"Rise", @"Both at full volume, the next song opening up under a filter", @"arrow.up.right"],
             @[@"Fade", @"A slow fade, this song thinning away as the next one fills in", @"arrow.down.right"],
             @[@"Crossfade", @"One down as the other comes up, the bass swapped between", @"arrow.left.arrow.right"],
             @[@"Cut", @"Straight in on the bar, not eased in", @"scissors"]];
}

static NSArray<NSArray<NSString *> *> *eqChoices(void) {
    return @[@[@"Automatic", @"AutoMix's choice: the preset's filters, the bass swapped on the cue", @"wand.and.stars"],
             @[@"Bass swap", @"Only the bass changes hands, on the cue, with no filters", @"speaker.wave.2"],
             @[@"Filter sweep", @"This song thins out as the next one opens up, the bass swapped too", @"line.3.horizontal.decrease"],
             @[@"Full sound", @"No filters or EQ on either song", @"waveform"]];
}

static NSArray<NSArray<NSString *> *> *effectChoices(void) {
    return @[@[@"None", @"Nothing added", @"circle.slash"],
             @[@"Echo out", @"This song echoes away on the beat", @"dot.radiowaves.right"],
             @[@"Reverb wash", @"This song dissolves into a large room", @"cloud"]];
}

// The tempo around `t` in a song's map: the median beat over the 12 s around it, the song's own without enough beats.
static double tempoAt(const SGAutoMixSongMap *m, double t) {
    double gaps[64];
    int count = 0;
    for (int i = 1; i < m->beats && count < 64; i++) {
        if (m->beat[i] < t - 6 || m->beat[i - 1] > t + 6) continue;
        double gap = m->beat[i] - m->beat[i - 1];
        if (gap > 0.2 && gap < 2) gaps[count++] = gap;
    }
    if (count < 4) return m->tempo;
    for (int i = 1; i < count; i++) {
        for (int j = i; j > 0 && gaps[j - 1] > gaps[j]; j--) {
            double swap = gaps[j];
            gaps[j] = gaps[j - 1];
            gaps[j - 1] = swap;
        }
    }
    return 60 / gaps[count / 2];
}

// How far apart two tempos are, in the nearest octave (71 and 142 are the same groove): 0.05 is 5%.
static double tempoGap(double a, double b) {
    if (a <= 0 || b <= 0) return INFINITY;
    double s = b / a;
    if (fabs(s * 2 - 1) < fabs(s - 1)) s *= 2;
    else if (fabs(s / 2 - 1) < fabs(s - 1)) s /= 2;
    return fabs(s - 1);
}

#pragma mark - the editor

typedef enum { SGPreviewIdle, SGPreviewStarting, SGPreviewPlaying, SGPreviewDone } SGPreviewStage;

@interface SGAutoMixEditor : UIViewController
@property (nonatomic, strong) SPTPlayerTrack *oldTrack, *freshTrack;
@property (nonatomic, copy) NSString *oldID, *freshID, *oldURI, *freshURI;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UILabel *heading, *intro, *link, *waiting, *soundCaption, *soundNote, *tip, *status;
@property (nonatomic, strong) UIButton *close, *play, *automatic, *useTip;
@property (nonatomic, strong) UIButton *templates;
@property (nonatomic, strong) SGAccountScope *templateOwner;
@property (nonatomic, strong) SGAutoMixHoldButton *save;
@property (nonatomic, strong) UIView *sound, *tipBox;
@property (nonatomic, strong) CAGradientLayer *shade;
@property (nonatomic, strong) NSArray<UILabel *> *soundNames;
@property (nonatomic, strong) NSArray<UIButton *> *soundPickers;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) SGAutoMixSongCard *oldCard, *freshCard;
@property (nonatomic) BOOL ready, blends, chosen, goingBack;
@property (nonatomic) SGAutoMixChoice choice;   // the chooser's pick at the markers (SGAutoMixChoose)
@property (nonatomic) int volume, eq, effect, tipVolume, tipEQ, tipEffect;
@property (nonatomic) SGPreviewStage stage;
@property (nonatomic) CFAbsoluteTime stageAt;
@property (nonatomic, strong) NSTimer *ticker;
@property (nonatomic, strong) id observer;
@end

@implementation SGAutoMixEditor

#include "SGTransitionTemplates.inc"

- (double)blend {
    return (double)SGInt(SGKeyAutoMixBlendSeconds, kSGAutoMixDefaultBlend);
}

- (UILabel *)labelWithSize:(CGFloat)size alpha:(CGFloat)alpha {
    UILabel *label = [UILabel new];
    label.numberOfLines = 0;
    label.font = [UIFont systemFontOfSize:size];
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    return label;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if (@available(iOS 26.0, *)) self.view.backgroundColor = UIColor.clearColor;
    else self.view.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
    self.oldURI = SGURIString(self.oldTrack.URI);
    self.freshURI = SGURIString(self.freshTrack.URI);

    self.close = symbolButton(@"xmark", 14);
    self.close.accessibilityLabel = SGL(@"common.close", @"Close");
    [self.close addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.close];

    self.heading = [UILabel new];
    self.heading.text = SGL(@"settings.automix.transition", @"Transition");
    self.heading.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.heading.textColor = UIColor.whiteColor;
    self.heading.textAlignment = NSTextAlignmentCenter;
    self.heading.accessibilityTraits = UIAccessibilityTraitHeader;
    [self.view addSubview:self.heading];

    self.scroll = [UIScrollView new];
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.delaysContentTouches = NO;
    self.scroll.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scroll];

    self.intro = [self labelWithSize:14 alpha:0.6];
    self.intro.textAlignment = NSTextAlignmentCenter;
    self.intro.text = SGL(@"settings.automix.edit_hint", @"Drag where one song hands over to the next and pick how it sounds. AutoMix uses it every time these two play in this order, in any playlist.");
    [self.scroll addSubview:self.intro];

    self.oldCard = [[SGAutoMixSongCard alloc] initWithCaption:SGL(@"settings.automix.out", @"Out of") verb:SGL(@"settings.automix.leaves", @"Leaves at")];
    self.freshCard = [[SGAutoMixSongCard alloc] initWithCaption:SGL(@"settings.automix.into", @"Into") verb:SGL(@"settings.automix.full", @"In full at")];
    self.freshCard.timeline.leavesBefore = YES;
    __weak typeof(self) weak = self;
    for (SGAutoMixSongCard *card in @[self.oldCard, self.freshCard]) {
        card.hidden = YES;
        [self.scroll addSubview:card];
        card.timeline.changed = ^(double value) { [weak changed]; };
        [card.earlier addTarget:self action:@selector(nudge:) forControlEvents:UIControlEventTouchUpInside];
        [card.later addTarget:self action:@selector(nudge:) forControlEvents:UIControlEventTouchUpInside];
    }
    SGAutoMixLoadCover(self.oldTrack, self.oldCard.cover);
    SGAutoMixLoadCover(self.freshTrack, self.freshCard.cover);
    self.oldCard.title.text = titleOf(self.oldTrack);
    self.oldCard.artist.text = artistOf(self.oldTrack);
    self.freshCard.title.text = titleOf(self.freshTrack);
    self.freshCard.artist.text = artistOf(self.freshTrack);

    // Between the cards: the blend the two share and their tempos there.
    self.link = [UILabel new];
    self.link.textAlignment = NSTextAlignmentCenter;
    self.link.adjustsFontSizeToFitWidth = YES;
    self.link.minimumScaleFactor = 0.75;
    self.link.hidden = YES;
    [self.scroll addSubview:self.link];

    [self makeSound];

    UIButtonConfiguration *automaticStyle = [UIButtonConfiguration plainButtonConfiguration];
    automaticStyle.baseForegroundColor = SGBrandAccentText();
    automaticStyle.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"settings.automix.reset", @"Use AutoMix's choice") attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightMedium]}];
    self.automatic = [UIButton buttonWithConfiguration:automaticStyle primaryAction:nil];
    [self.automatic addTarget:self action:@selector(automaticTapped) forControlEvents:UIControlEventTouchUpInside];
    self.automatic.hidden = YES;
    [self.scroll addSubview:self.automatic];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.spinner.color = UIColor.whiteColor;
    [self.scroll addSubview:self.spinner];
    self.waiting = [self labelWithSize:15 alpha:0.6];
    self.waiting.textAlignment = NSTextAlignmentCenter;
    self.waiting.text = SGL(@"settings.automix.reading", @"Reading the beats of both songs…");
    [self.scroll addSubview:self.waiting];

    // Pinned under the list: what plays, Play transition and Hold to save, over a shade the list scrolls under.
    self.shade = [CAGradientLayer layer];
    self.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.7].CGColor];
    self.shade.locations = @[@0, @0.45];
    [self.view.layer addSublayer:self.shade];
    self.status = [UILabel new];
    self.status.font = digitsFont(13, UIFontWeightMedium);
    self.status.textColor = [UIColor colorWithWhite:1 alpha:0.65];
    self.status.textAlignment = NSTextAlignmentCenter;
    self.status.adjustsFontSizeToFitWidth = YES;
    self.status.minimumScaleFactor = 0.75;
    [self.view addSubview:self.status];
    self.play = [UIButton buttonWithConfiguration:buttonStyle(NO) primaryAction:nil];
    [self.play addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.play];
    self.save = [SGAutoMixHoldButton new];
    self.save.held = ^{ [weak saved]; };
    [self.view addSubview:self.save];
    self.play.enabled = NO;
    self.save.enabled = NO;
    [self showPlay];

    // Spotify's maps of the two, asked now if they have not come yet.
    SGAutoMixAskStructure(self.oldID);
    SGAutoMixAskStructure(self.freshID);
    self.observer = [NSNotificationCenter.defaultCenter addObserverForName:SGAutoMixMapsArrivedNotification object:nil queue:nil
                                                                    usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weak fill]; });
    }];
    [self fill];
    if (!self.ready) [self.spinner startAnimating];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        typeof(self) strong = weak;
        if (!strong || strong.ready) return;
        [strong.spinner stopAnimating];
        strong.waiting.text = SGL(@"settings.automix.analysis_failed", @"Spotify's analysis of these songs didn't come. Close this and try again in a moment.");
        [strong.view setNeedsLayout];
    });
}

// The card of pickers: Volume, EQ and Effect, a note when the two cannot blend, and the tip.
- (void)makeSound {
    self.sound = [UIView new];
    self.sound.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    self.sound.layer.cornerRadius = 26;
    self.sound.layer.cornerCurve = kCACornerCurveContinuous;
    self.sound.hidden = YES;
    [self.scroll addSubview:self.sound];
    self.soundCaption = [UILabel new];
    self.soundCaption.attributedText = captionText(SGL(@"settings.automix.sound", @"Sound"));
    [self.sound addSubview:self.soundCaption];
    NSMutableArray *names = [NSMutableArray array], *pickers = [NSMutableArray array];
    for (NSString *name in @[SGL(@"settings.automix.volume", @"Volume"), @"EQ", SGL(@"settings.automix.effect", @"Effect")]) {
        UILabel *label = [UILabel new];
        label.text = name;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.75;
        label.font = [UIFont systemFontOfSize:16];
        label.textColor = UIColor.whiteColor;
        [self.sound addSubview:label];
        [names addObject:label];
        UIButtonConfiguration *style = buttonStyle(NO);
        style.contentInsets = NSDirectionalEdgeInsetsMake(7, 14, 7, 12);
        style.imagePlacement = NSDirectionalRectEdgeTrailing;
        style.imagePadding = 6;
        style.image = [UIImage systemImageNamed:@"chevron.up.chevron.down" withConfiguration:
                       [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightSemibold]];
        UIButton *picker = [UIButton buttonWithConfiguration:style primaryAction:nil];
        picker.showsMenuAsPrimaryAction = YES;
        picker.accessibilityLabel = name;
        [self.sound addSubview:picker];
        [pickers addObject:picker];
    }
    self.soundNames = names;
    self.soundPickers = pickers;
    self.templateOwner = SGAccountScope.current;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(templateAccountChanged:) name:SGAccountDidChange object:nil];
    UIButtonConfiguration *templates = buttonStyle(NO);
    templates.title = SGL(@"settings.mixtemplate.title", @"Transition templates");
    templates.titleLineBreakMode = NSLineBreakByWordWrapping;
    templates.image = [UIImage systemImageNamed:@"square.stack.3d.up"];
    templates.imagePadding = 8;
    self.templates = [UIButton buttonWithConfiguration:templates primaryAction:nil];
    self.templates.showsMenuAsPrimaryAction = YES;
    [self.sound addSubview:self.templates];
    [self updateTemplateMenu];
    self.soundNote = [self labelWithSize:12 alpha:0.5];
    [self.sound addSubview:self.soundNote];

    self.tipBox = [UIView new];
    self.tipBox.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    self.tipBox.layer.cornerRadius = 18;
    self.tipBox.layer.cornerCurve = kCACornerCurveContinuous;
    [self.sound addSubview:self.tipBox];
    self.tip = [self labelWithSize:14 alpha:0.85];
    [self.tipBox addSubview:self.tip];
    UIButtonConfiguration *useStyle = [UIButtonConfiguration plainButtonConfiguration];
    useStyle.baseForegroundColor = SGBrandAccentText();
    useStyle.contentInsets = NSDirectionalEdgeInsetsMake(4, 0, 4, 0);
    useStyle.attributedTitle = [[NSAttributedString alloc] initWithString:SGL(@"settings.automix.apply", @"Use this") attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]}];
    self.useTip = [UIButton buttonWithConfiguration:useStyle primaryAction:nil];
    [self.useTip addTarget:self action:@selector(useTipTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.tipBox addSubview:self.useTip];
    [self showPickers];
}

// Each picker's menu, checked at its choice, and its title.
- (void)showPickers {
    NSArray *lists = @[volumeChoices(), eqChoices(), effectChoices()];
    int chosen[3] = {self.volume, self.eq, self.effect};
    __weak typeof(self) weak = self;
    for (int which = 0; which < 3; which++) {
        NSArray<NSArray<NSString *> *> *choices = lists[which];
        NSMutableArray<UIAction *> *actions = [NSMutableArray array];
        for (int i = 0; i < (int)choices.count; i++) {
            UIAction *action = [UIAction actionWithTitle:choices[i][0] image:[UIImage systemImageNamed:choices[i][2]] identifier:nil
                                                 handler:^(UIAction *a) { [weak pick:which choice:i]; }];
            action.subtitle = choices[i][1];
            action.state = i == chosen[which] ? UIMenuElementStateOn : UIMenuElementStateOff;
            [actions addObject:action];
        }
        UIButton *picker = self.soundPickers[which];
        picker.menu = [UIMenu menuWithTitle:@"" children:actions];
        UIButtonConfiguration *style = picker.configuration;
        style.attributedTitle = [[NSAttributedString alloc] initWithString:choices[chosen[which]][0] attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightMedium],
        }];
        style.baseForegroundColor = chosen[which] ? accent() : UIColor.whiteColor;
        picker.configuration = style;
        picker.accessibilityValue = choices[chosen[which]][0];
    }
}

- (void)pick:(int)which choice:(int)choice {
    if (which == 0) self.volume = choice;
    else if (which == 1) self.eq = choice;
    else self.effect = choice;
    [[UISelectionFeedbackGenerator new] selectionChanged];
    [self showPickers];
    [self changed];
}

- (void)dealloc {
    [self.ticker invalidate];
    if (self.observer) [NSNotificationCenter.defaultCenter removeObserver:self.observer];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(resumeTicker:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(pauseTicker:) name:UIApplicationWillResignActiveNotification object:nil];
    [self resumeTicker:nil];
}

- (void)pauseTicker:(NSNotification *)note {
    [self.ticker invalidate];
    self.ticker = nil;
}

- (void)resumeTicker:(NSNotification *)note {
    if (self.ticker || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    __weak typeof(self) weak = self;
    self.ticker = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) { [weak tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.ticker forMode:NSRunLoopCommonModes];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:UIApplicationDidBecomeActiveNotification object:nil];
    [center removeObserver:self name:UIApplicationWillResignActiveNotification object:nil];
    [self pauseTicker:nil];
    if (self.isBeingDismissed || !self.presentingViewController) {
        SGAutoMixPairSetDraft(nil, nil, NULL);
        SGAutoMixStopTransition();
    }
}

// Both maps in: the timelines, at the pair saved for the two or at AutoMix's own choice.
- (void)fill {
    if (self.ready) return;
    SGAutoMixSongMap a, b;
    if (!SGAutoMixStructureMap(self.oldID, &a) || !SGAutoMixStructureMap(self.freshID, &b)) return;
    self.ready = YES;
    [self.spinner stopAnimating];
    self.spinner.hidden = self.waiting.hidden = YES;
    // AutoMix's own cues, as AutoMixEngine.x's chooser picks them (from the song's start: the editor plays it there).
    SGAutoMixChoice choice;
    SGAutoMixChoiceInput in = [self choiceInputExit:-1 entry:-1];
    BOOL chosen = SGAutoMixChoose(&a, &b, &in, &choice);
    double automaticExit = chosen ? choice.exit : SGAutoMixExitTime(&a, kFade), automaticEntry = chosen ? choice.entry : SGAutoMixEntryTime(&b);
    SGAutoMixPair saved = SGAutoMixPairAutomatic();
    SGAutoMixPairStored(self.oldID, self.freshID, &saved);
    self.volume = saved.volume;
    self.eq = saved.eq;
    self.effect = saved.effect;
    SGAutoMixTimeline *old = self.oldCard.timeline, *fresh = self.freshCard.timeline;
    old.map = a;
    fresh.map = b;
    // As AutoMixEngine.x takes them: an exit that leaves the fade and 2 s, an entry 10 s before the end.
    old.latest = a.duration - kFade - 2;
    fresh.latest = b.duration - 10;
    old.automatic = automaticExit;
    fresh.automatic = automaticEntry;
    old.value = [old snap:saved.exit > 0 ? saved.exit : automaticExit];
    fresh.value = [fresh snap:saved.entry >= 0 ? saved.entry : automaticEntry];
    NSArray<UIView *> *shown = @[self.oldCard, self.freshCard, self.link, self.sound];
    for (UIView *view in shown) {
        view.hidden = NO;
        view.alpha = 0;
    }
    self.play.enabled = YES;
    self.save.enabled = YES;
    [self showPickers];
    [self changed];
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    [UIView animateWithDuration:0.35 animations:^{
        for (UIView *view in shown) view.alpha = 1;
    }];
}

// The chooser's input: the Transition length before the cues, AutoMix's room for the whole overlap (AutoMixEngine.x's
// longestOverlap), the tempo units there are, and the markers when set (-1: the chooser's).
- (SGAutoMixChoiceInput)choiceInputExit:(double)exit entry:(double)entry {
    BOOL matchTempo = SGEnabled(SGKeyAutoMixMatchTempo), stretch = matchTempo && SGAutoMixEngineCanStretch();
    SGAutoMixChoiceInput in = {exit, entry, 0, self.blend, 21, -1, stretch, stretch && SGAutoMixEngineCanGlide()};
    // The DJ's hint for the two, while the listener has no pair of their own for them: AutoMix leans the same way as it
    // plays them, so the preview shows what will play.
    SGAutoMixHint hint;
    if (SGAutoMixHintFor(self.oldID, self.freshID, &hint)) in.hint = hint;
    return in;
}

// A cut on the bar: only when set as one. Otherwise songs that cannot be beat-matched take Spotify's fallback.
- (BOOL)cuts {
    return self.volume == SGAutoMixVolumeCut;
}

// What the editor shows as a pair: a marker left at AutoMix's own choice is kept as AutoMix's (-1), so it follows it.
- (SGAutoMixPair)pair {
    SGAutoMixTimeline *old = self.oldCard.timeline, *fresh = self.freshCard.timeline;
    SGAutoMixPair pair = {-1, -1, self.volume, self.eq, self.effect};
    if (fabs(old.value - old.automatic) > 0.01) pair.exit = old.value;
    if (fabs(fresh.value - fresh.automatic) > 0.01) pair.entry = fresh.value;
    return pair;
}

// What the blend is now: the shading, the times, the tempos, the tip; and the draft the driver plays while this is open.
- (void)changed {
    if (!self.ready) return;
    SGAutoMixTimeline *old = self.oldCard.timeline, *fresh = self.freshCard.timeline;
    SGAutoMixSongMap a = old.map, b = fresh.map;
    // The chooser at the markers: the preset and its bars, or Spotify's fallback, as AutoMix will play them.
    SGAutoMixChoice choice;
    SGAutoMixChoiceInput in = [self choiceInputExit:old.value entry:fresh.value];
    self.chosen = SGAutoMixChoose(&a, &b, &in, &choice);
    self.choice = choice;
    self.blends = self.chosen && choice.beatmatch;
    double before = self.cuts ? 0 : self.chosen ? choice.before : kSGAutoMixFallbackSeconds / 2;
    double after = self.cuts ? 0 : self.chosen ? choice.after : kSGAutoMixFallbackSeconds / 2;
    double blend = fmin(before, fmax(0, fresh.value));
    old.shadeBefore = blend;
    // The old song past the marker: the overlap's second half, the fade, or an effect ringing on (after a cut an echo
    // for 3 s).
    double rings = !self.effect ? (self.cuts ? 0.5 : kFade) : self.cuts && self.effect != SGAutoMixEffectReverb ? 3 : 4.5;
    old.fadeAfter = fmax(after, rings);
    fresh.shadeBefore = blend;
    fresh.fadeAfter = 0;
    [old setNeedsDisplay];
    [fresh setNeedsDisplay];
    [self.oldCard showTime];
    [self.freshCard showTime];
    double bpmA = tempoAt(&a, old.value), bpmB = tempoAt(&b, fresh.value);
    self.oldCard.bpm.text = bpmA > 0 ? [NSString stringWithFormat:@"%.0f BPM", bpmA] : nil;
    self.freshCard.bpm.text = bpmB > 0 ? [NSString stringWithFormat:@"%.0f BPM", bpmB] : nil;
    [self.oldCard setNeedsLayout];
    [self.freshCard setNeedsLayout];

    // AutoMix's mark, then the blend in words and, when both tempos are known, how far apart they are.
    NSMutableAttributedString *link = [NSMutableAttributedString new];
    UIImage *mark = [SGAutoMixMark(11) imageWithTintColor:SGBrandAccentText() renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (mark) {
        NSTextAttachment *symbol = [NSTextAttachment new];
        symbol.image = mark;
        // On the text's line: the attachment's foot sits a little under the baseline, as a symbol's does.
        symbol.bounds = CGRectMake(0, -1.5, mark.size.width, mark.size.height);
        [link appendAttributedString:[NSAttributedString attributedStringWithAttachment:symbol]];
    }
    double gap = tempoGap(bpmA, bpmB);
    NSString *blendText = self.cuts ? @"Cut on the bar"
                        : !self.blends ? @"5 second crossfade on the cues"
                        : [NSString stringWithFormat:@"%s over %d bars, %.0f s", SGAutoMixPresetName(choice.preset), choice.bars, before + after];
    NSString *linkText = isfinite(gap) ? [NSString stringWithFormat:@"%@. %.0f to %.0f BPM, %.0f%% apart.", blendText, bpmA, bpmB, gap * 100] : blendText;
    [link appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:linkText] attributes:@{
        NSFontAttributeName: digitsFont(13, UIFontWeightSemibold),
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.75],
    }]];
    self.link.attributedText = link;
    self.link.accessibilityLabel = linkText;

    // Spotify's fallback: a 5 second crossfade centred on both markers, the bass changing hands in the middle. Said in
    // the listener's terms; the chooser's own reason (its scores) is in the AutoMix log (AutoMixEngine.x).
    if (self.blends || self.cuts) self.soundNote.text = nil;
    else if (!SGEnabled(SGKeyAutoMixMatchTempo)) self.soundNote.text = SGL(@"settings.automix.tempo_off", @"Match tempo is off, so these two crossfade over 5 seconds on the markers, the bass changing hands in the middle.");
    else self.soundNote.text = SGL(@"settings.automix.tempo_failed", @"These two can't be matched on the beat, so they crossfade over 5 seconds on the markers, the bass changing hands in the middle.");
    [self makeTip:gap drop:SGAutoMixEntryIsDrop(&b, fresh.value)];

    SGAutoMixPair pair = self.pair, saved;
    SGAutoMixPairSetDraft(self.oldID, self.freshID, &pair);
    BOOL yours = SGAutoMixPairStored(self.oldID, self.freshID, &saved);
    BOOL moved = pair.exit > 0 || pair.entry >= 0 || pair.volume || pair.eq || pair.effect;
    self.automatic.hidden = !(yours || moved);
    [self.view setNeedsLayout];
}

// The way to go for the two tempos, and whether the cue is a drop.
- (void)makeTip:(double)gap drop:(BOOL)drop {
    NSString *into = titleOf(self.freshTrack), *outOf = titleOf(self.oldTrack), *text;
    NSString *onDrop = drop ? [NSString stringWithFormat:@" %@ comes in on a drop, so the bass lands right on it.", into] : @"";
    int volume, eq, effect = SGAutoMixEffectNone;
    if (!self.blends) {
        text = [NSString stringWithFormat:@"Nothing to line up, so %@ crossfades into %@ over 5 seconds. An echo on %@ can carry it out instead.", outOf, into, outOf];
        volume = SGAutoMixVolumeAuto;
        eq = SGAutoMixEQAuto;
        effect = SGAutoMixEffectEcho;
    } else if (gap <= 0.02) {
        text = [NSString stringWithFormat:@"Same tempo: both at full volume with a bass swap plays them like one long track.%@", onDrop];
        volume = SGAutoMixVolumeRise;
        eq = SGAutoMixEQBassSwap;
    } else if (gap <= 0.07) {
        text = [NSString stringWithFormat:@"%.0f%% apart: AutoMix stretches them to meet. Both at full volume with a bass swap keeps the groove.%@", gap * 100, onDrop];
        volume = SGAutoMixVolumeRise;
        eq = SGAutoMixEQBassSwap;
    } else {
        text = [NSString stringWithFormat:@"%.0f%% apart: both tempos glide to meet. A slow fade under a filter sweep hides it best.", gap * 100];
        volume = SGAutoMixVolumeFade;
        eq = SGAutoMixEQFilter;
    }
    self.tipVolume = volume;
    self.tipEQ = eq;
    self.tipEffect = effect;
    NSMutableAttributedString *tip = [NSMutableAttributedString new];
    NSTextAttachment *bulb = [NSTextAttachment new];
    bulb.image = [[UIImage systemImageNamed:@"lightbulb.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]]
                  imageWithTintColor:SGBrandAccentText() renderingMode:UIImageRenderingModeAlwaysOriginal];
    [tip appendAttributedString:[NSAttributedString attributedStringWithAttachment:bulb]];
    [tip appendAttributedString:[[NSAttributedString alloc] initWithString:@"  " attributes:nil]];
    [tip appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:14],
        NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.85],
    }]];
    self.tip.attributedText = tip;
    self.useTip.hidden = self.volume == volume && self.eq == eq && self.effect == effect;
}

- (void)useTipTapped {
    self.volume = self.tipVolume;
    self.eq = self.tipEQ;
    self.effect = self.tipEffect;
    [[UISelectionFeedbackGenerator new] selectionChanged];
    [UIView transitionWithView:self.sound duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
        [self showPickers];
        [self changed];
    } completion:nil];
}

- (void)nudge:(UIButton *)button {
    SGAutoMixSongCard *card = button.superview == self.oldCard ? self.oldCard : self.freshCard;
    SGAutoMixTimeline *timeline = card.timeline;
    SGAutoMixSongMap map = timeline.map;
    double to = [timeline snap:stepBars(&map, timeline.value, button == card.later ? 1 : -1)];
    if (fabs(to - timeline.value) < 0.001) return;
    timeline.value = to;
    [[UISelectionFeedbackGenerator new] selectionChanged];
    [self changed];
}

#pragma mark - playing it here

- (void)showPlay {
    NSString *title = SGL(@"settings.automix.play", @"Play transition"), *symbol = @"play.fill";
    if (self.stage == SGPreviewStarting || self.stage == SGPreviewPlaying) {
        title = SGL(@"settings.automix.playing", @"Playing");
        symbol = @"waveform";
    } else if (self.stage == SGPreviewDone) {
        title = SGL(@"settings.automix.again", @"Play again");
        symbol = @"arrow.counterclockwise";
    }
    UIButtonConfiguration *style = buttonStyle(NO);
    style.image = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]];
    style.imagePadding = 8;
    style.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]}];
    style.contentInsets = NSDirectionalEdgeInsetsMake(10, 6, 10, 6);
    self.play.configuration = style;
    self.play.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.play.titleLabel.minimumScaleFactor = 0.75;
    self.play.enabled = self.ready && self.stage != SGPreviewStarting && self.stage != SGPreviewPlaying;
}

- (void)setStage:(SGPreviewStage)stage {
    _stage = stage;
    self.stageAt = CFAbsoluteTimeGetCurrent();
    [self showPlay];
}

- (void)playTapped {
    if (!self.ready || self.stage == SGPreviewStarting || self.stage == SGPreviewPlaying) return;
    if ([trackIDOf(SGPlayerState().track) isEqualToString:self.freshID]) [self playAgain];
    else [self startPreview];
}

- (void)previewWarning:(NSString *)message {
    self.status.text = message;
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeWarning];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
}

- (void)startPreview {
    SPTPlayerState *state = SGPlayerState();
    if (![trackIDOf(state.track) isEqualToString:self.oldID]) {
        [self previewWarning:[NSString stringWithFormat:SGL(@"settings.automix.play_first", @"Play %@ to hear it."), titleOf(self.oldTrack)]];
        return;
    }
    if (![trackIDOf(state.future.firstObject) isEqualToString:self.freshID]) {
        [self previewWarning:[NSString stringWithFormat:SGL(@"settings.automix.not_next", @"%@ is no longer up next."), titleOf(self.freshTrack)]];
        return;
    }
    SGAutoMixPair pair = self.pair;
    SGAutoMixPairSetDraft(self.oldID, self.freshID, &pair);
    NSString *why = SGAutoMixPlayTransition();
    if (why) {
        [self previewWarning:why];
        return;
    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    self.stage = SGPreviewStarting;
    self.status.text = SGL(@"settings.automix.aligning", @"Lining up…");
}

// Back to the first song, then played again. From under 3 s into the second, back is the song before rather than this
// one's start, so the second is put at its start first.
- (void)playAgain {
    id player = SGPlayer();
    if (![player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)] || ![player respondsToSelector:@selector(seekTo:)]) {
        [self previewWarning:[NSString stringWithFormat:SGL(@"settings.automix.play_first", @"Play %@ to hear it."), titleOf(self.oldTrack)]];
        return;
    }
    self.stage = SGPreviewStarting;
    self.goingBack = YES;
    self.status.text = [NSString stringWithFormat:SGL(@"settings.automix.back", @"Back to %@…"), titleOf(self.oldTrack)];
    [(id<SPTPlayer>)player seekTo:0];
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!weak.presentingViewController || weak.isBeingDismissed) return;
        [(id<SPTPlayer>)player skipToPreviousTrackWithOptions:nil];
        [weak waitForOld:0];
    });
}

- (void)waitForOld:(int)tries {
    if (!self.presentingViewController || self.isBeingDismissed) return;
    SPTPlayerState *state = SGPlayerState();
    __weak typeof(self) weak = self;
    if ([trackIDOf(state.track) isEqualToString:self.oldID]) {
        // A moment for the skip's own let-go (sent to main as it went out) to pass before the preview sets up.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            typeof(self) strong = weak;
            if (!strong.presentingViewController || strong.isBeingDismissed) return;
            strong.goingBack = NO;
            strong.stage = SGPreviewIdle;
            [strong startPreview];
        });
        return;
    }
    // Back went to the start of the second song: once more, now from under 3 s in.
    if (tries == 15 && [trackIDOf(state.track) isEqualToString:self.freshID]) {
        id player = SGPlayer();
        if ([player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)]) [(id<SPTPlayer>)player skipToPreviousTrackWithOptions:nil];
    }
    if (tries > 40) {
        self.goingBack = NO;
        self.stage = SGPreviewIdle;
        [self previewWarning:[NSString stringWithFormat:SGL(@"settings.automix.failed_back", @"Couldn’t go back to %@. Play it to hear the transition."), titleOf(self.oldTrack)]];
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 10), dispatch_get_main_queue(), ^{ [weak waitForOld:tries + 1]; });
}

// Ten times a second while open: the playheads, and where a transition being played here is.
- (void)tick {
    if (!self.ready) return;
    double old, fresh;
    SGAutoMixHeard(self.oldURI, self.freshURI, &old, &fresh);
    self.oldCard.timeline.playhead = old;
    self.freshCard.timeline.playhead = fresh;
    if (self.stage == SGPreviewIdle && !self.status.text.length) {
        self.status.text = SGL(@"settings.automix.preview_hint", @"Plays here, from about half a minute before the handover.");
    }
    if (self.stage != SGPreviewStarting && self.stage != SGPreviewPlaying) return;
    if (self.goingBack) return;
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (phase == SGAutoMixMixing && fresh >= 0) {
        if (self.stage != SGPreviewPlaying) self.stage = SGPreviewPlaying;
        double progress = SGAutoMixEngineMixProgress();
        self.status.text = progress >= 0 ? [NSString stringWithFormat:SGL(@"settings.automix.progress", @"Blending… %.0f%%"), fmin(100, progress * 100)] : SGL(@"settings.automix.blending", @"Blending…");
    } else if (fresh >= 0 && phase != SGAutoMixLookahead) {
        // The new song plays on its own: done, or come in straight when no mix could be made.
        BOOL mixed = self.stage == SGPreviewPlaying;
        self.stage = SGPreviewDone;
        self.status.text = mixed ? SGL(@"settings.automix.finished", @"That’s it. Make a change or play it again.") : SGL(@"settings.automix.missed", @"No blend this time. Try again or move the markers.");
        [[UISelectionFeedbackGenerator new] selectionChanged];
    } else if (old >= 0) {
        SGAutoMixTimeline *timeline = self.oldCard.timeline;
        double left = timeline.value - timeline.shadeBefore - old;
        self.status.text = left > 0.5 ? [NSString stringWithFormat:SGL(@"settings.automix.wait", @"Lining up. The blend starts in %.0f s."), ceil(left)] : SGL(@"settings.automix.aligning", @"Lining up…");
    } else if (CFAbsoluteTimeGetCurrent() - self.stageAt > 6) {
        self.stage = SGPreviewIdle;
        self.status.text = SGL(@"settings.automix.stopped", @"Stopped. Play it again when you're ready.");
    }
}

#pragma mark -

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat w = bounds.size.width, h = bounds.size.height, pad = 16, top = 18;
    self.close.frame = CGRectMake(pad, top, 44, 44);
    self.heading.frame = CGRectMake(80, top, w - 160, 44);
    CGFloat scrollTop = top + 52;
    self.scroll.frame = CGRectMake(0, scrollTop, w, h - scrollTop);

    // The bar at the bottom: the status over the two buttons, and the shade behind them.
    CGFloat buttonsY = h - MAX(safe.bottom, 12) - 8 - 52, half = (w - 2 * pad - 10) / 2;
    self.play.frame = CGRectMake(pad, buttonsY, half, 52);
    self.save.frame = CGRectMake(pad + half + 10, buttonsY, half, 52);
    self.status.frame = CGRectMake(pad, buttonsY - 26, w - 2 * pad, 18);
    CGFloat barTop = buttonsY - 26 - 28;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shade.frame = CGRectMake(0, barTop, w, h - barTop);
    [CATransaction commit];

    CGFloat width = w - 2 * pad, y = 4;
    CGFloat introHeight = [self.intro sizeThatFits:CGSizeMake(width - 24, CGFLOAT_MAX)].height;
    self.intro.frame = CGRectMake(pad + 12, y, width - 24, introHeight);
    y += introHeight + 18;
    if (!self.ready) {
        self.spinner.center = CGPointMake(w / 2, y + 40);
        CGFloat waitHeight = [self.waiting sizeThatFits:CGSizeMake(width - 40, CGFLOAT_MAX)].height;
        self.waiting.frame = CGRectMake(pad + 20, y + 64, width - 40, waitHeight);
        self.scroll.contentSize = CGSizeMake(w, y + 64 + waitHeight + 24);
        return;
    }
    CGFloat cardHeight = [self.oldCard heightForWidth:width];
    self.oldCard.frame = CGRectMake(pad, y, width, cardHeight);
    y += cardHeight;
    self.link.frame = CGRectMake(pad, y, width, 40);
    y += 40;
    self.freshCard.frame = CGRectMake(pad, y, width, cardHeight);
    y += cardHeight + 16;

    // The sound card: its caption, a row a picker, the note, the tip.
    CGFloat inner = width - 32, sy = 16;
    self.soundCaption.frame = CGRectMake(16, sy, inner, 14);
    sy += 22;
    for (NSUInteger i = 0; i < self.soundPickers.count; i++) {
        UIButton *picker = self.soundPickers[i];
        CGFloat pickerWidth = MIN(inner * 0.62, MAX(120, [picker sizeThatFits:CGSizeMake(inner, 44)].width));
        picker.frame = CGRectMake(16 + inner - pickerWidth, sy, pickerWidth, 44);
        self.soundNames[i].frame = CGRectMake(16, sy, inner - pickerWidth - 8, 44);
        sy += 50;
    }
    CGFloat templateHeight = MAX(44, [self.templates sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height);
    self.templates.frame = CGRectMake(16, sy, inner, templateHeight);
    sy += templateHeight + 10;
    self.soundNote.hidden = !self.soundNote.text.length;
    if (!self.soundNote.hidden) {
        CGFloat noteHeight = [self.soundNote sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height;
        self.soundNote.frame = CGRectMake(16, sy, inner, noteHeight);
        sy += noteHeight + 10;
    }
    sy += 4;
    CGFloat tipInner = inner - 28;
    CGFloat tipHeight = [self.tip sizeThatFits:CGSizeMake(tipInner, CGFLOAT_MAX)].height;
    self.tip.frame = CGRectMake(14, 12, tipInner, tipHeight);
    CGFloat boxHeight = 12 + tipHeight + 12;
    if (!self.useTip.hidden) {
        CGSize useSize = [self.useTip sizeThatFits:CGSizeMake(tipInner, 44)];
        self.useTip.frame = CGRectMake(14, boxHeight - 6, MIN(tipInner, useSize.width), 44);
        boxHeight += 42;
    }
    self.tipBox.frame = CGRectMake(16, sy, inner, boxHeight);
    sy += boxHeight + 16;
    self.sound.frame = CGRectMake(pad, y, width, sy);
    y += sy + 12;

    if (!self.automatic.hidden) {
        self.automatic.frame = CGRectMake(pad, y, width, 44);
        y += 44;
    }
    self.scroll.contentSize = CGSizeMake(w, y + 16);
    // The list scrolls under the bar; the scroll view adds the safe area itself.
    UIEdgeInsets inset = UIEdgeInsetsMake(0, 0, MAX(0, h - barTop - safe.bottom), 0);
    if (!UIEdgeInsetsEqualToEdgeInsets(self.scroll.contentInset, inset)) {
        self.scroll.contentInset = inset;
        self.scroll.verticalScrollIndicatorInsets = inset;
    }
}

- (void)dismiss {
    [self dismissViewControllerAnimated:YES completion:nil];
}

// Held to the end: stored (forgotten when it is AutoMix's own throughout), and the sheet goes.
- (void)saved {
    if (!self.ready) return;
    SGAutoMixPair pair = self.pair;
    SGAutoMixPairSave(self.oldID, self.freshID, pair);
    SGAutoMixNote([NSString stringWithFormat:@"transition %@ > %@ saved: leaves at %.2f s, in full at %.2f s (-1: AutoMix's), volume %d, EQ %d, effect %d",
                   self.oldID, self.freshID, pair.exit, pair.entry, pair.volume, pair.eq, pair.effect]);
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weak dismiss]; });
}

- (void)automaticTapped {
    SGAutoMixTimeline *old = self.oldCard.timeline, *fresh = self.freshCard.timeline;
    self.volume = 0;
    self.eq = 0;
    self.effect = 0;
    [UIView transitionWithView:self.scroll duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{
        old.value = old.automatic;
        fresh.value = fresh.automatic;
        [self showPickers];
        [self changed];
    } completion:nil];
    [[UISelectionFeedbackGenerator new] selectionChanged];
}

@end

#pragma mark - the menu's

// The playing song and the one after it, when both are Spotify's songs (a pair is kept by track id).
static BOOL nextPair(SPTPlayerTrack **old, SPTPlayerTrack **fresh) {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *a = state.track, *b = state.future.firstObject;
    if (!trackIDOf(a) || !trackIDOf(b)) return NO;
    if (old) *old = a;
    if (fresh) *fresh = b;
    return YES;
}

BOOL SGAutoMixEditorAvailable(void) {
    return SGAutoMixEngineOn() && nextPair(NULL, NULL);
}

NSString *SGAutoMixEditorSubtitle(void) {
    SPTPlayerTrack *a, *b;
    if (!nextPair(&a, &b)) return nil;
    SGAutoMixPair pair;
    NSString *into = titleOf(b);
    if (SGAutoMixPairStored(trackIDOf(a), trackIDOf(b), &pair)) return [NSString stringWithFormat:@"Yours, into %@", into];
    if (SGMixDJPlansTransitions() && SGAutoMixPairPlanned(trackIDOf(a), trackIDOf(b), &pair)) return [NSString stringWithFormat:@"Echo's, into %@", into];
    return [NSString stringWithFormat:@"Automatic, into %@", into];
}

void SGAutoMixShowEditor(void) {
    SPTPlayerTrack *a, *b;
    if (!nextPair(&a, &b)) return;
    SGAutoMixEditor *editor = [SGAutoMixEditor new];
    editor.oldTrack = a;
    editor.freshTrack = b;
    editor.oldID = trackIDOf(a);
    editor.freshID = trackIDOf(b);
    editor.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *sheet = editor.sheetPresentationController;
    sheet.detents = @[UISheetPresentationControllerDetent.largeDetent];
    sheet.prefersGrabberVisible = YES;
    SGPresentDark(editor);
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
        [top presentViewController:editor animated:YES completion:nil];
    };
    dispatch_async(dispatch_get_main_queue(), present);
}
