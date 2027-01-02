#import "PlayerStylesPosterLayout.h"

enum { SGRPosterTickCount = 17, SGRPosterBandCount = 3 };

// All bars use the same design units. The layer transform handles the size of
// the screen, so a resize can leave the running keyframes alone.
static CAKeyframeAnimation *SGRPosterWave(NSArray<NSNumber *> *heights) {
    CAKeyframeAnimation *wave = [CAKeyframeAnimation animationWithKeyPath:@"bounds.size.height"];
    wave.values = heights;
    wave.calculationMode = kCAAnimationCubic;
    wave.duration = 4.8;
    wave.repeatCount = HUGE_VALF;
    return wave;
}

@interface SGRStylePoster : SGRStyleSurface
@property (nonatomic, readonly) CAShapeLayer *edge;
- (CGFloat)lyricSize;
@end

@implementation SGRStylePoster {
    SGRPosterArc _arc;
    CAGradientLayer *_paper;
    CAShapeLayer *_edge, *_track, *_played;
    CALayer *_ticks[SGRPosterTickCount], *_pills[4];
    CAKeyframeAnimation *_waves[SGRPosterBandCount];
    CFTimeInterval _waveStart, _waveOffset;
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
    _waves[0] = SGRPosterWave(@[@35, @24, @31, @18, @37, @32, @21, @13, @36, @31, @38, @23,
                                 @11, @32, @24, @36, @30, @18, @33, @16, @29, @38, @19, @32, @35]);
    _waves[1] = SGRPosterWave(@[@39, @42, @19, @37, @30, @24, @13, @41, @34, @43, @25, @35,
                                 @14, @22, @36, @31, @40, @29, @18, @40, @34, @20, @14, @31, @39]);
    _waves[2] = SGRPosterWave(@[@32, @17, @27, @22, @38, @19, @30, @35, @16, @26, @37, @15,
                                 @21, @14, @30, @40, @28, @36, @21, @16, @32, @26, @35, @24, @32]);
    static const CGFloat lengths[SGRPosterTickCount] = {35, 36, 33, 32, 36, 34, 39, 36, 41, 39, 44, 41, 39, 41, 37, 31, 24};
    UIColor *color = [UIColor colorWithWhite:1 alpha:.24];
    for (NSUInteger i = 0; i < SGRPosterTickCount; ++i) {
        CALayer *tick = _ticks[i] = [CALayer layer];
        tick.backgroundColor = color.CGColor;
        tick.bounds = CGRectMake(0, 0, 4.5, lengths[i]);
        tick.cornerRadius = 2.25;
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
    CGFloat scale = _arc.scale;
    // The session can supply a new line before the first layout or rotation.
    if (!CGSizeEqualToSize(self.bounds.size, _layoutSize) || !UIEdgeInsetsEqualToEdgeInsets(self.margins, _layoutInsets)) {
        CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
        scale = SGRPosterLayoutIn(safe.size.width, safe.origin.y + 8, CGRectGetMaxY(safe) - 8).arc.scale;
    }
    return MAX(21, MIN(29, 24 * scale));
}

- (void)layoutArc {
    SGRPosterArc a = _arc;
    CGFloat w = a.width, s = a.scale, left = self.margins.left;
    CGFloat bottom = ceil(a.y + a.coverRadius);
    self.art.frame = CGRectMake(left, a.top, w, bottom - a.top);
    _paper.frame = CGRectMake(0, bottom, self.bounds.size.width, self.bounds.size.height - bottom);
    UIBezierPath *edge = [UIBezierPath bezierPathWithArcCenter:CGPointMake(a.x, a.y - a.top) radius:a.coverRadius
        startAngle:M_PI_2 + asin(a.x / a.coverRadius) endAngle:M_PI_2 - asin((w - a.x) / a.coverRadius) clockwise:NO];
    [edge addLineToPoint:CGPointMake(w, self.art.bounds.size.height)];
    [edge addLineToPoint:CGPointMake(0, self.art.bounds.size.height)];
    [edge closePath];
    _edge.frame = self.art.bounds;
    _edge.path = edge.CGPath;

    CGFloat top = floor(a.y + a.radius * cos(a.end) - MAX(38, 44 * s));
    SGRPosterBars bars = SGRPosterBarsIn(a);
    self.seek.frame = CGRectMake(left, top, w, ceil(a.y + MAX(bars.outer, a.radius + 28) - top));
    CGPoint center = CGPointMake(a.x, a.y - top);
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:center radius:a.radius
        startAngle:M_PI_2 - a.start endAngle:M_PI_2 - a.end clockwise:NO];
    _track.frame = _played.frame = self.seek.bounds;
    _track.lineWidth = _played.lineWidth = MAX(4, 6.5 * s);
    _track.path = _played.path = path.CGPath;
    for (NSUInteger i = 0; i < SGRPosterTickCount; ++i) {
        CGFloat t = bars.first + (bars.last - bars.first) * i / (SGRPosterTickCount - 1);
        CALayer *tick = _ticks[i];
        CGFloat sine = sin(t), cosine = cos(t);
        tick.position = CGPointMake(center.x + bars.radius * sine, center.y + bars.radius * cosine);
        tick.affineTransform = CGAffineTransformMake(s * cosine, -s * sine, s * sine, s * cosine, 0, 0);
    }
    // The two clocks sit on the opaque side of the cut, tangent to the
    // rail. Keep the trailing clock's rotated corners inside the canvas.
    CGFloat gap = 8 * s, half = MAX(7, MIN(10, 12 * s));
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
    CGFloat second = !self.nextLyric.text.length || room < self.nextLyric.font.lineHeight ? 0 :
        MIN(room, ceil([self.nextLyric sizeThatFits:limit].height));
    self.nextLyric.frame = CGRectMake(box.origin.x, box.origin.y + line + gap, box.size.width, second);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGSizeEqualToSize(self.bounds.size, _layoutSize) && UIEdgeInsetsEqualToEdgeInsets(self.margins, _layoutInsets)) {
        [self layoutPosterLines];
        return;
    }
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat top = safe.origin.y + 8, left = safe.origin.x;
    SGRPosterLayout layout = SGRPosterLayoutIn(safe.size.width, top, CGRectGetMaxY(safe) - 8);
    if (!layout.arc.scale) return;
    _layoutSize = self.bounds.size;
    _layoutInsets = self.margins;
    _arc = layout.arc;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self layoutArc];
    self.close.frame = CGRectMake(CGRectGetMaxX(safe) - layout.pad - 44, top + (layout.row ? 0 : 5), 44, 44);
    CGRect handle = styleHandleFrame(self);
    handle.origin.x = MIN(handle.origin.x, CGRectGetMinX(self.close.frame) - handle.size.width);
    self.styles.frame = handle;
    NSUInteger i = 0;
    for (UIButton *button in @[self.heart, self.previous, self.play, self.next]) {
        button.frame = CGRectMake(left + layout.keyX + i * layout.stepX, layout.keyY + i * layout.stepY, layout.keyWidth, 44);
        // 40pt capsules inside the original 44pt touch targets.
        CALayer *pill = _pills[i++];
        pill.frame = CGRectInset(button.bounds, 0, 2);
        pill.cornerRadius = pill.bounds.size.height / 2;
    }
    CGFloat x = left + layout.textX, width = layout.textWidth, s = _arc.scale;
    CGFloat titleHeight = layout.row ? 24 : 28, artistHeight = layout.row ? 20 : 22;
    self.title.frame = CGRectMake(x, layout.textBottom - titleHeight, width, titleHeight);
    self.artist.frame = CGRectMake(x, CGRectGetMinY(self.title.frame) - artistHeight, width, artistHeight);
    self.title.font = [UIFont systemFontOfSize:MIN(23, MAX(18, 20 * s)) weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:MIN(16, MAX(13, 14 * s)) weight:UIFontWeightMedium];
    if (!self.lyric.attributedText.length || ![self.lyric.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL])
        self.lyric.font = [UIFont systemFontOfSize:self.lyricSize weight:UIFontWeightBold];
    self.nextLyric.font = [UIFont systemFontOfSize:MAX(18, MIN(25, 23 * s)) weight:UIFontWeightBold];
    self.lyricsButton.frame = CGRectMake(x, layout.lyricY, width, layout.lyricHeight);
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

// Stagger neighbours along three contours. addAnimation: copies the timing
// for each bar and can share the immutable heights across the whole band.
- (void)updateMotion {
    [super updateMotion];
    BOOL attached = self.window != nil;
    BOOL play = attached && (!self.preview || self.focusedPreview) && self.moving && !self.paused && _arc.scale > 0;
    if (play == (_waveStart != 0)) return;
    CFTimeInterval now = [self.seek.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (play) {
        _waveStart = now - _waveOffset;
        NSUInteger i = 0;
        for (NSUInteger band = 0; band < SGRPosterBandCount; ++band) {
            CAKeyframeAnimation *wave = _waves[band];
            wave.beginTime = _waveStart;
            NSUInteger end = (band + 1) * SGRPosterTickCount / SGRPosterBandCount;
            for (; i < end; ++i) {
                wave.timeOffset = .055 * i;
                [_ticks[i] addAnimation:wave forKey:@"wave"];
            }
        }
    } else {
        _waveOffset = fmod(MAX(0, now - _waveStart), _waves[0].duration);
        _waveStart = 0;
        for (NSUInteger i = 0; i < SGRPosterTickCount; ++i) {
            CALayer *bar = _ticks[i];
            CALayer *visible = attached ? bar.presentationLayer : nil;
            if (visible) bar.bounds = visible.bounds;
            [bar removeAnimationForKey:@"wave"];
        }
    }
    [CATransaction commit];
}
@end
