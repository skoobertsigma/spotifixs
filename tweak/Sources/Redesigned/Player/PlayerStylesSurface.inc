// A card and the live player use the same drawing code. Surfaces own no
// observers, playback objects or clocks. Only the controller can issue commands.
@class SGRStyleSurface;
@interface SGRStyleSeek : UIControl
@property (nonatomic, weak) SGRStyleSurface *surface;
@end

@interface SGRStyleSurface : UIView
@property (nonatomic, readonly) UIImageView *art;
@property (nonatomic, readonly) UILabel *title, *artist, *album, *elapsed, *total, *lyric, *nextLyric;
@property (nonatomic, readonly) UIButton *previous, *play, *next, *heart, *close, *styles;
@property (nonatomic, readonly) UIControl *lyricsButton, *seek;
@property (nonatomic) BOOL preview, moving, paused, showsRemaining;
@property (nonatomic) UIEdgeInsets margins;
@property (nonatomic, readonly) CGFloat fraction;
@property (nonatomic, readonly) double duration;
@property (nonatomic, copy) void (^commitSeek)(double seconds);
- (CGFloat)fractionAtPoint:(CGPoint)point;
- (void)displayPosition:(double)seconds duration:(double)duration;
- (void)updateProgress;
- (void)updateMotion;
- (void)updateContent;
@end

@implementation SGRStyleSeek {
    CGFloat _last;
    BOOL _dragging;
}

- (CGFloat)sample:(CGPoint)point {
    return [_surface fractionAtPoint:[self convertPoint:point toView:_surface]];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return self.enabled && [super pointInside:point withEvent:event] && isfinite([self sample:point]);
}

- (BOOL)followTouch:(UITouch *)touch {
    CGFloat value = [self sample:[touch locationInView:self]];
    if (!isfinite(value)) return NO;
    _last = MIN(1, MAX(0, value));
    [_surface displayPosition:_last * _surface.duration duration:_surface.duration];
    return YES;
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _dragging = self.enabled && [self followTouch:touch];
    return _dragging;
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (!_dragging || !self.enabled) return NO;
    [self followTouch:touch];
    return YES;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (!_dragging) return;
    _dragging = NO;
    if (!touch || !self.enabled) { [self sendActionsForControlEvents:UIControlEventTouchCancel]; return; }
    [self followTouch:touch];
    if (_surface.commitSeek) _surface.commitSeek(_last * _surface.duration);
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    _dragging = NO;
    [super cancelTrackingWithEvent:event];
    [self sendActionsForControlEvents:UIControlEventTouchCancel];
}
- (void)adjustBy:(double)seconds {
    if (self.enabled && _surface.commitSeek)
        _surface.commitSeek(MIN(_surface.duration, MAX(0, _surface.fraction * _surface.duration + seconds)));
}
- (void)accessibilityIncrement { [self adjustBy:10]; }
- (void)accessibilityDecrement { [self adjustBy:-10]; }
@end

static UILabel *styleText(CGFloat size, UIFontWeight weight, CGFloat alpha) {
    UILabel *label = [UILabel new];
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .74;
    return label;
}

static UIButton *styleKey(NSString *symbol, NSString *label) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = label;
    [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightSemibold]
                                forImageInState:UIControlStateNormal];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    return button;
}

static NSString *styleTime(NSInteger seconds) {
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

@implementation SGRStyleSurface {
    NSInteger _lastElapsed, _lastTotal;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.backgroundColor = [UIColor colorWithRed:.082 green:.08 blue:.09 alpha:1];
    _art = [UIImageView new];
    SGAlbumCoverMarkOwnedImageView(_art);
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.tintColor = [UIColor colorWithWhite:1 alpha:.38];
    _art.layer.cornerCurve = kCACornerCurveContinuous;
    _title = styleText(22, UIFontWeightBold, 1);
    _artist = styleText(16, UIFontWeightMedium, .72);
    _album = styleText(15, UIFontWeightMedium, .63);
    _lyric = styleText(26, UIFontWeightBold, 1);
    _nextLyric = styleText(20, UIFontWeightSemibold, .42);
    _lyric.numberOfLines = 3;
    _nextLyric.numberOfLines = 2;
    _elapsed = styleText(12, UIFontWeightMedium, .85);
    _total = styleText(12, UIFontWeightMedium, .85);
    _elapsed.font = _total.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    _total.textAlignment = NSTextAlignmentRight;
    _lastElapsed = _lastTotal = -1;
    _previous = styleKey(@"backward.fill", SGL(@"settings.keyboard.previous", @"Previous track"));
    _next = styleKey(@"forward.fill", SGL(@"settings.keyboard.next", @"Next track"));
    _play = styleKey(@"pause.fill", SGL(@"settings.player.landscape.pause", @"Pause"));
    _heart = styleKey(@"heart", SGL(@"player.heart.like", @"Add to Liked Songs"));
    [_heart setImage:[UIImage systemImageNamed:@"heart.fill"] forState:UIControlStateSelected];
    _close = styleKey(@"chevron.down", SGL(@"immersive.back", @"Back to player"));
    _styles = styleKey(@"rectangle.stack", SGL(@"player.styles.title", @"Styles"));
    for (UIButton *button in @[_close, _styles]) {
        button.layer.cornerRadius = 22;
        button.backgroundColor = [UIColor colorWithWhite:.06 alpha:.54];
        [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIFontWeightSemibold]
                                 forImageInState:UIControlStateNormal];
    }
    _lyricsButton = [UIControl new];
    _lyricsButton.isAccessibilityElement = YES;
    _lyricsButton.accessibilityLabel = SGL(@"settings.lyrics.title", @"Lyrics");
    _lyricsButton.accessibilityTraits = UIAccessibilityTraitButton;
    SGRStyleSeek *scrub = [SGRStyleSeek new];
    scrub.surface = self;
    scrub.isAccessibilityElement = YES;
    scrub.accessibilityLabel = SGL(@"settings.echo6.seek", @"Playback position");
    scrub.accessibilityTraits = UIAccessibilityTraitAdjustable;
    _seek = scrub;
    for (UIView *item in @[_art, _title, _artist, _album, _lyric, _nextLyric, _elapsed, _total, _lyricsButton, _seek,
                           _previous, _play, _next, _heart, _styles, _close]) [self addSubview:item];
    return self;
}

- (void)setMargins:(UIEdgeInsets)margins {
    if (UIEdgeInsetsEqualToEdgeInsets(_margins, margins)) return;
    _margins = margins;
    [self setNeedsLayout];
}

- (void)setMoving:(BOOL)moving {
    if (_moving == moving) return;
    _moving = moving;
    [self updateMotion];
}

- (void)setPaused:(BOOL)paused {
    if (_paused == paused) return;
    _paused = paused;
    _play.accessibilityLabel = paused ? SGL(@"settings.player.landscape.play", @"Play") : SGL(@"settings.player.landscape.pause", @"Pause");
    [_play setImage:[UIImage systemImageNamed:SGRTransportPlaySymbol(paused)] forState:UIControlStateNormal];
    [self updateMotion];
}

- (CGFloat)fractionAtPoint:(CGPoint)point {
    CGFloat width = CGRectGetWidth(_seek.bounds);
    return width > 0 ? MIN(1, MAX(0, (point.x - CGRectGetMinX(_seek.frame)) / width)) : NAN;
}

- (void)displayPosition:(double)seconds duration:(double)duration {
    _duration = isfinite(duration) && duration > 0 && duration <= 86400 ? duration : 0;
    _seek.enabled = _duration > 0;
    seconds = isfinite(seconds) ? MIN(_duration, MAX(0, seconds)) : 0;
    _fraction = _duration ? seconds / _duration : 0;
    NSInteger elapsed = floor(seconds);
    NSInteger total = _showsRemaining ? ceil(_duration - seconds) : floor(_duration);
    if (elapsed != _lastElapsed || total != _lastTotal) {
        if (elapsed != _lastElapsed) _elapsed.text = styleTime(elapsed);
        if (total != _lastTotal) _total.text = _showsRemaining ? [@"−" stringByAppendingString:styleTime(total)] : styleTime(total);
        _lastElapsed = elapsed;
        _lastTotal = total;
        _seek.accessibilityValue = _elapsed.text;
    }
    [self updateProgress];
}

- (void)updateContent { [self setNeedsLayout]; }
- (void)updateProgress {}
- (void)updateMotion {}
@end
