// Player redesign: the lyrics turn sideways with the phone onto a landscape screen of their own. By default
// the cover is on the left with the title, artist and controls under it, and the lines are on the right.
// A track without lines keeps the screen: the cover grows to the screen's height with the title and the
// controls beside it, until a track with lines comes on. With Landscape player on, the player turns too while
// its lyrics are closed, onto the same screen laid out as for a track without lines.
// The controls fade after a few seconds without a touch and come back at a tap, as in the player: the
// tap that brings them back lands on a clear shield over the screen, so it never seeks. The button beside
// the title turns the screen back to portrait, as VoiceOver's escape does, for a phone held flat or on its
// side; the screen stays shut then until the phone has stood upright again.
//
// Spotify's iPhone Info.plist allows portrait only, and UIKit asks the app delegate's
// -application:supportedInterfaceOrientationsForWindow: in its place where there is one. So the delegate
// answers landscape for this screen's own window and portrait for every other, and the scene is asked to
// turn while the window is up. Spotify's own windows never turn.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGPowerMode.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRModeRail.h"
#import "Redesigned/Kit/SGRModeTransport.h"
#import "Redesigned/Kit/SGRAdaptiveLayout.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#if SG_CLOVER
#import "Redesigned/ShaderPort/SGRShaderPlayer.h"
#endif
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Player.h"
#import "Redesigned/Player/PlayerTransport.h"
#import "PlayerCoverCD.h"

static const CGFloat kSide = 32, kCoverGap = 16, kControlSide = 44, kColumnShare = 0.38;
// The title and the controls beside the cover of a track without lines.
static const CGFloat kBareInfoWidth = 300, kBareControlsWidth = 200;
static const NSTimeInterval kLandscapeRest = 4;

static UIWindow *sg_window;
static __weak UIWindow *sg_opaqueWindow;

BOOL SGRPlayerLandscapeCovers(UIWindow *window) {
    return sg_opaqueWindow && window && sg_opaqueWindow.windowScene == window.windowScene && window.windowLevel < sg_opaqueWindow.windowLevel;
}

static void didReveal(UIWindow *window) {
    if (!window || window != sg_window || window == sg_opaqueWindow) return;
    sg_opaqueWindow = window;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
}
// A manual close lasts until portrait or the end of this presentation. The
// phone may turn upright while we are unsubscribed between presentations.
static __weak UIViewController *sg_shutPlayer;
// Spotify's player (NowPlayingViewController) once laid out in a window, until it goes: the screen goes up in its
// scene, and only while it is on screen.
static __weak UIViewController *sg_player;
static __weak UIViewController *sg_dismissingPlayer;
static void syncOrientationSubscription(void);

// The auxiliary window is only for a full-screen, portrait-locked phone.
// An unfolded scene handles its own rotation. A compact Split View can have
// the same traits as the outer screen, but occupies only part of its display.
static BOOL sceneManagesRotation(UIWindow *window) {
    if (SGRRegularPhoneCanvas(window.traitCollection)) return YES;
    if (@available(iOS 27.0, *)) {
        UIWindowScene *scene = window.windowScene;
        if (!scene) return NO;
        id<UICoordinateSpace> screen = scene.screen.coordinateSpace;
        CGRect frame = [window convertRect:window.bounds toCoordinateSpace:screen];
        return CGRectGetWidth(frame) + 1 < CGRectGetWidth(screen.bounds) ||
               CGRectGetHeight(frame) + 1 < CGRectGetHeight(screen.bounds);
    }
    return NO;
}

#pragma mark - the screen

typedef NS_ENUM(NSUInteger, LandscapeScrub) {
    LandscapeScrubIdle, LandscapeScrubDragging, LandscapeScrubInterrupted
};

@interface SGRLandscapeLyricsController : UIViewController <SGPlayerStateObserver, UIGestureRecognizerDelegate>
@end

@implementation SGRLandscapeLyricsController {
    SGRArtworkField *_field;
    UIView *_backdrop;
    SGRPlayerBackgroundKind _background;
    CGSize _laidOutSize;
    UIImageView *_cover;
    UIView *_scrim;
    UILabel *_clock, *_elapsed, *_remaining;
    UISlider *_progress;
    CALayer *_modeRail;
    CGRect _railBounds, _railFrame;
    UIControlState _railState;
    UIUserInterfaceLayoutDirection _railDirection;
    CGFloat _railScale, _railShare;
    float _railMaximum;
    BOOL _railMeasured, _railRTL;
    NSTimer *_clockTimer, *_progressTimer;
    NSInteger _elapsedSecond, _remainingSecond;
    BOOL _progressActive, _hasPosition, _advancing;
    LandscapeScrub _scrub;
    BOOL _visible, _closing, _cinema, _right, _lyricsFirst, _tapOnly, _awake;
    SGRPlayerCoverCDView *_cd;
    SGMarqueeLabel *_title, *_artist;
    UIStackView *_controls;
    UIButton *_play, *_close;
    UIView *_stage;   // the lines' own view: the karaoke view dims every sibling it has
    SGRKaraokeView *_lyrics;
    NSTimer *_rest;
    UITapGestureRecognizer *_hide;   // only while the controls are up
    UIView *_shield;                 // only while they are not: the touch that brings them back
    BOOL _bare;                      // the track playing has no lines: the cover takes the screen
    BOOL _inactive, _sceneBackgrounded;
    NSString *_track;
}

// Portrait once the screen is on its way out, or the scene could not turn back while it fades.
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    if (sceneManagesRotation(self.viewIfLoaded.window)) return UIInterfaceOrientationMaskAll;
    return sg_window.rootViewController == self ? UIInterfaceOrientationMaskLandscape : UIInterfaceOrientationMaskPortrait;
}

- (BOOL)prefersStatusBarHidden {
    return YES;
}

- (BOOL)prefersHomeIndicatorAutoHidden {
    return YES;
}

// A glyph in a 44pt square, so the touch is as large as the default control whatever the glyph's size.
static UIButton *controlButton(NSString *symbol, CGFloat size, NSString *label, SEL action, id target) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = label;
    [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [button.widthAnchor constraintEqualToConstant:kControlSide].active = YES;
    [button.heightAnchor constraintEqualToConstant:kControlSide].active = YES;
    return button;
}

// The title and the artist at the phone's text size, capped where the column still holds a cover.
- (void)applyFonts {
    _title.font = SGCategoryCappedFont(UIFontTextStyleTitle3, UIFontWeightBold, UIContentSizeCategoryExtraExtraExtraLarge);
    _artist.font = SGCategoryCappedFont(UIFontTextStyleCallout, UIFontWeightRegular, UIContentSizeCategoryExtraExtraExtraLarge);
    if (SGCurrentVisualMode() && SGInt(SGKeyAppFont, -1) == -1) {
        _title.font = SGRModeLabelFont(_title.font, UIFontWeightBold);
        _artist.font = SGRModeLabelFont(_artist.font, UIFontWeightRegular);
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    _railMeasured = NO;
    [self applyFonts];
    [self.view setNeedsLayout];
}

- (void)refreshFieldMode:(NSNotification *)note {
    [self syncBackground:SGPlayerState()];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    // The player's own field behind the screen, so the colors carry over from the portrait player.
    _field = [[SGRArtworkField alloc] initWithFrame:self.view.bounds];
    _field.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshFieldMode:) name:SGOptimizedModeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(clockChanged:) name:UIApplicationSignificantTimeChangeNotification object:nil];
    [self.view addSubview:_field];

    _cover = [UIImageView new];
    SGAlbumCoverMarkOwnedImageView(_cover);
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = (SGRFocus() ? 8.0 : SGRRadiusArtwork);
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:_cover];
    _scrim = [UIView new];
    _scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.62];
    _scrim.userInteractionEnabled = NO;
    [self.view addSubview:_scrim];
    _track = SGURIString(SGPlayerState().track.URI);
    [self syncArtworkAnimated:NO];

    // A title or artist too long for the column scrolls, as the player's own do.
    _title = [SGMarqueeLabel new];
    _title.textColor = UIColor.whiteColor;
    _artist = [SGMarqueeLabel new];
    _artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [self applyFonts];
    [self.view addSubview:_title];
    [self.view addSubview:_artist];
    // Where the Music app keeps a song's ⋯: the way back to the player, for a phone that is not turned back.
    _close = controlButton(@"arrow.down.right.and.arrow.up.left", 17, @"Exit full screen", @selector(turnBack), self);
    [self.view addSubview:_close];

    SGVisualMode mode = SGCurrentVisualMode();
    _play = controlButton(SGRTransportPlaySymbol(NO), mode ? 20 : SGRFocus() ? 34 : 30, @"Pause", @selector(togglePlay), self);
    _controls = [[UIStackView alloc] initWithArrangedSubviews:@[
        controlButton(SGRTransportSkipSymbol(NO), mode ? 14 : 24, @"Previous track", @selector(previous), self), _play,
        controlButton(SGRTransportSkipSymbol(YES), mode ? 14 : 24, @"Next track", @selector(next), self),
    ]];
    if (mode) _play.tintColor = SGRModePlayInk(mode);
    _controls.distribution = UIStackViewDistributionEqualSpacing;
    _controls.alignment = UIStackViewAlignmentCenter;
    [self.view addSubview:_controls];

    _clock = [UILabel new];
    _elapsed = [UILabel new];
    _remaining = [UILabel new];
    for (UILabel *label in @[_clock, _elapsed, _remaining]) {
        label.font = [UIFont monospacedDigitSystemFontOfSize:label == _clock ? 21 : 13 weight:UIFontWeightMedium];
        label.textColor = UIColor.whiteColor;
        label.adjustsFontSizeToFitWidth = YES;
        [self.view addSubview:label];
    }
    if (mode) {
        _clock.font = SGMonospacedDigitsFont(SGRModeLabelFont(_clock.font, UIFontWeightSemibold));
        _clock.textColor = SGRModeRailInk(mode);
        if (mode == SGModeTokyoStereo) _elapsed.textColor = _remaining.textColor = SGColorRGB(0x99F3D7);
    }
    _remaining.textAlignment = NSTextAlignmentRight;
    _progress = [UISlider new];
    _progress.minimumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.9];
    _progress.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.3];
    if (mode) {
        _progress.minimumTrackTintColor = _progress.maximumTrackTintColor = UIColor.clearColor;
        [_progress setThumbImage:SGRModeSliderThumb(mode) forState:UIControlStateNormal];
        _modeRail = SGRModeMakeRail(mode);
        [_progress.layer insertSublayer:_modeRail atIndex:0];
    }
    _progress.accessibilityLabel = SGL(@"settings.player.landscape.progress", @"Playback progress");
    [_progress addTarget:self action:@selector(beginDrag) forControlEvents:UIControlEventTouchDown];
    [_progress addTarget:self action:@selector(progressChanged) forControlEvents:UIControlEventValueChanged];
    [_progress addTarget:self action:@selector(commitDrag) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    [_progress addTarget:self action:@selector(cancelDrag) forControlEvents:UIControlEventTouchCancel];
    [self.view addSubview:_progress];

    _stage = [UIView new];
    [self.view addSubview:_stage];
    _lyrics = [[SGRKaraokeView alloc] initWithFrame:CGRectZero];
    _lyrics.sizePlace = SGRLyricsPlaceFullScreen;
#if SG_CLOVER
    _lyrics.shaderCanvas = _field;
#endif
    _lyrics.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_stage addSubview:_lyrics];
    __weak SGRLandscapeLyricsController *weakSelf = self;
    _lyrics.browsingBegan = ^{
        SGRLandscapeLyricsController *screen = weakSelf;
        if (screen && !screen->_tapOnly) [screen rest];
    };

    _hide = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rest)];
    _hide.delegate = self;
    for (NSString *event in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification,
                              UISceneDidEnterBackgroundNotification, UISceneWillDeactivateNotification, UISceneDidActivateNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(restActivity:) name:event object:nil];
    [self.view addGestureRecognizer:_hide];
    _shield = [[UIView alloc] initWithFrame:self.view.bounds];
    _shield.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _shield.accessibilityElementsHidden = YES;
    [_shield addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(wake)]];
    [_shield addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(wake)]];
    [self landscapeSettingsChanged];
    [self updateBare:YES];
    SGAddPlayerStateObserver(self);
    [self playerStateDidChange:SGPlayerState()];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(artworkChanged)
                                               name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(translatedTitleChanged:)
                                               name:SGTranslatedTitleDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(titleSettingsChanged:)
                                               name:SGTitleTranslationSettingsDidChangeNotification object:nil];
    // The shield is hidden from VoiceOver, so turning it on brings the controls back and keeps them.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(wake)
                                               name:UIAccessibilityVoiceOverStatusDidChangeNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_rest invalidate];
    [_clockTimer invalidate];
    [_progressTimer invalidate];
    SGRLyricsHoldAwake(self, NO);
}

- (void)syncArtworkMotion:(BOOL)advancing withoutClip:(BOOL)withoutClip {
    _advancing = advancing;
    _field.motionHeld = !advancing || _backdrop || (withoutClip && SGRPlayerNoClipHoldEnabled());
    if (_cd) _cd.playbackVisible = advancing && SGFlag(SGRKeyPlayerCoverCD, NO);
}

- (void)syncBackground:(SPTPlayerState *)state {
    SGRPlayerBackgroundKind kind = SGRPlayerBackground();
    if (kind != _background) {
        _background = kind;
        [_backdrop removeFromSuperview];
        _backdrop = SGRPlayerBackdropPreview();
        if (_backdrop) {
            _backdrop.frame = _field.bounds;
            _backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [_field addSubview:_backdrop];
        }
        _field.backdropCovered = _backdrop != nil;
    }
    BOOL withoutClip = SGRPlayerTrackHasNoClip();
    SGRPlayerConfigureField(_field, withoutClip);
    [self syncArtworkMotion:SGPlayerClockRate(state) > 0 withoutClip:withoutClip];
}

- (void)landscapeSettingsChanged {
    [self syncBackground:SGPlayerState()];
    _cinema = SGFlag(SGRKeyLandscapeCinema, NO);
    _right = SGFlag(SGRKeyLandscapeRight, NO);
    _awake = SGFlag(SGRKeyLandscapeAwake, NO);
    BOOL tapOnly = SGFlag(SGRKeyLandscapeTapOnly, NO);
    BOOL first = SGFlag(SGRKeyLandscapeLyricsFirst, NO);
    _clock.hidden = !SGFlag(SGRKeyLandscapeClock, NO);
    _progress.hidden = _elapsed.hidden = _remaining.hidden = !SGFlag(SGRKeyLandscapeProgress, NO);
    _scrim.hidden = !_cinema;
    if (_cinema && SGCurrentVisualMode()) SGRModeRemoveReflection(_cover);
    _cover.layer.cornerRadius = _cinema ? 0 : SGRRadiusArtwork;
    if (_tapOnly != tapOnly) {
        _tapOnly = tapOnly;
        [self wake];
    }
    if (_lyricsFirst != first) {
        _lyricsFirst = first;
        [self updateBare:YES];
    }
    [self syncActivity];
    [self.view setNeedsLayout];
}

- (void)beginClosing {
    _closing = YES;
    _visible = NO;
    [_rest invalidate];
    _rest = nil;
    _progress.enabled = NO;
    [self syncActivity];
}

- (void)retireLyrics {
    _lyrics.renderingSuspended = YES;
}

- (BOOL)hasLandscapeLayout {
    [self.viewIfLoaded layoutIfNeeded];
    return _laidOutSize.height > 0 && _laidOutSize.width > _laidOutSize.height &&
        CGSizeEqualToSize(_laidOutSize, self.viewIfLoaded.bounds.size);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIWindow *window = self.view.window;
    if (window && window == sg_window && sceneManagesRotation(window)) {
        // Unfolding need not send a device-orientation event. Retire the
        // overlay after this layout, without rotating the new scene back.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (window == sg_window && sceneManagesRotation(window)) SGRPlayerShowLandscape(NO);
        });
        return;
    }
    CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    _laidOutSize = CGSizeZero;
    if (CGRectIsEmpty(safe) || safe.size.width <= safe.size.height) return;
    if (!_progress.hidden) {
        CGFloat stamp = 74;
        safe.size.height -= kControlSide;
        CGFloat y = CGRectGetMaxY(safe);
        _elapsed.frame = CGRectMake(CGRectGetMinX(safe) + kSide, y, stamp, kControlSide);
        _remaining.frame = CGRectMake(CGRectGetMaxX(safe) - kSide - stamp, y, stamp, kControlSide);
        _progress.frame = CGRectMake(CGRectGetMaxX(_elapsed.frame), y, safe.size.width - 2 * (kSide + stamp), kControlSide);
        [self updateModeRail:NO];
    }
    CGFloat column = round(safe.size.width * kColumnShare);
    CGFloat left = CGRectGetMinX(safe) + kSide;
    CGFloat titleHeight = ceil(_title.font.lineHeight), artistHeight = ceil(_artist.font.lineHeight);
    CGFloat textHeight = MAX(titleHeight + artistHeight, kControlSide), controlsHeight = kControlSide;
    CGFloat clockHeight = _clock.hidden ? 0 : kSide;
    CGFloat gap = kCoverGap, stack = textHeight + gap + controlsHeight;
    CGFloat info, textTop, controlsWidth, controlsLeft;
    if (_cinema) {
        _cover.frame = _scrim.frame = self.view.bounds;
        info = _bare ? kBareInfoWidth : column - kSide;
        textTop = CGRectGetMaxY(safe) - kSide - stack;
        controlsWidth = MIN(kBareControlsWidth, info);
        controlsLeft = left;
    } else if (_bare) {
        CGFloat side = MIN(safe.size.height - 2 * kSide, safe.size.width - 3 * kSide - kBareControlsWidth);
        info = MIN(kBareInfoWidth, safe.size.width - 3 * kSide - side);
        CGFloat x = CGRectGetMidX(safe) - (side + kSide + info) / 2;
        _cover.frame = CGRectMake(_right ? x + info + kSide : x, CGRectGetMidY(safe) - side / 2, side, side);
        left = _right ? x : x + side + kSide;
        textTop = CGRectGetMidY(safe) - (stack - clockHeight) / 2;
        controlsWidth = MIN(kBareControlsWidth, info);
        controlsLeft = left;
    } else {
        // Budget for the type, clock and 44 pt keys first. Tighten the
        // margins before taking space from the cover or the scrolling title.
        info = MAX(column - kSide, 3 * kControlSide);
        CGFloat freeHeight = safe.size.height - textHeight - controlsHeight - clockHeight;
        CGFloat margin = MIN(kSide, MAX(8, floor((freeHeight - 100) / 3)));
        gap = MIN(kCoverGap, MAX(8, floor((freeHeight - 100 - 2 * margin) / 2)));
        stack = textHeight + gap + controlsHeight;
        CGFloat side = MAX(0, MIN(info, freeHeight - 2 * (margin + gap)));
        if (_right) left = CGRectGetMaxX(safe) - kSide - info;
        CGFloat top = CGRectGetMidY(safe) - (side + gap + stack - clockHeight) / 2;
        _cover.frame = CGRectMake(left + (info - side) / 2, top, side, side);
        textTop = CGRectGetMaxY(_cover.frame) + gap;
        controlsWidth = MAX(info * 0.8, 3 * kControlSide);
        controlsLeft = left + (info - controlsWidth) / 2;
    }
    _clock.frame = CGRectMake(left, (_bare && !_cinema ? textTop : _cinema ? CGRectGetMinY(safe) + 2 * kSide : CGRectGetMinY(_cover.frame)) - clockHeight, info, clockHeight);
    _close.frame = CGRectMake(left + info - kControlSide + 12, textTop + (textHeight - kControlSide) / 2, kControlSide, kControlSide);
    _title.frame = CGRectMake(left, textTop + (textHeight - titleHeight - artistHeight) / 2, info - kControlSide, titleHeight);
    _artist.frame = CGRectMake(left, CGRectGetMaxY(_title.frame), info - kControlSide, artistHeight);
    _controls.frame = CGRectMake(controlsLeft, textTop + textHeight + gap, controlsWidth, controlsHeight);
    if (SGCurrentVisualMode()) {
        [_controls layoutIfNeeded];
        NSArray<UIView *> *keys = _controls.arrangedSubviews;
        for (UIView *key in keys) {
            BOOL play = key == _play;
            SGRModePlaceKey(key, SGCurrentVisualMode(), play, play ? kControlSide : 34, 0);
        }
        SGRModeConnectKeys(_controls, SGCurrentVisualMode(), keys.firstObject, _play, keys.lastObject, NO);
    }
    CGFloat linesLeft = _right && !_cinema ? CGRectGetMinX(safe) : left + info + kSide;
    CGFloat linesRight = _right && !_cinema ? left - kSide : CGRectGetMaxX(safe);
    if (!_bare) _stage.frame = CGRectMake(linesLeft, CGRectGetMinY(safe), linesRight - linesLeft, safe.size.height);
    _lyrics.frame = _stage.bounds;
    BOOL decorate = !_cinema && _bare && SGFlag(SGRKeyPlayerCoverCD, NO);
#if SG_CLOVER
    SGRShaderLandscape(_field, _cover, _bare);
#endif
    if (SGCurrentVisualMode()) {
        if (_cinema || decorate) SGRModeRemoveReflection(_cover);
        else SGRModeFinishCover(_cover);
    }
    if (!decorate && _cd) {
        [_cd removeFromSuperview];
        _cd = nil;
    }
    if (decorate) {
        if (!_cd) {
            _cd = [SGRPlayerCoverCDView new];
            [self.view insertSubview:_cd belowSubview:_cover];
        }
        [_cd placeBehindSleeve:_cover inSlot:_cover.frame];
        _cd.artwork = _cover.image;
        _cd.playbackVisible = _advancing;
    }
    _laidOutSize = self.view.bounds.size;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _visible = YES;
    [self syncActivity];
    [self restartRest];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [self syncActivity];
}

// The window comes up clear and fades in as the scene turns, so the screen is never seen laid out upright.
- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    UIWindow *window = self.view.window;
    if (!window || window != sg_window || size.width <= size.height) return;
    [coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        window.alpha = 1;
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!context.isCancelled) didReveal(window);
    }];
}

- (void)syncArtworkAnimated:(BOOL)animated {
    NSString *owner = nil, *identity = nil;
    UIImage *art = SGRNowPlayingArtwork(&owner, &identity);
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *playing = SGURIString(track.URI);
    if (![owner isEqualToString:playing]) {
        if (art && playing && SGRTrackArtworkSource(track, NULL)) return;
        art = nil;
    }
    _cd.artwork = art;
    if (!art) {
        _cover.image = nil;
        [_field clearArtwork];
        return;
    }
    if (animated && _cover.image != art) {
        // On the field's clock, so the cover and the colors behind it change as one.
        UIImageView *cover = _cover;
        [UIView transitionWithView:cover duration:SGRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{ cover.image = art; } completion:nil];
    } else {
        _cover.image = art;
    }
    [_field setArtwork:art identity:identity animated:animated];
}

- (void)artworkChanged {
    [self syncArtworkAnimated:YES];
}

// A state report may precede the lyrics watcher's new grace. Only its verdict can expand the cover.
- (void)updateBare:(BOOL)mayGoBare {
    BOOL bare = SGRPlayerLyricsOpen()
        ? (!SGRPlayerLyricsAvailable() && (mayGoBare ? SGRPlayerLyricsNone() : _bare))
        : !(_lyricsFirst && SGRPlayerLyricsAvailable() && SGKaraokeLinesForTrack(SGKaraokePlayingTrack()).count);
    if (bare == _bare) return;
    _bare = bare;
    SGLog(@"redesign player: landscape %@", bare ? @"without lines, the cover takes the screen" : @"with lines");
    // The lines leave the window while they are away, so their display link stops with them.
    if (!bare) [self.view insertSubview:_stage aboveSubview:_controls];
    UIView *stage = _stage;
    void (^change)(void) = ^{
        [self.view setNeedsLayout];
        [self.view layoutIfNeeded];
        stage.alpha = bare ? 0 : 1;
    };
    void (^done)(BOOL) = ^(BOOL finished) {
        if (self->_bare) [stage removeFromSuperview];
    };
    if (self.view.window) SGRAnimateLayout(self.view, change, done);
    else {
        change();
        done(YES);
    }
    // Without lines there is nothing to read past the controls, so they stay.
    if (bare) [self wake];
    else [self restartRest];
}

// A late title must not wake the controls, restart the idle timer, or alter playback state.
- (void)updateTitleForState:(SPTPlayerState *)state {
    if (!state) return;
    // The title and artist as the player shows them, simplified or translated (PlayerTitle.x).
    NSString *artist = nil, *uri = SGURIString(state.track.URI);
    NSString *track = [uri hasPrefix:@"spotify:track:"] ? [uri substringFromIndex:@"spotify:track:".length] : nil;
    _title.text = SGRShownTitle(track, state.track.trackTitle, state.track.artistName, &artist);
    _artist.text = artist;
}
- (void)translatedTitleChanged:(NSNotification *)note {
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    NSString *track = [uri hasPrefix:@"spotify:track:"] ? [uri substringFromIndex:@"spotify:track:".length] : nil;
    if (track && [note.object isEqual:track]) [self updateTitleForState:state];
}
- (void)titleSettingsChanged:(NSNotification *)note { [self updateTitleForState:SGPlayerState()]; }

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self syncBackground:state];
    NSString *track = SGURIString(state.track.URI);
    if (track != _track && ![track isEqualToString:_track]) {
        if (_scrub == LandscapeScrubDragging) _scrub = LandscapeScrubInterrupted;
        _track = track;
        [self syncArtworkAnimated:YES];
    }
    [self syncActivity];
    if (!state) return;
    [self updateBare:NO];
    [self updateTitleForState:state];
    [_play setImage:[UIImage systemImageNamed:SGRTransportPlaySymbol(state.isPaused) withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:SGCurrentVisualMode() ? 20 : SGRFocus() ? 34 : 30 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
    _play.accessibilityLabel = state.isPaused ? SGL(@"settings.player.landscape.play", @"Play") : SGL(@"settings.player.landscape.pause", @"Pause");
    // A pause brings the controls back and keeps them; playing again, from here or anywhere, starts the
    // clock. The tap on the play button cannot: the state saying so arrives a beat after it.
    if (state.isPaused) [self setControlsShown:YES];
    else if (!_rest && !_shield.superview) [self restartRest];
}

#pragma mark - controls

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isDescendantOfView:_progress];
}

static NSString *timeLabel(double seconds) {
    NSInteger total = (NSInteger)seconds;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

// Follow UISlider's actual thumb centers so a drag and a VoiceOver step land
// on the same mark. The existing position callbacks drive the fill.
- (void)updateModeRail:(BOOL)interactive {
    if (!_modeRail || _progress.hidden) return;
    CGRect bounds = _progress.bounds;
    UIControlState state = _progress.state;
    UIUserInterfaceLayoutDirection direction = _progress.effectiveUserInterfaceLayoutDirection;
    CGFloat scale = _progress.traitCollection.displayScale ?: 1;
    float end = _progress.maximumValue;
    CGFloat share = end > 0 ? _progress.value / end : 0;
    if (!_railMeasured || !CGRectEqualToRect(bounds, _railBounds) || end != _railMaximum ||
        scale != _railScale || state != _railState || direction != _railDirection) {
        CGRect track = [_progress trackRectForBounds:bounds];
        CGFloat a = CGRectGetMidX([_progress thumbRectForBounds:bounds trackRect:track value:0]);
        CGFloat b = CGRectGetMidX([_progress thumbRectForBounds:bounds trackRect:track value:end]);
        _railFrame = CGRectMake(MIN(a,b), track.origin.y, fabs(b-a), track.size.height);
        _railRTL = b < a;
        _railBounds = bounds;
        _railMaximum = end;
        _railScale = scale;
        _railState = state;
        _railDirection = direction;
        _railMeasured = YES;
    } else if (!interactive && _scrub == LandscapeScrubIdle) {
        // Keep the slider's precise value. Only the decorative fill can wait
        // for a new display pixel. Always land exactly on the two endpoints.
        CGFloat pixels = _railFrame.size.width * scale;
        if (share == _railShare || (share > 0 && share < 1 && round(share * pixels) == round(_railShare * pixels))) return;
    }
    _railShare = share;
    SGRModePlaceRail(_modeRail, SGCurrentVisualMode(), _railFrame, share, _railRTL);
}

- (void)displayPosition:(double)position duration:(double)duration {
    NSInteger elapsed = (NSInteger)position, remaining = (NSInteger)MAX(0, duration - position);
    if (!_hasPosition || elapsed != _elapsedSecond) {
        _elapsedSecond = elapsed;
        _elapsed.text = timeLabel(elapsed);
        _progress.accessibilityValue = _elapsed.text;
    }
    if (!_hasPosition || remaining != _remainingSecond) {
        _remainingSecond = remaining;
        _remaining.text = [@"−" stringByAppendingString:timeLabel(remaining)];
    }
    _hasPosition = YES;
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (_closing) return;
    // A buffer can clear on a report alone, even with the slider hidden or
    // under the finger. A seek can also change position while the timer rests.
    BOOL advancing = SGPlayerClockRate(state) > 0;
    if (advancing != _advancing) {
        [self syncArtworkMotion:advancing withoutClip:SGRPlayerTrackHasNoClip()];
        [self syncProgressTimer];
    }
    if (!_progressActive || _scrub != LandscapeScrubIdle) return;
    double duration = state.duration;
    BOOL enabled = isfinite(duration) && duration > 0 && duration < (double)NSIntegerMax;
    if (_progress.enabled != enabled) _progress.enabled = enabled;
    if (!enabled) duration = 0;
    // Spotify's position clock already advances at playbackSpeed.
    double position = state.isPlaying && !state.isPaused ? state.position : state.positionAsOfTimestamp;
    position = isfinite(position) ? MIN(duration, MAX(0, position)) : 0;
    if (_progress.maximumValue != (float)duration) _progress.maximumValue = duration;
    if (_progress.value != (float)position) _progress.value = position;
    [self updateModeRail:NO];
    [self displayPosition:position duration:duration];
}

- (void)beginDrag {
    _scrub = LandscapeScrubDragging;
    [_rest invalidate];
    _rest = nil;
}

- (void)progressChanged {
    if (_closing || _scrub == LandscapeScrubInterrupted) return;
    [self updateModeRail:YES];
    [self displayPosition:_progress.value duration:_progress.maximumValue];
    if (_scrub == LandscapeScrubIdle) [self.player seekTo:_progress.value]; // VoiceOver adjustment
}

- (void)commitDrag {
    if (_scrub != LandscapeScrubDragging) {
        [self cancelDrag];
        return;
    }
    _scrub = LandscapeScrubIdle;
    [self.player seekTo:_progress.value];
    [self restartRest];
}

- (void)cancelDrag {
    _scrub = LandscapeScrubIdle;
    [self playerStateDidReport:SGPlayerState()];
    [self restartRest];
}

- (void)updateClock {
    _clock.text = [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterShortStyle];
}

- (void)clockChanged:(NSNotification *)note {
    if (!_clockTimer) return;
    [self updateClock];
    // Short time has no seconds. Align the first tick with the next wall-clock minute.
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    _clockTimer.fireDate = [NSDate dateWithTimeIntervalSinceReferenceDate:(floor(now / 60) + 1) * 60];
}

- (void)syncActivity {
    SPTPlayerState *state = SGPlayerState();
    UIWindow *window = self.viewIfLoaded.window;
    BOOL active = _visible && window && window == sg_window && !window.hidden && [self restHostActive] &&
        window.windowScene && window.windowScene.activationState == UISceneActivationStateForegroundActive;
    BOOL playing = active && state.isPlaying && !state.isPaused;
    SGRLyricsHoldAwake(self, playing && _awake);
    __weak SGRLandscapeLyricsController *weakSelf = self;
    if (!active || _clock.hidden) {
        [_clockTimer invalidate];
        _clockTimer = nil;
    } else if (!_clockTimer) {
        _clockTimer = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *timer) {
            [weakSelf updateClock];
        }];
        [self clockChanged:nil];
    }
    _progressActive = active && !_progress.hidden && !_shield.superview;
    if (!_progressActive) _scrub = LandscapeScrubIdle;
    else [self playerStateDidReport:state];
    [self syncProgressTimer];
}

- (void)syncProgressTimer {
    if (!_advancing || !_progressActive) {
        [_progressTimer invalidate];
        _progressTimer = nil;
    } else if (!_progressTimer) {
        __weak SGRLandscapeLyricsController *weakSelf = self;
        _progressTimer = [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
            [weakSelf playerStateDidReport:SGPlayerState()];
        }];
        _progressTimer.tolerance = .04;
    }
}

- (id<SPTPlayer>)player {
    id player = SGKaraokePlayer();
    return [player conformsToProtocol:@protocol(SPTPlayer)] || [player respondsToSelector:@selector(pause:)] ? player : nil;
}

- (void)togglePlay {
    id<SPTPlayer> player = self.player;
    if (SGPlayerState().isPaused) [player resume:nil];
    else [player pause:nil];
    [self restartRest];
}

- (void)previous {
    [self.player skipToPreviousTrackWithOptions:nil];
    [self restartRest];
}

- (void)next {
    [self.player skipToNextTrackWithOptions:nil];
    [self restartRest];
}

- (void)turnBack {
    sg_shutPlayer = sg_player ?: sg_dismissingPlayer;
    SGRPlayerShowLandscape(NO);
}

// VoiceOver's two-finger scrub.
- (BOOL)accessibilityPerformEscape {
    [self turnBack];
    return YES;
}

// The lines on their own, unless VoiceOver needs the controls to be there.
- (void)rest {
    if ((!_bare || _tapOnly) && _scrub == LandscapeScrubIdle && !SGPlayerState().isPaused && !UIAccessibilityIsVoiceOverRunning()) [self setControlsShown:NO];
}

- (void)wake {
    [self setControlsShown:YES];
}

- (void)setControlsShown:(BOOL)shown {
    [_rest invalidate];
    _rest = nil;
    _hide.enabled = shown;
    if (shown) [_shield removeFromSuperview];
    else if (!_shield.superview) {
        _shield.frame = self.view.bounds;
        [self.view addSubview:_shield];
    }
    // Back at a tap with the Kit's response, from where a fade out is; they go with the slow fade, as the
    // portrait player's do (PlayerLyrics.x).
    SGRAnimate(shown ? SGRMotionRespond : SGRMotionFade, ^{
        // Keeping the title (Player.h), the title and the artist stay over the lines.
        for (UIView *view in @[self->_controls, self->_close, self->_progress, self->_elapsed, self->_remaining])
            view.alpha = shown ? 1 : 0;
        self->_title.alpha = self->_artist.alpha = shown || SGRLyricsHideMode() == SGRLyricsHideControls ? 1 : 0;
        self->_lyrics.extrasHidden = !shown;
    }, nil);
    [self syncActivity];
    if (shown) [self restartRest];
}

- (BOOL)restHostActive {
    if (_closing || _inactive || _sceneBackgrounded || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    UIWindow *window = self.viewIfLoaded.window;
    id scene = [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
    return !([scene respondsToSelector:@selector(activationState)] &&
             [(UIWindowScene *)scene activationState] == UISceneActivationStateBackground);
}

- (void)restartRest {
    [_rest invalidate];
    _rest = nil;
    if (_tapOnly || _scrub != LandscapeScrubIdle || ![self restHostActive] || _shield.superview ||
        _bare || SGRLyricsHideMode() == SGRLyricsHideOff || SGPlayerState().isPaused || UIAccessibilityIsVoiceOverRunning()) return;
    __weak SGRLandscapeLyricsController *weakSelf = self;
    _rest = [NSTimer scheduledTimerWithTimeInterval:kLandscapeRest repeats:NO block:^(NSTimer *timer) {
        // A sheet over the lines (a line's meanings) keeps them up, and the clock runs again behind it.
        SGRLandscapeLyricsController *strongSelf = weakSelf;
        if (!strongSelf || ![strongSelf restHostActive]) return;
        if (strongSelf.presentedViewController) [strongSelf restartRest];
        else [strongSelf rest];
    }];
}

- (void)restActivity:(NSNotification *)note {
    NSString *name = note.name;
    if ([name isEqual:UISceneDidEnterBackgroundNotification] || [name isEqual:UISceneWillDeactivateNotification] ||
        [name isEqual:UISceneDidActivateNotification]) {
        UIWindow *window = self.viewIfLoaded.window;
        id scene = [window respondsToSelector:@selector(windowScene)] ? window.windowScene : nil;
        if (!scene || note.object != scene) return;
        _sceneBackgrounded = ![name isEqual:UISceneDidActivateNotification];
    } else {
        _inactive = ![name isEqual:UIApplicationDidBecomeActiveNotification];
    }
    [self syncActivity];
    [self restartRest];
}

@end

#pragma mark - turning

static UIInterfaceOrientationMask (*sg_origOrientations)(id, SEL, UIApplication *, UIWindow *);

static UIInterfaceOrientationMask orientationsFor(id self, SEL _cmd, UIApplication *application, UIWindow *window) {
    if (window && window == sg_window && !sceneManagesRotation(window)) return UIInterfaceOrientationMaskLandscape;
    return sg_origOrientations ? sg_origOrientations(self, _cmd, application, window) : UIInterfaceOrientationMaskPortrait;
}

// The delegate's own answer stays for every window but the landscape one; one that has none answers
// portrait, which is what the Info.plist said.
static void answerForOrientations(void) {
    static BOOL done;
    id delegate = UIApplication.sharedApplication.delegate;
    if (done || !delegate) return;
    done = YES;
    SEL selector = @selector(application:supportedInterfaceOrientationsForWindow:);
    Method method = class_getInstanceMethod([delegate class], selector);
    if (method) sg_origOrientations = (void *)method_setImplementation(method, (IMP)orientationsFor);
    else class_addMethod([delegate class], selector, (IMP)orientationsFor, "Q@:@@");
    SGLog(@"redesign player: landscape lyrics answer for %@ (%@)", NSStringFromClass([delegate class]), method ? @"its own answer kept" : @"portrait otherwise");
}

// A landscape window still clear when no turn is coming to fade it in.
static void reveal(UIWindow *window) {
    if (window && window == sg_window && window.alpha < 1)
        SGRAnimate(SGRMotionFade, ^{ window.alpha = 1; }, ^(BOOL finished) { if (finished) didReveal(window); });
}

static void requestOrientations(UIWindowScene *scene, UIInterfaceOrientationMask mask) {
    __weak UIWindow *window = sg_window;
    UIWindowSceneGeometryPreferencesIOS *preferences = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:mask];
    [scene requestGeometryUpdateWithPreferences:preferences errorHandler:^(NSError *error) {
        SGLog(@"redesign player: the scene did not turn: %@", error.localizedDescription);
        if (mask != UIInterfaceOrientationMaskLandscape) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIWindow *requested = window;
            if (!requested || requested != sg_window || requested.windowScene != scene) return;
            if (UIInterfaceOrientationIsLandscape(scene.interfaceOrientation) &&
                [(SGRLandscapeLyricsController *)requested.rootViewController hasLandscapeLayout])
                reveal(requested);
            else SGRPlayerShowLandscape(NO);
        });
    }];
}

void SGRPlayerLandscapeLinesChanged(void) {
    id screen = sg_window.rootViewController;
    if ([screen isKindOfClass:SGRLandscapeLyricsController.class]) [screen updateBare:YES];
}

void SGRPlayerLandscapeCoverStyleChanged(void) {
    UIView *screen = sg_window.rootViewController.viewIfLoaded;
    [screen setNeedsLayout];
    [screen layoutIfNeeded];
}

// The scene of the player on screen; nil while it is closed, or opening or closing.
static UIWindowScene *playerScene(void) {
    UIWindow *window = sg_player.viewIfLoaded.window;
    // An interactive gesture can outlive the shared animation-duration estimate.
    return window && !sg_player.transitionCoordinator && !SGRPlayerIsTransitioning() ? window.windowScene : nil;
}

void SGRPlayerShowLandscape(BOOL show) {
    // iPad rotates Spotify's own player; never replace it with the portrait-only iPhone workaround.
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return;
    // The scene the screen went up in, or for a new one the player's, in front.
    UIWindowScene *scene = sg_window.windowScene ?: (show ? playerScene() : nil);
    if (show && (!scene || sceneManagesRotation(sg_player.viewIfLoaded.window))) return;
    if (show && !sg_window) {
        if (scene.activationState != UISceneActivationStateForegroundActive) return;
        answerForOrientations();
        sg_window = [[UIWindow alloc] initWithWindowScene:scene];
        sg_window.windowLevel = UIWindowLevelNormal + 1;
        // The window is the mod's own, so what it presents (Sing's alerts, a line's meanings) is dark too.
        sg_window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        sg_window.alpha = 0;
        sg_window.rootViewController = [SGRLandscapeLyricsController new];
        [sg_window makeKeyAndVisible];
        requestOrientations(scene, UIInterfaceOrientationMaskLandscape);
        if (UIInterfaceOrientationIsLandscape(scene.interfaceOrientation)) reveal(sg_window);
        SGLog(@"redesign player: the lyrics turn sideways");
    } else if (!show && sg_window) {
        UIWindow *window = sg_window;
        sg_window = nil;
        syncOrientationSubscription();
        [(SGRLandscapeLyricsController *)window.rootViewController beginClosing];
        sg_opaqueWindow = nil;
        // The portrait field and progress clocks are seen through the fade, and a scene that never turned has no
        // layout to wake them: they resume now, the landscape page only once its fade is done.
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
        SGRPlayerPreparePortraitLyricsForReveal();
        window.userInteractionEnabled = NO;
        // A sheet up over the lines (a line's meanings) goes with them, or it would be left on a hidden window.
        [window.rootViewController dismissViewControllerAnimated:NO completion:nil];
        [window.rootViewController setNeedsUpdateOfSupportedInterfaceOrientations];
        if (scene && !sceneManagesRotation(window)) requestOrientations(scene, UIInterfaceOrientationMaskPortrait);
        // Faded out as the scene turns back; the player is key again once it is gone, unless the lines came
        // back meanwhile.
        SGRAnimate(SGRMotionFade, ^{ window.alpha = 0; }, ^(BOOL finished) {
            [(SGRLandscapeLyricsController *)window.rootViewController retireLyrics];
            window.hidden = YES;
            // The screen goes with the window, and its lines' display link with it.
            window.rootViewController = nil;
            [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
            if (sg_window) return;
            for (UIWindow *other in scene.windows) {
                if (other != window && !other.hidden && other.windowLevel == UIWindowLevelNormal) {
                    [other makeKeyWindow];
                    break;
                }
            }
        });
        SGLog(@"redesign player: the lyrics turn back");
    }
}

// The lyrics open as Landscape lyrics has it, or the player with them closed as Landscape player has it.
static BOOL sg_generatingOrientation, sg_orientationAllowed;

static void orientationChanged(BOOL active) {
    if (!active) return;
    UIDeviceOrientation orientation = UIDevice.currentDevice.orientation;
    if (sg_generatingOrientation && UIDeviceOrientationIsLandscape(orientation)) {
        BOOL wanted = SGFlag(SGRKeyPlayerLandscape, NO) || (SGRPlayerLyricsOpen() && SGEnabled(SGRKeyLyricsLandscape));
        if (sg_player != sg_shutPlayer && wanted && !SGCustomVideos().fullscreen) SGRPlayerShowLandscape(YES);
    } else if (orientation == UIDeviceOrientationPortrait) {
        sg_shutPlayer = nil;
        SGRPlayerShowLandscape(NO);
    }
}

// UIKit and Spotify may also own a subscription. Balance only ours, and only
// while a player that can respond to rotation is actually on screen.
static void syncOrientationSubscription(void) {
    BOOL needed = sg_orientationAllowed && (sg_window || sg_player.viewIfLoaded.window);
    if (needed != sg_generatingOrientation) {
        sg_generatingOrientation = needed;
        if (needed) [UIDevice.currentDevice beginGeneratingDeviceOrientationNotifications];
        else [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
    }
}

static void reconcileOrientation(BOOL active, BOOL lyrics, BOOL player) {
    sg_orientationAllowed = active && (lyrics || player);
    syncOrientationSubscription();
    orientationChanged(active);
}

%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *player = (UIViewController *)self;
    if (player.viewIfLoaded.window && player != sg_dismissingPlayer && sg_player != player &&
        !player.isBeingDismissed && !player.isMovingFromParentViewController) {
        sg_dismissingPlayer = nil;
        sg_player = player;
        syncOrientationSubscription();
    } else if (sg_player == player && !player.viewIfLoaded.window) {
        sg_player = nil;
        syncOrientationSubscription();
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    UIViewController *player = (UIViewController *)self;
    if (sg_player == player) {
        sg_player = nil;
        syncOrientationSubscription();
        id<UIViewControllerTransitionCoordinator> coordinator = player.transitionCoordinator;
        if (coordinator.isInteractive) {
            sg_dismissingPlayer = player;
            __weak UIViewController *weakPlayer = player;
            BOOL registered = [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                BOOL cancelled = context.isCancelled;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIViewController *owner = weakPlayer;
                    if (!owner || sg_dismissingPlayer != owner) return;
                    sg_dismissingPlayer = nil;
                    if (!cancelled || !owner.viewIfLoaded.window) return;
                    sg_player = owner;
                    syncOrientationSubscription();
                    orientationChanged(sg_generatingOrientation);
                });
            }];
            if (!registered) sg_dismissingPlayer = nil;
        }
    }
    %orig;
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    // A cancelled interactive dismissal returns to the same presentation.
    UIViewController *player = (UIViewController *)self;
    if (sg_shutPlayer == player && !player.transitionCoordinator.isCancelled) sg_shutPlayer = nil;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return;
    %init;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = UIApplication.sharedApplication;
        __block BOOL active = app && app.applicationState == UIApplicationStateActive;
        __block BOOL lyrics = SGEnabled(SGRKeyLyricsLandscape), player = SGFlag(SGRKeyPlayerLandscape, NO);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        NSOperationQueue *main = NSOperationQueue.mainQueue;
        for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                                           UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:main usingBlock:^(NSNotification *note) {
                active = [note.name isEqual:UIApplicationDidBecomeActiveNotification];
                reconcileOrientation(active, lyrics, player);
            }];
        }
        [center addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_block_t changed = ^{
                SGPrefsChanged();
                [(SGRLandscapeLyricsController *)sg_window.rootViewController landscapeSettingsChanged];
                BOOL newLyrics = SGEnabled(SGRKeyLyricsLandscape), newPlayer = SGFlag(SGRKeyPlayerLandscape, NO);
                if (newLyrics == lyrics && newPlayer == player) return;
                lyrics = newLyrics;
                player = newPlayer;
                reconcileOrientation(active, lyrics, player);
                if (!lyrics && !player && sg_window) SGRPlayerShowLandscape(NO);
            };
            if (NSThread.isMainThread) changed();
            else dispatch_async(dispatch_get_main_queue(), changed);
        }];
        [center addObserverForName:UIDeviceOrientationDidChangeNotification object:nil queue:main
                                                    usingBlock:^(NSNotification *note) { orientationChanged(active); }];
        [center addObserverForName:SGCustomVideoClosedNotification object:nil queue:main
                                                    usingBlock:^(NSNotification *note) { orientationChanged(active); }];
        // A player opened on a phone already on its side turns once it is up.
        [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionEndedNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                syncOrientationSubscription();
                orientationChanged(active);
            });
        }];
        reconcileOrientation(active, lyrics, player);
    });
    SGRequireClasses(@[@"_TtC19NowPlaying_ViewImpl24NowPlayingViewController"]);
}
