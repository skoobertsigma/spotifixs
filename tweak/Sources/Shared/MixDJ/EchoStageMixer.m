#import "EchoStageMixer.h"
#import "EchoSixJob.h"
#import "EchoStage.h"
#import "EchoStageFaders.h"
#import "EchoStageLayout.h"
#import "EchoStemPower.h"
#import "MixDJ.h"
#import "Core/SGCore.h"
#import "Shared/LyricsBackground/LyricsBackground.h"
#import "Shared/Player/SGPlayingArtwork.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/SGSingStems.h"

static UILabel *caption(CGFloat size, CGFloat weight, CGFloat alpha) {
    UILabel *label = [UILabel new];
    label.font = [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:size weight:weight]
                                             maximumPointSize:size * 1.3];
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    label.adjustsFontForContentSizeCategory = YES;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .75;
    return label;
}

static UIButton *symbolButton(NSString *symbol, NSString *title, id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.accessibilityLabel = title;
    button.tintColor = UIColor.whiteColor;
    if (action) [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static NSString *listenerName(void) { return SGL(@"settings.echostage.listener", @"Listener"); }

@interface SGEchoMixerController : UIViewController <SGPlayerStateObserver, UIScrollViewDelegate>
@end

@implementation SGEchoMixerController {
    UIScrollView *_scroll;
    UIImageView *_cover, *_backdrop;
    CAGradientLayer *_shade;
    UILabel *_titleLabel, *_artist, *_status, *_effectName, *_effectNumber, *_reading;
    UILabel *_reverbName, *_reverbNumber;
    UIButton *_previous, *_play, *_next, *_venue, *_mode, *_reset, *_seat, *_focus, *_offline;
    UISwitch *_dj;
    UIStackView *_toggle;
    NSUInteger _routeToken;
    BOOL _checkingRoute, _checkedRoute;
    SGEchoStageMap *_map;
    SGEchoStageFaders *_rack;
    UISegmentedControl *_source, *_parameter;
    UISlider *_position, *_amount, *_reverb;
    SGEchoScene _scene;
    NSInteger _selection;
    BOOL _visible, _resting, _expanded, _dirty, _stems;
    NSTimer *_clock;
    int _frequency;
    float _levels[SGEchoBands];
    CFTimeInterval _lastSignal, _lastTick;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.echostage.title", @"Echo Stage");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = [UIColor colorWithRed:.047 green:.084 blue:.143 alpha:1];
    self.view.tintColor = [UIColor colorWithRed:.57 green:.90 blue:1 alpha:1];
    _stems = SGEchoStemsRequested();
    _scene = SGEchoStoredScene(SGEchoCurrentVenue());
    _selection = -1;
    _backdrop = [UIImageView new];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.clipsToBounds = YES;
    [self.view addSubview:_backdrop];
    _shade = [CAGradientLayer layer];
    _shade.colors = @[(id)[UIColor colorWithRed:.14 green:.23 blue:.38 alpha:.43].CGColor,
                      (id)[UIColor colorWithRed:.02 green:.04 blue:.08 alpha:.63].CGColor,
                      (id)[UIColor colorWithWhite:.035 alpha:.98].CGColor];
    [self.view.layer addSublayer:_shade];
    _scroll = [UIScrollView new];
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scroll.delaysContentTouches = NO;
    _scroll.canCancelContentTouches = NO;
    _scroll.delegate = self;
    [self.view addSubview:_scroll];

    _cover = [UIImageView new];
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:.1];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.layer.cornerRadius = 7;
    _cover.clipsToBounds = YES;
    _titleLabel = caption(16, UIFontWeightSemibold, 1);
    _artist = caption(13, UIFontWeightMedium, .72);
    _previous = symbolButton(@"backward.fill", SGL(@"settings.keyboard.previous", @"Previous track"), self, @selector(transport:));
    _play = symbolButton(@"play.fill", SGL(@"settings.karaoke.card.play.a11y", @"Play"), self, @selector(transport:));
    _next = symbolButton(@"forward.fill", SGL(@"settings.keyboard.next", @"Next track"), self, @selector(transport:));
    _source = [[UISegmentedControl alloc] initWithItems:@[SGL(@"settings.echostage.band_mode", @"Bands"),
        SGL(@"settings.echostage.stem_mode", @"AI stems")]];
    _source.exclusiveTouch = YES;
    _source.selectedSegmentTintColor = self.view.tintColor;
    [_source setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor} forState:UIControlStateSelected];
    _source.selectedSegmentIndex = _stems ? 1 : 0;
    [_source addTarget:self action:@selector(changeSource) forControlEvents:UIControlEventValueChanged];
    if (SGEchoSixAvailable()) {
        NSString *title = SGL(@"settings.echo6.title", @"Offline stems");
        UIButtonConfiguration *style = [UIButtonConfiguration tintedButtonConfiguration];
        style.title = title;
        style.baseForegroundColor = self.view.tintColor;
        style.baseBackgroundColor = self.view.tintColor;
        style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        style.background.backgroundInsets = NSDirectionalEdgeInsetsMake(6, 0, 6, 0);
        style.contentInsets = NSDirectionalEdgeInsetsMake(0, 8, 0, 8);
        style.buttonSize = UIButtonConfigurationSizeSmall;
        style.image = [UIImage systemImageNamed:@"chevron.right"];
        style.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:10 weight:UIImageSymbolWeightBold];
        style.imagePlacement = NSDirectionalRectEdgeTrailing;
        style.imagePadding = 4;
        _offline = [UIButton buttonWithConfiguration:style primaryAction:nil];
        _offline.titleLabel.adjustsFontSizeToFitWidth = YES;
        _offline.titleLabel.minimumScaleFactor = .75;
        _offline.titleLabel.numberOfLines = 2;
        _offline.titleLabel.textAlignment = NSTextAlignmentCenter;
        _offline.accessibilityIdentifier = @"echo.stage.offline";
        [_offline addTarget:self action:@selector(openOffline) forControlEvents:UIControlEventTouchUpInside];
        [_scroll addSubview:_offline];
    }
    _venue = [UIButton buttonWithType:UIButtonTypeSystem];
    _venue.showsMenuAsPrimaryAction = YES;
    _venue.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    _reset = symbolButton(@"arrow.counterclockwise", SGL(@"settings.echostage.reset", @"Reset positions"), self, @selector(reset));
    _mode = symbolButton(@"slider.horizontal.3", SGL(@"player.volume", @"Volume"), self, @selector(toggleMode));
    _seat = symbolButton(@"person.fill", listenerName(), self, @selector(listener));
    // A native item on either side keeps the title centered on glass bars.
    // The switch already has its own material and belongs with the venue.
    UIBarButtonItem *help = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"questionmark"]
        style:UIBarButtonItemStylePlain target:self action:@selector(showHelp)];
    help.accessibilityLabel = SGL(@"settings.echostage.instructions", @"How to use Echo Stage");
    help.accessibilityIdentifier = @"echo.stage.help";
    self.navigationItem.rightBarButtonItem = help;
    _status = caption(13, UIFontWeightMedium, .86);
    _status.textAlignment = NSTextAlignmentCenter;
    _status.numberOfLines = 0;
    _dj = [UISwitch new];
    _dj.onTintColor = [UIColor colorWithRed:.24 green:.51 blue:.77 alpha:1];
    _dj.accessibilityLabel = SGL(@"menu.dj", @"DJ");
    [_dj addTarget:self action:@selector(toggleDJ) forControlEvents:UIControlEventValueChanged];
    UILabel *djLabel = caption(13, UIFontWeightSemibold, 1);
    djLabel.text = _dj.accessibilityLabel;
    djLabel.isAccessibilityElement = NO;
    _toggle = [[UIStackView alloc] initWithArrangedSubviews:@[djLabel, _dj]];
    _toggle.alignment = UIStackViewAlignmentCenter;
    _toggle.spacing = 8;

    _map = [SGEchoStageMap new];
    _map.exclusiveTouch = YES;
    _rack = [SGEchoStageFaders new];
    __weak typeof(self) weak = self;
    _map.edited = ^(SGEchoScene next, NSInteger selection, BOOL finished) {
        [weak mapChanged:next selection:selection finished:finished];
    };
    _rack.edited = ^(NSInteger band, int level, BOOL finished) { [weak setBand:band level:level finished:finished]; };
    _rack.selected = ^(NSInteger band) { [weak selectBand:band]; };
    UIButtonConfiguration *focus = [UIButtonConfiguration plainButtonConfiguration];
    focus.baseForegroundColor = self.view.tintColor;
    focus.contentInsets = NSDirectionalEdgeInsetsZero;
    focus.image = [UIImage systemImageNamed:@"chevron.down"];
    focus.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
    focus.imagePlacement = NSDirectionalRectEdgeTrailing;
    focus.imagePadding = 6;
    _focus = [UIButton buttonWithConfiguration:focus primaryAction:nil];
    _focus.showsMenuAsPrimaryAction = YES;
    _focus.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    _focus.titleLabel.adjustsFontSizeToFitWidth = YES;
    _focus.titleLabel.minimumScaleFactor = .75;
    _reading = caption(15, UIFontWeightSemibold, .95);
    _reading.textAlignment = NSTextAlignmentRight;
    _parameter = [[UISegmentedControl alloc] initWithItems:@[SGL(@"settings.echostage.angle", @"Angle"),
        SGL(@"settings.echostage.radius", @"Radius"), SGL(@"settings.echostage.spread", @"Spread")]];
    _parameter.selectedSegmentIndex = 0;
    _parameter.selectedSegmentTintColor = self.view.tintColor;
    [_parameter setTitleTextAttributes:@{NSForegroundColorAttributeName:UIColor.blackColor} forState:UIControlStateSelected];
    [_parameter addTarget:self action:@selector(updateReadout) forControlEvents:UIControlEventValueChanged];
    _effectName = caption(14, UIFontWeightSemibold, .88);
    _effectName.text = SGL(@"settings.echostage.mix", @"Music effect");
    _effectNumber = caption(14, UIFontWeightSemibold, .88);
    _effectNumber.textAlignment = NSTextAlignmentRight;
    _reverbName = caption(14, UIFontWeightSemibold, .88);
    _reverbName.text = SGL(@"settings.audioeffects.reverb.title", @"Reverb");
    _reverbNumber = caption(14, UIFontWeightSemibold, .88);
    _reverbNumber.textAlignment = NSTextAlignmentRight;
    _position = [UISlider new];
    _amount = [UISlider new];
    _amount.maximumValue = 100;
    _amount.accessibilityLabel = _effectName.text;
    _reverb = [UISlider new];
    _reverb.maximumValue = SGEchoReverbMax;
    _reverb.accessibilityIdentifier = @"echo.stage.reverb";
    _reverb.accessibilityLabel = _reverbName.text;
    _reverb.accessibilityHint = SGL(@"settings.echostage.reverb_hint", @"At 100%, you hear the venue’s original reverb. At 0%, placement stays on without the room sound. Each venue remembers its level.");
    for (UISlider *control in @[_position, _amount, _reverb]) {
        control.minimumTrackTintColor = self.view.tintColor;
        control.exclusiveTouch = YES;
        [control addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];
        [control addTarget:self action:@selector(releaseSlider:) forControlEvents:UIControlEventTouchUpInside |
                                      UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    }
    for (UIView *view in @[_cover, _titleLabel, _artist, _previous, _play, _next, _source, _venue, _seat, _mode, _reset, _status,
                           _map, _rack, _focus, _reading, _parameter, _position, _effectName, _effectNumber, _amount,
                           _reverbName, _reverbNumber, _reverb, _toggle])
        [_scroll addSubview:view];
    _map.accessibilityIdentifier = @"echo.stage.map";
    _rack.accessibilityIdentifier = @"echo.stage.levels";
    _source.accessibilityIdentifier = @"echo.stage.source";
    _venue.accessibilityIdentifier = @"echo.stage.venue";
    _mode.accessibilityIdentifier = @"echo.stage.expand";
    [self refreshScene:NO];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[SGCurrentArtworkDidChange, SGEchoStageActivityChanged, SGPlayerPlaybackLocationDidChangeNotification,
        SGMixDJChangedNotification, UIApplicationDidBecomeActiveNotification, NSProcessInfoPowerStateDidChangeNotification,
        NSProcessInfoThermalStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification,
        UIAccessibilityReduceTransparencyStatusDidChangeNotification, UISceneDidActivateNotification])
        [center addObserver:self selector:@selector(changed:) name:name object:nil];
    for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UISceneWillDeactivateNotification])
        [center addObserver:self selector:@selector(rest:) name:name object:nil];
    SGAddPlayerStateObserver(self);
    [self refreshPlayer];
}

- (void)openOffline {
    [self finishEdits];
    [self.navigationController pushViewController:SGEchoSixPage() animated:YES];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _visible = YES;
    _resting = NO;
    [self refreshPlayer];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [self clearRouteCheck];
    [self finishEdits];
    [self setFrequency:0];
}

- (void)dealloc {
    [_clock invalidate];
    if (_frequency) SGEchoMetering(NO);
}

- (void)rest:(NSNotification *)note {
    if (note.object && [note.object isKindOfClass:UIScene.class] && note.object != self.view.window.windowScene) return;
    _resting = YES;
    [self clearRouteCheck];
    [self finishEdits];
    [self setFrequency:0];
}

- (void)changed:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed:note]; });
        return;
    }
    if ([note.name isEqual:UISceneDidActivateNotification] && note.object != self.view.window.windowScene) return;
    if ([note.name isEqual:UIApplicationDidBecomeActiveNotification] || [note.name isEqual:UISceneDidActivateNotification])
        _resting = NO;
    if (_visible && !_resting) [self refreshPlayer];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_visible && !_resting) [self refreshPlayer];
}

- (void)transport:(UIButton *)sender {
    id<SPTPlayer> player = SGPlayerInstance();
    if (sender == _previous) {
        if ([player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)]) [player skipToPreviousTrackWithOptions:nil];
    } else if (sender == _next) {
        if ([player respondsToSelector:@selector(skipToNextTrack)]) [player skipToNextTrack];
    } else if (SGPlayerState().isPaused) {
        if ([player respondsToSelector:@selector(resume:)]) [player resume:nil];
    } else if ([player respondsToSelector:@selector(pause:)]) [player pause:nil];
}

- (void)showHelp {
    NSString *guide = SGL(@"settings.echostage.guide", @"Drag a sound or the blue listener. Pull the ends of an arc to change its spread.");
    NSString *mix = _stems ?
        SGL(@"settings.echostage.stem_help", @"Echo separates the song on this device. This can take a few seconds. Faders still work with Music effect at 0%. At that setting, raise all four faders to 100% to pause separation.") :
        SGL(@"settings.echostage.bands", @"Turn Music effect all the way up to hear only the mix from the four faders. Echo estimates these four parts from frequency and attack. Instruments can overlap.");
    if (SGSingGPUStems()) {
        NSString *gpu = SGL(@"settings.echostage.stem_gpu", @"When locked, Echo uses lighter Bands if GPU access ends or the phone warms up. Low Power Mode or high heat restores the original mix. Live stems resume when you return.");
        mix = [NSString stringWithFormat:@"%@\n\n%@\n\n%@", SGEchoLockHelp(), gpu, mix];
    } else if (SGSingDevicePolicy() != SGSingStandard) {
        NSString *cpu = SGL(@"settings.echostage.stem_session", @"Live stems use only the CPU on this iPhone and may use more battery. Each launch starts on Bands.");
        mix = [NSString stringWithFormat:@"%@\n\n%@", cpu, mix];
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.navigationItem.rightBarButtonItem.accessibilityLabel
        message:[NSString stringWithFormat:@"%@\n\n%@\n\n%@", guide, _reverb.accessibilityHint, mix] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleDefault handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)changeSource {
    [self finishEdits];
    SGEchoSetStemsRequested(_source.selectedSegmentIndex == 1);
    [self refreshPlayer];
}

- (void)refreshPlayer {
    BOOL stems = SGEchoStemsRequested();
    if (_stems != stems) {
        [self setFrequency:0];
        _stems = stems;
        _source.selectedSegmentIndex = stems ? 1 : 0;
        _scene = SGEchoStoredScene(SGEchoCurrentVenue());
        _selection = -1;
        _parameter.selectedSegmentIndex = 0;
        [_map reloadSources];
        [_rack reloadSources];
        [self refreshScene:YES];
    }
    SPTPlayerState *state = SGPlayerState();
    _titleLabel.text = state.track.trackTitle ?: self.title;
    _artist.text = state.track.artistName;
    BOOL paused = !state || state.isPaused;
    [_play setImage:[UIImage systemImageNamed:paused ? @"play.fill" : @"pause.fill"] forState:UIControlStateNormal];
    _play.accessibilityLabel = paused ? SGL(@"settings.karaoke.card.play.a11y", @"Play") : SGL(@"settings.karaoke.card.pause.a11y", @"Pause");
    _play.enabled = _next.enabled = _previous.enabled = state && SGPlayerInstance();
    UIImage *image = SGCurrentArtwork();
    if (image != _cover.image) {
        _cover.image = image;
        _backdrop.image = nil;
        if (image.CGImage) {
            // Reuse the shared cached renderer. A small still supplies the entire wash.
            __weak typeof(self) weak = self;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                SGLyricsBackgroundStyle style = {.mode = SGLyricsBackgroundBlur, .blur = 95, .darkness = .42};
                CGImageRef cg = SGLyricsBackgroundCreate(image.CGImage, CGSizeMake(64, 96), style);
                if (!cg) return;
                UIImage *wash = [UIImage imageWithCGImage:cg];
                CGImageRelease(cg);
                dispatch_async(dispatch_get_main_queue(), ^{
                    typeof(self) owner = weak;
                    if (owner && owner->_cover.image == image) owner->_backdrop.image = wash;
                });
            });
        }
    }
    _backdrop.hidden = UIAccessibilityIsReduceTransparencyEnabled();
    _dj.on = SGMixDJOn();
    // The status is above the controls. Don't shift them under a moving finger.
    if (!_dirty && !_amount.isTracking && !_reverb.isTracking && !_position.isTracking) [self refreshStatus];
    [self updateLighting];
}

- (void)clearRouteCheck {
    _routeToken++;
    _checkingRoute = _checkedRoute = NO;
}

- (BOOL)confirmedRemote:(SPTPlayerState *)player {
    // Connect can still describe the previous device while local playback
    // starts. Recheck once on the main queue, without a polling timer.
    if (!_visible || _resting || !player.isPlaying || player.isPaused || player.isLoading || !SGPlayerPlaybackIsRemote()) {
        [self clearRouteCheck];
        return NO;
    }
    if (!_checkedRoute && !_checkingRoute) {
        _checkingRoute = YES;
        NSUInteger token = ++_routeToken;
        __weak typeof(self) weak = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            typeof(self) owner = weak;
            if (!owner || token != owner->_routeToken) return;
            SGPlayerRecheckPlaybackLocation();
            if (token != owner->_routeToken) return;
            owner->_checkingRoute = NO;
            owner->_checkedRoute = YES;
            [owner refreshPlayer];
        });
    }
    return SGEchoShowRemote(player.isPlaying, player.isPaused, player.isLoading, _checkedRoute, SGPlayerMusicOutputRunning());
}

- (void)refreshStatus {
    NSString *status = nil;
    SPTPlayerState *player = SGPlayerState();
    SGEchoStemState state = _stems ? SGEchoStemStatus() : SGEchoStemOff;
    BOOL mixing = NO;
    BOOL enabled = SGEchoMusicEnabled() && _scene.venue;
    if (!enabled || state == SGEchoStemUnavailable) [self clearRouteCheck];
    if (state == SGEchoStemUnavailable)
        status = SGL(@"settings.echostage.stem_unavailable", @"Original mix · AI stems require iOS 18 or later, a supported device and a compatible model.");
    else if (!enabled)
        status = SGL(@"settings.echostage.help", @"Choose a venue, then turn on DJ or enable the stage without DJ in Echo Stage settings.");
    else if ([self confirmedRemote:player])
        status = SGL(@"settings.echostage.remote", @"Spotify Connect is playing on another device. Echo Stage only affects audio on this iPhone.");
    else if (_stems) {
        // The player can report a pause before the separation worker stops.
        if (state == SGEchoStemPlaying || state == SGEchoStemPreparing || state == SGEchoStemLoading) {
            if (!player.isPlaying || player.isPaused) state = SGEchoStemIdle;
        }
        switch (state) {
            case SGEchoStemDeferred:
                status = SGL(@"settings.echostage.stem_deferred", @"AutoMix is blending · Live stems will resume after the transition");
                break;
            case SGEchoStemLowPower:
                status = SGL(@"settings.echostage.stem_low_power", @"Original mix · Low Power Mode");
                break;
            case SGEchoStemHot:
                status = SGL(@"settings.echostage.stem_hot", @"Original mix · Waiting for the device to cool");
                break;
            case SGEchoStemBehind:
                status = SGL(@"settings.echostage.stem_behind", @"Original mix · Separation fell behind");
                break;
            case SGEchoStemLoading:
                status = SGL(@"settings.echostage.stem_loading", @"Original mix · Loading the local model. First use can take up to 2 minutes.");
                break;
            case SGEchoStemCPUOnly:
                status = SGL(@"settings.echostage.stem_cpu", @"For AI stems, change Runs on to Automatic in Karaoke settings.");
                break;
            case SGEchoStemStopped:
                status = SGL(@"settings.echostage.stem_stopped", @"Original mix · Stems couldn’t start. Tap Bands, then AI stems to retry.");
                break;
            case SGEchoStemPreparing:
                status = SGL(@"settings.echostage.stem_preparing", @"Original mix · Buffering stems…");
                break;
            case SGEchoStemPlaying:
                mixing = YES;
                status = SGSingGPUStems() ? SGL(@"settings.echostage.stem_playing_gpu", @"Mixing four stems · CPU + GPU mode") :
                    SGSingDevicePolicy() != SGSingStandard ? SGL(@"settings.echostage.stem_playing_cpu", @"Mixing four stems · CPU only")
                                               : SGL(@"settings.echostage.stem_playing", @"Mixing four AI stems");
                break;
            default:
                status = SGL(@"settings.echostage.stem_idle", @"Original mix · AI stems idle");
                break;
        }
    } else if (!_scene.amount) status = SGL(@"settings.echostage.dry", @"Keep the original mix.");
    if (_status.text == status || [_status.text isEqualToString:status]) return;
    _status.text = status;
    _status.textColor = mixing ? self.view.tintColor : [UIColor colorWithWhite:1 alpha:.86];
    [self.view setNeedsLayout];
}

- (void)toggleDJ {
    SGMixDJSetOn(_dj.on);
    [self refreshPlayer];
}

#pragma mark - Editing

- (void)publish:(BOOL)finished {
    _dirty = !finished;
    SGEchoEditScene(_scene, finished);
    if (finished) [self refreshStatus];
}

- (void)finishEdits {
    if (_dirty) [self publish:YES];
}

- (void)mapChanged:(SGEchoScene)next selection:(NSInteger)selection finished:(BOOL)finished {
    BOOL changed = _selection != selection;
    _selection = selection;
    if (changed) {
        _parameter.selectedSegmentIndex = 0;
        [self updateFocus];
    } else if (selection >= 0) {
        SGEchoPoint a = _scene.point[selection], b = next.point[selection];
        if (a.spread != b.spread) _parameter.selectedSegmentIndex = 2;
        else if (a.angle != b.angle) _parameter.selectedSegmentIndex = 0;
        else if (a.radius != b.radius) _parameter.selectedSegmentIndex = 1;
    }
    BOOL moved = SGEchoApplyDrag(&_scene, next, (int)selection);
    if (moved || (finished && _dirty)) [self publish:finished];
    [_rack showScene:_scene selection:_selection];
    [self updateReadout];
}

- (void)setBand:(NSInteger)band level:(int)level finished:(BOOL)finished {
    _scene.point[band].level = level;
    [self publish:finished];
    [_map showScene:_scene selection:_selection animated:NO];
}

- (void)selectBand:(NSInteger)band {
    _selection = band;
    _parameter.selectedSegmentIndex = 0;
    [self updateFocus];
    [self updateReadout];
    [_rack showScene:_scene selection:band];
    [_map showScene:_scene selection:band animated:YES];
}

- (void)listener { [self selectBand:-1]; }

- (void)chooseVenue:(int)venue {
    [self finishEdits];
    _scene = SGEchoStoredScene(venue);
    [self publish:YES];
    _selection = -1;
    [self refreshScene:YES];
    [self refreshPlayer];
}

- (void)reset {
    SGEchoScene layout = SGEchoPreset(_scene.venue, _scene.amount);
    for (int i = -1; i < SGEchoBands; ++i) SGEchoApplyDrag(&_scene, layout, i);
    [self publish:YES];
    [self refreshScene:YES];
}

- (void)refreshScene:(BOOL)animated {
    __weak typeof(self) weak = self;
    NSArray<NSString *> *names = SGEchoVenues();
    NSMutableArray *items = [NSMutableArray array];
    for (int i = 0; i < (int)names.count; i++) {
        UIAction *action = [UIAction actionWithTitle:names[i] image:nil identifier:nil
                                            handler:^(UIAction *sender) { [weak chooseVenue:i]; }];
        action.state = i == _scene.venue ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:action];
    }
    NSString *venue = SGL(@"settings.echostage.venue", @"Venue");
    _venue.menu = [UIMenu menuWithTitle:venue children:items];
    UIButtonConfiguration *style = [UIButtonConfiguration filledButtonConfiguration];
    style.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:.14];
    style.baseForegroundColor = UIColor.whiteColor;
    style.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    style.title = _scene.venue ? names[_scene.venue] : [NSString stringWithFormat:@"%@ · %@", venue, names[0]];
    style.image = [UIImage systemImageNamed:@"chevron.up.chevron.down"];
    style.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:11 weight:UIImageSymbolWeightBold];
    style.imagePlacement = NSDirectionalRectEdgeTrailing;
    style.imagePadding = 7;
    style.titleLineBreakMode = NSLineBreakByTruncatingTail;
    style.contentInsets = NSDirectionalEdgeInsetsMake(7, 13, 7, 13);
    _venue.configuration = style;
    _venue.accessibilityLabel = venue;
    _venue.accessibilityValue = names[_scene.venue];
    _map.userInteractionEnabled = _rack.userInteractionEnabled = _scene.venue != 0;
    _rack.accessibilityElementsHidden = !_scene.venue;
    _reset.enabled = _mode.enabled = _focus.enabled = _parameter.enabled = _position.enabled = _scene.venue != 0;
    _reverb.enabled = _scene.venue != 0;
    _reverbName.alpha = _reverbNumber.alpha = _reverb.enabled ? 1 : .5;
    _seat.enabled = !_expanded && _scene.venue;
    if (!_scene.venue && _expanded) [self toggleMode];
    _rack.alpha = _scene.venue ? 1 : .5;
    _map.alpha = _expanded ? 0 : _rack.alpha;
    [_map showScene:_scene selection:_selection animated:animated];
    [_rack showScene:_scene selection:_selection];
    [self updateFocus];
    [self updateReadout];
}

- (void)updateFocus {
    NSMutableArray *items = [NSMutableArray array];
    __weak typeof(self) weak = self;
    for (int b = -1; b < SGEchoBands; b++) {
        NSString *name = b < 0 ? listenerName() : SGEchoBandName(b);
        NSString *symbol = b < 0 ? @"person.fill" : SGEchoBandSymbol(b);
        UIAction *action = [UIAction actionWithTitle:name image:[UIImage systemImageNamed:symbol] identifier:nil
                                            handler:^(UIAction *sender) { [weak selectBand:b]; }];
        if (_selection == b) {
            action.state = UIMenuElementStateOn;
            UIButtonConfiguration *focus = _focus.configuration;
            focus.title = name;
            _focus.configuration = focus;
            _focus.accessibilityLabel = name;
        }
        [items addObject:action];
    }
    _focus.menu = [UIMenu menuWithTitle:SGL(@"settings.echostage.position", @"Sound positions") children:items];
    _seat.tintColor = _selection < 0 ? self.view.tintColor : UIColor.whiteColor;
    _parameter.hidden = _selection < 0 || _expanded;
    [self.view setNeedsLayout];
}

- (void)updateReadout {
    BOOL listener = _selection < 0;
    NSInteger index = _parameter.selectedSegmentIndex;
    int value = _scene.distance;
    if (!listener) {
        SGEchoPoint p = _scene.point[_selection];
        value = index == 0 ? p.angle : index == 1 ? p.radius : p.spread;
    }
    _position.minimumValue = !listener && index == 0 ? -180 : 0;
    _position.maximumValue = listener || index == 1 ? 100 : 180;
    if (!_position.isTracking) _position.value = value;
    NSString *unit = listener ? SGL(@"settings.spatial.distance.title", @"Distance") : [_parameter titleForSegmentAtIndex:index];
    NSString *number = listener || index == 1 ? [NSString stringWithFormat:@"%d%%", value] : [NSString stringWithFormat:@"%d°", value];
    if (listener && !value) number = SGL(@"settings.echostage.center", @"Centre");
    _reading.text = listener && value ? [NSString stringWithFormat:@"%@  %@", unit, number] : number;
    _position.accessibilityLabel = unit;
    _position.accessibilityValue = number;
    _effectNumber.text = [NSString stringWithFormat:@"%d%%", _scene.amount];
    _amount.accessibilityValue = _effectNumber.text;
    if (!_amount.isTracking) _amount.value = _scene.amount;
    _reverbNumber.text = [NSString stringWithFormat:@"%d%%", _scene.reverb];
    _reverb.accessibilityValue = _reverbNumber.text;
    if (!_reverb.isTracking) _reverb.value = _scene.reverb;
}

- (void)slide:(UISlider *)slider {
    int value = (int)lround(slider.value);
    if (slider == _amount) _scene.amount = value;
    else if (slider == _reverb) _scene.reverb = abs(value - SGEchoReverbDefault) <= 2 ? SGEchoReverbDefault : value;
    else if (_selection < 0) _scene.distance = value;
    else {
        SGEchoPoint *p = &_scene.point[_selection];
        switch (_parameter.selectedSegmentIndex) {
            case 0: p->angle = value; break;
            case 1: p->radius = value; break;
            default: p->spread = value; break;
        }
    }
    [self publish:!slider.isTracking];
    if (slider == _position) [_map showScene:_scene selection:_selection animated:NO];
    [self updateReadout];
}

- (void)releaseSlider:(UISlider *)slider {
    if (_dirty) [self finishEdits];
    else [self refreshStatus];
    [self updateReadout];
}

- (void)toggleMode {
    _expanded = !_expanded;
    [_mode setImage:[UIImage systemImageNamed:_expanded ? @"person.spatialaudio.fill" : @"slider.horizontal.3"]
           forState:UIControlStateNormal];
    _mode.accessibilityLabel = _expanded ? SGL(@"settings.echostage.position", @"Sound positions") : SGL(@"player.volume", @"Volume");
    _seat.enabled = !_expanded && _scene.venue;
    _focus.hidden = _reading.hidden = _position.hidden = _expanded;
    _parameter.hidden = _expanded || _selection < 0;
    [self updateLighting];
    BOOL motion = SGEchoStageAllowsAnimation();
    [UIView animateWithDuration:motion ? .45 : 0 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
        animations:^{
            self->_map.alpha = self->_expanded ? 0 : self->_rack.alpha;
            [self.view setNeedsLayout];
            [self.view layoutIfNeeded];
            [self->_rack setExpanded:self->_expanded animated:motion];
            [self->_rack layoutIfNeeded];
        } completion:nil];
}

#pragma mark - The map is the only consumer of the meter

- (void)scrollViewDidScroll:(UIScrollView *)scrollView { [self updateLighting]; }

- (void)updateLighting {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    UIWindow *window = self.view.window;
    BOOL visible = _visible && !_resting && !_expanded && window && CGRectIntersectsRect(_scroll.bounds, _map.frame) &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive);
    BOOL playing = visible && SGEchoMusicActive() && (!_stems || SGEchoStemStatus() == SGEchoStemPlaying);
    int hz = SGEchoLightRate(visible, playing, UIAccessibilityIsReduceMotionEnabled(),
                             process.lowPowerModeEnabled, process.thermalState >= NSProcessInfoThermalStateSerious,
                             process.thermalState == NSProcessInfoThermalStateFair);
    if (_frequency == 4 && hz) return;
    [self setFrequency:hz];
}

- (void)setFrequency:(int)hz {
    if (_frequency == hz) return;
    [_clock invalidate];
    _clock = nil;
    if (!_frequency || !hz) SGEchoMetering(hz > 0);
    _frequency = hz;
    if (!hz) {
        memset(_levels, 0, sizeof _levels);
        [_map showLevels:NULL];
        return;
    }
    _lastSignal = _lastTick = CACurrentMediaTime();
    __weak typeof(self) weak = self;
    _clock = [NSTimer timerWithTimeInterval:1. / hz repeats:YES block:^(NSTimer *timer) {
        [weak illuminate];
    }];
    _clock.tolerance = .1 / hz;
    [NSRunLoop.mainRunLoop addTimer:_clock forMode:NSRunLoopCommonModes];
}

- (void)illuminate {
    uint32_t peaks = SGEchoPeaks();
    if (_frequency == 4) {
        if (!peaks) return;
        [self setFrequency:0];
        [self updateLighting];
        if (!_frequency) return;
    }
    CFTimeInterval now = CACurrentMediaTime(), dt = now - _lastTick;
    _lastTick = now;
    if (peaks) _lastSignal = now;
    if (now - _lastSignal > 1) {
        [_map showLevels:NULL];
        [self setFrequency:4];
        return;
    }
    float decay = expf(-dt / .16);
    for (int b = 0; b < SGEchoBands; b++) {
        float target = sqrtf(((peaks >> (8 * b)) & 255) / 255.f);
        _levels[b] = fmaxf(target, _levels[b] * decay);
    }
    [_map showLevels:_levels];
}

#pragma mark - Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    _backdrop.frame = _shade.frame = self.view.bounds;
    _scroll.frame = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    CGFloat width = _scroll.bounds.size.width;
    CGFloat inner = MIN(460, MAX(1, width - 32)), x = (width - inner) / 2;
    CGFloat end = x + inner, y = 14;
    _cover.frame = CGRectMake(x, y, 46, 46);
    CGFloat text = MAX(1, inner - 56 - 132 - 8);
    _titleLabel.frame = CGRectMake(x + 56, y, text, 25);
    _artist.frame = CGRectMake(x + 56, y + 25, text, 21);
    _previous.frame = CGRectMake(end - 132, y, 44, 46);
    _play.frame = CGRectMake(end - 88, y, 44, 46);
    _next.frame = CGRectMake(end - 44, y, 44, 46);
    y += 62;
    CGFloat offlineWidth = _offline ? MIN(inner * .39, ceil([_offline sizeThatFits:CGSizeMake(inner, 44)].width)) : 0;
    _offline.frame = CGRectMake(end - offlineWidth, y - 6, offlineWidth, 44);
    _source.frame = CGRectMake(x, y, inner - (offlineWidth ? offlineWidth + 10 : 0), 32);
    y += 44;
    CGFloat toggleWidth = ceil([_toggle systemLayoutSizeFittingSize:UILayoutFittingCompressedSize].width);
    _toggle.frame = CGRectMake(end - toggleWidth, y, toggleWidth, 44);
    CGFloat venueWidth = ceil([_venue sizeThatFits:CGSizeMake(inner, 44)].width);
    SGEchoToolbar row = SGEchoToolbarFit(inner, venueWidth, toggleWidth);
    _venue.frame = CGRectMake(x, y, row.venue, 44);
    // The listener is also selectable on the map and in the focus menu.
    _seat.hidden = !row.seat;
    _seat.frame = CGRectMake(x + row.tools, y, 44, 44);
    CGFloat resetX = x + row.tools + (row.seat ? 44 : 0);
    _reset.frame = CGRectMake(resetX, y, 44, 44);
    _mode.frame = CGRectMake(resetX + 44, y, 44, 44);
    y += 48;
    CGFloat statusHeight = _status.text.length ? ceil([_status sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height) + 8 : 0;
    _status.frame = CGRectMake(x, y, inner, statusHeight);
    y += statusHeight;
    CGFloat labelWidth = MAX(_effectName.intrinsicContentSize.width, _reverbName.intrinsicContentSize.width);
    SGEchoStageLayout fit = SGEchoStageFit(inner, _scroll.bounds.size.height - y, _expanded, labelWidth);
    _map.frame = CGRectMake(x, y, inner, fit.map);
    _rack.frame = CGRectMake(x, y + (_expanded ? 0 : fit.map), inner, fit.rack);
    y = CGRectGetMaxY(_rack.frame) + 4;
    if (!_expanded) {
        _focus.frame = CGRectMake(x, y, inner * .48, 44);
        _reading.frame = CGRectMake(x + inner * .48, y, inner * .52, 44);
        y += 44;
        if (_selection >= 0) {
            _parameter.frame = CGRectMake(x, y, inner, 32);
            y += 36;
        }
        _position.frame = CGRectMake(x, y, inner, 44);
        y += 44;
    }
    CGFloat w = fit.sliderWidth;
    _effectName.frame = CGRectMake(x, y, w - 62, 22);
    _effectNumber.frame = CGRectMake(x + w - 56, y, 56, 22);
    _amount.frame = CGRectMake(x, y + 22, w, 44);
    y += fit.sliderOffset;
    _reverbName.frame = CGRectMake(end - w, y, w - 62, 22);
    _reverbNumber.frame = CGRectMake(end - 56, y, 56, 22);
    _reverb.frame = CGRectMake(end - w, y + 22, w, 44);
    _scroll.contentSize = CGSizeMake(width, CGRectGetMaxY(_reverb.frame) + 2);
    [self updateLighting];
}
@end

UIViewController *SGEchoStageMixer(void) { return [SGEchoMixerController new]; }
