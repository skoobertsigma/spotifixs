// Flagship, Bedside, Cinema and the expanded lyrics page share a straight scrubber.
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
    // The trailing edge is the playhead itself.
    _fill.layer.anchorPoint = CGPointMake(1, 0);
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
    CGFloat thickness = [self railThickness];
    if (CGRectEqualToRect(self.seek.frame, box) && _track.bounds.size.height == thickness) return;
    self.seek.frame = box;
    CGFloat width = box.size.width;
    _track.frame = CGRectMake(0, (box.size.height - thickness) / 2, width, thickness);
    _track.layer.cornerRadius = _fill.layer.cornerRadius = thickness / 2;
    _fill.bounds = _track.bounds;
    [self updateProgress];
}
- (void)updateProgress {
    [super updateProgress];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *layer = _fill.layer;
    layer.position = CGPointMake([self progressForLayer:layer key:@"position.x" start:0 end:_track.bounds.size.width], 0);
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

// The fade belongs to the image so it can travel with the cover when
// expanding lyrics. Drawing over the image avoids a full-size mask.
@interface SGRStyleSleeve : SGRStyleRail
@property (nonatomic, readonly) CAGradientLayer *fade;
- (void)placeSleeve:(CGRect)frame horizontal:(BOOL)horizontal;
@end
@implementation SGRStyleSleeve
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _fade = [CAGradientLayer layer];
    [self.art.layer addSublayer:_fade];
    return self;
}
- (void)placeSleeve:(CGRect)frame horizontal:(BOOL)horizontal {
    self.art.frame = frame;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = self.art.bounds;
    _fade.startPoint = horizontal ? CGPointMake(0, .5) : CGPointMake(.5, 0);
    _fade.endPoint = horizontal ? CGPointMake(1, .5) : CGPointMake(.5, 1);
    [CATransaction commit];
}
@end

@interface SGRStyleDeck : SGRStyleSleeve
@end
@interface SGRStyleBed : SGRStyleDeck
- (void)setLyricRows:(NSArray<NSString *> *)rows current:(NSInteger)index animated:(BOOL)animated;
@end

@implementation SGRStyleDeck {
    UIView *_strip;
    UIImageView *_thumbnail;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    BOOL bed = [self isKindOfClass:SGRStyleBed.class];
    UIColor *field = bed ? UIColor.blackColor : SGRDeckGray(.083);
    self.backgroundColor = field;
    // Keep both the grabber and the metadata readable over a white cover.
    self.fade.colors = @[(id)[field colorWithAlphaComponent:.58].CGColor,
                         (id)[field colorWithAlphaComponent:0].CGColor,
                         (id)[field colorWithAlphaComponent:.78].CGColor, (id)field.CGColor];
    self.fade.locations = bed ? @[@0, @.20, @.42, @1] : @[@0, @.55, @.86, @1];
    if (bed) {
        _thumbnail = [UIImageView new];
        SGAlbumCoverMarkOwnedImageView(_thumbnail);
        _thumbnail.clipsToBounds = YES;
        _thumbnail.layer.cornerRadius = 6;
        [self insertSubview:_thumbnail aboveSubview:self.art];
    } else {
        _strip = [UIView new];
        _strip.userInteractionEnabled = NO;
        _strip.backgroundColor = [UIColor colorWithWhite:1 alpha:.055];
        [self insertSubview:_strip aboveSubview:self.art];
        styleSmallKey(self.heart, 17, .16);
        self.lyric.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
        self.lyric.textAlignment = NSTextAlignmentCenter;
        self.lyric.numberOfLines = 2;
        self.lyric.isAccessibilityElement = NO;
        self.nextLyric.hidden = YES;
    }
    CGFloat points = bed ? 22 : 39;
    for (UIButton *button in @[self.previous, self.play, self.next])
        [button setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:points weight:UIFontWeightBold]
                                  forImageInState:UIControlStateNormal];
    return self;
}

- (void)updateContent {
    // Titles, controls and the rail have fixed slots. Changes to the song
    // and its words update only their contents, never the entire deck.
    self.lyricsButton.accessibilityValue = self.lyric.text;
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
    BOOL wide = width > height && width >= 440;
    CGFloat pad = wide ? MIN(26, width * .036) : MIN(34, width * (bed ? .055 : .078));
    CGFloat left = CGRectGetMinX(safe) + pad, right = CGRectGetMaxX(safe) - pad;
    CGFloat top = CGRectGetMinY(safe), bottom = CGRectGetMaxY(safe);
    self.styles.frame = styleHandleFrame(self);

    // In a short window Bedside keeps the song and transport on the left
    // and gives the entire right column to the scrolling lyrics.
    CGFloat seam = CGRectGetMidX(safe);
    CGFloat x = wide && !bed ? seam + pad : left;
    CGFloat w = (wide && bed ? seam - pad : right) - x, mid = x + w / 2;
    CGFloat info = bed ? (wide ? bottom - 190 : top + height * .254)
                       : wide ? MAX(CGRectGetMaxY(self.styles.frame) + 4, top + (height - 220) / 2)
                              : MIN(bottom - 232, self.bounds.size.height * .586);
    CGFloat artEnd = bed ? info + 175 : info + 49;
    CGRect sleeve = wide ? CGRectMake(0, 0, seam, self.bounds.size.height)
                         : CGRectMake(0, 0, self.bounds.size.width, MAX(1, artEnd));
    [self placeSleeve:sleeve horizontal:wide && !bed];
    _thumbnail.frame = CGRectMake(x, info + 3, 42, 42);
    CGFloat text = x + (bed ? 53 : 0), span = MAX(0, x + w - text - 46);
    self.title.frame = CGRectMake(text, info, span, 26);
    self.artist.frame = CGRectMake(text, info + 26, span, 21);
    self.heart.frame = CGRectMake(x + w - 40, info + 2, 44, 44);
    self.close.frame = CGRectMake(left, top + 4, 44, 44);
    CGFloat rail = info + (bed ? 90 : 74);
    [self placeRail:CGRectMake(x, rail - 22, w, 44)];
    CGFloat clocks = bed ? rail - 35 : rail + 11;
    self.elapsed.frame = CGRectMake(x, clocks, w / 2, 18);
    self.total.frame = CGRectMake(mid, clocks, w / 2, 18);
    CGFloat buttons = bed ? rail + 58 : MIN((rail + bottom) * .5, bottom - 80);
    [self placeTransportAt:CGPointMake(mid, buttons) spacing:MAX(44, MIN(116, w * (bed ? .225 : .33)))];
    if (bed) {
        CGFloat start = wide ? MAX(CGRectGetMaxY(self.styles.frame), CGRectGetMaxY(self.close.frame)) + 8
                             : buttons + MAX(36, MIN(59, height * .095 - 10));
        self.lyricsButton.frame = CGRectMake(wide ? seam + pad : x, start, w, MAX(0, bottom - start));
    } else {
        _strip.frame = CGRectMake(wide ? seam : 0, bottom - 44, wide ? w + pad * 2 : self.bounds.size.width,
                                  44 + self.margins.bottom);
        self.lyricsButton.frame = self.lyric.frame = CGRectMake(x, bottom - 44, w, 44);
    }
}
@end

@implementation SGRStyleBed {
    UIView *_lyricViewport, *_lines;
    UILabel *_departing, *_previousLine;
    NSArray<UILabel *> *_rows;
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
    _rows = @[_previousLine, self.lyric, self.nextLyric, [UILabel new], [UILabel new], [UILabel new]];
    for (UILabel *label in [_rows arrayByAddingObject:_departing]) {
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
    [_lines.layer removeAnimationForKey:@"bedside"];
    [_previousLine.layer removeAnimationForKey:@"light"];
    [self.lyric.layer removeAnimationForKey:@"light"];
}

- (void)setLyricRows:(NSArray<NSString *> *)rows current:(NSInteger)index animated:(BOOL)animated {
    BOOL advance = animated && self.window && index > 0 && index < (NSInteger)rows.count;
    CGFloat rise = advance ? CGRectGetMinY(self.lyric.frame) : 0;
    _departing.text = rise > 0 ? _previousLine.text : nil;
    for (NSInteger i = 0; i < (NSInteger)_rows.count; i++) {
        if (i == 1) continue; // Keep the timing attributes on the current line.
        NSInteger source = index + i - 1;
        _rows[i].text = source >= 0 && source < (NSInteger)rows.count ? rows[source] : nil;
    }
    self.lyricsButton.accessibilityValue = self.lyric.text;
    [self layoutRowsRising:rise];
    if (!advance) {
        [_lines.layer removeAnimationForKey:@"bedside"];
        [_previousLine.layer removeAnimationForKey:@"light"];
        [self.lyric.layer removeAnimationForKey:@"light"];
        return;
    }
    // Advance the text layer alone. Layout the deck only when its geometry
    // changes, keeping the playhead sweep untouched on every lyric change.
    CABasicAnimation *lift = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    lift.additive = YES;
    lift.duration = .38;
    lift.fromValue = @(rise);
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

- (void)layoutRowsRising:(CGFloat)rise {
    CGFloat w = _lyricViewport.bounds.size.width;
    if (w <= 0) return;
    CGFloat y = 0;
    _departing.frame = CGRectMake(0, -rise, w, MAX(0, rise - 13));
    for (UILabel *line in _rows) {
        CGFloat height = line.text.length ? ceil([line sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height) : 0;
        line.frame = CGRectMake(0, y, w, height);
        if (height) y += height + 13;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGRectEqualToRect(_lyricViewport.frame, self.lyricsButton.frame)) return;
    _lyricViewport.frame = self.lyricsButton.frame;
    _lines.frame = _lyricViewport.bounds;
    [self layoutRowsRising:0];
}
@end

// Cinema bleeds the sleeve into the controls. The fade follows the long
// axis of the window while text, gestures and accessibility stay upright.
@interface SGRStyleWide : SGRStyleSleeve
@end
@implementation SGRStyleWide
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    UIColor *field = [UIColor colorWithRed:.025 green:.025 blue:.035 alpha:1];
    self.backgroundColor = field;
    self.fade.colors = @[(id)[field colorWithAlphaComponent:.68].CGColor,
                         (id)[field colorWithAlphaComponent:0].CGColor,
                         (id)[field colorWithAlphaComponent:0].CGColor,
                         (id)[field colorWithAlphaComponent:.82].CGColor, (id)field.CGColor];
    self.fade.locations = @[@0, @.29, @.52, @.81, @1];
    self.title.font = [UIFont systemFontOfSize:32 weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
    self.title.textAlignment = self.artist.textAlignment = NSTextAlignmentCenter;
    self.heart.backgroundColor = self.close.backgroundColor;
    self.heart.layer.cornerRadius = 22;
    self.play.backgroundColor = [UIColor colorWithWhite:1 alpha:.15];
    self.play.layer.borderWidth = .5;
    self.play.layer.borderColor = [UIColor colorWithWhite:1 alpha:.20].CGColor;
    for (UIButton *key in @[self.previous, self.next])
        [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightBold]
                             forImageInState:UIControlStateNormal];
    return self;
}
- (CGFloat)railThickness { return 4; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat width = safe.size.width, height = safe.size.height;
    if (width < 180 || height < 220) return;
    BOOL wide = width > height && width >= 440;
    CGFloat pad = MIN(38, round(width * .078));
    CGFloat inset = MIN(26, round(width * .055));
    CGFloat top = CGRectGetMinY(safe) + 4, bottom = CGRectGetMaxY(safe);
    self.styles.frame = styleHandleFrame(self);
    self.close.frame = CGRectMake(CGRectGetMinX(safe) + inset, top, 44, 44);
    self.heart.frame = CGRectMake(CGRectGetMaxX(safe) - inset - 44, top, 44, 44);

    // Anchor a single playback group below the artwork in portrait, or
    // center it in the free space to the right of the image in landscape.
    CGFloat x = wide ? CGRectGetMidX(safe) + pad / 2 : CGRectGetMinX(safe) + pad;
    CGFloat span = CGRectGetMaxX(safe) - pad - x, mid = x + span / 2;
    CGFloat group = MIN(260, MAX(190, height * .34));
    CGFloat end = wide ? (CGRectGetMaxY(self.heart.frame) + bottom + group) / 2
                       : bottom - MIN(74, height * .08);
    CGFloat info = end - group, rail = info + group * .46;
    CGRect sleeve = self.bounds;
    if (wide) sleeve.size.width = x + width * .105;
    else sleeve.size.height = info + 90;
    [self placeSleeve:sleeve horizontal:wide];

    self.title.frame = CGRectMake(x, info, span, 39);
    self.artist.frame = CGRectMake(x, info + 40, span, 23);
    self.lyricsButton.frame = CGRectMake(x, info, span, 63);
    [self placeRail:CGRectMake(x, rail - 22, span, 44)];
    self.elapsed.frame = CGRectMake(x, rail + 9, span / 2, 18);
    self.total.frame = CGRectMake(mid, rail + 9, span / 2, 18);
    [self placeTransportAt:CGPointMake(mid, end - 34) spacing:MIN(112, span * .32)];
    self.play.layer.cornerRadius = self.play.bounds.size.height / 2;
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
    // Preblend the warm tint with the solid field. Both clocks ride the
    // moving edge, so one layer sweep keeps the three elements in lockstep.
    _tint.backgroundColor = [UIColor colorWithRed:.494 green:.452 blue:.424 alpha:1];
    _tint.userInteractionEnabled = NO;
    _tint.layer.anchorPoint = CGPointMake(0, 1);
    [self insertSubview:_tint atIndex:0];
    [_tint addSubview:self.elapsed];
    [_tint addSubview:self.total];
    self.total.textAlignment = NSTextAlignmentLeft;
    self.art.layer.cornerRadius = 15;
    self.title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightBold];
    self.artist.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    for (UIButton *key in @[self.previous, self.play, self.next]) styleSmallKey(key, 16, key == self.play ? .28 : .14);
    styleSmallKey(self.close, 14, .14);
    styleSmallKey(self.heart, 16, .14);
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height;
    CGFloat pad = MIN(36, w * .056), x = CGRectGetMinX(safe) + pad;
    self.styles.frame = styleHandleFrame(self);
    CGFloat right = CGRectGetMaxX(safe) - pad;
    CGFloat mid = CGRectGetMidX(safe), bottom = CGRectGetMaxY(safe);
    CGFloat actions = CGRectGetMinY(safe) + 4;
    self.close.frame = CGRectMake(x - 6, actions, 44, 44);
    self.heart.frame = CGRectMake(right - 38, actions, 44, 44);
    CGFloat top = CGRectGetMaxY(self.close.frame) + 12;
    self.art.frame = CGRectMake(x, top, 57, 57);
    self.title.frame = CGRectMake(x + 69, top + 6, MAX(0, right - x - 69), 24);
    self.artist.frame = CGRectMake(x + 69, top + 30, MAX(0, right - x - 69), 20);
    self.lyricsButton.frame = CGRectMake(x, top, right - x, 57);
    NSInteger i = 0;
    CGFloat spacing = MAX(44, MIN(80, w * .21));
    for (UIButton *button in @[self.previous, self.play, self.next])
        button.frame = CGRectMake(mid + (i++ - 1) * spacing - 22, bottom - 44, 44, 44);
    CGFloat size = MIN(107, MIN(w * .196, h * .112));
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightBold];
    CGFloat row = ceil(self.elapsed.font.lineHeight);
    _tint.bounds = self.bounds;
    CGFloat edge = CGRectGetMaxY(_tint.bounds);
    self.elapsed.frame = CGRectMake(x, edge - row, w - 2 * pad, row);
    self.total.frame = CGRectMake(x, edge, w - 2 * pad, row);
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
    CALayer *layer = _tint.layer;
    layer.position = CGPointMake(0, [self progressForLayer:layer key:@"position.y" start:_start end:_start + _range]);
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
    self.lyricsButton.hidden = YES;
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
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w < 180 || h < 220) return;
    BOOL wide = w > h && w >= 440;
    CGFloat pad = wide ? MIN(26, w * .036) : MIN(36, w * .088);
    CGFloat x = CGRectGetMinX(safe) + pad, right = CGRectGetMaxX(safe) - pad;
    CGFloat bottom = CGRectGetMaxY(safe), mid = CGRectGetMidX(safe);
    self.styles.frame = styleHandleFrame(self);
    CGFloat top = CGRectGetMaxY(self.styles.frame) + 4, side = wide ? 46 : MIN(57, w * .14);
    CGFloat gutter = wide ? pad : MIN(28, w * .056);
    self.art.frame = CGRectMake(CGRectGetMinX(safe) + gutter, top, side, side);
    CGFloat name = CGRectGetMaxX(self.art.frame) + 12;
    CGFloat actions = CGRectGetMaxX(safe) - gutter - 88;
    self.heart.frame = CGRectMake(actions, top + side / 2 - 22, 44, 44);
    self.close.frame = CGRectMake(actions + 44, top + side / 2 - 22, 44, 44);
    CGFloat titleWidth = MAX(0, actions - name - 6);
    self.title.frame = CGRectMake(name, top + side / 2 - 24, titleWidth, 25);
    self.artist.frame = CGRectMake(name, top + side / 2 + 4, titleWidth, 21);

    // A short screen cannot stack the queue, player and lyrics.
    // Keep the controls and queue together, giving lyrics their own column.
    CGFloat end = wide ? mid - pad / 2 : right;
    CGFloat center = (x + end) / 2;
    _upNext.frame = wide ? CGRectMake(x, bottom - 46, end - x, 46)
                         : CGRectMake(mid - (w - 32) / 2, bottom - 46, w - 32, 46);
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat span = CGRectGetWidth(_upNext.bounds);
    CGFloat inset = _nextCover.image ? 49 : 14;
    _nextCover.frame = CGRectMake(rtl ? span - 40 : 13, 9, 27, 27);
    _nextCaption.frame = CGRectMake(rtl ? 14 : inset, 5, MAX(0, span - inset - 14), 15);
    _nextTitle.frame = CGRectMake(rtl ? 14 : inset, 20, MAX(0, span - inset - 14), 19);
    CGFloat start = top + side + 10;
    CGFloat buttons = bottom - (_upNext.hidden ? 52 : MIN(108, h * .18));
    CGFloat rail = buttons - MIN(102, h * .145);
    if (wide) {
        _stage.frame = CGRectMake(mid + pad / 2, start, CGRectGetMaxX(safe) - mid - pad / 2, MAX(0, bottom - start));
        CGFloat foot = _upNext.hidden ? bottom : CGRectGetMinY(_upNext.frame);
        buttons = foot - 36;
        rail = start + 22 + MAX(0, buttons - 66 - start - 22) / 2;
    } else {
        _stage.frame = CGRectMake(CGRectGetMinX(safe), start, w, MAX(0, rail - 26 - start));
    }
    [self placeTransportAt:CGPointMake(center, buttons) spacing:MIN(118, (end - x) * .30)];
    [self placeRail:CGRectMake(x, rail - 22, end - x, 44)];
    self.elapsed.frame = CGRectMake(x, rail + 11, center - x, 18);
    self.total.frame = CGRectMake(center, rail + 11, end - center, 18);
    CGFloat row = MIN(115, _stage.bounds.size.height * .64);
    CGFloat next = MIN(55, MAX(0, _stage.bounds.size.height - row - 5));
    CGFloat y = CGRectGetMidY(_stage.frame) - (row + next + 5) * .5;
    CGFloat lyricX = wide ? CGRectGetMinX(_stage.frame) + pad / 2 : x;
    self.lyric.frame = CGRectMake(lyricX, y, MAX(0, right - lyricX), row);
    self.nextLyric.frame = CGRectMake(lyricX, y + row + 5, MAX(0, right - lyricX), next);
}
@end
