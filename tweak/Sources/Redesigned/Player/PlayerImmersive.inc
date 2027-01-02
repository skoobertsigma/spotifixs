// Presented over the player so its current page, queue, auto-hide setting and
// accessibility order survive the session. Only one set of lyrics renders.
#import "PlayerImmersiveLayout.h"
#import "Core/SGGlass.h"

@implementation SGRPlayerSession

- (void)stopRendering {}

- (void)restorePlayer {
    if (sg_immersive != self) return;
    sg_immersive = nil;
    SGRPlayerLyricsOverlay *overlay = objc_getAssociatedObject(sg_host, &kOverlayKey);
    [overlay updateRendering];
    restartRest();
    if (_source.window) UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _source);
}

- (void)closeAnimated:(BOOL)animated {
    if (_closing) return;
    _closing = YES;
    [self stopRendering];
    [self dismissViewControllerAnimated:animated completion:^{ [self restorePlayer]; }];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self stopRendering];
    if (_closing || self.isBeingDismissed || !self.presentingViewController) [self restorePlayer];
}
@end

#import "Redesigned/Player/PlayerStylesPresentation.inc"

@interface SGRImmersiveController : SGRPlayerSession <SGPlayerStateObserver, UIGestureRecognizerDelegate>
@end

@implementation SGRImmersiveController {
    SGRArtworkField *_field;
    UIImageView *_cover;
    UIView *_stage;
    SGRKaraokeView *_lines;
    UILabel *_status;
    UIButton *_exit;
    NSString *_track;
    BOOL _timed, _presented, _hintExpired;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.view.accessibilityViewIsModal = YES;
    _field = [[SGRArtworkField alloc] initWithFrame:self.view.bounds];
    _field.showsBackdrop = YES;
    _field.userInteractionEnabled = NO;
    [self.view addSubview:_field];
    UIView *shade = [[UIView alloc] initWithFrame:self.view.bounds];
    shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    shade.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.3];
    shade.userInteractionEnabled = NO;
    [self.view addSubview:shade];

    _cover = [UIImageView new];
    SGAlbumCoverMarkOwnedImageView(_cover);
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _cover.tintColor = [UIColor.whiteColor colorWithAlphaComponent:.7];
    _cover.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:.08];
    _cover.isAccessibilityElement = YES;
    [self.view addSubview:_cover];
    _stage = [UIView new];
    _stage.clipsToBounds = YES;
    [self.view addSubview:_stage];
    _lines = [[SGRKaraokeView alloc] initWithFrame:_stage.bounds];
    _lines.sizePlace = SGRLyricsPlacePlayer;
    _lines.keepsSing = NO;
    _lines.extrasHidden = YES;
    _lines.renderingSuspended = YES;
    _lines.tapYieldsToHost = ^BOOL(UITouch *touch) { return YES; };
    [_stage addSubview:_lines];

    _status = [UILabel new];
    _status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    _status.adjustsFontForContentSizeCategory = YES;
    _status.numberOfLines = 0;
    _status.textColor = [UIColor.whiteColor colorWithAlphaComponent:.82];
    _status.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:_status];

    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.image = [UIImage systemImageNamed:@"chevron.down"];
    config.imagePadding = 8;
    config.title = SGL(@"immersive.back", @"Back to player");
    config.baseBackgroundColor = [UIColor.blackColor colorWithAlphaComponent:.72];
    config.baseForegroundColor = UIColor.whiteColor;
    _exit = [UIButton buttonWithConfiguration:config primaryAction:nil];
    _exit.accessibilityLabel = SGL(@"immersive.exit", @"Exit immersive mode");
    [_exit addTarget:self action:@selector(leave) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_exit];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(leave)];
    tap.delegate = self;
    [self.view addGestureRecognizer:tap];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGKaraokeLinesKeptNotification, SGRNowPlayingArtworkDidChangeNotification,
                             SGLocalFileEditsDidChangeNotification, SGSceneActivityDidChangeNotification,
                             SGRPlayerVisibilityDidChangeNotification, SGLyricsDidReloadNotification])
        [center addObserver:self selector:@selector(refresh) name:name object:nil];
    for (NSString *name in @[UIAccessibilityVoiceOverStatusDidChangeNotification, UIAccessibilitySwitchControlStatusDidChangeNotification])
        [center addObserver:self selector:@selector(updateExit) name:name object:nil];
    SGAddPlayerStateObserver(self);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _field.frame = self.view.bounds;
    CGRect safe = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    BOOL rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    SGRImmersiveLayout l = SGRImmersiveFrames(safe.size.width, safe.size.height, _timed, rtl);
    _cover.frame = CGRectMake(safe.origin.x + l.x, safe.origin.y + l.y, l.side, l.side);
    _cover.layer.cornerRadius = MIN(l.side * .065, 24);
    _stage.frame = CGRectMake(safe.origin.x + l.linesX, safe.origin.y + l.linesY, l.linesWidth, l.linesHeight);
    _lines.frame = _stage.bounds;
    CGRect box = CGRectInset(_stage.frame, MIN(24, l.linesWidth * .08), 0);
    CGFloat height = MIN([_status sizeThatFits:box.size].height, box.size.height);
    if (l.linesX || l.linesWidth < safe.size.width) box.origin.y = CGRectGetMidY(box) - height / 2;
    box.size.height = height;
    _status.frame = box;
    CGSize hint = [_exit sizeThatFits:CGSizeMake(MAX(0, safe.size.width - 32), CGFLOAT_MAX)];
    CGFloat width = MIN(hint.width, MAX(0, safe.size.width - 32));
    _exit.frame = CGRectMake(CGRectGetMidX(safe) - width / 2, CGRectGetMinY(safe) + 6, width, MAX(44, hint.height));
}

- (void)viewIsAppearing:(BOOL)animated {
    [super viewIsAppearing:animated];
    _presented = YES;
    [self refresh];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateExit];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _exit);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        SGRImmersiveController *screen = weakSelf;
        if (!screen || screen.closing) return;
        screen->_hintExpired = YES;
        [screen updateExit];
    });
}

- (void)updateExit {
    BOOL show = !_hintExpired || UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsSwitchControlRunning();
    _exit.userInteractionEnabled = show;
    _exit.accessibilityElementsHidden = !show;
    [UIView animateWithDuration:SGRReduceMotion() ? 0 : .2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
        animations:^{ self->_exit.alpha = show ? 1 : 0; } completion:nil];
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self refresh]; }

- (void)refresh {
    if (self.closing || sg_immersive != self || !self.isViewLoaded) return;
    if (_presented && SGRPlayerLandscapeCovers(self.view.window)) { [self closeAnimated:NO]; return; }
    BOOL visible = _presented && SGViewForegroundActive(self.view);
    _field.offscreen = !visible;
    if (!visible) { _lines.renderingSuspended = YES; return; }
    NSString *track = SGKaraokePlayingTrack();
    if (track != _track && ![track isEqual:_track]) {
        _track = [track copy];
        if (track.length && !SGKaraokeLinesForTrack(track) && !SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
    }
    NSArray *lines = track.length ? SGKaraokeLinesForTrack(track) : nil;
    _timed = lines.count && SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    _stage.hidden = !_timed;
    _lines.renderingSuspended = !_timed;
    _status.hidden = _timed;
    _status.text = track.length && SGKaraokeLooking(track) ? SGL(@"settings.locallyrics.viewer.loading", @"Loading lyrics…")
        : SGL(@"immersive.unavailable", @"No synced lyrics for this song");

    NSString *identity = nil;
    UIImage *art = SGRCurrentTrackArtwork(&identity);
    SPTPlayerTrack *playing = SGPlayerState().track;
    // A local or offline song can have a visible cover before the artwork
    // bridge publishes it. Never carry that snapshot over to a new song.
    if (art || ![self.openingURI isEqual:SGURIString(playing.URI)]) self.openingCover = nil;
    if (!art) art = self.openingCover;
    _cover.contentMode = art ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
    _cover.image = art ?: [UIImage systemImageNamed:@"music.note" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:44 weight:UIImageSymbolWeightRegular]];
    _cover.accessibilityLabel = [playing respondsToSelector:@selector(trackTitle)] ? playing.trackTitle : nil;
    _field.hidden = !art;
    if (art) [_field setArtwork:art identity:identity animated:!SGRReduceMotion()];
    [self.view setNeedsLayout];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    return ![touch.view isDescendantOfView:_exit];
}

- (BOOL)accessibilityPerformEscape { [self leave]; return YES; }
- (void)leave { [self closeAnimated:!SGRReduceMotion()]; }

- (void)stopRendering {
    _presented = NO;
    _lines.renderingSuspended = YES;
    _field.offscreen = YES;
}
@end

static BOOL openPlayerSession(UIView *anchor, NSString *uri, BOOL styles, BOOL browse) {
    UIViewController *player = sg_player;
    UIView *host = player.viewIfLoaded;
    if (sg_immersive || !host.window || host != sg_host || host.window != anchor.window ||
        !SGViewForegroundActive(host) || player.presentedViewController || player.isBeingDismissed ||
        ![uri isEqual:SGURIString(SGPlayerState().track.URI)]) return NO;
    SGRPlayerSession *screen = styles ? [SGRStylePresentation new] : [SGRImmersiveController new];
    if (browse) ((SGRStyleController *)screen).browsingFromCover = YES;
    screen.source = anchor;
    screen.openingURI = uri;
    screen.openingCover = thumbPicture(!sg_open && !sg_wide);
    screen.modalPresentationStyle = UIModalPresentationOverFullScreen;
    if (!styles) screen.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    screen.modalPresentationCapturesStatusBarAppearance = YES;
    sg_immersive = screen;
    [sg_rest invalidate];
    sg_rest = nil;
    SGRPlayerLyricsOverlay *overlay = objc_getAssociatedObject(host, &kOverlayKey);
    [overlay updateRendering];
    SGPresentDark(screen);
    [player presentViewController:screen animated:!styles && !SGRReduceMotion() completion:nil];
    if (!screen.presentingViewController) [screen restorePlayer];
    return screen.presentingViewController != nil;
}

static void presentPlayerSession(UIView *anchor, NSString *uri, BOOL styles) {
    openPlayerSession(anchor, uri, styles, NO);
}

BOOL SGRBrowseStylesFromCover(UIView *cover) {
    if (!cover.window || ![cover isDescendantOfView:sg_host] || sg_open || sg_queuePage || sg_wide ||
        SGRPlayerNativeVideoShowing() || SGRPlayerClosePending() || SGRLandscapeAboveWindow(cover.window)) return NO;
    NSString *uri = SGURIString(SGPlayerState().track.URI);
    if (![uri hasPrefix:@"spotify:track:"] && ![uri hasPrefix:@"spotify:local:"]) return NO;
    return openPlayerSession(cover, uri, YES, YES);
}

// An interrupted dismissal can send viewDidAppear again. Only a real exit
// from Now Playing makes this controller eligible to auto-open a second time.
static __weak UIViewController *sg_styleVisit;
static void offerPreferredStyle(UIViewController *player) {
    if (sg_styleVisit == player) return;
    sg_styleVisit = player;
    if (!SGFlag(SGRKeyStyleAutoOpen, NO)) return;
    __weak UIViewController *owner = player;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *host = owner;
        if (!host || host != sg_styleVisit || host != sg_player || sg_open || sg_queuePage || sg_wide ||
            SGRPlayerNativeVideoShowing() || SGRPlayerClosePending() || SGRLandscapeAboveWindow(host.viewIfLoaded.window)) return;
        NSString *uri = SGURIString(SGPlayerState().track.URI);
        if ([uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"])
            presentPlayerSession(host.viewIfLoaded, uri, YES);
    });
}

static UIAction *playerSessionAction(UIView *source, BOOL styles) {
    __weak UIView *anchor = source;
    NSString *uri = [SGURIString(SGPlayerState().track.URI) copy];
    return [UIAction actionWithTitle:styles ? SGL(@"player.styles.menu", @"Player styles") : SGL(@"settings.player.immersive", @"Immersive mode")
        image:[UIImage systemImageNamed:styles ? @"rectangle.stack" : @"arrow.up.left.and.arrow.down.right"]
        identifier:styles ? @"playerStyles" : @"immersive" handler:^(UIAction *action) {
            dispatch_async(dispatch_get_main_queue(), ^{
                presentPlayerSession(anchor, uri, styles);
            });
        }];
}

UIAction *SGRImmersiveAction(UIView *source) { return playerSessionAction(source, NO); }
UIAction *SGRPlayerStylesAction(UIView *source) { return playerSessionAction(source, YES); }
