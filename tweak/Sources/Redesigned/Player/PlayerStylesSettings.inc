#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"

static NSInteger SGRSelectedPlayerStyle(void) {
    NSInteger style = SGInt(SGRKeyPlayerStyle, SGRStyleArc);
    return style >= 0 && style < SGRStyleCount() ? style : SGRStyleArc;
}

// Settings uses the actual surfaces, sized as a portrait phone. This is a
// still example. It owns no playback observer, song request, timer or decoder.
@interface SGRStyleStill : UIControl
@end
@implementation SGRStyleStill
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    BOOL tall = size.height > size.width;
    UIEdgeInsets margins = tall ? UIEdgeInsetsMake(MIN(47, size.height * .06), 0, 34, 0)
                                : UIEdgeInsetsMake(0, 44, 21, 44);
    placeStyle((SGRStyleSurface *)self.subviews.firstObject, size, margins);
}
@end

static SGRStyleStill *SGRPlayerStylePreview(NSInteger index, CGSize phone) {
    SGRStyleSurface *face = SGRMakeStyle(index, phone, YES);
    SGRStyleStill *sample = [[SGRStyleStill alloc] initWithFrame:(CGRect){CGPointZero, phone}];
    sample.accessibilityElementsHidden = YES;
    sample.userInteractionEnabled = NO;
    sample.backgroundColor = UIColor.blackColor;
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *song = state.track;
    UIImage *cover = SGRCurrentTrackArtwork(NULL);
    face.art.image = cover ?: [UIImage systemImageNamed:@"music.note" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:72 weight:UIImageSymbolWeightRegular]];
    face.art.contentMode = cover ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
    face.title.text = [song respondsToSelector:@selector(trackTitle)] ? song.trackTitle : nil;
    if (!face.title.text.length) face.title.text = SGL(@"settings.player.not_playing", @"Not Playing");
    face.artist.text = [song respondsToSelector:@selector(artistName)] ? song.artistName : nil;
    face.lyric.text = SGL(@"settings.lyrics.title", @"Lyrics");
    face.paused = !state || state.isPaused;
    [face updateContent];
    [face displayPosition:SGPlayerClockPositionMs(state) / 1000. duration:state.duration];
    [sample addSubview:face];
    return sample;
}

// The index walks the settings tree without loading any player views. Create
// a single, non-playing phone sample only when someone opens the page.
@interface SGRStyleSample : UIView
@property (nonatomic, copy) void (^choose)(NSInteger index);
- (void)showStyle:(NSInteger)index;
@end

@implementation SGRStyleSample {
    SGRStyleStill *_sample;
    UIButton *_previous, *_next;
    NSInteger _index;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _previous = [UIButton buttonWithType:UIButtonTypeSystem];
    _next = [UIButton buttonWithType:UIButtonTypeSystem];
    for (UIButton *key in @[_previous, _next]) {
        BOOL next = key == _next;
        key.accessibilityLabel = next ? SGL(@"settings.liveactivity.preview.control.next", @"Next") :
            SGL(@"settings.liveactivity.preview.control.previous", @"Previous");
        [key setImage:[UIImage systemImageNamed:next ? @"chevron.forward.circle.fill" : @"chevron.backward.circle.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:27 weight:UIImageSymbolWeightMedium]]
            forState:UIControlStateNormal];
        key.tintColor = SGAccentMark();
        [key addTarget:self action:@selector(step:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:key];
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
        swipe.direction = next ? UISwipeGestureRecognizerDirectionLeft : UISwipeGestureRecognizerDirectionRight;
        [self addGestureRecognizer:swipe];
    }
    return self;
}

- (void)openStyle {
    if (_choose) _choose(_index);
}

- (void)step:(UIButton *)key {
    NSInteger count = SGRStyleCount();
    if (_choose) _choose((_index + count + (key == _next ? 1 : -1)) % count);
}

- (void)swiped:(UISwipeGestureRecognizer *)swipe {
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    [self step:(swipe.direction == UISwipeGestureRecognizerDirectionLeft) != rtl ? _next : _previous];
}

- (void)showStyle:(NSInteger)index {
    if (_sample && index == _index) return;
    _index = index;
    [_sample removeFromSuperview];
    _sample = SGRPlayerStylePreview(index, CGSizeMake(390, 844));
    _sample.layer.cornerCurve = kCACornerCurveContinuous;
    _sample.layer.cornerRadius = 46;
    _sample.clipsToBounds = YES;
    _sample.userInteractionEnabled = YES;
    _sample.accessibilityElementsHidden = NO;
    _sample.isAccessibilityElement = YES;
    _sample.accessibilityTraits = UIAccessibilityTraitButton;
    _sample.accessibilityLabel = SGL(@"player.styles.menu", @"Player styles");
    _sample.accessibilityValue = SGRStyleName(index);
    [_sample addTarget:self action:@selector(openStyle) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_sample];
    [self setNeedsLayout];
    if (self.window && SGRStyleTransitionsEnabled()) {
        _sample.alpha = 0;
        [UIView animateWithDuration:.18 delay:0 options:UIViewAnimationOptionAllowUserInteraction
            animations:^{ self->_sample.alpha = 1; } completion:nil];
    }
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width, MIN(286, size.width * .76));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    CGFloat scale = MAX(0, MIN((w - 112) / 390, (h - 16) / 844));
    _sample.center = CGPointMake(w / 2, h / 2);
    _sample.transform = CGAffineTransformMakeScale(scale, scale);
    CGFloat dx = MIN(w / 2 - 22, 195 * scale + 46);
    if (self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) dx = -dx;
    _previous.frame = CGRectMake(w / 2 - dx - 22, h / 2 - 22, 44, 44);
    _next.frame = CGRectMake(w / 2 + dx - 22, h / 2 - 22, 44, 44);
}
@end

@interface SGRStyleOptionsPage : SGModPage
- (void)choose:(NSInteger)index;
@end
@implementation SGRStyleOptionsPage
- (void)viewDidLoad {
    SGRStyleSample *preview = [SGRStyleSample new];
    self.banner = preview;
    __weak typeof(self) weakSelf = self;
    SGModRow *layout = self.sections.firstObject.rows.firstObject;
    preview.choose = ^(NSInteger index) { [weakSelf showVisualMenu:layout startingAt:index]; };
    [preview showStyle:SGRSelectedPlayerStyle()];
    [super viewDidLoad];
}
- (void)choose:(NSInteger)index {
    if (index < 0 || index >= SGRStyleCount() || SGRSelectedPlayerStyle() == index) return;
    SGSetInt(SGRKeyPlayerStyle, index);
    [(SGRStyleSample *)self.banner showStyle:index];
    if (self.isViewLoaded) [self tick];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, SGRStyleName(index));
}
@end

static UIViewController *styleOptionsPage(void) {
    __block __weak SGRStyleOptionsPage *owner;
    NSArray *names = SGRPlayerStyleNames();
    SGModRow *style = SGMenuRow(SGL(@"settings.player.landscape.layout", @"Layout"), names,
        ^NSString *{ return SGRStyleName(SGRSelectedPlayerStyle()); }, ^(NSInteger index) { [owner choose:index]; });
    style.visualPreview = ^UIView *(NSInteger index, CGSize size) { return SGRPlayerStylePreview(index, size); };
    style.previewMotion = ^BOOL { return SGRStyleTransitionsEnabled(); };
    SGSearchIdentified(style, SGRKeyPlayerStyle);
    SGSearchKeywords(style, [names componentsJoinedByString:@" "]);
    SGModRow *open = SGOptionRow(SGL(@"player.styles.auto", @"Open with Now Playing"), nil, SGRKeyStyleAutoOpen);
    SGModRow *motion = SGSwitchRow(SGL(@"settings.appearance.motion.title", @"Motion"),
        SGL(@"player.styles.motion_note", @"Animate transitions, the record and Poster bars."), SGRKeyStyleMotion);
    SGModRow *words = SGSwitchRow(SGL(@"player.styles.highlight", @"Highlight sung words"), nil, SGRKeyStyleWords);
    SGRStyleOptionsPage *page = [[SGRStyleOptionsPage alloc] initWithTitle:SGL(@"player.styles.menu", @"Player styles")
        intro:nil sections:@[
            SGNotedSection(nil, @[style, open], SGL(@"player.styles.hold_note",
                @"In Now Playing, hold the center of the album cover to browse styles. Holding either edge changes speed when enabled.")),
            SGSection(nil, @[motion, words])
        ] footer:SGL(@"player.styles.open_note", @"You can also open Player styles from a song’s menu. Pull down to return to Now Playing.")];
    owner = page;
    return page;
}

SGModRow *SGRPlayerStylesSettingsRow(void) {
    SGModRow *row = SGPageRow(SGL(@"player.styles.menu", @"Player styles"), ^UIViewController *{ return styleOptionsPage(); });
    row.value = ^NSString *{ return SGRStyleName(SGRSelectedPlayerStyle()); };
    SGWithTile(row, @"rectangle.stack", UIColor.systemIndigoColor);
    SGSearchIdentified(row, @"page.player.styles");
    SGSearchKeywords(row, [[SGRPlayerStyleNames() componentsJoinedByString:@" "] stringByAppendingFormat:@" %@",
        SGL(@"player.styles.keywords", @"vinyl record needle iPod wheel layout full screen")]);
    return row;
}
