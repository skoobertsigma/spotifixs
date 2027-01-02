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

static void exampleCover(UIView *host, CGRect rect, CGFloat radius) {
    UIImage *art = SGRCurrentTrackArtwork(NULL) ?: SGPlaceholderArtwork(SGGreen());
    UIImageView *image = [[UIImageView alloc] initWithFrame:rect];
    SGAlbumCoverMarkOwnedImageView(image);
    image.contentMode = UIViewContentModeScaleAspectFill;
    image.clipsToBounds = YES;
    image.layer.cornerRadius = radius;
    image.layer.cornerCurve = kCACornerCurveContinuous;
    image.image = art;
    [host addSubview:image];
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

static UIView *queueExample(CGSize bounds, BOOL music, SGRPlayerElementStyle search) {
    UIView *stage = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 370, 584)];
    CGFloat y = 20;
    if (!music) {
        stage.backgroundColor = [UIColor colorWithWhite:.07 alpha:1];
        stage.layer.cornerRadius = 28;
        exampleText(stage, SGL(@"settings.player.queue.header", @"Queue"), CGRectMake(22, y, 326, 42),
            26, UIFontWeightBold, 1).textAlignment = NSTextAlignmentCenter;
        exampleGlyph(stage, @"chevron.down", 18, 36, y + 21);
        y += 60;
    }
    exampleCover(stage, CGRectMake(20, y, 66, 66), 8);
    exampleSong(stage, CGRectMake(100, y + 8, 240, 50));
    y += 94;
    exampleText(stage, SGL(@"settings.player.queue.playing_next", @"Playing Next"),
        CGRectMake(20, y, 330, 32), 21, UIFontWeightBold, 1);
    y += 44;
    if (music) {
        NSArray *buttons = @[@"shuffle", @"repeat", @"moon", @"waveform"];
        for (NSUInteger i = 0; i < buttons.count; ++i) {
            examplePlate(stage, CGRectMake(20 + 84 * i, y, 74, 40), SGRPlayerElementGlass);
            exampleGlyph(stage, buttons[i], 17, 57 + 84 * i, y + 20);
        }
        y += 58;
    }
    if (search != SGRPlayerElementHidden) {
        examplePlate(stage, CGRectMake(20, y, 282, 42), search);
        exampleGlyph(stage, @"magnifyingglass", 15, 42, y + 21);
        exampleText(stage, SGL(@"settings.player.queue.search", @"Search queue"),
            CGRectMake(60, y, 232, 42), 16, UIFontWeightRegular, .70);
        exampleGlyph(stage, @"scope", 21, 328, y + 21);
        y += 62;
    }
    // The queue can be empty. Keep the example local and independent of
    // listening history, with neutral stubs for the unplayed songs.
    for (NSInteger i = 0; i < 4; i++, y += 72) {
        UIView *tile = [[UIView alloc] initWithFrame:CGRectMake(20, y, 54, 54)];
        tile.backgroundColor = [UIColor colorWithHue:.54 + i * .09 saturation:.32 brightness:.53 alpha:1];
        tile.layer.cornerRadius = 6;
        [stage addSubview:tile];
        exampleGlyph(stage, @"music.note", 18, 47, y + 27);
        for (NSInteger j = 0; j < 2; ++j) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(88, y + 12 + 20 * j, 162 - j * 55 + (i % 2) * 22, 9)];
            line.layer.cornerRadius = 4.5;
            line.backgroundColor = [UIColor colorWithWhite:1 alpha:j ? .27 : .68];
            [stage addSubview:line];
        }
        exampleGlyph(stage, @"line.3.horizontal", 17, 330, y + 27);
    }
    return playerExample(stage, bounds);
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
