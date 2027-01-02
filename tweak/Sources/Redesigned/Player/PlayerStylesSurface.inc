// A card and the live player use the same drawing code. Surfaces own no
// observers, playback objects or clocks. Only the controller can issue commands.
@class SGRStyleSurface;
@interface SGRStyleSeek : UIControl
@property (nonatomic, weak) SGRStyleSurface *surface;
@end

// These controls need one vector each, including at the reduced size of a
// gallery card. Build the path at its final point size. Switching play state
// changes only the path, and liking a song changes only the ink.
typedef NS_ENUM(NSInteger, SGRKeyShape) {
    SGRKeyNone, SGRKeyPrevious, SGRKeyNext, SGRKeyPlay, SGRKeyPause,
    SGRKeyPlayPause, SGRKeyBackEnd, SGRKeyForwardEnd, SGRKeyHeart,
    SGRKeyDown, SGRKeyUp
};

static void styleTriangle(UIBezierPath *path, CGFloat x, CGFloat width, CGFloat h) {
    [path moveToPoint:CGPointMake(x, -h)];
    [path addLineToPoint:CGPointMake(x + width, 0)];
    [path addLineToPoint:CGPointMake(x, h)];
    [path closePath];
}

static UIBezierPath *styleKeyPath(SGRKeyShape shape, CGFloat size) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    // A 24 pt design grid centered at the control's origin. Round line joins
    // soften the tips without rounding off the gap between the pause bars.
    switch (shape) {
        case SGRKeyHeart:
            [p moveToPoint:CGPointMake(0, 9.5)];
            [p addCurveToPoint:CGPointMake(-10.7, -3.3) controlPoint1:CGPointMake(-1.8, 8.2) controlPoint2:CGPointMake(-10.7, 2.7)];
            [p addCurveToPoint:CGPointMake(0, -6.9) controlPoint1:CGPointMake(-10.7, -9.6) controlPoint2:CGPointMake(-3.8, -11.8)];
            [p addCurveToPoint:CGPointMake(10.7, -3.3) controlPoint1:CGPointMake(3.8, -11.8) controlPoint2:CGPointMake(10.7, -9.6)];
            [p addCurveToPoint:CGPointMake(0, 9.5) controlPoint1:CGPointMake(10.7, 2.7) controlPoint2:CGPointMake(1.8, 8.2)];
            [p closePath];
            break;
        case SGRKeyPlay:
            styleTriangle(p, -6.6, 16.4, 9.5);
            break;
        case SGRKeyPause:
        case SGRKeyPlayPause: {
            BOOL both = shape == SGRKeyPlayPause;
            if (both) styleTriangle(p, -13, 13, 8);
            CGFloat x = both ? 3 : -7.1, w = both ? 3.4 : 5.5, h = both ? 17 : 20;
            for (NSUInteger i = 0; i < 2; ++i)
                [p appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x + i * (w + 3.2), -h / 2, w, h) cornerRadius:1.25]];
            break;
        }
        case SGRKeyNext:
        case SGRKeyPrevious:
            styleTriangle(p, -13.4, 13.4, 8.4);
            styleTriangle(p, 0, 13.4, 8.4);
            break;
        case SGRKeyForwardEnd:
        case SGRKeyBackEnd:
            styleTriangle(p, -10, 14.8, 8.9);
            [p appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(6.6, -9, 3.4, 18) cornerRadius:1.1]];
            break;
        case SGRKeyDown:
        case SGRKeyUp:
            [p moveToPoint:CGPointMake(-8.7, -4.3)];
            [p addLineToPoint:CGPointMake(0, 4.3)];
            [p addLineToPoint:CGPointMake(8.7, -4.3)];
            break;
        case SGRKeyNone: break;
    }
    CGFloat scale = size / 24;
    BOOL back = shape == SGRKeyPrevious || shape == SGRKeyBackEnd;
    [p applyTransform:CGAffineTransformMakeScale(back ? -scale : scale, shape == SGRKeyUp ? -scale : scale)];
    return p;
}

@interface SGRStyleKey : UIControl
@property (nonatomic) SGRKeyShape shape;
@property (nonatomic, readonly) CALayer *glyphLayer;
- (void)useSize:(CGFloat)points weight:(UIImageSymbolWeight)weight;
- (void)showMenu:(NSString *)title ink:(UIColor *)ink;
@end

@implementation SGRStyleKey {
    CAShapeLayer *_glyph;
    UILabel *_menu;
    CGFloat _points;
    UIImageSymbolWeight _weight;
    BOOL _needsSymbol;
}

- (void)useSize:(CGFloat)points weight:(UIImageSymbolWeight)weight {
    if (_points == points && _weight == weight) return;
    _points = points;
    _weight = weight;
    _needsSymbol = YES;
    [self setNeedsLayout];
}

- (void)setShape:(SGRKeyShape)shape {
    if (_shape == shape) return;
    _shape = shape;
    _needsSymbol = YES;
    [self setNeedsLayout];
}

- (void)colorGlyph {
    if (!_glyph) return;
    BOOL heart = _shape == SGRKeyHeart;
    BOOL open = _shape == SGRKeyUp || _shape == SGRKeyDown || (heart && !self.selected);
    CGColorRef ink = (heart && self.selected ? UIColor.systemPinkColor : self.tintColor).CGColor;
    _glyph.fillColor = open ? NULL : ink;
    _glyph.strokeColor = ink;
}

- (void)tintColorDidChange {
    [super tintColorDidChange];
    if (!_glyph) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self colorGlyph];
    [CATransaction commit];
}

- (void)setSelected:(BOOL)selected {
    if (self.selected == selected) return;
    [super setSelected:selected];
    self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self colorGlyph];
    [CATransaction commit];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _glyph.opacity = _menu.alpha = highlighted ? .55 : 1;
    [CATransaction commit];
}

- (void)showMenu:(NSString *)title ink:(UIColor *)ink {
    _menu = [UILabel new];
    _menu.text = title;
    _menu.textColor = ink;
    _menu.textAlignment = NSTextAlignmentCenter;
    _menu.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    _menu.adjustsFontSizeToFitWidth = YES;
    _menu.minimumScaleFactor = .7;
    [self addSubview:_menu];
}

- (CALayer *)glyphLayer { return _glyph ?: _menu.layer; }

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_shape) { _menu.frame = self.bounds; return; }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_needsSymbol) {
        _needsSymbol = NO;
        if (!_glyph) {
            _glyph = [CAShapeLayer layer];
            _glyph.lineJoin = kCALineJoinRound;
            _glyph.lineCap = kCALineCapRound;
            [self.layer addSublayer:_glyph];
        }
        _glyph.path = styleKeyPath(_shape, _points).CGPath;
        CGFloat line = _shape == SGRKeyHeart ? (_weight == UIImageSymbolWeightRegular ? 2.1 : 2.5) :
            (_shape == SGRKeyUp || _shape == SGRKeyDown) ? 3.4 : _shape == SGRKeyPause ? 0 : 1.75;
        _glyph.lineWidth = line * _points / 24;
        _glyph.bounds = CGRectMake(-_points, -_points, _points * 2, _points * 2);
        [self colorGlyph];
    }
    _glyph.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    [CATransaction commit];
}
@end

@interface SGRStyleSurface : UIView
@property (nonatomic, readonly) UIImageView *art;
@property (nonatomic, readonly) UILabel *title, *artist, *album, *elapsed, *total, *lyric, *nextLyric;
@property (nonatomic, readonly) SGRStyleKey *previous, *play, *next, *heart, *close, *styles;
@property (nonatomic, readonly) UIControl *lyricsButton, *seek;
@property (nonatomic) BOOL preview, focusedPreview, moving, paused, showsRemaining, interactionMotion;
@property (nonatomic) UIEdgeInsets margins;
@property (nonatomic, readonly) CGFloat fraction;
@property (nonatomic, readonly) double duration;
@property (nonatomic, copy) void (^commitSeek)(double seconds);
- (SGRStyleSeek *)makeSeek;
- (CGFloat)fractionAtPoint:(CGPoint)point;
- (CGPoint)dragOffsetAtPoint:(CGPoint)point;
- (CGFloat)dragFractionAtPoint:(CGPoint)point;
- (void)displayPosition:(double)seconds duration:(double)duration;
- (void)displayPosition:(double)seconds duration:(double)duration rate:(double)rate;
- (void)stopProgress;
- (CGFloat)progressForLayer:(CALayer *)layer key:(NSString *)key start:(CGFloat)start end:(CGFloat)end;
- (void)updateProgress;
- (void)updateMotion;
- (void)updateContent;
@end

// The grabber is also the Styles button, with a larger touch target.
static CGRect styleHandleFrame(SGRStyleSurface *face) {
    CGFloat length = MIN(96, round(MIN(face.bounds.size.width, face.bounds.size.height) * .25));
    CGFloat y = MAX(22, face.margins.top + 10);
    SGRStyleKey *button = face.styles;
    UIView *bar = [button viewWithTag:1701];
    if (!bar) {
        button.backgroundColor = UIColor.clearColor;
        bar = [UIView new];
        bar.tag = 1701;
        bar.layer.cornerRadius = 2;
        bar.userInteractionEnabled = NO;
        bar.backgroundColor = [UIColor colorWithWhite:1 alpha:.52];
        bar.layer.shadowOpacity = .20;
        bar.layer.shadowOffset = CGSizeMake(0, 1);
        bar.layer.shadowRadius = 2;
        [button addSubview:bar];
    }
    bar.frame = CGRectMake((112 - length) / 2, 20, length, 4);
    return CGRectMake(CGRectGetMidX(face.bounds) - 56, y - 22, 112, 44);
}

@implementation SGRStyleSeek {
    CGFloat _last;
    CGPoint _offset;
    BOOL _dragging;
}

- (CGFloat)sample:(CGPoint)point {
    return [_surface fractionAtPoint:[self convertPoint:point toView:_surface]];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return self.enabled && [super pointInside:point withEvent:event] && isfinite([self sample:point]);
}

- (BOOL)followTouch:(UITouch *)touch {
    CGPoint point = [self convertPoint:[touch locationInView:self] toView:_surface];
    if (_dragging) { point.x += _offset.x; point.y += _offset.y; }
    CGFloat value = _dragging ? [_surface dragFractionAtPoint:point] : [_surface fractionAtPoint:point];
    if (!isfinite(value)) return NO;
    if (!_dragging) _offset = [_surface dragOffsetAtPoint:point];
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
    if (!touch || !self.enabled) { [self cancelTrackingWithEvent:event]; return; }
    [self followTouch:touch];
    _dragging = NO;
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

static SGRStyleKey *styleKey(SGRKeyShape shape, NSString *label) {
    SGRStyleKey *button = [SGRStyleKey new];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = label;
    button.isAccessibilityElement = YES;
    button.accessibilityTraits = UIAccessibilityTraitButton;
    [button useSize:21 weight:UIImageSymbolWeightSemibold];
    button.shape = shape;
    return button;
}

static NSString *styleTime(NSInteger seconds) {
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

@implementation SGRStyleSurface {
    NSInteger _lastElapsed, _lastTotal;
    CFTimeInterval _sweepBegan;
    double _sweepPosition, _sweepRate;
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
    _previous = styleKey(SGRKeyPrevious, SGL(@"settings.keyboard.previous", @"Previous track"));
    _next = styleKey(SGRKeyNext, SGL(@"settings.keyboard.next", @"Next track"));
    _play = styleKey(SGRKeyPause, SGL(@"settings.player.landscape.pause", @"Pause"));
    _heart = styleKey(SGRKeyHeart, SGL(@"player.heart.like", @"Add to Liked Songs"));
    _close = styleKey(SGRKeyDown, SGL(@"immersive.back", @"Back to player"));
    _styles = styleKey(SGRKeyNone, SGL(@"player.styles.title", @"Styles"));
    for (SGRStyleKey *button in @[_close, _styles]) {
        button.layer.cornerRadius = 22;
        button.backgroundColor = [UIColor colorWithWhite:.06 alpha:.54];
        [button useSize:16 weight:UIImageSymbolWeightSemibold];
    }
    for (SGRStyleKey *button in @[_previous, _play, _next, _heart, _close, _styles])
        [button addTarget:self action:@selector(pressKey:) forControlEvents:UIControlEventTouchDown];
    _lyricsButton = [UIControl new];
    _lyricsButton.isAccessibilityElement = YES;
    _lyricsButton.accessibilityLabel = SGL(@"settings.lyrics.title", @"Lyrics");
    _lyricsButton.accessibilityTraits = UIAccessibilityTraitButton;
    SGRStyleSeek *scrub = [self makeSeek];
    scrub.surface = self;
    scrub.isAccessibilityElement = YES;
    scrub.accessibilityLabel = SGL(@"settings.echo6.seek", @"Playback position");
    scrub.accessibilityTraits = UIAccessibilityTraitAdjustable;
    _seek = scrub;
    for (UIView *item in @[_art, _title, _artist, _album, _lyric, _nextLyric, _elapsed, _total, _lyricsButton, _seek,
                           _previous, _play, _next, _heart, _styles, _close]) [self addSubview:item];
    return self;
}

// Animate the glyph, leaving its touch target and any artwork transition alone.
- (void)pressKey:(SGRStyleKey *)button {
    if (!_interactionMotion || _preview) return;
    CALayer *glyph = button.glyphLayer;
    if (button == _styles && [button viewWithTag:1701]) glyph = [button viewWithTag:1701].layer;
    if (!glyph) return;
    CAKeyframeAnimation *press = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    press.values = @[@1, @.86, @1.035, @1];
    press.keyTimes = @[@0, @.27, @.72, @1];
    press.calculationMode = kCAAnimationCubic;
    press.duration = .27;
    [glyph addAnimation:press forKey:@"press"];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [self stopProgress];
}

- (void)setMargins:(UIEdgeInsets)margins {
    if (UIEdgeInsetsEqualToEdgeInsets(_margins, margins)) return;
    _margins = margins;
    [self setNeedsLayout];
}

- (void)setMoving:(BOOL)moving {
    if (_moving == moving) return;
    _moving = moving;
    if (!moving) [self stopProgress];
    [self updateMotion];
}

- (void)setPaused:(BOOL)paused {
    if (_paused == paused) return;
    _paused = paused;
    if (paused) [self stopProgress];
    _play.accessibilityLabel = paused ? SGL(@"settings.player.landscape.play", @"Play") : SGL(@"settings.player.landscape.pause", @"Pause");
    _play.shape = paused ? SGRKeyPlay : SGRKeyPause;
    [self updateMotion];
}

- (SGRStyleSeek *)makeSeek { return [SGRStyleSeek new]; }

- (CGFloat)fractionAtPoint:(CGPoint)point {
    CGFloat width = CGRectGetWidth(_seek.bounds);
    return width > 0 ? MIN(1, MAX(0, (point.x - CGRectGetMinX(_seek.frame)) / width)) : NAN;
}

- (CGPoint)dragOffsetAtPoint:(CGPoint)point { return CGPointZero; }
- (CGFloat)dragFractionAtPoint:(CGPoint)point { return [self fractionAtPoint:point]; }

- (void)displayPosition:(double)seconds duration:(double)duration {
    [self displayPosition:seconds duration:duration rate:0];
}

- (void)displayPosition:(double)seconds duration:(double)duration rate:(double)rate {
    double previous = _duration;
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
    // A single, finite Core Animation sweep follows the playback epoch. Clock
    // labels can still update each second without restarting it on every word.
    BOOL play = _moving && !_paused && (!_preview || _focusedPreview) && self.window && !_seek.tracking &&
        seconds < _duration && rate > 0 && isfinite(rate);
    CFTimeInterval now = CACurrentMediaTime();
    if (play && rate == _sweepRate && previous == _duration &&
        fabs(seconds - (_sweepPosition + (now - _sweepBegan) * rate)) < .18) return;
    _sweepBegan = now;
    _sweepPosition = seconds;
    _sweepRate = play ? rate : 0;
    [self updateProgress];
}

- (void)stopProgress {
    if (!_sweepRate) return;
    [self displayPosition:_sweepPosition + (CACurrentMediaTime() - _sweepBegan) * _sweepRate duration:_duration];
}

// Each face assigns the returned model value without implicit animations.
// A relayout reuses the same time base, even if the extent of the rail changes.
- (CGFloat)progressForLayer:(CALayer *)layer key:(NSString *)key start:(CGFloat)start end:(CGFloat)end {
    if (!_sweepRate || start == end) {
        [layer removeAnimationForKey:@"playhead"];
        return start + (end - start) * _fraction;
    }
    CFTimeInterval began = [layer convertTime:_sweepBegan fromLayer:nil];
    CGFloat from = start + (end - start) * (_sweepPosition / _duration);
    CABasicAnimation *existing = (id)[layer animationForKey:@"playhead"];
    CFTimeInterval duration = (_duration - _sweepPosition) / _sweepRate;
    if (existing && existing.beginTime == began && existing.duration == duration &&
        [existing.fromValue doubleValue] == from && [existing.toValue doubleValue] == end) return end;
    CABasicAnimation *sweep = [CABasicAnimation animationWithKeyPath:key];
    sweep.beginTime = began;
    sweep.duration = duration;
    sweep.fromValue = @(from);
    sweep.toValue = @(end);
    sweep.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [layer addAnimation:sweep forKey:@"playhead"];
    return end;
}

- (void)updateContent { [self setNeedsLayout]; }
- (void)updateProgress {}
- (void)updateMotion {}
@end
