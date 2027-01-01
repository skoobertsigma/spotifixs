#import "PlayerStylesPosterLayout.h"

@interface SGRStylePoster : SGRStyleSurface
@property (nonatomic, readonly) CAShapeLayer *edge;
- (CGFloat)lyricSize;
@end

@implementation SGRStylePoster {
    SGRPosterArc _arc;
    CAGradientLayer *_paper;
    CAShapeLayer *_edge, *_track, *_played;
    CALayer *_ticks[17], *_pills[4];
    CFTimeInterval _waveStart, _waveOffset;
    CGFloat _waveScale;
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
    self.title.textColor = [UIColor colorWithWhite:1 alpha:.67];
    self.artist.textColor = [UIColor colorWithWhite:1 alpha:.62];
    self.nextLyric.textColor = [UIColor colorWithWhite:1 alpha:.44];
    self.close.tintColor = [UIColor colorWithWhite:1 alpha:.76];
    self.close.backgroundColor = [UIColor colorWithWhite:.14 alpha:.66];
    NSUInteger i = 0;
    for (UIButton *button in @[self.heart, self.previous, self.play, self.next]) {
        CALayer *pill = _pills[i++] = [CALayer layer];
        pill.backgroundColor = [UIColor colorWithWhite:1 alpha:.06].CGColor;
        [button.layer insertSublayer:pill atIndex:0];
        button.tintColor = [UIColor colorWithWhite:1 alpha:.76];
        [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18
            weight:button == self.heart ? UIImageSymbolWeightRegular : UIImageSymbolWeightBold]
                                     forImageInState:UIControlStateNormal];
    }
    return self;
}

- (CAShapeLayer *)edge { return _edge; }

- (CGFloat)lyricSize {
    CGFloat width = self.bounds.size.width - self.margins.left - self.margins.right;
    CGFloat bottom = self.bounds.size.height - self.margins.bottom - 8;
    BOOL wide = width > bottom * .93;
    CGFloat scale = SGRPosterArcIn(wide ? width * .5 : width, bottom, wide).scale;
    return MAX(21, MIN(29, 24 * scale));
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
    static const CGFloat lengths[] = {35, 36, 33, 32, 36, 34, 39, 36, 41, 39, 44, 41, 39, 41, 37, 31, 24};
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
    // Reserve the emphasized word's ascent so a short line stays still as
    // the emphasis moves from word to word.
    CGFloat row = MIN(50, MAX(36, ceil(42 * _arc.scale)));
    CGFloat line = MIN(box.size.height, MAX(row, ceil([self.lyric sizeThatFits:limit].height)));
    self.lyric.frame = CGRectMake(box.origin.x, box.origin.y, box.size.width, line);
    CGFloat gap = 2 * _arc.scale;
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
    self.styles.frame = styleHandleFrame(self);
    self.close.frame = CGRectMake(right - pad - 42, top + 5, 44, 44);
    CGFloat keyWidth = MIN(64, MAX(52, round(56 * _arc.scale)));
    CGFloat keyX = right - pad - keyWidth;
    CGFloat step = MIN(62, MAX(44, round(51 * _arc.scale)));
    step = MIN(step, (bottom - top - 48) / 4);
    CGFloat height = MIN(44, step);
    CGFloat y = bottom - height + 2 - 3 * step;
    NSUInteger i = 0;
    for (UIButton *button in @[self.heart, self.previous, self.play, self.next]) {
        button.frame = CGRectMake(keyX, y, keyWidth, height);
        // 40pt capsules inside the original 44pt touch targets.
        CALayer *pill = _pills[i++];
        pill.frame = CGRectInset(button.bounds, 0, MIN(2, height * .05));
        pill.cornerRadius = pill.bounds.size.height / 2;
        y += step;
    }
    CGFloat x = left + (wide ? _arc.width : 0) + round(pad * 1.28);
    CGFloat width = MAX(0, keyX - x - 12);
    self.title.frame = CGRectMake(x, bottom - 28, width, 28);
    self.artist.frame = CGRectMake(x, bottom - 50, width, 22);
    CGFloat s = _arc.scale, rail = _arc.y + _arc.radius;
    self.title.font = [UIFont systemFontOfSize:MIN(23, MAX(18, 20 * s)) weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:MIN(16, MAX(13, 14 * s)) weight:UIFontWeightMedium];
    if (!self.lyric.attributedText.length || ![self.lyric.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL])
        self.lyric.font = [UIFont systemFontOfSize:self.lyricSize weight:UIFontWeightBold];
    self.nextLyric.font = [UIFont systemFontOfSize:MAX(18, MIN(25, 23 * s)) weight:UIFontWeightBold];
    CGFloat lyricY = wide ? top + 58 : rail + 84 * s;
    CGFloat space = MAX(0, bottom - 60 - lyricY);
    self.lyricsButton.frame = CGRectMake(x, lyricY, width, space);
    [self layoutPosterLines];
    [CATransaction commit];
    [self updateMotion];
}

- (CGFloat)fractionAtPoint:(CGPoint)point {
    return SGRPosterArcFraction(_arc, point.x - self.margins.left, point.y);
}

- (CGFloat)dragFractionAtPoint:(CGPoint)point {
    return SGRStyleArcDrag(point.x - self.margins.left - _arc.x, point.y - _arc.y, _arc.radius,
                           _arc.start, _arc.end, MAX(24, 26 * _arc.scale), true);
}

- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _played.strokeEnd = [self progressForLayer:_played key:@"strokeEnd" start:0 end:1];
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updateMotion];
}

// Three overlapping contours keep adjacent bars related. Core Animation
// interpolates their lengths at the fixed upper anchors, including between
// lyrics and on instrumentals. There is no per-frame work on the player clock.
- (void)updateMotion {
    [super updateMotion];
    BOOL play = self.window && self.moving && !self.paused && _arc.scale > 0;
    CGFloat scale = play ? _arc.scale : 0;
    if (_waveScale == scale) return;
    const CFTimeInterval duration = 4.8;
    CFTimeInterval now = [self.seek.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_waveScale) {
        _waveOffset = fmod(MAX(0, now - _waveStart), duration);
        for (NSUInteger i = 0; i < 17; ++i) {
            CALayer *bar = _ticks[i];
            if (!play && bar.presentationLayer) bar.bounds = bar.presentationLayer.bounds;
            [bar removeAnimationForKey:@"wave"];
        }
    }
    _waveScale = scale;
    if (play) {
        static const CGFloat levels[3][24] = {
            {35, 24, 31, 18, 37, 32, 21, 13, 36, 31, 38, 23, 11, 32, 24, 36, 30, 18, 33, 16, 29, 38, 19, 32},
            {39, 42, 19, 37, 30, 24, 13, 41, 34, 43, 25, 35, 14, 22, 36, 31, 40, 29, 18, 40, 34, 20, 14, 31},
            {32, 17, 27, 22, 38, 19, 30, 35, 16, 26, 37, 15, 21, 14, 30, 40, 28, 36, 21, 16, 32, 26, 35, 24}
        };
        _waveStart = now - _waveOffset;
        CAKeyframeAnimation *wave = [CAKeyframeAnimation animationWithKeyPath:@"bounds.size.height"];
        wave.calculationMode = kCAAnimationCubic;
        wave.duration = duration;
        wave.repeatCount = HUGE_VALF;
        wave.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
        wave.beginTime = _waveStart;
        for (NSUInteger i = 0; i < 17; ++i) {
            NSUInteger band = i < 8 ? 0 : 1;
            CGFloat mix = (i - band * 8) / 8.;
            NSMutableArray *heights = [NSMutableArray arrayWithCapacity:25];
            for (NSUInteger j = 0; j < 24; ++j) {
                CGFloat value = levels[band][j] * (1 - mix) + levels[band + 1][j] * mix;
                CGFloat detail = (NSInteger)((i * 5 + j * 3) % 7) - 3;
                [heights addObject:@((value + detail) * scale)];
            }
            [heights addObject:heights.firstObject];
            wave.values = heights;
            wave.timeOffset = .014 * i;
            [_ticks[i] addAnimation:wave forKey:@"wave"];
        }
    }
    [CATransaction commit];
}
@end
