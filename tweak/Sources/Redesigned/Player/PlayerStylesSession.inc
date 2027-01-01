// There is a single clock for the whole presentation. Wake for the next
// second or sung word. No display link, audio analysis or animation loop.
static BOOL styleConservingPower(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return process.lowPowerModeEnabled || process.thermalState >= NSProcessInfoThermalStateFair;
}

static BOOL styleMotionAllowed(void) {
    return !styleConservingPower() && !SGRReduceMotion() && SGEnabled(SGRKeyStyleMotion);
}

static BOOL styleInlineLyrics(NSInteger index) {
    return index == SGRStyleArc || index == SGRStyleVinyl || index == SGRStyleHero || index == SGRStyleBedside;
}

// Use the provider's actual words, including joined syllables. A timed line
// stays whole unless the listener has opted into estimated word timing.
static NSAttributedString *styleSungText(SGKaraokeLine *line, NSInteger ms, BOOL emphasize) {
    NSString *text = SGKaraokeLineText(line);
    NSMutableAttributedString *result = [[NSMutableAttributedString alloc] initWithString:text];
    if (!emphasize || !text.length) return result;
    NSUInteger end = 0;
    for (SGKaraokeWord *word in line.words) {
        if (word.start > ms) break;
        if (end && !word.joined) end++;
        end += word.text.length;
    }
    if (end < text.length) {
        [result addAttribute:NSForegroundColorAttributeName value:[UIColor colorWithWhite:1 alpha:.40]
                       range:NSMakeRange(end, text.length - end)];
    }
    return result;
}

@interface SGRStyleController () <SGPlayerStateObserver>
@end

@implementation SGRStyleController {
    NSInteger _style;
    SGRStyleSurface *_face;
    SGRStyleGallery *_gallery;
    SGRKaraokeView *_karaoke;
    NSArray<SGKaraokeLine *> *_lines;
    NSString *_uri, *_uid, *_track;
    UIImage *_artwork;
    NSTimer *_timer;
    NSInteger _lineIndex, _wordIndex;
    double _sampleTime, _position, _rate;
    BOOL _presented, _active, _expanded, _timed, _waiting, _saved;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.view.accessibilityViewIsModal = YES;
    _style = SGInt(SGRKeyPlayerStyle, SGRStyleArc);
    if (_style < 0 || _style >= SGRStyleCount()) _style = SGRStyleArc;
    [self replaceFace];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[SGRNowPlayingArtworkDidChangeNotification, SGLocalFileEditsDidChangeNotification,
              SGKaraokeLinesKeptNotification, SGLyricsDidReloadNotification, SGLyricsOffsetsDidChangeNotification,
              SGLyricsWordTimingDidChangeNotification, SGSceneActivityDidChangeNotification,
              UIApplicationDidBecomeActiveNotification, SGRPlayerVisibilityDidChangeNotification,
              NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
              UIAccessibilityReduceMotionStatusDidChangeNotification])
        [center addObserver:self selector:@selector(refresh) name:name object:nil];
    [center addObserver:self selector:@selector(suspend) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(refreshSaved) name:SGRPlayerSaveDidChangeNotification object:nil];
    SGAddPlayerStateObserver(self);
}

- (void)viewIsAppearing:(BOOL)animated {
    [super viewIsAppearing:animated];
    _presented = YES;
    SGRPlayerSetStyleCover(self.view.window);
    [self refresh];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    placeStyle(_face, self.view.bounds.size, self.view.safeAreaInsets);
    _gallery.frame = self.view.bounds;
}

- (void)suspend {
    _active = NO;
    [_timer invalidate];
    _timer = nil;
    _face.moving = NO;
    _karaoke.renderingSuspended = YES;
    if (_face.seek.tracking) [_face.seek cancelTrackingWithEvent:nil];
}

- (void)stopRendering {
    if (!_presented) return;
    _presented = NO;
    [self suspend];
    SGRPlayerSetStyleCover(nil);
}

- (void)dealloc { [_timer invalidate]; }

- (BOOL)accessibilityPerformEscape {
    if (_gallery) [self hideGallery];
    else [self goBack];
    return YES;
}

- (void)goBack {
    if (_expanded) [self toggleLyrics];
    else [self closeAnimated:styleMotionAllowed()];
}

- (void)toggleLyrics {
    if (self.closing || _gallery) return;
    _expanded = !_expanded;
    [self replaceFace];
    [self refresh];
}

- (void)replaceFace {
    SGRStyleSurface *old = _face;
    old.moving = NO;
    old.userInteractionEnabled = NO;
    old.accessibilityElementsHidden = YES;
    _karaoke.renderingSuspended = YES;
    [_karaoke removeFromSuperview];
    _karaoke = nil;
    _face = _expanded ? [[SGRStyleReading alloc] initWithFrame:self.view.bounds] : SGRMakeStyle(_style, self.view.bounds.size, NO);
    placeStyle(_face, self.view.bounds.size, self.view.safeAreaInsets);
    [_face.styles addTarget:self action:@selector(showGallery) forControlEvents:UIControlEventTouchUpInside];
    [_face.close addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_face.lyricsButton addTarget:self action:@selector(toggleLyrics) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *key in @[_face.play, _face.previous, _face.next, _face.heart])
        [key addTarget:self action:@selector(command:) forControlEvents:UIControlEventTouchUpInside];
    [_face.seek addTarget:self action:@selector(scrubCancelled) forControlEvents:UIControlEventTouchCancel];
    __weak typeof(self) weakSelf = self;
    _face.commitSeek = ^(double seconds) { [weakSelf commitSeek:seconds]; };
    if (!_expanded) {
        // Give artwork a second way into Styles. Scrubbing and the wheel
        // stay independent because this recognizer belongs to the image.
        _face.art.userInteractionEnabled = YES;
        [_face.art addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(heldCover:)]];
    }
    if (_gallery) [self.view insertSubview:_face belowSubview:_gallery];
    else [self.view addSubview:_face];
    _lineIndex = _wordIndex = NSIntegerMin;
    if (!old) return;
    if (_gallery || !styleMotionAllowed()) {
        [old removeFromSuperview];
        if (!_gallery) UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _face.close);
        return;
    }
    SGRStyleSurface *next = _face;
    next.alpha = 0;
    [UIView animateWithDuration:.24 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseOut
        animations:^{ next.alpha = 1; old.alpha = 0; } completion:^(BOOL done) { [old removeFromSuperview]; }];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, next.close);
}

- (void)heldCover:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self showGallery];
}

- (void)refreshSaved {
    if (!_active || _gallery) return;
    _saved = SGRStyleSongSaved();
    _face.heart.selected = _saved;
}

- (BOOL)currentSong {
    SPTPlayerTrack *track = SGPlayerState().track;
    return _active && !_gallery && SGRTrackOccurrenceMatches(_uri, _uid, SGURIString(track.URI), SGRPlayerTrackUID(track));
}

- (id<SPTPlayer>)player { return SGKaraokePlayer() ?: SGPlayerInstance(); }

- (void)command:(UIButton *)sender {
    if (![self currentSong]) return;
    id<SPTPlayer> player = self.player;
    if (sender == _face.heart) {
        // Selection can mean membership in another playlist. Like stays additive.
        if (SGLikePlayingTrack()) sender.selected = YES;
    } else if (sender == _face.previous && [player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)]) {
        [player skipToPreviousTrackWithOptions:nil];
    } else if (sender == _face.next && [player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) {
        [player skipToNextTrackWithOptions:nil];
    } else if (sender == _face.play) {
        if (SGPlayerState().isPaused) {
            if ([player respondsToSelector:@selector(resume:)]) [player resume:nil];
        } else if ([player respondsToSelector:@selector(pause:)]) [player pause:nil];
    }
}

- (void)commitSeek:(double)seconds {
    id<SPTPlayer> player = self.player;
    if (![self currentSong] || !_face.seek.enabled || !isfinite(seconds) || ![player respondsToSelector:@selector(seekTo:)]) return;
    [_face displayPosition:seconds duration:_face.duration];
    [player seekTo:seconds];
}

- (void)scrubCancelled {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf tick]; });
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self refresh]; }
- (void)playerUpNextDidChange:(SPTPlayerState *)state {
    if (!_active || !_expanded || _gallery) return;
    SGRStyleReading *page = (SGRStyleReading *)_face;
    SPTPlayerTrack *next = SGPlayerUpNextIn(state);
    NSString *title = [next respondsToSelector:@selector(trackTitle)] ? next.trackTitle : nil;
    NSString *artist = [next respondsToSelector:@selector(artistName)] ? next.artistName : nil;
    page.upNext.hidden = !title.length;
    page.upNext.text = title.length ? [NSString stringWithFormat:@"%@   %@%@", SGL(@"settings.player.queue.up_next", @"Up Next"),
        title, artist.length ? [@" · " stringByAppendingString:artist] : @""] : nil;
    [page setNeedsLayout];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!_active || _gallery) return;
    // The shared change callback compares track URIs. Consecutive copies
    // can advance under the same URI, leaving only the queue UID changed.
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    if (_uri.length && ![_uri isEqual:uri]) return; // didChange will refresh the new song
    NSString *uid = SGRPlayerTrackUID(track);
    if (_uri.length && !SGRTrackOccurrenceMatches(_uri, _uid, uri, uid)) {
        [self refresh];
        return;
    }
    if (!_uid && uid) _uid = [uid copy];
    double position = SGPlayerClockPositionMs(state) / 1000.;
    double predicted = _position + (CACurrentMediaTime() - _sampleTime) * _rate;
    double rate = SGPlayerClockRate(state);
    if (rate != _rate || fabs(position - predicted) > .18 || (!_rate && position != _position) ||
        (isfinite(state.duration) && fabs(state.duration - _face.duration) > .01)) [self tick];
}

- (void)refresh {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
        return;
    }
    if (!_presented || self.closing) return;
    if (SGRLandscapeAboveWindow(self.view.window)) { [self closeAnimated:NO]; return; }
    if (!SGViewForegroundActive(self.view)) { [self suspend]; return; }
    _active = YES;
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *playing = state.track;
    NSString *uri = SGURIString(playing.URI);
    NSString *uid = SGRPlayerTrackUID(playing);
    BOOL changed = !SGRTrackOccurrenceMatches(_uri, _uid, uri, uid);
    if (changed) {
        for (UIControl *control in @[_face.seek, _face.heart, _face.previous, _face.play, _face.next])
            if (control.tracking) [control cancelTrackingWithEvent:nil];
        _waiting = NO;
    }
    _uri = [uri copy];
    if (changed || !_uid) _uid = [uid copy];
    UIImage *art = SGRCurrentTrackArtwork(NULL);
    if (art || ![self.openingURI isEqual:uri]) self.openingCover = nil;
    art = art ?: self.openingCover;
    BOOL newArt = art != _artwork;
    _artwork = art;
    NSString *track = SGKaraokePlayingTrack();
    BOOL needsLyrics = _expanded || styleInlineLyrics(_style) || _gallery;
    if (!(_track == track || [_track isEqual:track])) { _track = [track copy]; _waiting = NO; }
    NSArray *lines = track.length ? SGKaraokeLinesForTrack(track) : nil;
    if (needsLyrics && track.length && !lines && !_waiting) {
        _waiting = YES;
        if (!SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
        lines = SGKaraokeLinesForTrack(track);
    }
    BOOL newLines = lines != _lines;
    if (newLines) {
        _lines = lines;
        _timed = lines.count && SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    }
    if (_gallery) {
        if (changed || newArt || newLines) [_gallery reloadPreviews];
        return;
    }
    [self refreshSaved];
    [self configure:_face state:state];
    [self playerUpNextDidChange:state];
    if (_expanded) {
        SGRStyleReading *page = (SGRStyleReading *)_face;
        BOOL render = _lines.count && (!_timed || (styleMotionAllowed() && SGEnabled(SGRKeyStyleWords)));
        if (render && !_karaoke) {
            _karaoke = [[SGRKaraokeView alloc] initWithFrame:page.stage.bounds];
            _karaoke.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _karaoke.renderingSuspended = YES;
            _karaoke.sizePlace = SGRLyricsPlacePlayer;
            _karaoke.extrasHidden = YES;
            _karaoke.keepsSing = NO;
            [page.stage addSubview:_karaoke];
        }
        [page layoutIfNeeded];
        _karaoke.frame = page.stage.bounds;
        _karaoke.renderingSuspended = !render;
        page.stage.hidden = !render;
        page.lyric.hidden = page.nextLyric.hidden = render;
    }
    _lineIndex = _wordIndex = NSIntegerMin;
    [self tick];
}

- (void)configure:(SGRStyleSurface *)face state:(SPTPlayerState *)state {
    SPTPlayerTrack *song = state.track;
    face.title.text = [song respondsToSelector:@selector(trackTitle)] ? song.trackTitle : nil;
    face.artist.text = [song respondsToSelector:@selector(artistName)] ? song.artistName : nil;
    NSDictionary *metadata = [song respondsToSelector:@selector(metadata)] ? song.metadata : nil;
    id album = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"album_title"] : nil;
    face.album.text = [album isKindOfClass:NSString.class] ? album : nil;
    face.art.contentMode = _artwork ? UIViewContentModeScaleAspectFill : UIViewContentModeCenter;
    face.art.image = _artwork ?: [UIImage systemImageNamed:@"music.note" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:54 weight:UIImageSymbolWeightRegular]];
    face.paused = !state || state.isPaused;
    face.heart.enabled = [_uri hasPrefix:@"spotify:track:"];
    face.heart.selected = _saved;
    [face updateContent];
}

// Return the next lyric boundary in media milliseconds, or -1 for no wake.
- (NSInteger)showLyrics:(SGRStyleSurface *)face at:(NSInteger)ms {
    NSInteger index = _timed ? SGKaraokeLeadLine(_lines, ms) : -1;
    SGKaraokeLine *line = index >= 0 ? _lines[index] : nil;
    BOOL words = line && !styleConservingPower() && SGEnabled(SGRKeyStyleWords) &&
        (line.timing == SGKaraokeTimingWords || SGHidden(SGKeyLyricsSimulateWords));
    NSInteger word = -1;
    if (words) for (SGKaraokeWord *part in line.words) { if (part.start > ms) break; word++; }
    if (face.preview || _lineIndex != index || _wordIndex != word) {
        NSString *previousText = face.lyric.text;
        BOOL change = !face.preview && _lineIndex != NSIntegerMin && _lineIndex != index;
        if (!face.preview) { _lineIndex = index; _wordIndex = word; }
        if (change && face.moving) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = .16;
            [face.lyric.layer addAnimation:fade forKey:@"line"];
            [face.nextLyric.layer addAnimation:fade forKey:@"line"];
        }
        if (line) {
            face.lyric.attributedText = styleSungText(line, ms, words);
            SGKaraokeLine *next = line.backing ?: (index + 1 < (NSInteger)_lines.count ? _lines[index + 1] : nil);
            face.nextLyric.text = next ? SGKaraokeLineText(next) : nil;
        } else {
            face.lyric.text = _timed ? SGKaraokeLineText(_lines.firstObject) :
                _lines.count ? SGL(@"settings.lyrics.pip.untimed", @"These lyrics are not synced") :
                (_track.length && SGKaraokeLooking(_track) ? SGL(@"settings.locallyrics.viewer.loading", @"Loading lyrics…") :
                SGL(@"immersive.unavailable", @"No synced lyrics for this song"));
            face.nextLyric.text = nil;
        }
        if (change || face.preview || ![face.lyric.text isEqualToString:previousText]) [face updateContent];
    }
    return _timed && !face.preview ? SGKaraokeMsToChange(_lines, ms, words ? index : -1) : -1;
}

- (void)tick {
    [_timer invalidate];
    _timer = nil;
    if (!_active || _gallery || self.closing) return;
    SPTPlayerState *state = SGPlayerState();
    NSInteger ms = SGPlayerClockPositionMs(state);
    _sampleTime = CACurrentMediaTime();
    _rate = SGPlayerClockRate(state);
    _position = ms / 1000.;
    _face.paused = !state || state.isPaused;
    _face.moving = _rate > 0 && ms >= 0 && styleMotionAllowed();
    if (!_face.seek.tracking) [_face displayPosition:_position duration:state.duration];
    NSInteger delay = 1000 - MAX(0, ms) % 1000;
    if (_expanded ? (!_karaoke || _karaoke.renderingSuspended) : styleInlineLyrics(_style)) {
        NSInteger next = [self showLyrics:_face at:ms - SGKaraokeDelayMs()];
        if (next > 0) delay = MIN(delay, next);
    }
    if (_rate <= 0 || ms < 0 || !_face.duration || _position >= _face.duration) {
        _face.moving = NO;
        return;
    }
    NSTimeInterval interval = MAX(styleConservingPower() ? .5 : .10, delay / (1000. * _rate));
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:NO block:^(NSTimer *timer) { [weakSelf tick]; }];
    _timer.tolerance = MIN(.045, interval * .08);
}

#import "PlayerStylesPicker.inc"
@end
