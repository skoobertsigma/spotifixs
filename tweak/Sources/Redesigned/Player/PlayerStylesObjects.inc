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
static const CGFloat SGRNeedleStart = 100 * M_PI / 180;
static const CGFloat SGRNeedleSweep = 16 * M_PI / 180;

@interface SGRStyleTurntable : SGRStyleSurface
@end

@implementation SGRStyleTurntable {
    CAGradientLayer *_deck, *_disc, *_shaft;
    CAShapeLayer *_grooves, *_rail, *_played;
    CALayer *_arm, *_weight, *_head, *_foot, *_strip, *_tip, *_labelWell;
    CGFloat _radius;
    CGPoint _pivot;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    _deck = [CAGradientLayer layer];
    _deck.colors = @[(id)[UIColor colorWithRed:.095 green:.09 blue:.125 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.155 green:.14 blue:.12 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.055 green:.085 blue:.11 alpha:1].CGColor];
    _deck.startPoint = CGPointMake(.2, 0);
    _deck.endPoint = CGPointMake(.8, 1);
    [self.layer insertSublayer:_deck atIndex:0];
    _disc = [CAGradientLayer layer];
    _disc.type = kCAGradientLayerConic;
    _disc.startPoint = CGPointMake(.5, .5);
    _disc.endPoint = CGPointMake(.5, 0);
    id ink = (id)SGRDeckGray(.052).CGColor, shine = (id)SGRDeckGray(.155).CGColor;
    _disc.colors = @[ink, ink, shine, ink, ink, shine, ink];
    _disc.locations = @[@0, @.09, @.23, @.35, @.59, @.73, @1];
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
    self.art.backgroundColor = SGRDeckGray(.037);
    self.art.layer.cornerRadius = 2;

    _rail = [CAShapeLayer layer];
    _played = [CAShapeLayer layer];
    for (CAShapeLayer *arc in @[_rail, _played]) {
        arc.fillColor = nil;
        arc.strokeColor = [UIColor colorWithWhite:1 alpha:arc == _rail ? .32 : 1].CGColor;
        arc.lineWidth = 4.5;
        arc.lineCap = kCALineCapRound;
        [self.layer insertSublayer:arc below:self.total.layer];
    }
    // Only the arm crosses the edge of the rotating label.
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
    _weight = SGRDeckGradient(_arm, .23, .08);
    _weight.cornerRadius = 5;
    _head = SGRDeckGradient(_arm, .22, .095);
    _head.cornerRadius = 3;
    _head.borderWidth = .5;
    _head.borderColor = SGRDeckGray(.32).CGColor;
    _tip = SGRDeckPart(_head, .72, 1.5);
    _strip = SGRDeckPart(_deck, 1, 0);
    _strip.opacity = .045;
    self.title.font = [UIFont systemFontOfSize:26 weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    self.lyric.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    self.lyric.numberOfLines = 2;
    self.lyric.textAlignment = NSTextAlignmentCenter;
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
    self.elapsed.textAlignment = self.total.textAlignment = NSTextAlignmentCenter;
    self.elapsed.textColor = UIColor.whiteColor;
    self.elapsed.shadowColor = self.total.shadowColor = UIColor.blackColor;
    self.elapsed.shadowOffset = self.total.shadowOffset = CGSizeMake(0, 1);
    for (UIButton *key in @[self.previous, self.next, self.play, self.heart]) {
        key.backgroundColor = [UIColor colorWithWhite:1 alpha:.085];
        key.layer.cornerRadius = 22;
        [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIFontWeightBold]
                                  forImageInState:UIControlStateNormal];
    }
    styleSmallKey(self.close, 14, .085);
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w <= 0 || h <= 0) return;
    CGFloat left = CGRectGetMinX(safe), right = CGRectGetMaxX(safe), bottom = CGRectGetMaxY(safe);
    CGFloat top = CGRectGetMinY(safe), pad = MIN(28, round(w * .055));
    BOOL wide = w > h && w >= 420;
    CGFloat unit = wide ? MIN(w * .49, h * .71) : MIN(w, MAX(0, (bottom - 145) * .78));
    if (unit <= 0) return;
    CGFloat dy = wide ? CGRectGetMidY(safe) - unit * .7 : 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _deck.frame = self.bounds;
    CGFloat d = unit * 1.4;
    _disc.position = CGPointMake(left + unit * .16, dy + d / 2);
    if (_disc.bounds.size.width != d) {
        _disc.bounds = CGRectMake(0, 0, d, d);
        _disc.cornerRadius = d / 2;
        _disc.shadowPath = [UIBezierPath bezierPathWithOvalInRect:_disc.bounds].CGPath;
        _grooves.frame = _disc.bounds;
        UIBezierPath *rings = [UIBezierPath bezierPath];
        for (NSUInteger i = 1; i < 43; i++) {
            CGFloat inset = d * (i * .005 + .004);
            [rings appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectInset(_disc.bounds, inset, inset)]];
        }
        _grooves.path = rings.CGPath;
    }
    _labelWell.frame = CGRectInset(_disc.bounds, .236 * d, .236 * d);
    _labelWell.cornerRadius = .264 * d;
    self.art.bounds = CGRectMake(0, 0, d * .33, d * .33);
    self.art.center = _disc.position;
    self.styles.frame = styleHandleFrame(self);

    // Leave room for the counterweight below the status area. Both clocks
    // sit on the dark grooves beneath the rail, clear of the rotating sleeve.
    CGFloat radius = unit * 1.055;
    CGFloat lowest = bottom - (wide ? 34 : 168) - radius * sin(SGRNeedleStart);
    CGFloat pivotY = MAX(dy + unit * .112, top * .8);
    CGFloat pivotX = left + unit * .74;
    if (!wide) pivotX = MIN(right - .10 * radius, MAX(pivotX, CGRectGetMaxX(self.styles.frame) + .09 * radius + 4));
    CGPoint pivot = CGPointMake(pivotX, MAX(dy + .08 * radius, MIN(lowest, pivotY)));
    if (_radius != radius || !CGPointEqualToPoint(_pivot, pivot)) {
        _pivot = pivot;
        _radius = radius;
        UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:pivot radius:radius startAngle:SGRNeedleStart
            endAngle:SGRNeedleStart + SGRNeedleSweep clockwise:YES];
        _rail.frame = _played.frame = self.bounds;
        _rail.path = _played.path = arc.CGPath;
        CGRect hit = CGRectInset(arc.bounds, -24, -24);
        hit.origin.y -= .20 * radius;
        hit.size.height += .20 * radius;
        hit.size.width += .05 * radius;
        self.seek.frame = hit;
        CGFloat width = MIN(66, unit * .23), clocks = CGRectGetMaxY(arc.bounds) + 10;
        self.elapsed.frame = CGRectMake(CGRectGetMaxX(arc.bounds) - width / 2, clocks, width, 20);
        self.total.frame = CGRectMake(CGRectGetMinX(arc.bounds) - width / 2, clocks, width, 20);
        _arm.position = pivot;
        _arm.bounds = CGRectMake(0, 0, radius * .14, radius);
        _foot.frame = CGRectMake(.052 * radius, -.075 * radius, .036 * radius, 1.014 * radius);
        _shaft.frame = CGRectMake(.056 * radius, .09 * radius, .028 * radius, .735 * radius);
        _weight.frame = CGRectMake(0, -.044 * radius, .14 * radius, .088 * radius);
        _head.bounds = CGRectMake(0, 0, .056 * radius, .136 * radius);
        _head.position = CGPointMake(.056 * radius, .916 * radius);
        _head.transform = CATransform3DMakeRotation(-.22, 0, 0, 1);
        _tip.frame = CGRectMake(.024 * radius, .128 * radius, .008 * radius, .019 * radius);
        _arm.shadowPath = [UIBezierPath bezierPathWithRect:_foot.frame].CGPath;
    }
    CGFloat x = left + pad + (wide ? w * .46 : 0);
    CGFloat railX = right - pad - 56;
    self.close.frame = CGRectMake(left + pad - 6, top + 4, 44, 44);
    CGFloat step = MIN(55, MAX(44, floor((h - 119) / 4)));
    CGFloat y = bottom - 55 - step * 4;
    for (UIButton *button in @[self.heart, self.previous, self.play, self.next]) {
        button.frame = CGRectMake(railX, y, 56, 44);
        y += step;
    }
    self.title.frame = CGRectMake(x, bottom - 108, MAX(0, railX - x - 12), 35);
    self.artist.frame = CGRectMake(x, bottom - 73, MAX(0, railX - x - 12), 24);
    CGFloat start = wide ? x - pad : 0;
    _strip.frame = CGRectMake(start, bottom - 38, self.bounds.size.width - start, 38 + self.margins.bottom);
    self.lyric.frame = CGRectMake(x, bottom - 44, right - pad - x, 44);
    self.lyricsButton.frame = self.lyric.frame;
    [CATransaction commit];
    [self updateProgress];
}

- (CGFloat)fractionAtPoint:(CGPoint)point {
    CGFloat x = _pivot.x - point.x, y = point.y - _pivot.y;
    CGFloat start = SGRNeedleStart - M_PI_2;
    CGFloat value = SGRStyleArcDrag(x, y, _radius, start, start + SGRNeedleSweep, 24, false);
    if (isfinite(value)) return value;
    // A finger can also grab the cartridge itself above the thin rail.
    CGFloat r = hypot(x, y);
    CGFloat angle = atan2(x, y) - start;
    if (r >= .82 * _radius && r < _radius && fabs(angle - self.fraction * SGRNeedleSweep) < .065)
        return self.fraction;
    return NAN;
}

- (CGPoint)dragOffsetAtPoint:(CGPoint)point {
    if (hypot(_pivot.x - point.x, point.y - _pivot.y) >= _radius - 24) return CGPointZero;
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
    [super updateContent];
    // Artwork can arrive after playback starts without changing the clock.
    [self updateMotion];
}

- (void)updateMotion {
    [super updateMotion];
    // Only the label rotates. The grooves, arm and specular highlights stay still.
    CALayer *label = self.art.layer;
    if (!self.art.image || self.art.contentMode == UIViewContentModeCenter) {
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
    spin.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
    [label addAnimation:spin forKey:@"vinyl"];
}
@end

// Mirror the same artwork texture at the foot of the display. No second image
// request, album-art observer or bitmap copy is needed when the song changes.
@interface SGRWheelSleeve : UIView
@end

@implementation SGRWheelSleeve
+ (Class)layerClass { return CAReplicatorLayer.class; }
@end

@interface SGRStyleWheel : SGRStyleSurface
@end

@implementation SGRStyleWheel {
    CAGradientLayer *_shell, *_header, *_rim, *_fill, *_fade;
    CALayer *_screen, *_track;
    SGRWheelSleeve *_sleeve;
    UILabel *_now;
    UIImageView *_status;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.showsRemaining = YES;
    _shell = [CAGradientLayer layer];
    _shell.colors = @[(id)SGRDeckGray(.89).CGColor, (id)SGRDeckGray(.825).CGColor];
    [self.layer insertSublayer:_shell atIndex:0];
    _screen = SGRDeckPart(_shell, .992, 15);
    _screen.borderColor = SGRDeckGray(.56).CGColor;
    _screen.borderWidth = 4;
    _screen.masksToBounds = YES;
    _header = SGRDeckGradient(_screen, .995, .68);
    _track = SGRDeckPart(_shell, .919, 1);
    _track.masksToBounds = YES;
    _track.borderWidth = .75;
    _track.borderColor = SGRDeckGray(.62).CGColor;
    _fill = [CAGradientLayer layer];
    _fill.colors = @[(id)[UIColor colorWithRed:.26 green:.49 blue:.76 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.45 green:.72 blue:.96 alpha:1].CGColor];
    [_track addSublayer:_fill];
    _rim = SGRDeckGradient(_shell, 1, .99);
    _rim.borderWidth = .75;
    _rim.borderColor = SGRDeckGray(.68).CGColor;
    _now = [UILabel new];
    _now.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    _now.text = SGL(@"settings.player.queue.now", @"Now Playing");
    _now.textColor = UIColor.blackColor;
    _now.isAccessibilityElement = NO;
    [self addSubview:_now];
    _status = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.fill"]];
    _status.contentMode = UIViewContentModeScaleAspectFit;
    _status.tintColor = [UIColor colorWithRed:.18 green:.43 blue:.74 alpha:1];
    _status.isAccessibilityElement = NO;
    [self addSubview:_status];
    _sleeve = [SGRWheelSleeve new];
    _sleeve.userInteractionEnabled = NO;
    [self insertSubview:_sleeve belowSubview:self.art];
    [_sleeve addSubview:self.art];
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor,
                     (id)[UIColor colorWithWhite:0 alpha:.23].CGColor, (id)UIColor.clearColor.CGColor];
    _fade.locations = @[@0, @.8, @.801, @1];
    _sleeve.layer.mask = _fade;
    self.art.clipsToBounds = YES;
    self.art.tintColor = SGRDeckGray(.37);
    self.title.textColor = self.elapsed.textColor = self.total.textColor = UIColor.blackColor;
    self.artist.textColor = self.album.textColor = SGRDeckGray(.32);
    self.title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    self.artist.font = self.album.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightBold];
    self.elapsed.textAlignment = self.total.textAlignment = NSTextAlignmentCenter;
    for (UILabel *label in @[self.title, self.artist, self.album, self.elapsed, self.total, _now]) {
        label.numberOfLines = 1;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .8;
    }

    UIColor *ink = SGRDeckGray(.66);
    for (UIButton *key in @[self.previous, self.play, self.next, self.heart, self.close, self.styles]) {
        key.backgroundColor = UIColor.clearColor;
        key.tintColor = ink;
    }
    [self.close setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:25 weight:UIImageSymbolWeightRegular]
        forImageInState:UIControlStateNormal];
    self.close.tintColor = SGRDeckGray(.35);
    for (UIButton *key in @[self.previous, self.next, self.play])
        [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold]
                              forImageInState:UIControlStateNormal];
    [self.previous setImage:[UIImage systemImageNamed:@"backward.end.fill"] forState:UIControlStateNormal];
    [self.next setImage:[UIImage systemImageNamed:@"forward.end.fill"] forState:UIControlStateNormal];
    [self.play setImage:[UIImage systemImageNamed:@"playpause.fill"] forState:UIControlStateNormal];
    [self.heart setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:11]
        forImageInState:UIControlStateNormal];
    self.heart.tintColor = [UIColor colorWithRed:.14 green:.36 blue:.64 alpha:1];
    [self.styles setImage:nil forState:UIControlStateNormal];
    [self.styles setTitle:SGL(@"menu.dropdown.title", @"Menu").uppercaseString forState:UIControlStateNormal];
    [self.styles setTitleColor:ink forState:UIControlStateNormal];
    self.styles.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    self.styles.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.styles.titleLabel.minimumScaleFactor = .7;
    self.lyricsButton.backgroundColor = SGRDeckGray(.88);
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
    CGFloat top = CGRectGetMinY(safe), center = CGRectGetMidX(safe), available = h - 56;
    self.close.frame = CGRectMake(center - 24, top + 1, 48, 48);
    CGFloat width = floor(MIN(510, wide ? MIN(w * .48, available * 1.18) : MIN(w * .85, available * .61)));
    CGFloat height = round(width * .754);
    CGFloat x = (wide ? CGRectGetMinX(safe) + w * .27 : center) - width / 2;
    CGFloat y = top + 56 + (wide ? (available - height) / 2 : 3);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shell.frame = self.bounds;
    _screen.frame = CGRectMake(x, y, width, height);
    CGFloat heading = MAX(21, round(width * .074));
    _header.frame = CGRectMake(0, 0, width, heading);
    _now.frame = CGRectMake(x + 11, y + 2, MAX(0, width - 67), heading - 3);
    _status.frame = CGRectMake(x + width - 44, y + heading / 2 - 3, 8, 8);
    self.heart.frame = CGRectMake(x + width - 44, y + heading / 2 - 21, 44, 44);

    CGFloat line = y + height - MAX(23, width * .077);
    CGFloat bar = MAX(9, round(width * .047));
    _track.frame = CGRectMake(x + width * .213, line - bar / 2, width * .55, bar);
    self.seek.frame = CGRectMake(CGRectGetMinX(_track.frame), line - 22, _track.bounds.size.width, 44);
    self.elapsed.frame = CGRectMake(x + 7, line - 10, width * .213 - 9, 20);
    self.total.frame = CGRectMake(CGRectGetMaxX(_track.frame) + 2, line - 10, width * .237 - 9, 20);

    CGFloat mid = (y + heading + line - 16) / 2;
    CGFloat sleeve = MAX(0, MIN(width * .385, (line - y - heading) * .69));
    _sleeve.bounds = CGRectMake(0, 0, sleeve, sleeve);
    _sleeve.center = CGPointMake(x + width * .24, mid + width * .011);
    self.art.frame = _sleeve.bounds;
    _fade.frame = CGRectMake(0, 0, sleeve, sleeve * 1.25);
    CAReplicatorLayer *surface = (CAReplicatorLayer *)_sleeve.layer;
    surface.instanceCount = 2;
    surface.instanceTransform = CATransform3DScale(CATransform3DMakeTranslation(0, sleeve, 0), 1, -1, 1);
    CATransform3D angle = CATransform3DIdentity;
    angle.m34 = -1 / (width * 1.25);
    _sleeve.layer.transform = CATransform3DRotate(angle, .63, 0, 1, 0);
    CGFloat labelX = x + width * .53, labelWidth = MAX(0, width * .47 - 11);
    self.title.frame = CGRectMake(labelX, mid - 29, labelWidth, 22);
    self.artist.frame = CGRectMake(labelX, mid - 7, labelWidth, 18);
    self.album.frame = CGRectMake(labelX, mid + 11, labelWidth, 18);

    CGFloat d = floor(MIN(360, wide ? MIN(w * .38, available * .91) : MIN(w * .655, available * .46)));
    CGFloat cx = wide ? CGRectGetMinX(safe) + w * .765 : center;
    CGFloat edge = d * .395, key = MAX(44, d * .22), hub = MAX(44, d * .36);
    CGFloat bottom = CGRectGetMaxY(safe);
    CGFloat gap = bottom - y - height;
    CGFloat bias = MIN(available * .031, MAX(0, gap / 2 - edge - key / 2 - 4));
    CGFloat cy = wide ? y + height / 2 : bottom - gap / 2 + bias;
    _rim.frame = CGRectMake(cx - d / 2, cy - d / 2, d, d);
    _rim.cornerRadius = d / 2;
    self.previous.frame = CGRectMake(cx - edge - key / 2, cy - key / 2, key, key);
    self.next.frame = CGRectMake(cx + edge - key / 2, cy - key / 2, key, key);
    self.styles.frame = CGRectMake(cx - d * .25, cy - edge - key / 2, d * .5, key);
    self.play.frame = CGRectMake(cx - key / 2, cy + edge - key / 2, key, key);
    self.lyricsButton.frame = CGRectMake(cx - hub / 2, cy - hub / 2, hub, hub);
    self.lyricsButton.layer.cornerRadius = hub / 2;
    [CATransaction commit];
    [self updateProgress];
}

- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat half = _track.bounds.size.width * .5;
    _fill.bounds = _track.bounds;
    _fill.position = CGPointMake([self progressForLayer:_fill key:@"position.x" start:-half end:half],
                                 CGRectGetMidY(_track.bounds));
    [CATransaction commit];
}
@end
