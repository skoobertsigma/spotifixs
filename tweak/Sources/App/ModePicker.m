#import "ModePicker.h"
#import "Core/SGBrand.h"
#import "Core/SGGlass.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerTransport.h"
#import "Redesigned/Player/PlayerPoster.h"
#import "Settings/SGPageStyle.h"

// Keep the app's glass across mode switches, without adding touch handlers.
static UIView *sampleGlass(UIView *host, BOOL visible, BOOL flat) {
    static char paneKey;
    UIView *pane = objc_getAssociatedObject(host, &paneKey);
    BOOL solid = visible && (flat || UIAccessibilityIsReduceTransparencyEnabled() ||
        UIAccessibilityDarkerSystemColorsEnabled() || host.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh);
    if (!visible || solid) {
        pane.hidden = YES;
        host.backgroundColor = solid ? [UIColor colorWithWhite:.16 alpha:1] : UIColor.clearColor;
        host.layer.cornerRadius = solid ? CGRectGetHeight(host.bounds) / 2 : 0;
        return nil;
    }
    host.backgroundColor = UIColor.clearColor;
    pane = SGGlassFor(host, &paneKey);
    pane.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    pane.hidden = NO;
    pane.frame = host.bounds;
    SGShapeGlass(pane, CGRectGetHeight(host.bounds) / 2, YES);
    return pane;
}

#import "ModePlaylistSample.inc"

typedef NS_ENUM(NSInteger, SGModeSampleSurface) {
    SGSampleHome, SGSamplePlayer, SGSamplePlaylist
};

static const CGFloat kSampleToolbarHeight = 58, kSampleCoverLimit = 196;
static const CGFloat kChipWidth = 54, kChipHeight = 80, kChipGap = 10;

// One opening snapshot for the entire comparison. The preview never starts
// an artwork fetch or talks to the transport, even while a song is playing.
@interface SGModeSample : UIView
@property (nonatomic, readonly) UIImageView *scene;
@property (nonatomic, readonly) UIView *panel;
@property (nonatomic, readonly) UISegmentedControl *frameChoice;
@property (nonatomic, readonly) BOOL player, usesModePhoto;
@property (nonatomic) BOOL poster;
- (void)showMode:(SGVisualMode)mode name:(NSString *)name surface:(SGModeSampleSurface)surface;
@end

@implementation SGModeSample {
    UIImageView *_art, *_glyph, *_backdrop;
    UIButton *_favorite, *_more;
    UILabel *_track, *_artist;
    UIView *_transport;
    SGModePlaylistSample *_playlist;
    NSArray<NSString *> *_frameTitles;
    CGFloat _frameTextWidth;
    BOOL _frameIcons;
    UIButton *_previous, *_play, *_next;
    CALayer *_rail;
    UIView *_miniGlass;
    CAGradientLayer *_face;
    CAGradientLayer *_deck, *_shade;
    CGFloat _share;
    SGVisualMode _mode;
    BOOL _example, _black, _paused;
    CGFloat _playPoints;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = 22;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _scene = [UIImageView new];
    _scene.contentMode = UIViewContentModeScaleAspectFill;
    _scene.clipsToBounds = YES;
    [self addSubview:_scene];
    _deck = [CAGradientLayer layer];
    _deck.colors = SGRPosterColors();
    [_scene.layer addSublayer:_deck];
    _panel = [UIView new];
    _panel.userInteractionEnabled = NO;
    _panel.isAccessibilityElement = YES;
    _panel.accessibilityTraits = UIAccessibilityTraitImage;
    [self addSubview:_panel];

    SPTPlayerState *state = SGPlayerState();
    _example = !state.track.trackTitle.length;
    double length = state.duration, position = state.position;
    _share = !_example && isfinite(length) && length > 0 && isfinite(position) ? position / length : _example ? 0.38 : 0;
    _art = [UIImageView new];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.image = SGRCurrentTrackArtwork(NULL) ?: SGBrandLogo(kSampleCoverLimit);
    _art.layer.cornerCurve = kCACornerCurveContinuous;
    _track = [UILabel new];
    _artist = [UILabel new];
    _track.text = state.track.trackTitle;
    _artist.text = _example ? @"Spotifix" : state.track.artistName;
    _paused = _example || state.isPaused;
    _glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:SGRTransportPlaySymbol(_paused)]];
    _glyph.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightBold];
    _glyph.contentMode = UIViewContentModeCenter;
    for (UIView *view in @[_art, _track, _artist, _glyph]) [_panel addSubview:view];

    _rail = [CALayer layer];
    _rail.masksToBounds = YES;
    [_rail addSublayer:[CALayer layer]];
    [_panel.layer addSublayer:_rail];
    _face = [CAGradientLayer layer];
    [_panel.layer insertSublayer:_face atIndex:0];

    _frameTitles = @[SGL(@"settings.home.title", @"Home"), SGL(@"settings.player.title", @"Player"),
                     SGL(@"settings.pixie.category.playlist", @"Playlist")];
    _frameChoice = [[UISegmentedControl alloc] initWithItems:_frameTitles];
    _frameChoice.apportionsSegmentWidthsByContent = YES;
    _frameTextWidth = _frameChoice.intrinsicContentSize.width;
    _frameChoice.selectedSegmentIndex = SGSampleHome;
    _frameChoice.accessibilityIdentifier = @"spotifix.cinema.frame";
    _frameChoice.backgroundColor = [UIColor colorWithWhite:0 alpha:.72];
    _frameChoice.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_frameChoice];
    return self;
}

- (void)prepareTransport {
    if (_transport) return;
    // Keep one accessible image. The sample keys never receive playback actions.
    _transport = [UIView new];
    _transport.userInteractionEnabled = NO;
    _transport.accessibilityElementsHidden = YES;
    [_panel addSubview:_transport];
    _previous = [UIButton buttonWithType:UIButtonTypeCustom];
    _play = [UIButton buttonWithType:UIButtonTypeCustom];
    _next = [UIButton buttonWithType:UIButtonTypeCustom];
    [_previous setImage:[UIImage systemImageNamed:SGRTransportSkipSymbol(NO)] forState:UIControlStateNormal];
    [_play setImage:_glyph.image forState:UIControlStateNormal];
    [_next setImage:[UIImage systemImageNamed:SGRTransportSkipSymbol(YES)] forState:UIControlStateNormal];
    for (UIButton *key in @[_previous, _play, _next]) {
        key.isAccessibilityElement = NO;
        key.userInteractionEnabled = NO;
        if (key != _play) [key setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24
            weight:UIImageSymbolWeightRegular] forImageInState:UIControlStateNormal];
        [_transport addSubview:key];
    }
    _favorite = [UIButton buttonWithType:UIButtonTypeCustom];
    _more = [UIButton buttonWithType:UIButtonTypeCustom];
    for (UIButton *icon in @[_favorite, _more]) {
        icon.isAccessibilityElement = NO;
        icon.userInteractionEnabled = NO;
        [icon setImage:[UIImage systemImageNamed:icon == _favorite ? @"star.fill" : @"ellipsis"] forState:UIControlStateNormal];
        [icon setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13
            weight:UIImageSymbolWeightSemibold] forImageInState:UIControlStateNormal];
        [_panel addSubview:icon];
    }
    _shade = [CAGradientLayer layer];
    _shade.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:.67].CGColor,
                      (id)[UIColor colorWithWhite:0 alpha:.88].CGColor];
    _shade.locations = @[@0, @.16, @1];
    [_panel.layer insertSublayer:_shade atIndex:0];
}

- (void)showMode:(SGVisualMode)mode name:(NSString *)name surface:(SGModeSampleSurface)surface {
    BOOL player = surface == SGSamplePlayer, playlist = surface == SGSamplePlaylist;
    _mode = mode;
    _player = player;
    // Compare one static cover without running a second Canvas player.
    NSInteger background = mode ? SGInt(SGKeyModePlayerBackground, -1) : -1;
    _usesModePhoto = mode && (!player || background == SGRPlayerBackgroundScene);
    if (background < SGRPlayerBackgroundStill || background > SGRPlayerBackgroundScene)
        background = SGInt(SGRKeyPlayerBackground, SGRPlayerBackgroundAnimated);
    _black = background == SGRPlayerBackgroundBlack;
    if (_example) _track.text = name;
    NSString *song = _example ? name : [NSString stringWithFormat:@"%@, %@", name, _track.text];
    _panel.accessibilityLabel = _artist.text.length ? [NSString stringWithFormat:@"%@, %@", song, _artist.text] : song;
    self.backgroundColor = !mode && !player ? UIColor.secondarySystemBackgroundColor : UIColor.blackColor;
    _face.hidden = !mode || player || playlist;
    _miniGlass.hidden = player || playlist;
    _rail.hidden = playlist;
    _favorite.hidden = _more.hidden = !player || !mode;
    _art.hidden = _track.hidden = _artist.hidden = playlist;
    _glyph.hidden = player || playlist;
    _transport.hidden = !player;
    _playlist.hidden = !playlist;
    [self setNeedsLayout];
    if (playlist) {
        if (!_playlist) {
            _playlist = [SGModePlaylistSample new];
            [_panel addSubview:_playlist];
        }
        [_playlist showMode:mode title:name artwork:_art.image
                       song:_example ? SGL(@"settings.player.queue.now", @"Now Playing") : _track.text
                     artist:_artist.text];
        _panel.accessibilityLabel = [NSString stringWithFormat:@"%@, %@",
            SGL(@"settings.pixie.category.playlist", @"Playlist"), _panel.accessibilityLabel];
        return;
    }
    UIFont *title = [UIFont systemFontOfSize:player ? 20 : 16 weight:UIFontWeightSemibold];
    UIFont *artist = [UIFont systemFontOfSize:player ? 16 : 14];
    _track.adjustsFontForContentSizeCategory = _artist.adjustsFontForContentSizeCategory = player;
    _track.font = player ? [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle3]
        scaledFontForFont:title maximumPointSize:28 compatibleWithTraitCollection:self.traitCollection] : title;
    _artist.font = player ? [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCallout]
        scaledFontForFont:artist maximumPointSize:23 compatibleWithTraitCollection:self.traitCollection] : artist;
    _track.textColor = UIColor.whiteColor;
    _artist.textColor = [UIColor colorWithWhite:1 alpha:.76];
    if (player) {
        [self prepareTransport];
        if (!_usesModePhoto && !_black && !_backdrop) {
            _backdrop = [[UIImageView alloc] initWithImage:_art.image];
            _backdrop.contentMode = UIViewContentModeScaleAspectFill;
            _backdrop.clipsToBounds = YES;
            UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:
                [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]];
            blur.frame = _backdrop.bounds;
            blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [_backdrop addSubview:blur];
            [self insertSubview:_backdrop belowSubview:_panel];
        }
        _favorite.hidden = _more.hidden = !mode;
        UIColor *ink = mode ? SGRModeTintFor(mode) : UIColor.whiteColor;
        _play.tintColor = _previous.tintColor = _next.tintColor = _more.tintColor = ink;
        _favorite.tintColor = mode ? SGRModeAccentFor(mode) : ink;
        return;
    }
    _glyph.tintColor = mode ? SGRModeTintFor(mode) : UIColor.whiteColor;
    if (mode) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        SGRModeGradientFor(mode, _face, SGRModeBar);
        [CATransaction commit];
    }
}

- (void)placeRail:(CGRect)frame rtl:(BOOL)rtl {
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled() ||
        self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    CGFloat played = frame.size.width * MIN(1, MAX(0, _share));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _rail.frame = frame;
    _rail.cornerRadius = frame.size.height / 2;
    _rail.backgroundColor = [UIColor colorWithWhite:1 alpha:contrast ? .38 : .25].CGColor;
    CALayer *fill = _rail.sublayers.firstObject;
    fill.frame = CGRectMake(rtl ? frame.size.width - played : 0, 0, played, frame.size.height);
    fill.cornerRadius = _rail.cornerRadius;
    fill.backgroundColor = (_player ? _play.tintColor : _glyph.tintColor).CGColor;
    [CATransaction commit];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (previous.accessibilityContrast != self.traitCollection.accessibilityContrast ||
        ![previous.preferredContentSizeCategory isEqual:self.traitCollection.preferredContentSizeCategory]) {
        [self setNeedsLayout];
        [_playlist setNeedsLayout];
    }
}

- (void)layoutPlayerRTL:(BOOL)rtl {
    CGFloat width = self.bounds.size.width, height = MAX(0, self.bounds.size.height - kSampleToolbarHeight);
    _panel.frame = CGRectMake(0, kSampleToolbarHeight, width, height);
    CGFloat inset = round(width * .07), content = width - 2 * inset;
    CGFloat play = MIN(64, MAX(44, floor(content / 4))), skip = round(play * .75);
    CGFloat span = MIN(content, 252), top = height - play - round(inset * .8);
    _transport.frame = CGRectMake(round((width - span) / 2), top, span, play);
    _previous.frame = CGRectMake(rtl ? span - skip - 6 : 6, (play - skip) / 2, skip, skip);
    _next.frame = CGRectMake(rtl ? 6 : span - skip - 6, (play - skip) / 2, skip, skip);
    _play.frame = CGRectMake((span - play) / 2, 0, play, play);
    CGFloat points = _mode ? SGRTransportPlayPoints(play) : MIN(38, play * .7);
    if (_playPoints != points) {
        _playPoints = points;
        [_play setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:points
            weight:UIImageSymbolWeightRegular] forImageInState:UIControlStateNormal];
    }
    // All three controls are bare symbols. Only the triangle needs optical centering.
    CGFloat offset = _mode ? SGRTransportPlayOffset(_paused, play) : 0;
    if (_play.imageView.transform.tx != offset) _play.imageView.transform = CGAffineTransformMakeTranslation(offset, 0);

    CGFloat title = ceil(_track.font.lineHeight), artist = _artist.text.length ? ceil(_artist.font.lineHeight) : 0;
    CGFloat lines = title + (artist ? artist + 2 : 0);
    CGFloat railTop = top - 25, bottom = railTop - 16;
    [self placeRail:CGRectMake(inset, railTop, content, 4) rtl:rtl];
    CGFloat button = _mode ? MIN(32, floor(content / 6)) : 0;
    CGFloat block = MAX(lines, button), y = bottom - block;
    CGFloat side = MAX(0, MIN(kSampleCoverLimit, MIN(content, floor(y - 24))));
    _art.frame = CGRectMake(round((width - side) / 2), round((y - side) / 2), side, side);
    _art.layer.cornerRadius = SGRModeCoverRadiusFor(_mode, side);
    CGFloat spacing = button ? button + 8 : 0;
    BOOL centered = SGFlag(SGRKeyPlayerCenterTitle, NO);
    BOOL addLeft = (centered && SGInt(SGRKeyPlayerTitleAddSide, 0) != 1) != rtl;
    BOOL moreLeft = (centered && SGInt(SGRKeyPlayerTitleMoreSide, 1) == 0) != rtl;
    CGFloat gutter = spacing * (addLeft == moreLeft ? 2 : 1);
    CGFloat x = inset + (centered || rtl ? gutter : 0);
    CGFloat textWidth = MAX(0, content - gutter * (centered ? 2 : 1));
    _track.textAlignment = _artist.textAlignment = centered ? NSTextAlignmentCenter : rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _track.frame = CGRectMake(x, y + floor((block - lines) / 2), textWidth, title);
    _artist.frame = CGRectMake(x, CGRectGetMaxY(_track.frame) + 2, textWidth, artist);
    if (_mode) {
        CGFloat other = width - inset - button;
        CGFloat inside = addLeft == moreLeft ? spacing : 0;
        _favorite.frame = CGRectMake(addLeft ? inset + inside : other - inside, y + (block - button) / 2, button, button);
        _more.frame = CGRectMake(moreLeft ? inset : other, y + (block - button) / 2, button, button);
        BOOL headerGlass = SGEnabled(SGRKeyPlayerHeaderGlass);
        sampleGlass(_favorite, headerGlass, NO);
        sampleGlass(_more, headerGlass, NO);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shade.frame = CGRectMake(0, y - 40, width, height - y + 40);
    [CATransaction commit];
}

- (void)layoutFrameChoiceForWidth:(CGFloat)width {
    // Reserve the two insets, the eye and its gap. Keep translated names
    // available to VoiceOver when only the symbols fit.
    BOOL icons = width - 72 < MAX(156, _frameTextWidth);
    if (width <= 0 || icons == _frameIcons) return;
    _frameIcons = icons;
    NSArray *symbols = @[@"house.fill", @"play.rectangle.fill", @"music.note.list"];
    for (NSUInteger i = 0; i < _frameTitles.count; ++i) {
        if (icons) {
            UIImage *image = [[UIImage systemImageNamed:symbols[i]] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            image.accessibilityLabel = _frameTitles[i];
            [_frameChoice setImage:image forSegmentAtIndex:i];
        } else {
            [_frameChoice setTitle:_frameTitles[i] forSegmentAtIndex:i];
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect frame = self.bounds;
    // The controller can finish layout before the stack resizes this sample.
    [self layoutFrameChoiceForWidth:frame.size.width];
    BOOL photoOnly = _panel.hidden;
    _scene.contentMode = photoOnly ? UIViewContentModeScaleAspectFit : UIViewContentModeScaleAspectFill;
    _backdrop.hidden = !_player || photoOnly || _usesModePhoto || _black || UIAccessibilityIsReduceTransparencyEnabled();
    if (_backdrop && !_backdrop.hidden) _backdrop.frame = frame;
    BOOL cinema = _usesModePhoto && SGModeCinema(_mode) != NULL;
    if (photoOnly || (_player && cinema)) {
        frame.origin.y += kSampleToolbarHeight;
        frame.size.height = MAX(0, frame.size.height - kSampleToolbarHeight);
    }
    if (_player && cinema && !photoOnly) {
        CGFloat width = MIN(frame.size.width, frame.size.height * 9 / 19.5);
        frame.origin.x = (frame.size.width - width) / 2;
        frame.size.width = width;
        if (_poster) frame = SGRPosterFrame(frame, _scene.image.size);
    }
    _scene.frame = frame;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shade.hidden = !_player;
    _deck.hidden = !_poster || photoOnly;
    _deck.frame = _scene.bounds;
    _deck.locations = SGRPosterStops(_scene.bounds.size);
    [CATransaction commit];
    CGFloat w = CGRectGetWidth(self.bounds) - 28, h = 76;
    _panel.alpha = w < 160 ? 0 : 1;
    if (w < 160 || photoOnly) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (_playlist && !_playlist.hidden) {
        _panel.frame = CGRectMake(0, kSampleToolbarHeight, self.bounds.size.width,
                                  MAX(0, self.bounds.size.height - kSampleToolbarHeight));
        // Resolve direction once on the same host as the mini and full player.
        // UIKit may lay out this nested preview before its traits propagate.
        UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft
                                                   : UISemanticContentAttributeForceLeftToRight;
        if (_playlist.semanticContentAttribute != direction) _playlist.semanticContentAttribute = direction;
        _playlist.frame = _panel.bounds;
        [_playlist setNeedsLayout];
        return;
    }
    if (_player) {
        [self layoutPlayerRTL:rtl];
        return;
    }
    CGFloat top = _mode ? CGRectGetHeight(self.bounds) - h - 14 : (CGRectGetHeight(self.bounds) - h) / 2;
    _panel.frame = CGRectMake(14, MAX(kSampleToolbarHeight, top), w, h);
    static char miniKey;
    _miniGlass = SGGlassFor(_panel, &miniKey);
    _miniGlass.hidden = NO;
    _miniGlass.frame = _panel.bounds;
    CGFloat radius = _mode ? SGRModeSurfaceRadiusFor(_mode, SGRModeBar, h) : 24;
    SGShapeGlass(_miniGlass, radius, NO);
    CGFloat side = w < 215 ? 40 : 48, inset = 12;
    _art.frame = CGRectMake(rtl ? w - side - inset : inset, (h - side) / 2, side, side);
    _art.layer.cornerRadius = _mode ? SGRModeMiniCoverRadiusFor(_mode, side, h) : side / 2;
    _art.layer.cornerCurve = _art.layer.cornerRadius >= side / 2 ? kCACornerCurveCircular : kCACornerCurveContinuous;
    _glyph.frame = CGRectMake(rtl ? 10 : w - 46, (h - 36) / 2, 36, 36);
    CGFloat start = inset + side + 10, end = 52, x = rtl ? end : start;
    _track.textAlignment = _artist.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _track.frame = CGRectMake(x, 16, w - start - end, 22);
    _artist.frame = CGRectMake(x, 38, w - start - end, 19);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _face.opacity = SGRCinemaBarOpacity();
    _face.frame = _panel.bounds;
    _face.cornerRadius = radius;
    [CATransaction commit];
    [self placeRail:CGRectMake(20, h - 7, w - 40, 2) rtl:rtl];
}
@end

static UILabel *caption(UIFontTextStyle style, UIColor *ink) {
    UILabel *label = [UILabel new];
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.textColor = ink;
    return label;
}

@interface SGModePickerController : UIViewController <UIScrollViewDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, copy) NSArray<NSString *> *names, *notes;
@end

@implementation SGModePickerController {
    SGModeSample *_sample;
    NSLayoutConstraint *_homeHeight, *_playerHeight, *_minimumHeight;
    UIScrollView *_strip;
    UISegmentedControl *_collection;
    SGVisualMode _lastChoice[2];
    NSOperation *_thumbnails[SGModeCount];
    CGRect _preparedStrip;
    CGSize _stripSize;
    BOOL _stripRTL;
    NSArray<UIButton *> *_chips;
    UILabel *_name, *_detail, *_credit, *_amount, *_hint;
    UIStackView *_adjustment;
    UISlider *_strength;
    UIButton *_eye;
    SGVisualMode _choice;
    NSInteger _percent[SGModeCount];
    NSBundle *_bundle;
    NSOperationQueue *_images;
    NSOperation *_requestedPhoto, *_requestedPoster;
    UIImage *_photoImage, *_posterImage;
    BOOL _hasPoster;
    NSString *_frameAsset;
    BOOL _reveal;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = UIColor.blackColor;
    self.title = SGL(@"settings.visual_mode.title", @"Mode");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"common.save", @"Save")
        style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    _bundle = SGResourceBundle();
    _images = [NSOperationQueue new];
    _images.maxConcurrentOperationCount = 1;
    _images.qualityOfService = NSQualityOfServiceUserInitiated;
    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];
    UIStackView *column = [UIStackView new];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 12;
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:column];
    _collection = [[UISegmentedControl alloc] initWithItems:@[
        SGL(@"settings.home.layout.classic", @"Classic"), SGL(@"settings.player.landscape.cinema", @"Cinema")]];
    _collection.accessibilityIdentifier = @"spotifix.collection";
    [_collection addTarget:self action:@selector(changeCollection) forControlEvents:UIControlEventValueChanged];
    [column addArrangedSubview:_collection];
    _sample = [SGModeSample new];
    [column addArrangedSubview:_sample];
    _eye = [UIButton buttonWithType:UIButtonTypeSystem];
    _eye.tintColor = UIColor.whiteColor;
    _eye.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    _eye.layer.cornerRadius = 22;
    _eye.translatesAutoresizingMaskIntoConstraints = NO;
    [_eye addTarget:self action:@selector(togglePhoto) forControlEvents:UIControlEventTouchUpInside];
    [_sample addSubview:_eye];
    [_sample.frameChoice addTarget:self action:@selector(loadFrame) forControlEvents:UIControlEventValueChanged];
    for (NSInteger i = 0; i < 2; ++i) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipe:)];
        swipe.delegate = self;
        swipe.direction = i ? UISwipeGestureRecognizerDirectionLeft : UISwipeGestureRecognizerDirectionRight;
        [_sample addGestureRecognizer:swipe];
    }

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.delegate = self;
    _strip.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [column addArrangedSubview:_strip];
    [self makeStrip];
    _name = caption(UIFontTextStyleTitle2, UIColor.whiteColor);
    _name.accessibilityTraits |= UIAccessibilityTraitHeader;
    _detail = caption(UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);
    _credit = caption(UIFontTextStyleFootnote, UIColor.secondaryLabelColor);
    for (UILabel *label in @[_name, _detail, _credit]) {
        [column addArrangedSubview:label];
        [column setCustomSpacing:5 afterView:label];
    }
    [column setCustomSpacing:14 afterView:_credit];
    UILabel *strengthTitle = caption(UIFontTextStyleBody, UIColor.whiteColor);
    strengthTitle.text = SGL(@"settings.visual_mode.strength", @"Photo strength");
    _amount = caption(UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);
    [_amount setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[strengthTitle, _amount]];
    row.spacing = 10;
    _strength = [UISlider new];
    _strength.maximumValue = 100;
    _strength.accessibilityLabel = strengthTitle.text;
    _strength.accessibilityIdentifier = @"spotifix.mode.strength";
    [_strength addTarget:self action:@selector(adjust) forControlEvents:UIControlEventValueChanged];
    [_strength.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    _adjustment = [[UIStackView alloc] initWithArrangedSubviews:@[row, _strength]];
    _adjustment.axis = UILayoutConstraintAxisVertical;
    [column addArrangedSubview:_adjustment];
    _hint = caption(UIFontTextStyleFootnote, UIColor.secondaryLabelColor);
    [column addArrangedSubview:_hint];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *frame = scroll.frameLayoutGuide, *content = scroll.contentLayoutGuide;
    NSLayoutConstraint *width = [column.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-32];
    width.priority = 999;
    _homeHeight = [_sample.heightAnchor constraintEqualToAnchor:_sample.widthAnchor multiplier:0.83];
    _playerHeight = [_sample.heightAnchor constraintEqualToAnchor:_sample.widthAnchor multiplier:1.36];
    // Grow vertically inside the scroll view on narrow split-screen layouts.
    _playerHeight.priority = _homeHeight.priority = 998;
    _minimumHeight = [_sample.heightAnchor constraintGreaterThanOrEqualToConstant:174];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:frame.widthAnchor],
        [column.centerXAnchor constraintEqualToAnchor:content.centerXAnchor],
        [column.topAnchor constraintEqualToAnchor:content.topAnchor constant:10],
        [column.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-28],
        width, [column.widthAnchor constraintLessThanOrEqualToConstant:460],
        _homeHeight, _minimumHeight,
        [_eye.widthAnchor constraintEqualToConstant:44], [_eye.heightAnchor constraintEqualToConstant:44],
        [_eye.topAnchor constraintEqualToAnchor:_sample.topAnchor constant:10],
        [_eye.trailingAnchor constraintEqualToAnchor:_sample.trailingAnchor constant:-10],
        [_sample.frameChoice.leadingAnchor constraintEqualToAnchor:_sample.leadingAnchor constant:10],
        [_sample.frameChoice.trailingAnchor constraintLessThanOrEqualToAnchor:_eye.leadingAnchor constant:-8],
        [_sample.frameChoice.centerYAnchor constraintEqualToAnchor:_eye.centerYAnchor],
        [_sample.frameChoice.heightAnchor constraintGreaterThanOrEqualToConstant:40],
        [_strip.heightAnchor constraintEqualToConstant:92],
    ]];
    NSInteger initial = SGInt(SGKeyVisualMode, SGModeNormal);
    SGVisualMode mode = (NSUInteger)initial < SGModeCount ? (SGVisualMode)initial : SGModeNormal;
    _lastChoice[0] = SGModeFilmStyle(mode) ? SGModeNormal : mode;
    _lastChoice[1] = SGModeCinema(mode) ? mode : SGModeNightCity;
    _collection.selectedSegmentIndex = SGModeCinema(mode) ? 1 : 0;
    [self changeCollection];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(contrastChanged:)
        name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(contrastChanged:)
        name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
}

- (void)contrastChanged:(NSNotification *)note {
    [self refreshStrength];
    [_sample setNeedsLayout];
}

- (void)makeStrip {
    NSMutableArray *chips = [NSMutableArray array];
    for (NSInteger i = 0; i < SGModeCount; ++i) {
        SGVisualMode mode = (SGVisualMode)i;
        _percent[i] = SGModePhotoStrength(mode);
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
        chip.tag = i;
        chip.accessibilityLabel = self.names[i];
        chip.accessibilityIdentifier = [NSString stringWithFormat:@"spotifix.mode.%ld", (long)i];
        chip.imageView.contentMode = UIViewContentModeScaleAspectFill;
        chip.clipsToBounds = YES;
        chip.layer.cornerRadius = 10;
        chip.layer.borderColor = UIColor.whiteColor.CGColor;
        chip.backgroundColor = UIColor.secondarySystemBackgroundColor;
        chip.tintColor = UIColor.whiteColor;
        [chip addTarget:self action:@selector(pick:) forControlEvents:UIControlEventTouchUpInside];
        [chips addObject:chip];
        [_strip addSubview:chip];
        if (mode == SGModeNormal) {
            [chip setImage:[UIImage systemImageNamed:@"circle.lefthalf.filled"] forState:UIControlStateNormal];
            chip.imageView.contentMode = UIViewContentModeCenter;
            continue;
        }
        chip.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
        chip.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
    }
    _chips = [chips copy];
}

- (void)changeCollection {
    NSInteger group = _collection.selectedSegmentIndex;
    if (group < 0 || group > 1) return;
    for (UIButton *chip in _chips) {
        SGVisualMode mode = (SGVisualMode)chip.tag;
        const SGCinemaStyle *film = SGModeCinema(mode);
        chip.hidden = group ? !film : SGModeFilmStyle(mode);
        if (chip.hidden) continue;
        chip.accessibilityLabel = group ? film->film : self.names[mode];
    }
    _stripSize = CGSizeZero;
    _sample.frameChoice.selectedSegmentIndex = SGSampleHome;
    [self selectMode:_lastChoice[group]];
}

// A collection change can expose twenty buttons before a horizontal stack
// has moved them out of the same collapsed frame. Place the fixed-size cells
// before revealing a selection or deciding which photos to decode.
- (void)layoutStrip {
    CGSize size = _strip.bounds.size;
    BOOL rtl = _strip.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (_stripRTL == rtl && CGSizeEqualToSize(size, _stripSize)) return;
    _stripSize = size;
    _stripRTL = rtl;
    _reveal = YES;
    _preparedStrip = CGRectNull;
    NSUInteger count = 0;
    for (UIButton *chip in _chips) if (!chip.hidden) ++count;
    CGFloat stride = kChipWidth + kChipGap;
    CGFloat width = MAX(size.width, stride * count - kChipGap);
    CGFloat x = rtl ? width - kChipWidth : 0, y = floor((size.height - kChipHeight) / 2);
    for (UIButton *chip in _chips) {
        if (chip.hidden) continue;
        chip.frame = CGRectMake(x, y, kChipWidth, kChipHeight);
        x += rtl ? -stride : stride;
    }
    _strip.contentSize = CGSizeMake(width, size.height);
}

// Prepare the visible strip and its neighbours. A fast swipe can skip whole
// groups of stills. Leave already-decoded thumbnails on their buttons.
- (void)prepareThumbnails {
    CGRect bounds = _strip.bounds;
    if (CGRectIsEmpty(bounds) || CGRectContainsRect(_preparedStrip, bounds)) return;
    _preparedStrip = CGRectInset(bounds, -32, 0);
    CGRect nearby = CGRectInset(bounds, -96, 0);
    for (UIButton *chip in _chips) {
        SGVisualMode mode = (SGVisualMode)chip.tag;
        if (!mode || chip.currentImage) continue;
        NSOperation *pending = _thumbnails[mode];
        if (chip.hidden || !CGRectIntersectsRect(nearby, chip.frame)) {
            if (pending && !pending.executing) {
                [pending cancel];
                _thumbnails[mode] = nil;
            }
            continue;
        }
        if (pending) continue;
        NSBundle *bundle = _bundle;
        __weak UIButton *weakChip = chip;
        NSBlockOperation *request = [NSBlockOperation blockOperationWithBlock:^{
            UIImage *photo = SGModePhotoPreview(bundle, mode);
            if (photo) dispatch_async(dispatch_get_main_queue(), ^{
                [weakChip setImage:photo forState:UIControlStateNormal];
            });
        }];
        _thumbnails[mode] = request;
        [_images addOperation:request];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (scroll == _strip && !_reveal) [self prepareThumbnails];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController.viewControllers.firstObject == self)
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
            target:self action:@selector(close)];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (CGRectIsEmpty(_strip.bounds)) return;
    [self layoutStrip];
    if (_reveal) {
        UIButton *chip = _chips[_choice];
        [_strip scrollRectToVisible:CGRectInset(chip.frame, -8, 0) animated:NO];
        _reveal = NO;
    }
    [self prepareThumbnails];
}

- (void)dealloc {
    [_images cancelAllOperations];
}

- (void)pick:(UIButton *)chip {
    if (chip.tag != _choice) [self selectMode:(SGVisualMode)chip.tag];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    // Dragging the selected segment must never change the mode underneath it.
    return [touch locationInView:_sample].y >= kSampleToolbarHeight;
}

- (void)swipe:(UISwipeGestureRecognizer *)swipe {
    BOOL left = swipe.direction == UISwipeGestureRecognizerDirectionLeft;
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSInteger step = left != rtl ? 1 : -1;
    for (NSInteger next = _choice + step; next >= 0 && next < SGModeCount; next += step) {
        if (_chips[next].hidden) continue;
        [self selectMode:(SGVisualMode)next];
        break;
    }
}

- (void)setPhotoOnly:(BOOL)photoOnly {
    _sample.panel.hidden = photoOnly;
    [self loadPhoto];
    [_sample setNeedsLayout];
    _eye.accessibilityLabel = photoOnly ? SGL(@"settings.visual_mode.show_player", @"Show controls")
                                        : SGL(@"settings.visual_mode.show_photo", @"Show photo only");
    [_eye setImage:[UIImage systemImageNamed:photoOnly ? @"eye.slash" : @"eye"] forState:UIControlStateNormal];
    [self refreshStrength];
}

- (void)togglePhoto {
    [self setPhotoOnly:!_sample.panel.hidden];
}

- (void)refreshStrength {
    _amount.text = [NSString stringWithFormat:@"%ld%%", (long)_percent[_choice]];
    _strength.accessibilityValue = _amount.text;
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled();
    _sample.scene.alpha = _sample.panel.hidden ? 1 : _sample.player
        ? SGModePlayerOpacity(_choice, contrast, _percent[_choice])
        : SGModeSceneLimit(_choice, contrast) * _percent[_choice] / 100.0;
}

- (void)adjust {
    _percent[_choice] = lround(_strength.value);
    if (_sample.panel.hidden) [self setPhotoOnly:NO];
    else [self refreshStrength];
}

- (void)selectMode:(SGVisualMode)mode {
    if (_choice != mode) {
        [_requestedPhoto cancel];
        [_requestedPoster cancel];
        _requestedPhoto = _requestedPoster = nil;
        _photoImage = _posterImage = nil;
        _hasPoster = NO;
        _frameAsset = nil;
    }
    _choice = mode;
    _lastChoice[_collection.selectedSegmentIndex == 1] = mode;
    const SGCinemaStyle *film = SGModeCinema(mode);
    _reveal = YES;
    [self.view setNeedsLayout];
    for (UIButton *chip in _chips) {
        BOOL selected = chip.tag == mode;
        chip.layer.borderWidth = selected ? 3 : 0;
        chip.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    }
    _name.text = _collection.selectedSegmentIndex && film && !SGModeFilmStyle(mode)
        ? [NSString stringWithFormat:@"%@ · %@", self.names[mode], film->film] : self.names[mode];
    _detail.text = self.notes[mode];
    _hint.text = mode ? SGL(@"settings.visual_mode.footer", @"Swipe to compare. At 0% you keep the controls without the photo. Choose Default in Background to see photos. Switching modes requires a restart.") : nil;
    _hint.hidden = !mode;
    _eye.hidden = !mode;
    _strength.minimumTrackTintColor = mode ? SGRModeAccentFor(mode) : UIColor.whiteColor;
    _strength.value = _percent[mode];
    [self loadFrame];
}

- (void)loadFrame {
    SGVisualMode mode = _choice;
    SGModeSampleSurface surface = (SGModeSampleSurface)_sample.frameChoice.selectedSegmentIndex;
    BOOL expanded = surface != SGSampleHome;
    [_sample showMode:mode name:_name.text surface:surface];
    if (_playerHeight.active != expanded) {
        _minimumHeight.constant = expanded ? 320 : 174;
        (expanded ? _homeHeight : _playerHeight).active = NO;
        (expanded ? _playerHeight : _homeHeight).active = YES;
    }
    [self setPhotoOnly:mode && _sample.panel.hidden];
}

- (void)loadPhoto {
    SGVisualMode mode = _choice;
    BOOL player = _sample.player;
    _adjustment.hidden = !_sample.usesModePhoto;
    _sample.scene.hidden = !_sample.usesModePhoto && !_sample.panel.hidden;
    if (_sample.scene.hidden) {
        _frameAsset = nil;
        _sample.scene.image = nil;
        _sample.poster = NO;
        _credit.hidden = YES;
        return;
    }
    // Only Cinema's full player changes the image. Keep the shared photo
    // in place when possible, including a decode that's still in flight.
    const SGCinemaStyle *film = SGModeCinema(mode);
    NSString *poster = film && player ? film->poster : nil;
    NSString *asset = poster ?: SGModeWallpaperName(mode);
    if ([_frameAsset isEqualToString:asset]) return;
    _frameAsset = asset;
    NSDictionary *credit = poster ? nil : SGModePhotoCredit(_bundle, mode);
    _credit.text = credit[@"archive"] ?: (credit ? [NSString stringWithFormat:@"%@ · %@", credit[@"artist"], credit[@"license"]] : nil);
    _credit.hidden = !_credit.text.length;
    // Keep at most one wallpaper and one poster for the selected mode.
    // Switching surfaces reuses both pending operations and decoded images.
    _sample.poster = poster && _hasPoster && mode != SGModeNightCity;
    _sample.scene.image = poster ? _posterImage : mode ? (_photoImage ?: _chips[mode].currentImage) : nil;
    if (!mode || (poster ? _requestedPoster : _requestedPhoto)) return;
    NSBundle *bundle = _bundle;
    __weak SGModePickerController *weakSelf = self;
    NSBlockOperation *request = [NSBlockOperation new];
    __weak NSBlockOperation *weakRequest = request;
    [request addExecutionBlock:^{
        NSBlockOperation *job = weakRequest;
        if (!job || job.cancelled) return;
        UIImage *photo = nil;
        if (poster && bundle) {
            UIImage *frame = [UIImage imageWithContentsOfFile:[bundle.resourcePath stringByAppendingPathComponent:poster]];
            photo = [frame imageByPreparingThumbnailOfSize:CGSizeMake(720, 850)];
        }
        BOOL hasPoster = photo != nil;
        if (!photo && !job.cancelled) photo = SGModePickerPhoto(bundle, mode);
        if (photo && !job.cancelled) dispatch_async(dispatch_get_main_queue(), ^{
            SGModePickerController *page = weakSelf;
            if (!page || job.cancelled || job != (poster ? page->_requestedPoster : page->_requestedPhoto)) return;
            if (poster) {
                page->_posterImage = photo;
                page->_hasPoster = hasPoster;
            } else {
                page->_photoImage = photo;
            }
            if ([page->_frameAsset isEqualToString:asset]) {
                page->_sample.poster = hasPoster && mode != SGModeNightCity;
                page->_sample.scene.image = photo;
                [page->_sample setNeedsLayout];
            }
        });
    }];
    request.queuePriority = NSOperationQueuePriorityVeryHigh;
    if (poster) _requestedPoster = request;
    else _requestedPhoto = request;
    [_images addOperation:request];
}

- (void)closeWithCompletion:(void (^)(void))completion {
    UINavigationController *nav = self.navigationController;
    if (nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
        if (completion && ![nav.transitionCoordinator animateAlongsideTransition:nil
            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) { completion(); }]) completion();
    } else {
        [self dismissViewControllerAnimated:YES completion:completion];
    }
}

- (void)close {
    [self closeWithCompletion:nil];
}

- (void)save {
    SGVisualMode live = SGCurrentVisualMode();
    BOOL refresh = live && SGModePhotoStrength(live) != _percent[live];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *strengths = [NSMutableDictionary dictionary];
    for (NSInteger i = 1; i < SGModeCount; ++i) {
        if (_percent[i] != 100) strengths[SGModePhotoKey((SGVisualMode)i)] = @(_percent[i]);
    }
    if (![strengths isEqualToDictionary:[defaults dictionaryForKey:SGKeyModeStrengths] ?: @{}]) {
        if (strengths.count) [defaults setObject:strengths forKey:SGKeyModeStrengths];
        else [defaults removeObjectForKey:SGKeyModeStrengths];
        SGPrefsChanged();
    }
    if (_choice != SGInt(SGKeyVisualMode, SGModeNormal)) SGSetInt(SGKeyVisualMode, _choice);
    if (refresh) [NSNotificationCenter.defaultCenter postNotificationName:SGModeStrengthDidChange object:nil];
    if (_choice == live) [self close];
    else [self closeWithCompletion:^{
        SGOfferRestart(SGL(@"settings.visual_mode.restart", @"Restart Spotify to apply the new mode."));
    }];
}
@end

UIViewController *SGModePicker(NSArray<NSString *> *names, NSArray<NSString *> *notes) {
    SGModePickerController *page = [SGModePickerController new];
    page.names = names;
    page.notes = notes;
    return page;
}
