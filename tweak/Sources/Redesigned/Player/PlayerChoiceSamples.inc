// Compare the player's controls at the same point in the song. The canvas
// keeps its layout coordinates when the gallery changes size or rotates.
@interface SGRPlayerChoiceSample : UIView
@property (nonatomic, strong) UIView *scene;
@end

@implementation SGRPlayerChoiceSample
+ (Class)layerClass { return CAGradientLayer.class; }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = _scene.bounds.size;
    CGFloat scale = MIN(self.bounds.size.width / size.width, self.bounds.size.height / size.height);
    _scene.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    _scene.transform = CGAffineTransformMakeScale(scale, scale);
}
@end

static UIView *playerExample(UIView *scene, CGSize size) {
    SGRPlayerChoiceSample *view = [[SGRPlayerChoiceSample alloc] initWithFrame:(CGRect){CGPointZero, size}];
    view.scene = scene;
    [view addSubview:scene];
    CAGradientLayer *wash = (id)view.layer;
    wash.colors = @[(id)[UIColor colorWithRed:.24 green:.29 blue:.34 alpha:1].CGColor,
                    (id)[UIColor colorWithRed:.07 green:.08 blue:.11 alpha:1].CGColor];
    view.userInteractionEnabled = NO;
    return view;
}

static SGRPlayerPreview *controlsExample(void) {
    SGRPlayerPreview *sample = [[SGRPlayerPreview alloc] initWithFrame:CGRectMake(0, 0, 368, 606) comparison:YES];
    sample.backgroundColor = UIColor.clearColor;
    return sample;
}

static UILabel *exampleText(UIView *host, NSString *text, CGRect rect, CGFloat points, UIFontWeight weight, CGFloat opacity) {
    UILabel *label = [[UILabel alloc] initWithFrame:rect];
    label.font = [UIFont systemFontOfSize:points weight:weight];
    label.textColor = [UIColor colorWithWhite:1 alpha:opacity];
    label.text = text;
    [host addSubview:label];
    return label;
}

static void exampleGlyph(UIView *host, NSString *symbol, CGFloat points, CGFloat x, CGFloat y) {
    UIImageView *icon = glyphView(symbol, points, UIImageSymbolWeightSemibold);
    icon.center = CGPointMake(x, y);
    [host addSubview:icon];
}

static void exampleArtwork(UIView *host, UIImage *art, CGRect rect, CGFloat radius) {
    UIImageView *image = [[UIImageView alloc] initWithFrame:rect];
    SGAlbumCoverMarkOwnedImageView(image);
    image.contentMode = UIViewContentModeScaleAspectFill;
    image.clipsToBounds = YES;
    image.layer.cornerRadius = radius;
    image.layer.cornerCurve = kCACornerCurveContinuous;
    image.image = art;
    [host addSubview:image];
}

static void exampleCover(UIView *host, CGRect rect, CGFloat radius) {
    exampleArtwork(host, SGRCurrentTrackArtwork(NULL) ?: SGPlaceholderArtwork(SGGreen()), rect, radius);
}

static void exampleSong(UIView *host, CGRect box) {
    SGShownTrack *song = SGShownTrackNow();
    CGFloat x = box.origin.x, y = box.origin.y, width = box.size.width;
    exampleText(host, song.title ?: SGL(@"settings.lyrics.pip.sample.song", @"A song for the night"),
        CGRectMake(x, y, width, 26), 20, UIFontWeightBold, 1);
    exampleText(host, song.artist ?: SGL(@"settings.lyrics.pip.sample.credit", @"Sample lyrics · Spotifix"),
        CGRectMake(x, y + 27, width, 22), 16, UIFontWeightMedium, .68);
}

static UIView *landscapeExample(CGSize bounds, BOOL cinema, BOOL right) {
    UIView *stage = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 690, 328)];
    stage.clipsToBounds = YES;
    stage.layer.cornerRadius = 28;
    stage.backgroundColor = [UIColor colorWithWhite:.08 alpha:.8];
    if (cinema) {
        exampleCover(stage, stage.bounds, 0);
        CAGradientLayer *shade = [CAGradientLayer layer];
        shade.frame = stage.bounds;
        shade.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:.88].CGColor];
        [stage.layer addSublayer:shade];
    } else {
        exampleCover(stage, CGRectMake(right ? 378 : 24, 20, 288, 288), SGRRadiusArtwork);
    }
    CGFloat x = cinema || right ? 36 : 350, y = cinema ? 178 : 106;
    exampleSong(stage, CGRectMake(x, y, 262, 50));
    exampleGlyph(stage, @"chevron.down", 18, x + 280, y + 22);
    exampleGlyph(stage, SGRTransportSkipSymbol(NO), 25, x + 22, y + 92);
    exampleGlyph(stage, SGRTransportPlaySymbol(NO), 34, x + 134, y + 92);
    exampleGlyph(stage, SGRTransportSkipSymbol(YES), 25, x + 246, y + 92);
    return playerExample(stage, bounds);
}

// Show material, bare and hidden elements against the same surrounding content.
static void examplePlate(UIView *host, CGRect frame, SGRPlayerElementStyle style) {
    if (style != SGRPlayerElementGlass) return;
    UIView *plate = [[UIView alloc] initWithFrame:frame];
    plate.backgroundColor = UIAccessibilityIsReduceTransparencyEnabled() ? [UIColor colorWithWhite:.16 alpha:1] :
        [UIColor colorWithWhite:1 alpha:.15];
    plate.layer.cornerRadius = frame.size.height / 2;
    plate.layer.borderWidth = .75;
    plate.layer.borderColor = [UIColor colorWithWhite:1 alpha:.22].CGColor;
    [host addSubview:plate];
}

// A small abstract sleeve for tracks whose art isn't already in the player.
// No queue cover requests, observers or playback controls in a settings card.
static void queueSampleSleeve(UIView *stage, CGRect box, NSUInteger index, CGFloat radius) {
    static const NSInteger colors[][3] = {
        {0x35205D, 0xFD945B, 0x572845}, {0x164963, 0x83E1CF, 0x133954},
        {0xC85445, 0xFFDC86, 0x872B4D}, {0x342E66, 0xB7A5EF, 0x24203E},
        {0x17483D, 0xB1D491, 0x234246}, {0x882757, 0xF99FA2, 0x451936}
    };
    const NSInteger *ink = colors[index % (sizeof(colors) / sizeof(colors[0]))];
    CAGradientLayer *sleeve = [CAGradientLayer layer];
    sleeve.frame = box;
    sleeve.cornerRadius = radius;
    sleeve.cornerCurve = kCACornerCurveContinuous;
    sleeve.masksToBounds = YES;
    sleeve.colors = @[(id)SGColorRGB(ink[0]).CGColor, (id)SGColorRGB(ink[1]).CGColor];
    [stage.layer addSublayer:sleeve];

    CGFloat side = box.size.width;
    CALayer *sun = [CALayer layer];
    sun.frame = CGRectMake(side * (.16 + .14 * (index % 3)), side * .21, side * .38, side * .38);
    sun.cornerRadius = side * .19;
    sun.backgroundColor = [UIColor colorWithWhite:1 alpha:.82].CGColor;
    [sleeve addSublayer:sun];
    CALayer *ridge = [CALayer layer];
    ridge.bounds = CGRectMake(0, 0, side * 1.8, side * 1.8);
    ridge.position = CGPointMake(index % 2 ? .78 * side : .22 * side, side * 1.41);
    ridge.cornerRadius = side * .9;
    ridge.backgroundColor = SGColorRGB(ink[2]).CGColor;
    [sleeve addSublayer:ridge];
}

// Keep the labels in reading order, including Latin titles inside an RTL app.
static void queueSampleText(UIView *stage, CGRect rect, BOOL rtl, NSString *title, NSString *artist, BOOL current) {
    CGFloat y = CGRectGetMidY(rect);
    UILabel *name = exampleText(stage, title, CGRectMake(rect.origin.x, artist.length ? y - 23 : y - 12, rect.size.width, 24),
        current ? 20 : 17, current ? UIFontWeightBold : UIFontWeightSemibold, 1);
    name.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    if (artist.length) {
        UILabel *credit = exampleText(stage, artist, CGRectMake(rect.origin.x, y + 2, rect.size.width, 20),
            current ? 16 : 14, UIFontWeightRegular, .76);
        credit.textAlignment = name.textAlignment;
        credit.lineBreakMode = NSLineBreakByTruncatingTail;
    }
}

@interface SGRQueueChoiceSample : UIView
@property (nonatomic) BOOL music;
@property (nonatomic) SGRPlayerElementStyle search;
@end

@implementation SGRQueueChoiceSample {
    UIView *_stage;
    BOOL _rtl;
}
+ (Class)layerClass { return CAGradientLayer.class; }

- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w < 200 || h < 200 || (_stage && CGRectEqualToRect(_stage.frame, self.bounds) && rtl == _rtl)) return;
    [_stage removeFromSuperview];
    _rtl = rtl;
    UIView *stage = _stage = [[UIView alloc] initWithFrame:self.bounds];
    [self addSubview:stage];
    BOOL wide = w > h && w >= 540;
    CGFloat pad = _music ? MIN(SGRPlayerSideMargin, round(w * .08)) : 20;
    CGFloat column = wide ? floor(w * .46) : w;
    CGFloat x = pad + (wide && rtl ? w - column : 0), width = column - 2 * pad;
    CGFloat y = wide ? MAX(28, (h - 214) / 2) : MAX(34, round(h * .065));
    NSTextAlignment alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    if (!_music) {
        exampleText(stage, SGL(@"settings.player.queue.header", @"Queue"), CGRectMake(x + 26, y, width - 52, 32),
            23, UIFontWeightBold, 1).textAlignment = NSTextAlignmentCenter;
        exampleGlyph(stage, @"chevron.down", 17, rtl ? x + width - 10 : x + 10, y + 16);
        y += 54;
        exampleText(stage, SGL(@"settings.player.queue.now", @"Now Playing"), CGRectMake(x, y, width, 26),
            18, UIFontWeightBold, 1).textAlignment = alignment;
        y += 36;
    }

    SGShownTrack *song = SGShownTrackNow();
    CGFloat art = _music ? 66 : 56;
    CGRect image = CGRectMake(rtl ? x + width - art : x, y, art, art);
    UIImage *current = SGRCurrentTrackArtwork(NULL);
    if (current) exampleArtwork(stage, current, image, 8);
    else queueSampleSleeve(stage, image, 0, 8);
    queueSampleText(stage, CGRectMake(rtl ? x : x + art + 14, y, width - art - 14, art), rtl,
        song.title.length ? song.title : @"Slow Orbit", song.title.length ? song.artist : @"Iris Vale, Sol", YES);
    y += art + 22;
    if (_music) {
        NSArray *buttons = @[@"shuffle", @"repeat", @"moon", @"waveform"];
        CGFloat gap = 13, key = (width - 3 * gap) / 4;
        for (NSUInteger i = 0; i < buttons.count; ++i) {
            CGFloat left = x + (rtl ? buttons.count - 1 - i : i) * (key + gap);
            examplePlate(stage, CGRectMake(left, y, key, 38), SGRPlayerElementGlass);
            exampleGlyph(stage, buttons[i], 17, left + key / 2, y + 19);
        }
        y += 52;
    }
    if (_search != SGRPlayerElementHidden) {
        CGFloat field = x + (rtl ? 44 : 0);
        examplePlate(stage, CGRectMake(field, y, width - 44, 42), _search);
        exampleGlyph(stage, @"magnifyingglass", 15, rtl ? field + width - 64 : field + 20, y + 21);
        exampleText(stage, SGL(@"settings.player.queue.search", @"Search queue"),
            CGRectMake(field + (rtl ? 10 : 38), y, width - 92, 42), 16, UIFontWeightRegular, .78).textAlignment = alignment;
        exampleGlyph(stage, @"scope", 21, rtl ? x + 16 : x + width - 16, y + 21);
        y += 56;
    }

    // A wide preview leaves the upcoming list at full type size alongside
    // the player instead of shrinking the whole portrait scene to fit.
    if (wide) {
        x = pad + (rtl ? 0 : column);
        width = w - column - 2 * pad;
        y = 28;
    }
    exampleText(stage, _music ? SGL(@"settings.player.queue.playing_next", @"Playing Next")
                             : SGL(@"settings.player.queue.up_next", @"Up Next"),
        CGRectMake(x, y, width, 32), 21, UIFontWeightBold, 1).textAlignment = alignment;
    y += 40;
    CGFloat pitch = _music ? 56 : 64, side = _music ? 48 : 44;
    NSUInteger count = floor(MAX(0, h - y - 16) / pitch);
    if (!count) return;
    NSArray<SPTPlayerTrack *> *future = SGPlayerUpcomingTracks(SGPlayerState(), count);
    NSArray *titles = @[@"Northbound", @"Soft Focus", @"Sundial", @"Tidal Light", @"Half Moon", @"Coda",
                        @"Low Sun", @"Far Shore", @"Lanterns", @"Still Water", @"Evening Air", @"Amber",
                        @"In the Pines", @"Side Street", @"Pacific", @"October", @"In Transit", @"Snowfall",
                        @"Tangerine", @"After Dark"];
    NSArray *artists = @[@"Iris Vale", @"Sol", @"Mira Grey", @"Iris Vale, Sol"];
    for (NSUInteger i = 0; i < count; i++, y += pitch) {
        SPTPlayerTrack *track = i < future.count ? future[i] : nil;
        CGFloat center = y + pitch / 2, lead = _music ? 0 : 32;
        if (!_music) exampleGlyph(stage, @"circle", 18, rtl ? x + width - 10 : x + 10, center);
        CGFloat tile = rtl ? x + width - lead - side : x + lead;
        queueSampleSleeve(stage, CGRectMake(tile, center - side / 2, side, side), i + 1, _music ? 4 : 5);
        CGFloat inset = lead + side + 12;
        CGRect label = CGRectMake(x + (rtl ? 32 : inset), y, width - inset - 32, pitch);
        NSString *title = track.trackTitle;
        queueSampleText(stage, label, rtl, title.length ? title : titles[i % titles.count],
                        title.length ? track.artistName : artists[i % artists.count], NO);
        exampleGlyph(stage, @"line.3.horizontal", 16, rtl ? x + 10 : x + width - 10, center);
    }
}
@end

static UIView *queueExample(CGSize bounds, BOOL music, SGRPlayerElementStyle search) {
    SGRQueueChoiceSample *sample = [[SGRQueueChoiceSample alloc] initWithFrame:(CGRect){CGPointZero, bounds}];
    sample.music = music;
    sample.search = search;
    sample.userInteractionEnabled = NO;
    sample.accessibilityElementsHidden = YES;
    if (music) {
        CAGradientLayer *wash = (id)sample.layer;
        wash.colors = @[(id)SGColorRGB(0x44334E).CGColor, (id)SGColorRGB(0x1C1D2D).CGColor, (id)SGColorRGB(0x101015).CGColor];
    } else sample.backgroundColor = SGColorRGB(0x121212);
    return sample;
}

static UIView *lyricsElementExample(CGSize bounds, BOOL timestamp, SGRPlayerElementStyle style) {
    UIView *stage = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 370, 520)];
    exampleCover(stage, CGRectMake(22, 18, 60, 60), 8);
    exampleSong(stage, CGRectMake(98, 22, 242, 50));
    exampleText(stage, SGL(@"settings.lyrics.pip.sample.song", @"A song for the night"),
        CGRectMake(22, 174, 326, 76), 26, UIFontWeightBold, .4).numberOfLines = 2;
    exampleText(stage, SGL(@"settings.lyrics.pip.sample.next", @"A new day is on its way"),
        CGRectMake(22, 258, 326, 90), 31, UIFontWeightBold, 1).numberOfLines = 2;
    if (style != SGRPlayerElementHidden) {
        if (timestamp) {
            examplePlate(stage, CGRectMake(22, 368, 82, 38), style);
            exampleGlyph(stage, @"play.fill", 12, 40, 387);
            exampleText(stage, @"1:03", CGRectMake(54, 368, 48, 38), 16, UIFontWeightSemibold, 1);
        } else {
            examplePlate(stage, CGRectMake(296, 446, 48, 48), style);
            exampleGlyph(stage, @"ellipsis", 20, 320, 470);
        }
    }
    return playerExample(stage, bounds);
}
