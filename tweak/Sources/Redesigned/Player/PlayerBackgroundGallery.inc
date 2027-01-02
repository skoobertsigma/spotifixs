// Each card owns its background and a snapshot of the player. None of the live editor's
// artwork fetches, marquee labels, playback observers or singleton previews travel with it.
@interface SGRBackgroundSample : UIView
@property (nonatomic) SGRPlayerBackgroundKind kind;
@property (nonatomic) SGRFluidRenderer renderer;
@property (nonatomic, copy) NSString *style;
@property (nonatomic) BOOL fullScreenCover;
@end

@implementation SGRBackgroundSample {
    SGShownTrack *_track;
    UIImage *_cover;
    NSString *_identity;
    CGSize _laidOut;
    NSTimeInterval _position, _duration;
    BOOL _paused;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.backgroundColor = SGRNeutralField();
    _track = SGShownTrackNow();
    NSString *identity = nil, *owner = nil;
    _cover = SGRNowPlayingArtwork(&owner, &identity);
    if (!_cover || ![owner isEqual:_track.uri]) {
        static UIImage *placeholder;
        static UIColor *tint;
        static NSString *placeholderID;
        if (!placeholder || ![tint isEqual:SGGreen()]) {
            tint = SGGreen();
            placeholder = SGPlaceholderArtwork(tint);
            placeholderID = NSUUID.UUID.UUIDString;
        }
        _cover = placeholder;
        identity = placeholderID;
    }
    _identity = identity ?: NSUUID.UUID.UUIDString;
    SPTPlayerState *state = SGPlayerState();
    BOOL timed = _track.current && state.duration > 0;
    _duration = timed ? state.duration : 180;
    _position = timed ? MIN(_duration, MAX(0, state.position)) : 63;
    _paused = !timed || state.isPaused;
    return self;
}

- (void)placeBackground:(CGSize)size artworkArea:(CGRect)area {
    if (!SGRPlayerBackgroundFromArtwork(_kind)) {
        [self addSubview:SGRPlayerBackdropSample(_kind, size)];
    } else if (_kind == SGRPlayerBackgroundAnimated) {
        [self addSubview:SGRPlayerMotionSample(_track.uri, _cover, size, _fullScreenCover)];
    } else if (_kind == SGRPlayerBackgroundFluid || _kind == SGRPlayerBackgroundVisualiser) {
        BOOL visualiser = _kind == SGRPlayerBackgroundVisualiser;
        // Poster and Cut draw their own opaque backing while a line is present.
        BOOL opaque = visualiser && ([_style isEqual:SGRVisualiserPosterID] || [_style isEqual:SGRVisualiserCutID]);
        if (!opaque) [self addSubview:SGRFluidSample(_cover, size, _renderer)];
        if (visualiser) [self addSubview:SGRPlayerVisualiserSample(_style, size, area, _cover, _identity)];
    } else {
        BOOL colors = _kind == SGRPlayerBackgroundColours;
        UIImageView *field = [[UIImageView alloc] initWithFrame:self.bounds];
        SGAlbumCoverMarkOwnedImageView(field);
        [self addSubview:field];
        SGRPaletteRequest request = {.flow = colors, .backdropSize = colors ? CGSizeZero : size};
        __weak UIImageView *weakField = field;
        [SGRPalette paletteForImage:_cover request:request completion:^(SGRPalette *palette) {
            UIImageView *target = weakField;
            if (!target || !palette) return;
            target.backgroundColor = palette.fieldColor;
            if (colors && palette.flowColors.count == 5) {
                SGRFlowLayer *flow = [SGRFlowLayer layer]; // at rest by default, no timer
                flow.frame = target.bounds;
                [flow setColors:palette.flowColors animated:NO];
                [target.layer addSublayer:flow];
            } else target.image = palette.backdrop;
        }];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(_laidOut, size) || CGRectIsEmpty(self.bounds)) return;
    _laidOut = size;
    // Rotation changes the viewport of the wallpaper as well as the controls.
    for (UIView *view in self.subviews) [view removeFromSuperview];

    CGFloat w = size.width, h = size.height;
    BOOL wide = w > h, rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL large = _kind <= SGRPlayerBackgroundFluid || _kind == SGRPlayerBackgroundBlack;
    CGFloat unit = MIN(1.25, MIN(w / (wide ? 640 : 360), h / (wide ? 365 : 640)));
    CGFloat center = wide ? w * .735 : w * .5;
    CGFloat span = MIN(380 * unit, (wide ? .43 : .84) * w);
    CGFloat left = center - span / 2, right = center + span / 2;
    CGFloat play = h - (wide ? 51 : 103) * unit;
    CGFloat bar = play - 68 * unit, top = bar - 77 * unit;
    CGRect area = wide ? CGRectMake(0, 0, w * .5, h) : CGRectMake(0, 52 * unit, w, top - 68 * unit);
    [self placeBackground:size artworkArea:area];
    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((w - 40 * unit) / 2, 23 * unit, 40 * unit, 5 * unit)];
    grabber.backgroundColor = [UIColor colorWithWhite:1 alpha:.48];
    grabber.layer.cornerRadius = 2.5 * unit;
    [self addSubview:grabber];

    // Expose the full artwork area for the spectrum, type and wallpaper. A thumbnail
    // beside the title keeps the source of the colors visible without masking the effect.
    CGFloat thumb = large || _kind == SGRPlayerBackgroundAnimated ? 0 : 52 * unit;
    if (large || thumb) {
        CGFloat side = large ? MIN(area.size.width * (wide ? .82 : .7), area.size.height * .78) : thumb;
        CGFloat x = large ? CGRectGetMidX(area) : (rtl ? right - side / 2 : left + side / 2);
        CGFloat y = large ? CGRectGetMidY(area) : top + thumb / 2;
        UIImageView *art = [[UIImageView alloc] initWithFrame:CGRectMake(x - side / 2, y - side / 2, side, side)];
        SGAlbumCoverMarkOwnedImageView(art);
        art.image = _cover;
        art.clipsToBounds = YES;
        art.contentMode = UIViewContentModeScaleAspectFill;
        art.layer.cornerCurve = kCACornerCurveContinuous;
        art.layer.cornerRadius = SGRModeCoverRadius(side);
        [self addSubview:art];
    }
    CGFloat pad = thumb ? thumb + 12 * unit : 0;
    CGFloat textX = left + (rtl ? 40 * unit : pad), textWidth = span - pad - 40 * unit;
    exampleText(self, _track.title ?: SGL(@"settings.lyrics.pip.sample.song", @"A song for the night"),
                CGRectMake(textX, top, textWidth, 28 * unit), 21 * unit, UIFontWeightBold, 1);
    exampleText(self, _track.artist ?: SGL(@"settings.lyrics.pip.sample.credit", @"Sample lyrics · Spotifix"),
                CGRectMake(textX, top + 28 * unit, textWidth, 24 * unit), 17 * unit, UIFontWeightMedium, .72);
    exampleGlyph(self, @"ellipsis", 20 * unit, rtl ? left + 14 * unit : right - 14 * unit, top + 26 * unit);

    CGFloat height = SGRPlayerBarHeight * unit;
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(left, bar, span, height)];
    track.backgroundColor = SGRPlayerBarTrack();
    track.layer.cornerRadius = height / 2;
    track.clipsToBounds = YES;
    CGFloat played = span * _position / _duration;
    UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(rtl ? span - played : 0, 0, played, height)];
    fill.backgroundColor = SGRPlayerBarFill(NO);
    [track addSubview:fill];
    [self addSubview:track];
    CGRect times = CGRectMake(left, bar + 11 * unit, span, 18 * unit);
    exampleText(self, timeText(_position), times, 12 * unit, UIFontWeightMedium, .68).textAlignment =
        rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    exampleText(self, [@"-" stringByAppendingString:timeText(_duration - _position)], times, 12 * unit, UIFontWeightMedium, .68).textAlignment =
        rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
    for (NSInteger i = -1; i <= 1; i++) {
        NSString *symbol = i ? SGRTransportSkipSymbol(i > 0) : SGRTransportPlaySymbol(_paused);
        UIImageView *icon = glyphView(symbol, (i ? 29 : SGRTransportPlayPoints(64)) * unit, UIImageSymbolWeightRegular);
        if (SGCurrentVisualMode()) icon.tintColor = SGRModeTint();
        icon.center = CGPointMake(center + i * span * .25 + (i ? 0 : SGRTransportPlayOffset(_paused, 64 * unit)), play);
        [self addSubview:icon];
    }
    BOOL swap = rtl != SGHidden(SGRKeyPlayerSwapOptions);
    if (!SGHidden(SGRKeyPlayerHideShuffle)) exampleGlyph(self, @"shuffle", 18 * unit, center + span * (swap ? .45 : -.45), play);
    if (!SGHidden(SGRKeyPlayerHideRepeat)) exampleGlyph(self, @"repeat", 18 * unit, center + span * (swap ? -.45 : .45), play);
}
@end

static UIView *backgroundSample(SGRPlayerBackgroundKind kind, CGSize size, SGRFluidRenderer renderer,
                                NSString *style, BOOL fullScreenCover) {
    if (kind < SGRPlayerBackgroundStill || kind > SGRPlayerBackgroundScene) return nil;
    SGRBackgroundSample *sample = [[SGRBackgroundSample alloc] initWithFrame:(CGRect){CGPointZero, size}];
    sample.kind = kind;
    sample.renderer = renderer;
    sample.style = style;
    sample.fullScreenCover = fullScreenCover;
    [sample setNeedsLayout];
    [sample layoutIfNeeded];
    return sample;
}

static UIView *backgroundGalleryPreview(SGRPlayerBackgroundKind kind, CGSize size) {
    return backgroundSample(kind, size, SGRFluidRendererChosen(), SGRVisualiserStyle(), NO);
}
