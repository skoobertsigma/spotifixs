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
- (void)placeRail:(CGRect)box {
    self.seek.frame = box;
    CGFloat width = box.size.width;
    _track.frame = CGRectMake(0, box.size.height / 2 - 3, width, 6);
    _track.layer.cornerRadius = _fill.layer.cornerRadius = 3;
    [self updateProgress];
}
- (void)updateProgress {
    [super updateProgress];
    _fill.frame = CGRectMake(0, 0, _track.bounds.size.width * self.fraction, _track.bounds.size.height);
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
@end

@implementation SGRStyleDeck {
    CAGradientLayer *_fade;
    UIView *_strip;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    _fade.locations = @[@0, @.63, @1];
    self.art.layer.mask = _fade;
    _strip = [UIView new];
    _strip.userInteractionEnabled = NO;
    _strip.backgroundColor = [UIColor colorWithWhite:1 alpha:.06];
    [self insertSubview:_strip aboveSubview:self.art];
    self.heart.backgroundColor = [UIColor colorWithWhite:1 alpha:.12];
    self.heart.layer.cornerRadius = 22;
    self.backgroundColor = [UIColor colorWithWhite:.07 alpha:1];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat width = safe.size.width, height = safe.size.height;
    if (width < 180 || height < 220) return;
    BOOL bed = [self isKindOfClass:SGRStyleBed.class];
    BOOL wide = width > height && width > 530;
    CGFloat pad = MIN(32, width * .07);
    CGFloat left = CGRectGetMinX(safe) + pad, right = CGRectGetMaxX(safe) - pad;
    CGFloat top = CGRectGetMinY(safe), bottom = CGRectGetMaxY(safe);
    CGFloat x = wide ? CGRectGetMidX(safe) + pad : left;
    CGFloat w = right - x, mid = x + w / 2;
    CGFloat stripHeight = MIN(66, height * .115);
    CGFloat transport = MIN(108, MAX(62, height * .14));
    CGFloat info = wide ? top + MAX(50, (height - 265) * .36)
                        : bed ? top + height * .31 : bottom - stripHeight - transport - 137;
    CGFloat artEnd = bed ? info + 66 : info + 16;
    self.art.frame = wide ? CGRectMake(0, 0, CGRectGetMidX(safe), self.bounds.size.height)
                          : CGRectMake(0, 0, self.bounds.size.width, MAX(1, artEnd));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = self.art.bounds;
    _fade.startPoint = wide ? CGPointMake(0, .5) : CGPointMake(.5, 0);
    _fade.endPoint = wide ? CGPointMake(1, .5) : CGPointMake(.5, 1);
    [CATransaction commit];
    self.close.frame = CGRectMake(right - 44, top + 4, 44, 44);
    self.styles.frame = CGRectMake(left, top + 4, 44, 44);
    self.title.frame = CGRectMake(x, info, w - 50, 28);
    self.artist.frame = CGRectMake(x, info + 28, w - 50, 21);
    self.heart.frame = CGRectMake(right - 44, info + 2, 44, 44);
    CGFloat railY = info + 72;
    [self placeRail:CGRectMake(x, railY - 22, w, 44)];
    self.elapsed.frame = CGRectMake(x, railY + 8, w / 2, 18);
    self.total.frame = CGRectMake(mid, railY + 8, w / 2, 18);
    CGFloat buttons = railY + (wide ? 59 : bed ? 66 : 41 + transport / 2);
    [self placeTransportAt:CGPointMake(mid, buttons) spacing:MIN(112, w * .31)];
    if (bed) {
        _strip.hidden = YES;
        CGFloat start = buttons + 42, space = MAX(0, bottom - start);
        self.lyric.frame = CGRectMake(x, start, w, MIN(100, space * .54));
        self.nextLyric.frame = CGRectMake(x, CGRectGetMaxY(self.lyric.frame) + 3, w, MIN(64, MAX(0, space * .46 - 3)));
        self.lyricsButton.frame = CGRectMake(x, start, w, space);
    } else {
        _strip.frame = CGRectMake(wide ? x - pad : 0, bottom - stripHeight,
            wide ? w + pad * 2 : self.bounds.size.width, stripHeight + self.margins.bottom);
        self.lyric.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        self.lyric.textAlignment = NSTextAlignmentCenter;
        self.lyric.numberOfLines = 2;
        self.lyricsButton.frame = self.lyric.frame = CGRectMake(x, bottom - stripHeight, w, stripHeight);
    }
}
@end

@implementation SGRStyleBed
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
    for (UIButton *button in @[self.previous, self.play, self.next]) {
        button.backgroundColor = [UIColor colorWithWhite:0 alpha:.25];
        button.layer.cornerRadius = 34;
    }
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
    self.styles.frame = CGRectMake(right - 96, top, 44, 44);
    self.heart.frame = CGRectMake(right - 148, top, 44, 44);
    self.title.frame = CGRectMake(x, top, MAX(0, width - 156), 27);
    self.artist.frame = CGRectMake(x, top + 28, MAX(0, width - 156), 21);
    self.lyricsButton.frame = CGRectMake(x, top, MAX(0, width - 156), 49);
    [self placeTransportAt:CGPointMake(mid, CGRectGetMidY(safe)) spacing:MIN(146, width * .26)];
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
    self.backgroundColor = [UIColor colorWithRed:.29 green:.25 blue:.235 alpha:1];
    _tint = [UIView new];
    _tint.backgroundColor = [UIColor colorWithWhite:1 alpha:.19];
    _tint.userInteractionEnabled = NO;
    [self insertSubview:_tint atIndex:0];
    self.total.textAlignment = NSTextAlignmentLeft;
    self.art.layer.cornerRadius = 13;
    for (UIButton *key in @[self.previous, self.play, self.next, self.heart]) {
        key.backgroundColor = [UIColor colorWithWhite:1 alpha:.18];
        key.layer.cornerRadius = 22;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height;
    CGFloat pad = MIN(36, w * .056), x = CGRectGetMinX(safe) + pad;
    CGFloat top = CGRectGetMinY(safe) + 6, right = CGRectGetMaxX(safe) - pad;
    CGFloat mid = CGRectGetMidX(safe), bottom = CGRectGetMaxY(safe) - 10;
    self.art.frame = CGRectMake(x, top, 54, 54);
    self.title.frame = CGRectMake(x + 66, top + 4, MAX(0, right - x - 162), 24);
    self.artist.frame = CGRectMake(x + 66, top + 28, MAX(0, right - x - 162), 20);
    self.lyricsButton.frame = CGRectMake(x, top, MAX(0, right - x - 98), 54);
    self.styles.frame = CGRectMake(right - 92, top + 5, 44, 44);
    self.close.frame = CGRectMake(right - 44, top + 5, 44, 44);
    CGFloat spacing = MIN(62, w * .19);
    NSInteger i = 0;
    for (UIButton *button in @[self.previous, self.play, self.next, self.heart])
        button.frame = CGRectMake(mid + (i++ - 1.5) * spacing - 22, bottom - 44, 44, 44);
    CGFloat size = MIN(107, MIN(w * .196, h * .112));
    self.elapsed.font = self.total.font = [UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightBold];
    CGFloat row = ceil(self.elapsed.font.lineHeight);
    self.elapsed.frame = self.total.frame = CGRectMake(x, 0, w - 2 * pad, row);
    _start = top + 62 + row;
    _range = MAX(1, bottom - 55 - row - _start);
    self.seek.frame = CGRectMake(x, top + 60, w - pad * 2, MAX(1, bottom - top - 110));
    [self updateProgress];
}
- (CGFloat)fractionAtPoint:(CGPoint)point {
    return _range > 0 ? MIN(1, MAX(0, (point.y - _start) / _range)) : NAN;
}
- (void)updateProgress {
    [super updateProgress];
    CGFloat split = _start + self.fraction * _range;
    _tint.frame = CGRectMake(0, 0, self.bounds.size.width, split);
    CGFloat mid = CGRectGetMidX(self.elapsed.frame), half = CGRectGetHeight(self.elapsed.frame) / 2;
    self.elapsed.center = CGPointMake(mid, split - half);
    self.total.center = CGPointMake(mid, split + half);
}
@end

@interface SGRStyleReading : SGRStyleRail
@property (nonatomic, readonly) UIView *stage;
@property (nonatomic, readonly) UILabel *upNext;
@end

@implementation SGRStyleReading
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor colorWithRed:.076 green:.08 blue:.09 alpha:1];
    self.art.layer.cornerRadius = 11;
    self.lyric.font = [UIFont systemFontOfSize:33 weight:UIFontWeightBold];
    self.styles.hidden = YES;
    [self.close setImage:[UIImage systemImageNamed:@"chevron.up"] forState:UIControlStateNormal];
    _stage = [UIView new];
    _stage.clipsToBounds = YES;
    [self insertSubview:_stage belowSubview:self.heart];
    _upNext = styleText(14, UIFontWeightSemibold, .8);
    _upNext.textAlignment = NSTextAlignmentCenter;
    _upNext.backgroundColor = [UIColor colorWithWhite:1 alpha:.065];
    _upNext.layer.cornerRadius = 16;
    _upNext.clipsToBounds = YES;
    [self addSubview:_upNext];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.margins);
    CGFloat w = safe.size.width, h = safe.size.height, pad = MIN(32, w * .068);
    CGFloat x = CGRectGetMinX(safe) + pad, top = CGRectGetMinY(safe) + 8, right = CGRectGetMaxX(safe) - pad;
    CGFloat bottom = CGRectGetMaxY(safe), mid = CGRectGetMidX(safe);
    CGFloat side = MIN(64, h * .105);
    self.art.frame = CGRectMake(x, top, side, side);
    CGFloat name = x + side + 14;
    self.title.frame = CGRectMake(name, top + side / 2 - 24, MAX(0, right - name - 50), 27);
    self.artist.frame = CGRectMake(name, top + side / 2 + 4, MAX(0, right - name - 50), 21);
    self.close.frame = CGRectMake(right - 44, top + (side - 44) / 2, 44, 44);
    _upNext.frame = CGRectMake(x, bottom - 42, right - x, 42);
    CGFloat buttons = bottom - (_upNext.hidden ? 40 : 92), rail = buttons - 78;
    [self placeTransportAt:CGPointMake(mid, buttons) spacing:MIN(118, (right - x) * .31)];
    [self placeRail:CGRectMake(x, rail - 22, right - x, 44)];
    self.elapsed.frame = CGRectMake(x, rail + 8, mid - x, 18);
    self.total.frame = CGRectMake(mid, rail + 8, right - mid, 18);
    self.heart.frame = CGRectMake(right - 44, rail - 72, 44, 44);
    CGFloat start = top + side + 9;
    _stage.frame = CGRectMake(0, start, w, MAX(0, rail - start - 24));
    CGFloat center = CGRectGetMidY(_stage.frame);
    self.lyric.frame = CGRectMake(x, center - 78, MAX(0, right - x - 46), 115);
    self.nextLyric.frame = CGRectMake(x, center + 42, MAX(0, right - x - 46), 55);
}
@end
