// Physical player faces share the same controls and playback clock as Poster.
static UIColor *SGRDeckGray(CGFloat white) {
    return [UIColor colorWithWhite:white alpha:1];
}

static CAGradientLayer *SGRDeckGradient(CALayer *parent, CGFloat top, CGFloat bottom) {
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[(id)SGRDeckGray(top).CGColor, (id)SGRDeckGray(bottom).CGColor];
    [parent addSublayer:gradient];
    return gradient;
}

static CALayer *SGRDeckPart(CALayer *parent, CGFloat white, CGFloat radius) {
    CALayer *part = [CALayer layer];
    part.backgroundColor = SGRDeckGray(white).CGColor;
    part.cornerRadius = radius;
    [parent addSublayer:part];
    return part;
}

// Keep the full 44pt touch target around the smaller circular controls.
static void styleSmallKey(UIButton *button, CGFloat size, CGFloat alpha) {
    button.backgroundColor = UIColor.clearColor;
    [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]
                                forImageInState:UIControlStateNormal];
    CALayer *disc = [CALayer layer];
    disc.backgroundColor = [UIColor colorWithWhite:1 alpha:alpha].CGColor;
    disc.frame = CGRectMake(6, 6, 32, 32);
    disc.cornerRadius = 16;
    [button.layer insertSublayer:disc atIndex:0];
}

// The stylus and seek bar share a pivot. Positive angles run clockwise in UIKit,
// so playing a record advances the needle from the outer edge towards the left.
static const CGFloat SGRNeedleStart = 104 * M_PI / 180;
static const CGFloat SGRNeedleSweep = 19 * M_PI / 180;

@interface SGRStyleTurntable : SGRStyleSurface
@end

@implementation SGRStyleTurntable {
    CAGradientLayer *_deck, *_sheen, *_shaft;
    CALayer *_disc;
    CAShapeLayer *_grooves, *_rail, *_played;
    CALayer *_arm, *_weight, *_bearing, *_head, *_foot, *_tip, *_labelWell, *_spindle, *_divider;
    UIImageView *_quote;
    CGFloat _radius;
    CGPoint _pivot;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    _deck = [CAGradientLayer layer];
    _deck.colors = @[(id)[UIColor colorWithRed:.225 green:.197 blue:.185 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.125 green:.124 blue:.137 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.052 green:.060 blue:.079 alpha:1].CGColor];
    _deck.startPoint = CGPointMake(.15, 0);
    _deck.endPoint = CGPointMake(.65, 1);
    [self.layer insertSublayer:_deck atIndex:0];
    // Clip the conic reflection itself. The platter can still cast its
    // shadow without masking the groove path, well, or any moving layers.
    _disc = [CALayer layer];
    _sheen = [CAGradientLayer layer];
    _sheen.masksToBounds = YES;
    _sheen.type = kCAGradientLayerConic;
    _sheen.startPoint = CGPointMake(.5, .5);
    _sheen.endPoint = CGPointMake(.5, 0);
    [_disc addSublayer:_sheen];
    id ink = (id)SGRDeckGray(.043).CGColor, shine = (id)SGRDeckGray(.21).CGColor;
    _sheen.colors = @[ink, ink, shine, ink, ink, shine, ink];
    _sheen.locations = @[@0, @.18, @.34, @.47, @.68, @.84, @1];
    _disc.borderColor = [UIColor colorWithWhite:1 alpha:.105].CGColor;
    _disc.borderWidth = .5;
    _disc.shadowOpacity = .68;
    _disc.shadowOffset = CGSizeMake(2, 8);
    _disc.shadowRadius = 14;
    [_deck addSublayer:_disc];
    _grooves = [CAShapeLayer layer];
    _grooves.fillColor = nil;
    _grooves.strokeColor = [UIColor colorWithWhite:0 alpha:.33].CGColor;
    _grooves.lineWidth = .7;
    [_disc addSublayer:_grooves];
    _labelWell = SGRDeckPart(_disc, .037, 0);
    _labelWell.borderWidth = 1;
    _labelWell.borderColor = [UIColor colorWithWhite:1 alpha:.036].CGColor;
    // A continuous corner curve stays squarish even at half the diameter.
    // Clip the single moving texture with the layer's circular corners.
    self.art.layer.cornerCurve = kCACornerCurveCircular;
    self.art.clipsToBounds = YES;
    // A separate, stationary metal hub keeps the image a leaf layer.
    _spindle = SGRDeckGradient(self.layer, .94, .42);
    _spindle.borderColor = SGRDeckGray(.07).CGColor;
    _spindle.hidden = YES;

    _rail = [CAShapeLayer layer];
    _played = [CAShapeLayer layer];
    for (CAShapeLayer *arc in @[_rail, _played]) {
        arc.fillColor = nil;
        arc.strokeColor = [UIColor colorWithWhite:1 alpha:arc == _rail ? .32 : 1].CGColor;
        arc.lineWidth = 3.5;
        arc.lineCap = kCALineCapRound;
        [self.layer insertSublayer:arc below:self.total.layer];
    }
    // The arm swings across the grooves about its counterweight.
    _arm = [CALayer layer];
    _arm.anchorPoint = CGPointMake(.5, 0);
    _arm.shadowOpacity = .8;
    _arm.shadowRadius = 4;
    _arm.shadowOffset = CGSizeMake(3, 4);
    [self.layer insertSublayer:_arm above:self.art.layer];
    _foot = SGRDeckPart(_arm, .09, 3);
    _shaft = SGRDeckGradient(_arm, .5, .16);
    _shaft.colors = @[(id)SGRDeckGray(.45).CGColor, (id)SGRDeckGray(.85).CGColor, (id)SGRDeckGray(.27).CGColor];
    _shaft.startPoint = CGPointMake(0, .5);
    _shaft.endPoint = CGPointMake(1, .5);
    _weight = SGRDeckGradient(_arm, .31, .075);
    _weight.borderWidth = .5;
    _weight.borderColor = SGRDeckGray(.39).CGColor;
    _bearing = SGRDeckGradient(_arm, .87, .39);
    _bearing.masksToBounds = YES;
    _bearing.borderWidth = 1;
    _bearing.borderColor = SGRDeckGray(.08).CGColor;
    _head = SGRDeckGradient(_arm, .29, .09);
    _head.cornerRadius = 3;
    _head.borderWidth = .5;
    _head.borderColor = SGRDeckGray(.32).CGColor;
    _tip = SGRDeckPart(_head, .93, 1);
    _divider = SGRDeckPart(_deck, .43, .5);
    _divider.bounds = CGRectMake(0, 0, 1, 12);
    _divider.transform = CATransform3DMakeRotation(.29, 0, 0, 1);
    self.title.font = [UIFont systemFontOfSize:25 weight:UIFontWeightBold];
    self.title.minimumScaleFactor = .66;
    self.artist.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    self.lyric.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    self.lyric.numberOfLines = 2;
    self.lyricsButton.layer.cornerRadius = 17;
    self.lyricsButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.lyricsButton.backgroundColor = [UIColor colorWithWhite:1 alpha:.065];
    _quote = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"text.quote"]];
    _quote.contentMode = UIViewContentModeScaleAspectFit;
    _quote.tintColor = [UIColor colorWithWhite:1 alpha:.64];
    _quote.isAccessibilityElement = NO;
    [self.lyricsButton addSubview:_quote];
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    self.elapsed.textAlignment = NSTextAlignmentRight;
    self.total.textAlignment = NSTextAlignmentLeft;
    self.elapsed.textColor = UIColor.whiteColor;
    self.total.textColor = [UIColor colorWithWhite:1 alpha:.64];
    self.play.backgroundColor = UIColor.whiteColor;
    self.play.tintColor = SGRDeckGray(.07);
    for (UIButton *key in @[self.previous, self.next, self.play]) {
        [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:23 weight:UIImageSymbolWeightBold]
                                  forImageInState:UIControlStateNormal];
    }
    styleSmallKey(self.heart, 16, .085);
    styleSmallKey(self.close, 14, .085);
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w <= 0 || h <= 0) return;
    CGFloat left = CGRectGetMinX(safe), bottom = CGRectGetMaxY(safe);
    CGFloat top = CGRectGetMinY(safe), pad = MIN(30, round(w * .064));
    BOOL wide = w > h && w >= 420;
    self.close.frame = CGRectMake(left + pad - 6, top + 4, 44, 44);
    self.styles.frame = styleHandleFrame(self);
    // The disc and clocks travel together. In landscape the song, transport
    // and lyrics move into the right column without stealing platter space.
    CGFloat start = MAX(CGRectGetMaxY(self.close.frame), CGRectGetMaxY(self.styles.frame)) + 4;
    CGFloat room = bottom - start;
    CGFloat play = room > 590 ? 72 : 60, lyrics = room > 590 ? 62 : 52;
    CGFloat controls = 58 + play + lyrics;
    CGFloat d = floor(MIN(room - 30 - (wide ? 0 : controls + 20), w * (wide ? .40 : .86)));
    if (d < 1) return;
    CGFloat spare = room - d - 30 - (wide ? 0 : controls);
    CGPoint center = CGPointMake(left + w * (wide ? .235 : .5), start + spare * (wide ? .5 : .2) + d / 2);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _deck.frame = self.bounds;
    _disc.position = _spindle.position = center;
    self.art.center = center;
    if (_disc.bounds.size.width != d) {
        _disc.bounds = CGRectMake(0, 0, d, d);
        _sheen.frame = _disc.bounds;
        _sheen.cornerRadius = _disc.cornerRadius = d / 2;
        _disc.shadowPath = [UIBezierPath bezierPathWithOvalInRect:_disc.bounds].CGPath;
        _grooves.frame = _disc.bounds;
        UIBezierPath *rings = [UIBezierPath bezierPath];
        for (NSUInteger i = 1; i < 43; i++) {
            CGFloat inset = d * (i * .006 + .004);
            [rings appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectInset(_disc.bounds, inset, inset)]];
        }
        _grooves.path = rings.CGPath;
        // The larger platter adds stationary grooves, keeping the rotating
        // image at about one third of the phone width.
        _labelWell.frame = CGRectInset(_disc.bounds, .287 * d, .287 * d);
        _labelWell.cornerRadius = .213 * d;
        CGFloat label = .396 * d;
        self.art.bounds = CGRectMake(0, 0, label, label);
        self.art.layer.cornerRadius = label / 2;
        CGFloat pin = MAX(7, round(.032 * d));
        _spindle.bounds = CGRectMake(0, 0, pin, pin);
        _spindle.cornerRadius = pin / 2;
        _spindle.borderWidth = pin * .24;
    }

    // Express the complete pickup in platter diameters. Its tip travels
    // from the outer groove to the runout just outside the label.
    CGFloat radius = d * .79;
    CGPoint pivot = CGPointMake(center.x + d * .49, center.y - d * .404);
    if (_radius != radius || !CGPointEqualToPoint(_pivot, pivot)) {
        _pivot = pivot;
        _radius = radius;
        UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:pivot radius:radius startAngle:SGRNeedleStart
            endAngle:SGRNeedleStart + SGRNeedleSweep clockwise:YES];
        CGRect track = CGRectInset(arc.bounds, -3, -3);
        CGRect hit = CGRectInset(arc.bounds, -24, -24);
        hit.origin.y -= .20 * radius;
        hit.size.height += .20 * radius;
        hit.size.width += .05 * radius;
        self.seek.frame = hit;
        // Only the short arc changes with playback. Keep its animated layer
        // local to the groove instead of spanning the entire player.
        [arc applyTransform:CGAffineTransformMakeTranslation(-track.origin.x, -track.origin.y)];
        _rail.frame = _played.frame = track;
        _rail.path = _played.path = arc.CGPath;
        _arm.position = pivot;
        _arm.bounds = CGRectMake(0, 0, radius * .14, radius);
        _foot.frame = CGRectMake(.052 * radius, -.075 * radius, .036 * radius, .96 * radius);
        _shaft.frame = CGRectMake(.056 * radius, .044 * radius, .028 * radius, .826 * radius);
        _weight.frame = CGRectMake(0, -.05 * radius, .14 * radius, .10 * radius);
        _weight.cornerRadius = .026 * radius;
        _bearing.frame = CGRectMake(.04 * radius, -.03 * radius, .06 * radius, .06 * radius);
        _bearing.cornerRadius = .03 * radius;
        // Run the metal shaft underneath the cartridge. Its stylus lands
        // at exactly one arm radius, the same length used for drag input.
        _head.frame = CGRectMake(.041 * radius, .848 * radius, .058 * radius, .131 * radius);
        _tip.frame = CGRectMake(.024 * radius, .129 * radius, .010 * radius, .023 * radius);
        _arm.shadowPath = [UIBezierPath bezierPathWithRect:_foot.frame].CGPath;
    }
    CGFloat clocks = center.y + d / 2 + 8;
    _divider.position = CGPointMake(center.x, clocks + 10);
    self.elapsed.frame = CGRectMake(center.x - 75, clocks, 66, 20);
    self.total.frame = CGRectMake(center.x + 9, clocks, 66, 20);

    CGFloat width = wide ? w * .45 : MIN(w - 2 * pad, 500);
    CGFloat mid = wide ? left + w * .735 : center.x;
    CGFloat x = mid - width / 2;
    CGFloat gap = wide ? (room - controls) / 4 : spare * .2;
    CGFloat y = (wide ? start : clocks + 22) + gap;
    self.title.frame = CGRectMake(x, y, width - 52, 33);
    self.artist.frame = CGRectMake(x, y + 33, width - 52, 25);
    self.heart.frame = CGRectMake(x + width - 44, y + 7, 44, 44);
    y += 58 + gap;
    CGFloat reach = MIN(width * .30, 109);
    self.previous.frame = CGRectMake(mid - reach - 24, y + play / 2 - 24, 48, 48);
    self.play.frame = CGRectMake(mid - play / 2, y, play, play);
    self.play.layer.cornerRadius = play / 2;
    self.next.frame = CGRectMake(mid + reach - 24, y + play / 2 - 24, 48, 48);
    y += play + gap;
    self.lyricsButton.frame = CGRectMake(x, y, width, lyrics);
    _quote.frame = CGRectMake(15, lyrics / 2 - 10, 20, 20);
    self.lyric.frame = CGRectMake(x + 47, y, width - 60, lyrics);
    [CATransaction commit];
    [self updateProgress];
}

// The cartridge can be inside the rail's 44pt touch target on smaller
// records. Give it priority so grabbing it never changes the song time.
- (BOOL)onCartridge:(CGPoint)point {
    CGFloat x = _pivot.x - point.x, y = point.y - _pivot.y;
    CGFloat r = hypot(x, y);
    if (r < .82 * _radius || r >= .985 * _radius) return NO;
    CGFloat angle = SGRNeedleStart - M_PI_2 + self.fraction * SGRNeedleSweep;
    return fabs(atan2(x, y) - angle) < .065;
}

- (CGFloat)fractionAtPoint:(CGPoint)point {
    if ([self onCartridge:point]) return self.fraction;
    CGFloat start = SGRNeedleStart - M_PI_2;
    return SGRStyleArcDrag(_pivot.x - point.x, point.y - _pivot.y, _radius, start, start + SGRNeedleSweep, 24, false);
}

- (CGPoint)dragOffsetAtPoint:(CGPoint)point {
    if (![self onCartridge:point]) return CGPointZero;
    // Preserve the grab offset so a stationary finger never seeks on release.
    CGFloat angle = SGRNeedleStart + self.fraction * SGRNeedleSweep;
    return CGPointMake(_pivot.x + _radius * cos(angle) - point.x, _pivot.y + _radius * sin(angle) - point.y);
}

- (CGFloat)dragFractionAtPoint:(CGPoint)point {
    CGFloat start = SGRNeedleStart - M_PI_2;
    return SGRStyleArcDrag(_pivot.x - point.x, point.y - _pivot.y, _radius, start, start + SGRNeedleSweep, 24, true);
}

- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _played.strokeEnd = [self progressForLayer:_played key:@"strokeEnd" start:0 end:1];
    CGFloat start = SGRNeedleStart - M_PI_2;
    CGFloat angle = [self progressForLayer:_arm key:@"transform.rotation.z" start:start end:start + SGRNeedleSweep];
    _arm.transform = CATransform3DMakeRotation(angle, 0, 0, 1);
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updateMotion];
}

- (void)updateContent {
    self.lyricsButton.accessibilityValue = self.lyric.text;
    // Text and artwork occupy fixed slots. A lyric change needs no rail or
    // platter layout. Start or stop the motor only at a placeholder change.
    BOOL placeholder = !self.art.image || self.art.contentMode == UIViewContentModeCenter;
    if (_spindle.hidden != placeholder) [self updateMotion];
}

- (void)updateMotion {
    [super updateMotion];
    // Only the label rotates. The grooves, arm and specular highlights stay still.
    CALayer *label = self.art.layer;
    _spindle.hidden = !self.art.image || self.art.contentMode == UIViewContentModeCenter;
    if (_spindle.hidden) {
        // The centered music-note fallback stays upright.
        [label removeAnimationForKey:@"vinyl"];
        label.transform = CATransform3DIdentity;
        return;
    }
    BOOL rotate = self.window && (!self.preview || self.focusedPreview) && self.moving && !self.paused;
    if (rotate == ([label animationForKey:@"vinyl"] != nil)) return;
    if (!rotate) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (label.presentationLayer) label.transform = label.presentationLayer.transform;
        [label removeAnimationForKey:@"vinyl"];
        [CATransaction commit];
        return;
    }
    CGFloat start = atan2(label.transform.m12, label.transform.m11);
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @(start);
    spin.toValue = @(start + 2 * M_PI);
    spin.duration = 6;
    spin.repeatCount = HUGE_VALF;
    spin.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    [label addAnimation:spin forKey:@"vinyl"];
}
@end

// Both the display rail and the physical wheel use the same seek session.
// The controller can interrupt either one on a skip or on backgrounding.
// No player command is sent while a finger is still turning the wheel.
@interface SGRStyleWheelSeek : SGRStyleSeek <UIGestureRecognizerDelegate>
- (void)turnWheel:(UIPanGestureRecognizer *)pan;
@end

@implementation SGRStyleWheelSeek {
    BOOL _turning;
    CGPoint _previous;
}

- (BOOL)isTracking { return _turning || super.isTracking; }

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    return !_turning && [super beginTrackingWithTouch:touch withEvent:event];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    _turning = NO;
    [super cancelTrackingWithEvent:event];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (!self.enabled || self.tracking) return NO;
    CGRect dial = gesture.view.bounds;
    CGPoint p = [touch locationInView:gesture.view];
    CGFloat r = hypot(p.x - CGRectGetMidX(dial), p.y - CGRectGetMidY(dial));
    return r <= dial.size.width / 2 && r > self.surface.lyricsButton.bounds.size.width / 2;
}

- (void)turnWheel:(UIPanGestureRecognizer *)pan {
    UIGestureRecognizerState state = pan.state;
    SGRStyleSurface *face = self.surface;
    if (!self.enabled || !face.duration || state == UIGestureRecognizerStateFailed || state == UIGestureRecognizerStateCancelled) {
        if (_turning) [self cancelTrackingWithEvent:nil];
        return;
    }
    CGRect dial = pan.view.bounds;
    CGPoint p = [pan locationInView:pan.view];
    p.x -= CGRectGetMidX(dial);
    p.y -= CGRectGetMidY(dial);
    if (state == UIGestureRecognizerStateBegan) {
        if (self.tracking) return;
        _turning = YES;
        [face stopProgress];
        CGPoint translation = [pan translationInView:pan.view];
        _previous = CGPointMake(p.x - translation.x, p.y - translation.y);
    }
    if (!_turning) return;
    // A signed delta stays continuous across the ±π seam.
    // Crossing the hub starts a fresh segment without a half-song jump.
    CGFloat hub = face.lyricsButton.bounds.size.width / 2;
    if (p.x * p.x + p.y * p.y <= hub * hub) p = CGPointZero;
    CGFloat cross = _previous.x * p.y - _previous.y * p.x;
    if (cross != 0) {
        CGFloat dot = _previous.x * p.x + _previous.y * p.y;
        CGFloat fraction = face.fraction + atan2(cross, dot) / (2 * M_PI);
        [face displayPosition:fraction * face.duration duration:face.duration];
    }
    _previous = p;
    if (state == UIGestureRecognizerStateEnded) {
        _turning = NO;
        if (face.commitSeek) face.commitSeek(face.fraction * face.duration);
    }
}
@end

@interface SGRStyleWheel : SGRStyleSurface
@end

@implementation SGRStyleWheel {
    CAGradientLayer *_shell, *_header, *_rim, *_hub, *_fill;
    CALayer *_lcd, *_track;
    UIControl *_dial;
    UILabel *_now;
    UIImageView *_status;
}

- (SGRStyleSeek *)makeSeek { return [SGRStyleWheelSeek new]; }

- (void)updateContent {
    BOOL missing = !self.album.text.length;
    if (self.album.hidden == missing) return;
    self.album.hidden = missing;
    [self setNeedsLayout];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.showsRemaining = YES;
    _shell = [CAGradientLayer layer];
    _shell.colors = @[(id)SGRDeckGray(.965).CGColor, (id)SGRDeckGray(.875).CGColor, (id)SGRDeckGray(.805).CGColor];
    _shell.startPoint = CGPointMake(.3, 0);
    _shell.endPoint = CGPointMake(.7, 1);
    [self.layer insertSublayer:_shell atIndex:0];
    _lcd = SGRDeckPart(_shell, .996, 13);
    _lcd.borderColor = SGRDeckGray(.24).CGColor;
    _lcd.borderWidth = 3;
    _lcd.masksToBounds = YES;
    _header = SGRDeckGradient(_lcd, 1, .77);
    _header.borderWidth = .5;
    _header.borderColor = SGRDeckGray(.62).CGColor;
    _track = SGRDeckGradient(_shell, .82, .96);
    _track.cornerRadius = 2;
    _track.masksToBounds = YES;
    _track.borderWidth = .75;
    _track.borderColor = SGRDeckGray(.62).CGColor;
    _fill = [CAGradientLayer layer];
    _fill.colors = @[(id)[UIColor colorWithRed:.26 green:.49 blue:.76 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.45 green:.72 blue:.96 alpha:1].CGColor];
    [_track addSublayer:_fill];
    _dial = [UIControl new];
    _dial.isAccessibilityElement = NO;
    [self addSubview:_dial];
    for (UIControl *key in @[self.previous, self.next, self.styles, self.play, self.lyricsButton])
        [_dial addSubview:key];
    SGRStyleWheelSeek *seek = (SGRStyleWheelSeek *)self.seek;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:seek action:@selector(turnWheel:)];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = seek;
    [_dial addGestureRecognizer:pan];
    _rim = SGRDeckGradient(_shell, 1, .965);
    _rim.borderWidth = .75;
    _rim.borderColor = SGRDeckGray(.61).CGColor;
    _hub = SGRDeckGradient(_rim, .916, .824);
    _hub.masksToBounds = YES;
    _hub.borderWidth = .75;
    _hub.borderColor = SGRDeckGray(.65).CGColor;
    _now = [UILabel new];
    _now.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    _now.textAlignment = NSTextAlignmentCenter;
    _now.text = SGL(@"settings.player.queue.now", @"Now Playing");
    _now.textColor = UIColor.blackColor;
    _now.isAccessibilityElement = NO;
    [self addSubview:_now];
    _status = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.fill"]];
    _status.contentMode = UIViewContentModeScaleAspectFit;
    _status.tintColor = [UIColor colorWithRed:.18 green:.43 blue:.74 alpha:1];
    _status.isAccessibilityElement = NO;
    [self addSubview:_status];
    // A perspective-transformed replicator here clipped everything painted
    // after the cover at its Y axis, including the controls below the LCD.
    // Keep the cover in the display plane and available for the lyrics zoom.
    self.art.layer.borderWidth = .5;
    self.art.layer.borderColor = [UIColor colorWithWhite:0 alpha:.22].CGColor;
    self.art.layer.cornerRadius = 2;
    self.art.tintColor = SGRDeckGray(.37);
    self.title.textColor = self.elapsed.textColor = self.total.textColor = UIColor.blackColor;
    self.artist.textColor = SGRDeckGray(.16);
    self.album.textColor = SGRDeckGray(.37);
    self.title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    self.album.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightBold];
    self.elapsed.textAlignment = self.total.textAlignment = NSTextAlignmentCenter;
    for (UILabel *label in @[self.title, self.artist, self.album, self.elapsed, self.total, _now]) {
        label.numberOfLines = 1;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .8;
    }

    self.title.numberOfLines = 2;
    UIColor *ink = SGRDeckGray(.41);
    for (UIButton *key in @[self.previous, self.play, self.next, self.heart, self.close, self.styles]) {
        key.backgroundColor = UIColor.clearColor;
        key.tintColor = ink;
    }
    [self.close setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold]
        forImageInState:UIControlStateNormal];
    self.close.tintColor = SGRDeckGray(.35);
    for (UIButton *key in @[self.previous, self.next, self.play])
        [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightBold]
                              forImageInState:UIControlStateNormal];
    [self.previous setImage:[UIImage systemImageNamed:@"backward.end.fill"] forState:UIControlStateNormal];
    [self.next setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
    [self.play setImage:[UIImage systemImageNamed:@"playpause.fill"] forState:UIControlStateNormal];
    [self.heart setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]
        forImageInState:UIControlStateNormal];
    self.heart.tintColor = [UIColor colorWithRed:.14 green:.36 blue:.64 alpha:1];
    [self.styles setImage:nil forState:UIControlStateNormal];
    [self.styles setTitle:SGL(@"menu.dropdown.title", @"Menu").uppercaseString forState:UIControlStateNormal];
    [self.styles setTitleColor:ink forState:UIControlStateNormal];
    self.styles.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    self.styles.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.styles.titleLabel.minimumScaleFactor = .7;
    // The blank hub remains a real button for opening the lyrics.
    return self;
}

- (void)setPaused:(BOOL)paused {
    if (self.paused == paused) return;
    [super setPaused:paused];
    [self.play setImage:[UIImage systemImageNamed:@"playpause.fill"] forState:UIControlStateNormal];
    _status.image = [UIImage systemImageNamed:paused ? @"pause.fill" : @"play.fill"];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w < 160 || h < 220) return;
    BOOL wide = w > h && w >= 420;
    CGFloat top = CGRectGetMinY(safe), center = CGRectGetMidX(safe), available = h - 52;
    self.close.frame = CGRectMake(center - 24, top + 2, 48, 48);
    CGFloat width = floor(MIN(510, wide ? MIN(w * .48, available * 1.2) : MIN(w * .88, available * .58)));
    CGFloat height = round(width * .755);
    CGFloat d = floor(MIN(384, wide ? MIN(w * .39, available * .94) : MIN(w * .725, available * .47)));
    CGFloat slack = available - height - d;
    CGFloat x = (wide ? CGRectGetMinX(safe) + w * .27 : center) - width / 2;
    CGFloat y = top + 52 + round(wide ? (available - height) / 2 : slack * .2);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shell.frame = self.bounds;
    _lcd.frame = CGRectMake(x, y, width, height);
    CGFloat heading = MAX(34, round(width * .115));
    CGFloat axis = y + (heading + _lcd.borderWidth) / 2;
    _header.frame = CGRectMake(0, 0, width, heading);
    _now.frame = CGRectMake(x + 48, axis - 12, MAX(0, width - 96), 24);
    _status.frame = CGRectMake(x + 17, axis - 7, 14, 14);
    self.heart.frame = CGRectMake(x + width - 46, axis - 22, 44, 44);

    CGFloat line = y + height - MAX(25, round(width * .084));
    CGFloat bar = MAX(10, round(width * .041));
    CGFloat clock = round(width * .205);
    _track.frame = CGRectMake(x + clock, line - bar / 2, width - 2 * clock, bar);
    _fill.bounds = _track.bounds;
    self.seek.frame = CGRectMake(CGRectGetMinX(_track.frame), line - 22, _track.bounds.size.width, 44);
    self.elapsed.frame = CGRectMake(x + 6, line - 10, clock - 8, 20);
    self.total.frame = CGRectMake(x + width - clock + 2, line - 10, clock - 8, 20);

    CGFloat pad = round(width * .045);
    CGFloat body = line - 22 - y - heading, mid = y + heading + body / 2;
    CGFloat cover = floor(MAX(0, MIN(width * .41, body - pad)));
    self.art.frame = CGRectMake(x + pad, mid - cover / 2, cover, cover);
    CGFloat labelX = CGRectGetMaxX(self.art.frame) + pad;
    CGFloat labelWidth = MAX(0, x + width - pad - labelX);
    CGFloat textY = mid - (self.album.hidden ? 32 : 43);
    self.title.frame = CGRectMake(labelX, textY, labelWidth, 42);
    self.artist.frame = CGRectMake(labelX, textY + 44, labelWidth, 20);
    self.album.frame = CGRectMake(labelX, textY + 66, labelWidth, 19);

    CGFloat cx = wide ? CGRectGetMinX(safe) + w * .765 : center;
    CGFloat key = MAX(44, d * .25), hub = MAX(44, d * .365);
    CGFloat edge = MIN(d * .36, (d - key) / 2);
    CGFloat cy = wide ? y + height / 2 : y + height + round(slack * .48) + d / 2;
    _rim.frame = CGRectMake(cx - d / 2, cy - d / 2, d, d);
    _rim.cornerRadius = d / 2;
    _dial.frame = _rim.frame;
    cx = cy = d / 2;
    self.previous.frame = CGRectMake(cx - edge - key / 2, cy - key / 2, key, key);
    self.next.frame = CGRectMake(cx + edge - key / 2, cy - key / 2, key, key);
    self.styles.frame = CGRectMake(cx - d * .25, cy - edge - key / 2, d * .5, key);
    self.play.frame = CGRectMake(cx - key / 2, cy + edge - key / 2, key, key);
    self.lyricsButton.frame = CGRectMake(cx - hub / 2, cy - hub / 2, hub, hub);
    _hub.frame = self.lyricsButton.frame;
    _hub.cornerRadius = self.lyricsButton.layer.cornerRadius = hub / 2;
    [CATransaction commit];
    [self updateProgress];
}

- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat half = _track.bounds.size.width * .5;
    _fill.position = CGPointMake([self progressForLayer:_fill key:@"position.x" start:-half end:half],
                                 CGRectGetMidY(_track.bounds));
    [CATransaction commit];
}
@end
