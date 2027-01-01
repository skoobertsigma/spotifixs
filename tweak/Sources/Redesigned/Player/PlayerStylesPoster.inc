#import "PlayerStylesPosterLayout.h"

@interface SGRStylePoster : SGRStyleSurface
@end

@implementation SGRStylePoster {
    SGRPosterArc _arc;
    CAGradientLayer *_paper;
    CAShapeLayer *_edge, *_track, *_played;
    CALayer *_ticks[17];
    NSString *_line;
    CFTimeInterval _lastPulse;
    CGSize _layoutSize;
    UIEdgeInsets _layoutInsets;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    UIColor *ink = [UIColor colorWithRed:.125 green:.115 blue:.11 alpha:1];
    _paper = [CAGradientLayer layer];
    _paper.colors = @[(id)ink.CGColor, (id)[UIColor colorWithRed:.055 green:.078 blue:.095 alpha:1].CGColor];
    self.backgroundColor = ink;
    [self.layer insertSublayer:_paper atIndex:0];
    // An opaque lower edge cuts the cover without masking the image layer.
    _edge = [CAShapeLayer layer];
    _edge.fillColor = ink.CGColor;
    [self.art.layer addSublayer:_edge];
    _track = [CAShapeLayer layer];
    _played = [CAShapeLayer layer];
    for (CAShapeLayer *rail in @[_track, _played]) {
        rail.fillColor = nil;
        rail.strokeColor = [UIColor colorWithWhite:1 alpha:rail == _played ? .98 : .29].CGColor;
        rail.lineCap = kCALineCapRound;
        [self.seek.layer addSublayer:rail];
    }
    _played.strokeEnd = 0;
    for (NSUInteger i = 0; i < 17; ++i) {
        CALayer *tick = _ticks[i] = [CALayer layer];
        tick.backgroundColor = [UIColor colorWithWhite:1 alpha:.24].CGColor;
        tick.anchorPoint = CGPointMake(.5, 0);
        [self.seek.layer addSublayer:tick];
    }
    self.elapsed.textAlignment = NSTextAlignmentRight;
    self.total.textAlignment = NSTextAlignmentLeft;
    self.album.hidden = YES;
    self.title.textColor = [UIColor colorWithWhite:1 alpha:.9];
    self.nextLyric.textColor = [UIColor colorWithWhite:1 alpha:.56];
    for (UIButton *button in @[self.heart, self.previous, self.play, self.next]) {
        button.backgroundColor = [UIColor colorWithWhite:1 alpha:.085];
        button.layer.cornerRadius = 22;
        [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIFontWeightBold]
                                     forImageInState:UIControlStateNormal];
    }
    return self;
}

- (void)layoutArc {
    SGRPosterArc a = _arc;
    CGFloat w = a.width, s = a.scale, left = self.margins.left;
    CGFloat bottom = ceil(a.y + a.coverRadius);
    self.art.frame = CGRectMake(left, 0, w, bottom);
    _paper.frame = CGRectMake(0, bottom, self.bounds.size.width, self.bounds.size.height - bottom);
    UIBezierPath *edge = [UIBezierPath bezierPathWithArcCenter:CGPointMake(a.x, a.y) radius:a.coverRadius
        startAngle:M_PI_2 + asin(a.x / a.coverRadius) endAngle:M_PI_2 - asin((w - a.x) / a.coverRadius) clockwise:NO];
    [edge addLineToPoint:CGPointMake(w, bottom)];
    [edge addLineToPoint:CGPointMake(0, bottom)];
    [edge closePath];
    _edge.frame = self.art.bounds;
    _edge.path = edge.CGPath;

    CGFloat top = floor(a.y + a.radius * cos(a.end) - MAX(38, 44 * s));
    self.seek.frame = CGRectMake(left, top, w, ceil(a.y + a.radius + MAX(28, 66 * s) - top));
    CGPoint center = CGPointMake(a.x, a.y - top);
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:center radius:a.radius
        startAngle:M_PI_2 - a.start endAngle:M_PI_2 - a.end clockwise:NO];
    _track.frame = _played.frame = self.seek.bounds;
    _track.lineWidth = _played.lineWidth = MAX(4, 6.5 * s);
    _track.path = _played.path = path.CGPath;
    CGFloat r = a.radius + 21 * s;
    CGFloat first = asin((w * .023 - a.x) / r), last = asin((w * .977 - a.x) / r);
    static const CGFloat lengths[] = {32, 30, 25, 28, 25, 18, 26, 24, 31, 26, 34, 30, 25, 28, 20, 27, 19};
    for (NSUInteger i = 0; i < 17; ++i) {
        CGFloat t = first + (last - first) * i / 16;
        CALayer *tick = _ticks[i];
        tick.bounds = CGRectMake(0, 0, 4.5 * s, lengths[i] * s);
        tick.position = CGPointMake(center.x + r * sin(t), center.y + r * cos(t));
        tick.cornerRadius = 2.25 * s;
        tick.affineTransform = CGAffineTransformMakeRotation(-t);
    }
    // The two clocks sit on the opaque side of the cut, tangent to the
    // rail. Keep the trailing clock's rotated corners inside the canvas.
    CGFloat gap = 8 * s, half = MIN(10, 12 * s);
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:MAX(10, MIN(14, 12 * s)) weight:UIFontWeightSemibold];
    CGFloat start = a.x + a.radius * sin(a.start), end = a.x + a.radius * sin(a.end);
    self.elapsed.frame = CGRectMake(left + gap, a.y + a.radius * cos(a.start) - half, start - 2 * gap, 2 * half);
    CGFloat length = (w - end - half * sin(a.end) - gap / 2) / cos(a.end) - gap;
    self.total.bounds = CGRectMake(0, 0, length, 2 * half);
    self.total.center = CGPointMake(left + end + (gap + length / 2) * cos(a.end),
                                    a.y + a.radius * cos(a.end) - (gap + length / 2) * sin(a.end));
    self.total.transform = CGAffineTransformMakeRotation(-a.end);
}

// Keep the response immediately below the sung words, even when the current
// line wraps. Reserve the full tap area when the song has no second line.
- (void)layoutPosterLines {
    CGRect box = self.lyricsButton.frame;
    CGSize limit = CGSizeMake(box.size.width, CGFLOAT_MAX);
    CGFloat line = MIN(box.size.height, ceil([self.lyric sizeThatFits:limit].height));
    self.lyric.frame = CGRectMake(box.origin.x, box.origin.y, box.size.width, line);
    CGFloat gap = 4 * _arc.scale;
    CGFloat room = box.size.height - line - gap;
    CGFloat second = room < self.nextLyric.font.lineHeight ? 0 : MIN(room, ceil([self.nextLyric sizeThatFits:limit].height));
    self.nextLyric.frame = CGRectMake(box.origin.x, box.origin.y + line + gap, box.size.width, second);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGSizeEqualToSize(self.bounds.size, _layoutSize) && UIEdgeInsetsEqualToEdgeInsets(self.margins, _layoutInsets)) {
        [self layoutPosterLines];
        return;
    }
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, bottom = CGRectGetMaxY(safe) - 8, top = safe.origin.y + 8;
    if (w < 180 || bottom <= top + 100) return;
    _layoutSize = self.bounds.size;
    _layoutInsets = self.margins;
    BOOL wide = w > bottom * .93;
    _arc = SGRPosterArcIn(wide ? w * .5 : w, bottom, wide);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self layoutArc];
    CGFloat pad = MIN(30, round(_arc.width * .055)), left = CGRectGetMinX(safe), right = CGRectGetMaxX(safe);
    self.styles.frame = CGRectMake(left + pad, top, 44, 44);
    self.close.frame = CGRectMake(right - pad - 44, top, 44, 44);
    CGFloat keyX = right - pad - 56;
    CGFloat step = MIN(62, MAX(44, round(51 * _arc.scale)));
    step = MIN(step, (bottom - top - 48) / 4);
    CGFloat height = MIN(44, step);
    CGFloat y = bottom - height - 3 * step;
    for (UIButton *button in @[self.heart, self.previous, self.play, self.next]) {
        button.frame = CGRectMake(keyX, y, 56, height);
        button.layer.cornerRadius = height / 2;
        y += step;
    }
    CGFloat x = left + (wide ? _arc.width : 0) + pad * 1.25;
    CGFloat width = MAX(0, keyX - x - 12);
    self.title.frame = CGRectMake(x, bottom - 28, width, 28);
    self.artist.frame = CGRectMake(x, bottom - 50, width, 22);
    CGFloat s = _arc.scale, rail = _arc.y + _arc.radius;
    self.lyric.font = [UIFont systemFontOfSize:MAX(22, MIN(29, 26 * s)) weight:UIFontWeightBold];
    self.nextLyric.font = [UIFont systemFontOfSize:MAX(18, MIN(25, 23 * s)) weight:UIFontWeightBold];
    CGFloat lyricY = wide ? top + 58 : rail + MAX(74 * s, MIN(96 * s, bottom - 60 - rail - 130));
    CGFloat space = MAX(0, bottom - 60 - lyricY);
    self.lyricsButton.frame = CGRectMake(x, lyricY, width, space);
    [self layoutPosterLines];
    [CATransaction commit];
}

- (CGFloat)fractionAtPoint:(CGPoint)point {
    return SGRPosterArcFraction(_arc, point.x - self.margins.left, point.y);
}

- (void)updateProgress {
    [super updateProgress];
    if (_played.strokeEnd == self.fraction) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _played.strokeEnd = self.fraction;
    [CATransaction commit];
}

// A new line sends one short ripple across the bars. No repeating animation,
// display link or audio analyser. Word highlights do not restart the ripple.
- (void)updateContent {
    [super updateContent];
    NSString *text = self.lyric.text;
    if (_line == text || [_line isEqualToString:text]) return;
    _line = [text copy];
    if (!self.window || self.preview || self.paused || !self.moving || !text.length) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastPulse < .7) return;
    _lastPulse = now;
    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
    pulse.autoreverses = YES;
    pulse.duration = .18;
    pulse.fromValue = @1;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    for (NSUInteger i = 0; i < 17; ++i) {
        pulse.beginTime = now + .016 * i;
        pulse.toValue = i % 3 == 0 ? @.65 : @1.22;
        [_ticks[i] addAnimation:pulse forKey:@"line"];
    }
}

- (void)updateMotion {
    [super updateMotion];
    if (self.moving && !self.paused) return;
    for (NSUInteger i = 0; i < 17; ++i) [_ticks[i] removeAnimationForKey:@"line"];
}
@end
