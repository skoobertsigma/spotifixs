// Flagship, Bedside and the expanded lyrics page share a straight scrubber.
// Keep the rail geometry constant while only the played width changes.
@interface SGRStyleRail : SGRStyleSurface
- (void)placeRail:(CGRect)box;
- (void)placeTransportAt:(CGPoint)center spacing:(CGFloat)spacing;
@end

@implementation SGRStyleRail {
    UIView *_track, *_fill;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:.25];
    _track.clipsToBounds = YES;
    _track.userInteractionEnabled = NO;
    _fill = [UIView new];
    _fill.backgroundColor = UIColor.whiteColor;
    [_track addSubview:_fill];
    [self.seek addSubview:_track];
    for (UIButton *button in @[self.previous, self.play, self.next]) {
        [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:31 weight:UIFontWeightBold]
                                forImageInState:UIControlStateNormal];
    }
    return self;
}
- (CGFloat)railThickness { return 6; }
- (void)placeRail:(CGRect)box {
    self.seek.frame = box;
    CGFloat width = box.size.width;
    CGFloat thickness = [self railThickness];
    _track.frame = CGRectMake(0, (box.size.height - thickness) / 2, width, thickness);
    _track.layer.cornerRadius = _fill.layer.cornerRadius = thickness / 2;
    [self updateProgress];
}
- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat half = _track.bounds.size.width * .5;
    _fill.bounds = _track.bounds;
    _fill.center = CGPointMake([self progressForLayer:_fill.layer key:@"position.x" start:-half end:half],
                               CGRectGetMidY(_track.bounds));
    [CATransaction commit];
}
- (void)placeTransportAt:(CGPoint)center spacing:(CGFloat)spacing {
    CGFloat side = MIN(68, spacing);
    for (UIButton *key in @[self.previous, self.play, self.next]) {
        CGFloat dx = key == self.play ? 0 : key == self.next ? spacing : -spacing;
        key.frame = CGRectMake(center.x + dx - side / 2, center.y - side / 2, side, side);
    }
}
@end

@interface SGRStyleDeck : SGRStyleRail
@end
@interface SGRStyleBed : SGRStyleDeck
- (void)setLyricRows:(NSArray<NSString *> *)rows current:(NSInteger)index animated:(BOOL)animated;
@end

@implementation SGRStyleDeck {
    CAGradientLayer *_fade;
    UIView *_strip;
    UIImageView *_thumbnail;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    BOOL bed = [self isKindOfClass:SGRStyleBed.class];
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    _fade.locations = @[@0, bed ? @.37 : @.67, @1];
    self.art.layer.mask = _fade;
    self.backgroundColor = bed ? UIColor.blackColor : SGRDeckGray(.083);
    if (bed) {
        _thumbnail = [UIImageView new];
        SGAlbumCoverMarkOwnedImageView(_thumbnail);
        _thumbnail.clipsToBounds = YES;
        _thumbnail.layer.cornerRadius = 6;
        [self insertSubview:_thumbnail aboveSubview:self.art];
        styleSmallKey(self.close, 14, .09);
    } else {
        _strip = [UIView new];
        _strip.userInteractionEnabled = NO;
        _strip.backgroundColor = [UIColor colorWithWhite:1 alpha:.055];
        [self insertSubview:_strip aboveSubview:self.art];
        styleSmallKey(self.heart, 15, .16);
        styleSmallKey(self.close, 13, .16);
        self.lyric.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
        self.lyric.textAlignment = NSTextAlignmentCenter;
        self.lyric.numberOfLines = 2;
    }
    CGFloat points = bed ? 22 : 39;
    for (UIButton *button in @[self.previous, self.play, self.next])
        [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:points weight:UIFontWeightBold]
                                  forImageInState:UIControlStateNormal];
    return self;
}

- (void)updateContent {
    [super updateContent];
    if (_thumbnail && _thumbnail.image != self.art.image) {
        _thumbnail.image = self.art.image;
        _thumbnail.contentMode = self.art.contentMode == UIViewContentModeCenter ? UIViewContentModeScaleAspectFit : self.art.contentMode;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat width = safe.size.width, height = safe.size.height;
    if (width < 180 || height < 220) return;
    BOOL bed = _thumbnail != nil;
    BOOL wide = width > height && width > 530;
    CGFloat pad = MIN(34, width * (bed ? .055 : .078));
    CGFloat left = CGRectGetMinX(safe) + pad, right = CGRectGetMaxX(safe) - pad;
    CGFloat top = CGRectGetMinY(safe), bottom = CGRectGetMaxY(safe);
    CGFloat x = wide ? CGRectGetMidX(safe) + pad : left;
    CGFloat w = right - x, mid = x + w / 2;
    CGFloat info = wide ? top + MAX(36, (height - 265) * .36)
                        : bed ? top + height * .254 : MIN(bottom - 224, self.bounds.size.height * .586);
    CGFloat artEnd = bed ? info + 175 : info + 49;
    self.art.frame = wide ? CGRectMake(0, 0, CGRectGetMidX(safe), self.bounds.size.height)
                          : CGRectMake(0, 0, self.bounds.size.width, MAX(1, artEnd));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = self.art.bounds;
    _fade.startPoint = wide ? CGPointMake(0, .5) : CGPointMake(.5, 0);
    _fade.endPoint = wide ? CGPointMake(1, .5) : CGPointMake(.5, 1);
    [CATransaction commit];
    self.styles.frame = styleHandleFrame(self);
    _thumbnail.frame = CGRectMake(x, info + 3, 42, 42);
    CGFloat text = x + (bed ? 53 : 0), span = MAX(0, right - text - (bed ? 46 : 86));
    self.title.frame = CGRectMake(text, info, span, 26);
    self.artist.frame = CGRectMake(text, info + 26, span, 21);
    self.heart.frame = CGRectMake(right - (bed ? 40 : 80), info + 2, 44, 44);
    self.close.frame = CGRectMake(right - 36, bed ? top + 3 : info + 2, 44, 44);
    CGFloat rail = info + (bed ? 90 : 74);
    [self placeRail:CGRectMake(x, rail - 22, w, 44)];
    CGFloat clocks = bed ? rail - 35 : rail + 11;
    self.elapsed.frame = CGRectMake(x, clocks, w / 2, 18);
    self.total.frame = CGRectMake(mid, clocks, w / 2, 18);
    CGFloat buttons = bed ? rail + 48 : (rail + bottom) * .5;
    [self placeTransportAt:CGPointMake(mid, buttons) spacing:MIN(116, w * (bed ? .225 : .33))];
    if (bed) {
        CGFloat start = buttons + MIN(69, height * .095);
        self.lyricsButton.frame = CGRectMake(x, start, w, MAX(0, bottom - start + 8));
    } else {
        _strip.frame = CGRectMake(wide ? x - pad : 0, bottom - 36,
            wide ? w + pad * 2 : self.bounds.size.width, 36 + self.margins.bottom);
        self.lyricsButton.frame = self.lyric.frame = CGRectMake(x, bottom - 44, w, 44);
    }
}
@end

@implementation SGRStyleBed {
    UIView *_lyricViewport, *_lines;
    UILabel *_departing, *_previousLine;
    NSArray<UILabel *> *_following;
    CGFloat _rise;
    BOOL _advance;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _lyricViewport = [UIView new];
    _lyricViewport.userInteractionEnabled = NO;
    _lyricViewport.clipsToBounds = YES;
    [self insertSubview:_lyricViewport belowSubview:self.lyricsButton];
    _lines = [UIView new];
    [_lyricViewport addSubview:_lines];
    _departing = [UILabel new];
    _previousLine = [UILabel new];
    _following = @[self.nextLyric, [UILabel new], [UILabel new], [UILabel new]];
    for (UILabel *label in [@[_departing, _previousLine, self.lyric] arrayByAddingObjectsFromArray:_following]) {
        label.numberOfLines = 3;
        label.font = [UIFont systemFontOfSize:25 weight:UIFontWeightBold];
        label.textColor = UIColor.whiteColor;
        label.alpha = label == self.lyric ? 1 : .36;
        label.isAccessibilityElement = NO;
        [_lines addSubview:label];
    }
    return self;
}

- (CGFloat)railThickness { return 4; }

- (void)updateMotion {
    [super updateMotion];
    if (self.moving && !self.paused) return;
    _advance = NO;
    [_lines.layer removeAnimationForKey:@"bedside"];
    [_previousLine.layer removeAnimationForKey:@"light"];
    [self.lyric.layer removeAnimationForKey:@"light"];
}

- (void)setLyricRows:(NSArray<NSString *> *)rows current:(NSInteger)index animated:(BOOL)animated {
    _advance = animated && self.window && index > 0 && index < (NSInteger)rows.count;
    _rise = _advance ? CGRectGetMinY(self.lyric.frame) : 0;
    _departing.text = _rise > 0 ? _previousLine.text : nil;
    _previousLine.text = index > 0 && index < (NSInteger)rows.count ? rows[index - 1] : nil;
    for (NSInteger i = 0; i < (NSInteger)_following.count; i++) {
        NSInteger next = index + i + 1;
        _following[i].text = next >= 0 && next < (NSInteger)rows.count ? rows[next] : nil;
    }
    self.lyricsButton.accessibilityValue = self.lyric.text;
    if (!_advance) [_lines.layer removeAnimationForKey:@"bedside"];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _lyricViewport.frame = self.lyricsButton.frame;
    _lines.frame = _lyricViewport.bounds;
    CGFloat w = _lyricViewport.bounds.size.width;
    if (w <= 0) return;
    CGFloat y = 0;
    _departing.frame = CGRectMake(0, -_rise, w, MAX(0, _rise - 13));
    for (UILabel *line in [@[_previousLine, self.lyric] arrayByAddingObjectsFromArray:_following]) {
        CGFloat height = line.text.length ? ceil([line sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height) : 0;
        line.frame = CGRectMake(0, y, w, height);
        if (height) y += height + 13;
    }
    if (!_advance) return;
    _advance = NO;
    // The outgoing line lives above the clipped window for just this sweep.
    // A word highlight changes a single label without relaying out this stack.
    CABasicAnimation *lift = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    lift.additive = YES;
    lift.duration = .38;
    lift.fromValue = @(_rise);
    lift.toValue = @0;
    lift.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.22 :.73 :.24 :1];
    [_lines.layer addAnimation:lift forKey:@"bedside"];
    for (UILabel *line in @[_previousLine, self.lyric]) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.duration = .27;
        fade.fromValue = line == self.lyric ? @.36 : @1;
        fade.toValue = @(line.alpha);
        [line.layer addAnimation:fade forKey:@"light"];
    }
}
@end

// A landscape sleeve that also works on Spotify's portrait-only phone window.
// The controller turns this view as a unit, including touch and VoiceOver frames.
@interface SGRStyleWide : SGRStyleRail
@end
@implementation SGRStyleWide {
    CAGradientLayer *_shade;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _shade = [CAGradientLayer layer];
    _shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:.78].CGColor, (id)[UIColor colorWithWhite:0 alpha:.24].CGColor,
                      (id)[UIColor colorWithWhite:0 alpha:.74].CGColor];
    [self.layer insertSublayer:_shade above:self.art.layer];
    styleSmallKey(self.heart, 15, .14);
    styleSmallKey(self.close, 13, .14);
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.art.frame = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shade.frame = self.bounds;
    [CATransaction commit];
    CGRect safe = CGRectInset(UIEdgeInsetsInsetRect(self.bounds, self.margins), 18, 10);
    CGFloat x = CGRectGetMinX(safe), right = CGRectGetMaxX(safe), top = CGRectGetMinY(safe);
    CGFloat width = safe.size.width, mid = CGRectGetMidX(safe), bottom = CGRectGetMaxY(safe);
    self.close.frame = CGRectMake(right - 44, top, 44, 44);
    self.styles.frame = styleHandleFrame(self);
    self.heart.frame = CGRectMake(right - 94, top, 44, 44);
    self.title.frame = CGRectMake(x, top, MAX(0, width - 156), 27);
    self.artist.frame = CGRectMake(x, top + 28, MAX(0, width - 156), 21);
    self.lyricsButton.frame = CGRectMake(x, top, MAX(0, width - 156), 49);
    [self placeTransportAt:CGPointMake(mid, CGRectGetMidY(safe)) spacing:MIN(116, width * .17)];
    self.elapsed.frame = CGRectMake(x, bottom - 44, 48, 44);
    self.total.frame = CGRectMake(right - 48, bottom - 44, 48, 44);
    [self placeRail:CGRectMake(x + 56, bottom - 44, MAX(0, width - 112), 44)];
}
@end

// The split between the two clocks IS the playhead. The thumb follows a
// vertical drag on the face without moving the surrounding controls.
@interface SGRStyleTimeline : SGRStyleSurface
@end
@implementation SGRStyleTimeline {
    UIView *_tint;
    CGFloat _start, _range;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:.33 green:.29 blue:.27 alpha:1];
    _tint = [UIView new];
    _tint.backgroundColor = [UIColor colorWithRed:1 green:.95 blue:.9 alpha:.245];
    _tint.userInteractionEnabled = NO;
    [self insertSubview:_tint atIndex:0];
    self.total.textAlignment = NSTextAlignmentLeft;
    self.art.layer.cornerRadius = 15;
    self.title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    for (UIButton *key in @[self.previous, self.play, self.next]) styleSmallKey(key, 13, .18);
    styleSmallKey(self.close, 13, .10);
    styleSmallKey(self.heart, 14, .10);
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height;
    CGFloat pad = MIN(36, w * .056), x = CGRectGetMinX(safe) + pad;
    CGFloat top = CGRectGetMinY(safe) + 21, right = CGRectGetMaxX(safe) - pad;
    CGFloat mid = CGRectGetMidX(safe), bottom = CGRectGetMaxY(safe);
    self.art.frame = CGRectMake(x, top, 57, 57);
    self.title.frame = CGRectMake(x + 69, top + 6, MAX(0, right - x - 150), 24);
    self.artist.frame = CGRectMake(x + 69, top + 29, MAX(0, right - x - 150), 20);
    self.lyricsButton.frame = CGRectMake(x, top, MAX(0, right - x - 85), 57);
    self.styles.frame = styleHandleFrame(self);
    self.close.frame = CGRectMake(right - 38, top + 6, 44, 44);
    self.heart.frame = CGRectMake(right - 82, top + 6, 44, 44);
    NSInteger i = 0;
    for (UIButton *button in @[self.previous, self.play, self.next])
        button.frame = CGRectMake(mid + (i++ - 1) * 44 - 22, bottom - 44, 44, 44);
    CGFloat size = MIN(107, MIN(w * .196, h * .112));
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightBold];
    CGFloat row = ceil(size * .98);
    self.elapsed.frame = self.total.frame = CGRectMake(x, 0, w - 2 * pad, row);
    _start = top + 64 + row;
    _range = MAX(1, bottom - 55 - row - _start);
    self.seek.frame = CGRectMake(x, top + 60, w - pad * 2, MAX(1, bottom - top - 110));
    [self updateProgress];
}
- (CGFloat)fractionAtPoint:(CGPoint)point {
    return _range > 0 ? MIN(1, MAX(0, (point.y - _start) / _range)) : NAN;
}
- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _tint.bounds = self.bounds;
    CGFloat edge = _start - CGRectGetMidY(self.bounds);
    _tint.center = CGPointMake(CGRectGetMidX(self.bounds),
        [self progressForLayer:_tint.layer key:@"position.y" start:edge end:edge + _range]);
    CGFloat half = CGRectGetHeight(self.elapsed.bounds) / 2;
    CGFloat upper = _start - half, lower = _start + half;
    self.elapsed.center = CGPointMake(self.elapsed.center.x,
        [self progressForLayer:self.elapsed.layer key:@"position.y" start:upper end:upper + _range]);
    self.total.center = CGPointMake(self.total.center.x,
        [self progressForLayer:self.total.layer key:@"position.y" start:lower end:lower + _range]);
    [CATransaction commit];
}
@end

@interface SGRStyleReading : SGRStyleRail
@property (nonatomic, readonly) UIView *stage;
@property (nonatomic, readonly) UIView *upNext;
@property (nonatomic, readonly) UIImageView *nextCover;
@property (nonatomic, readonly) UILabel *nextCaption, *nextTitle;
@property (nonatomic, strong) NSURL *nextURL;
@property (nonatomic, strong) NSProgress *coverLoad;
@end

@implementation SGRStyleReading
- (void)dealloc { [_coverLoad cancel]; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:.076 green:.08 blue:.09 alpha:1];
    self.art.layer.cornerRadius = 11;
    self.title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    styleSmallKey(self.heart, 16, .17);
    styleSmallKey(self.close, 13, .17);
    for (UIButton *key in @[self.play, self.previous, self.next])
        [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:38 weight:UIFontWeightBold]
                                  forImageInState:UIControlStateNormal];
    self.lyric.font = [UIFont systemFontOfSize:33 weight:UIFontWeightBold];
    self.styles.hidden = YES;
    [self.close setImage:[UIImage systemImageNamed:@"chevron.up"] forState:UIControlStateNormal];
    _stage = [UIView new];
    _stage.clipsToBounds = YES;
    [self insertSubview:_stage belowSubview:self.heart];
    _upNext = [UIView new];
    _upNext.backgroundColor = [UIColor colorWithWhite:1 alpha:.035];
    _upNext.layer.cornerRadius = 20;
    _upNext.layer.cornerCurve = kCACornerCurveContinuous;
    _upNext.layer.borderWidth = .5;
    _upNext.layer.borderColor = [UIColor colorWithWhite:1 alpha:.105].CGColor;
    _nextCover = [UIImageView new];
    SGAlbumCoverMarkOwnedImageView(_nextCover);
    _nextCover.contentMode = UIViewContentModeScaleAspectFill;
    _nextCover.clipsToBounds = YES;
    _nextCover.layer.cornerRadius = 7;
    _nextCaption = styleText(12, UIFontWeightMedium, .54);
    _nextCaption.text = SGL(@"settings.player.queue.up_next", @"Up Next");
    _nextTitle = styleText(14, UIFontWeightSemibold, .85);
    for (UIView *part in @[_nextCover, _nextCaption, _nextTitle]) [_upNext addSubview:part];
    [self addSubview:_upNext];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height, pad = MIN(36, w * .088);
    CGFloat x = CGRectGetMinX(safe) + pad, top = CGRectGetMinY(safe) + 26, right = CGRectGetMaxX(safe) - pad;
    CGFloat bottom = CGRectGetMaxY(safe), mid = CGRectGetMidX(safe);
    self.styles.frame = styleHandleFrame(self);
    CGFloat side = MIN(57, h * .105);
    self.art.frame = CGRectMake(x, top, side, side);
    CGFloat name = x + side + 17;
    self.title.frame = CGRectMake(name, top + side / 2 - 24, MAX(0, right - name), 25);
    self.artist.frame = CGRectMake(name, top + side / 2 + 4, MAX(0, right - name), 21);
    _upNext.frame = CGRectMake(mid - (w - 32) / 2, bottom - 46, w - 32, 46);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat span = CGRectGetWidth(_upNext.bounds);
    CGFloat inset = _nextCover.image ? 49 : 14;
    _nextCover.frame = CGRectMake(rtl ? span - 40 : 13, 9, 27, 27);
    _nextCaption.frame = CGRectMake(rtl ? 14 : inset, 5, MAX(0, span - inset - 14), 15);
    _nextTitle.frame = CGRectMake(rtl ? 14 : inset, 20, MAX(0, span - inset - 14), 19);
    CGFloat buttons = bottom - (_upNext.hidden ? 52 : MIN(108, h * .18));
    CGFloat rail = buttons - MIN(102, h * .145);
    [self placeTransportAt:CGPointMake(mid, buttons) spacing:MIN(118, (right - x) * .30)];
    [self placeRail:CGRectMake(x, rail - 22, right - x, 44)];
    self.elapsed.frame = CGRectMake(x, rail + 11, mid - x, 18);
    self.total.frame = CGRectMake(mid, rail + 11, right - mid, 18);
    self.heart.frame = CGRectMake(right - 37, rail - 58, 44, 44);
    self.close.frame = CGRectMake(right - 37, rail - 102, 44, 44);
    CGFloat start = top + side + 10;
    _stage.frame = CGRectMake(CGRectGetMinX(safe), start, w, MAX(0, CGRectGetMinY(self.close.frame) - start - 4));
    CGFloat row = MIN(115, _stage.bounds.size.height * .64);
    CGFloat next = MIN(55, MAX(0, _stage.bounds.size.height - row - 5));
    CGFloat y = CGRectGetMidY(_stage.frame) - (row + next + 5) * .5;
    self.lyric.frame = CGRectMake(x, y, MAX(0, right - x), row);
    self.nextLyric.frame = CGRectMake(x, y + row + 5, MAX(0, right - x), next);
}
@end
