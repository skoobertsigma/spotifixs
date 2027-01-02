// There is a single clock for the whole presentation. Wake for the next
// second or sung word. No display link, audio analysis or animation loop.
static BOOL styleConservingPower(void) {
    NSProcessInfo *process = NSProcessInfo.processInfo;
    return process.lowPowerModeEnabled || process.thermalState >= NSProcessInfoThermalStateFair;
}

static BOOL styleMotionAllowed(void) {
    return !styleConservingPower() && SGRStyleTransitionsEnabled();
}

static BOOL styleInlineLyrics(NSInteger index) {
    return index == SGRStyleArc || index == SGRStyleVinyl || index == SGRStyleHero || index == SGRStyleBedside;
}

@interface SGRStyleController () <SGPlayerStateObserver>
@end

@implementation SGRStyleController {
    NSInteger _style;
    SGRStyleSurface *_face;
    SGRStyleGallery *_gallery;
    __weak SGRStyleGallery *_leavingGallery;
    __weak SGRStyleSurface *_livePreview;
    NSInteger _previewStyle;
    SGRStyleSurface *_collapsedFace;
    UIViewPropertyAnimator *_readingMotion;
    SGRKaraokeView *_karaoke;
    NSArray<SGKaraokeLine *> *_lines;
    SGKaraokeLeadInterval _lead;
    NSString *_uri, *_uid, *_track;
    UIImage *_artwork;
    NSTimer *_timer;
    NSInteger _lineIndex, _wordIndex, _backingWordIndex;
    double _sampleTime, _position, _rate;
    SGRStyleSeekRequest _seekRequest;
    BOOL _styleWords, _estimateWords;
    CFTimeInterval _previousTapped;
    BOOL _presented, _active, _expanded, _timed, _waiting, _saved;
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.view.accessibilityViewIsModal = YES;
    _style = SGRSelectedPlayerStyle();
    // When the cover opened the gallery, no full-screen face is needed before Set.
    if (!self.browsingFromCover) [self replaceFace];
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

- (BOOL)styleCanPullDown {
    return _presented && _active && !_expanded && !_readingMotion && !_gallery && !_leavingGallery &&
        !self.closing && !_face.seek.tracking;
}

- (UIImageView *)styleTransitionArtwork {
    if (_expanded || _gallery || _leavingGallery) return nil;
    return _style == SGRStyleArc || _style == SGRStyleHero || _style == SGRStyleBedside ? _face.art : nil;
}

- (void)coverPlayer { SGRPlayerSetStyleCover(self.view.window); }

- (void)viewIsAppearing:(BOOL)animated {
    [super viewIsAppearing:animated];
    _presented = YES;
    [self coverPlayer];
    [self refresh];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_readingMotion && (fabs(_collapsedFace.frame.size.width - self.view.bounds.size.width) > .5 ||
                           fabs(_collapsedFace.frame.size.height - self.view.bounds.size.height) > .5)) [self finishReadingMotion];
    CGSize oldSize = _face.bounds.size;
    UIEdgeInsets oldInsets = _face.margins;
    placeStyle(_face, self.view.bounds.size, self.view.safeAreaInsets);
    if ([_face isKindOfClass:SGRStylePoster.class] && !_gallery && _active &&
        (!CGSizeEqualToSize(oldSize, _face.bounds.size) || !UIEdgeInsetsEqualToEdgeInsets(oldInsets, _face.margins))) {
        _lineIndex = NSIntegerMin;
        [self tick];
    }
    _gallery.frame = self.view.bounds;
}

- (void)suspend {
    _active = NO;
    _seekRequest.sent = 0;
    [self finishReadingMotion];
    if (_expanded) {
        SGRStyleReading *page = (SGRStyleReading *)_face;
        [page.coverLoad cancel];
        if (!page.nextCover.image) page.nextURL = nil;
    }
    [self stopGalleryPreview];
    [_gallery setMotionEnabled:NO];
    [_leavingGallery setMotionEnabled:NO];
    _face.interactionMotion = NO;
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
    if (_gallery) [self cancelGallery];
    else [self goBack];
    return YES;
}

- (void)goBack {
    if (_readingMotion || _expanded) [self toggleLyrics];
    else [self closeAnimated:SGRStyleTransitionsEnabled()];
}

- (void)bindFace {
    if (_expanded) {
        _face.styles.hidden = NO;
        _face.styles.accessibilityLabel = _face.close.accessibilityLabel;
    }
    [_face.styles addTarget:self action:_expanded ? @selector(toggleLyrics) : @selector(showGallery)
             forControlEvents:UIControlEventTouchUpInside];
    [_face.close addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_face.lyricsButton addTarget:self action:@selector(toggleLyrics) forControlEvents:UIControlEventTouchUpInside];
    for (SGRStyleKey *key in @[_face.play, _face.previous, _face.next, _face.heart])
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
    if (_expanded || _style == SGRStyleArc || _style == SGRStyleHero || _style == SGRStyleBedside) {
        _face.art.userInteractionEnabled = YES;
        [_face.art addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleLyrics)]];
    }
}

// Style selection swaps the resting player behind the moving card.
- (void)replaceFace {
    _face.moving = NO;
    [_face removeFromSuperview];
    _face = SGRMakeStyle(_style, self.view.bounds.size, NO);
    placeStyle(_face, self.view.bounds.size, self.view.safeAreaInsets);
    [self bindFace];
    if (_gallery) [self.view insertSubview:_face belowSubview:_gallery];
    else [self.view addSubview:_face];
    _lineIndex = _wordIndex = NSIntegerMin;
}

- (void)finishReadingMotion {
    UIViewPropertyAnimator *motion = _readingMotion;
    if (motion.state != UIViewAnimatingStateActive) return;
    BOOL reversed = motion.reversed;
    [motion stopAnimation:NO];
    [motion finishAnimationAtPosition:reversed ? UIViewAnimatingPositionStart : UIViewAnimatingPositionEnd];
}

- (void)toggleLyrics {
    if (self.closing || !_active || _gallery || _leavingGallery || _face.seek.tracking) return;
    if (_readingMotion) {
        _readingMotion.reversed = !_readingMotion.reversed;
        return;
    }
    BOOL opening = !_expanded;
    SGRStyleSurface *player = opening ? _face : _collapsedFace;
    SGRStyleReading *page = opening ? [[SGRStyleReading alloc] initWithFrame:self.view.bounds] : (id)_face;
    _face.moving = NO;
    _face.userInteractionEnabled = NO;
    _face.accessibilityElementsHidden = YES;
    _karaoke.renderingSuspended = YES;
    _collapsedFace = player;
    _expanded = opening;
    _face = opening ? page : player;
    _face.accessibilityElementsHidden = NO;
    _face.userInteractionEnabled = YES;
    placeStyle(_face, self.view.bounds.size, self.view.safeAreaInsets);
    if (opening) {
        [self bindFace];
        [self.view addSubview:page];
    } else {
        [self.view insertSubview:player belowSubview:page];
    }
    _lineIndex = _wordIndex = NSIntegerMin;
    [self refresh];
    _face.moving = NO;
    [self.view layoutIfNeeded];
    BOOL travel = SGRStyleTransitionsEnabled();
    NSTimeInterval duration = travel ? SGRTimingFor(SGRCurrentMotion(), .44, 1).duration : .15;
    __weak typeof(self) weakSelf = self;
    _readingMotion = styleReadingTransition(player, page, opening, travel, duration, ^(BOOL expanded) {
        SGRStyleController *owner = weakSelf;
        if (!owner) return;
        owner->_readingMotion = nil;
        owner->_expanded = expanded;
        owner->_face = expanded ? page : player;
        owner->_face.accessibilityElementsHidden = NO;
        owner->_face.userInteractionEnabled = YES;
        if (expanded) {
            player.moving = NO;
            [player removeFromSuperview];
        } else {
            owner->_karaoke.renderingSuspended = YES;
            owner->_karaoke = nil;
            owner->_collapsedFace = nil;
            [page removeFromSuperview];
        }
        if (!owner->_active || owner.closing) return;
        if (expanded != opening) {
            owner->_lineIndex = owner->_wordIndex = NSIntegerMin;
            [owner refresh];
        } else [owner tick];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, owner->_face.close);
    });
    [_readingMotion startAnimation];
}

- (void)heldCover:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) [self showGallery];
}

- (void)refreshSaved {
    if (!_active) return;
    BOOL wasSaved = _saved;
    _saved = SGRStyleSongSaved();
    _face.heart.selected = _saved;
    if (_gallery && _saved != wasSaved) [_gallery reloadPreviews];
}

- (BOOL)currentSong {
    SPTPlayerTrack *track = SGPlayerState().track;
    return _active && !_gallery && SGRTrackOccurrenceMatches(_uri, _uid, SGURIString(track.URI), SGRPlayerTrackUID(track));
}

- (id<SPTPlayer>)player { return SGKaraokePlayer() ?: SGPlayerInstance(); }

- (void)command:(SGRStyleKey *)sender {
    if (![self currentSong]) return;
    id<SPTPlayer> player = self.player;
    if (sender == _face.heart) {
        // Selection can mean membership in another playlist. Like stays additive.
        if (SGLikePlayingTrack()) sender.selected = YES;
    } else if (sender == _face.previous && [player respondsToSelector:@selector(skipToPreviousTrackWithOptions:)]) {
        _previousTapped = CACurrentMediaTime();
        [player skipToPreviousTrackWithOptions:nil];
    } else if (sender == _face.next && [player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) {
        _previousTapped = 0;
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
    _seekRequest = (SGRStyleSeekRequest){seconds, CACurrentMediaTime()};
    [_face displayPosition:seconds duration:_face.duration];
    [player seekTo:seconds];
    // UIKit clears tracking after returning from touch-up.
    [self scheduleSeekRefresh];
}

- (void)scrubCancelled { [self scheduleSeekRefresh]; }

- (void)scheduleSeekRefresh {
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
    NSString *value = title.length && artist.length ? [NSString stringWithFormat:@"%@ – %@", title, artist] : title;
    NSURL *url = title.length ? SGRPlayerTrackCoverURL(next, SGTrackAlbumURI(next), YES) : nil;
    if (page.upNext.hidden == !title.length && (page.nextTitle.text == value || [page.nextTitle.text isEqual:value]) &&
        (page.nextURL == url || [page.nextURL isEqual:url])) return;
    page.upNext.hidden = !title.length;
    page.nextTitle.text = value;
    if (page.nextURL != url && ![page.nextURL isEqual:url]) {
        [page.coverLoad cancel];
        page.nextURL = url;
        page.nextCover.image = nil;
        __weak SGRStyleReading *weakPage = page;
        page.coverLoad = SGRLoadTrackCover(url, ^(UIImage *image) {
            SGRStyleReading *reading = weakPage;
            if (!image || ![reading.nextURL isEqual:url]) return;
            reading.nextCover.image = image;
            [reading setNeedsLayout];
            if (reading.window && styleMotionAllowed()) styleFadeContents(reading.nextCover, .16);
        });
    }
    [page setNeedsLayout];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!_active || (_gallery && !_livePreview)) return;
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
    if (_seekRequest.sent || rate != _rate || fabs(position - predicted) > .18 || (!_rate && position != _position) ||
        (isfinite(state.duration) && fabs(state.duration - (_livePreview ?: _face).duration) > .01)) [self tick];
}

- (void)refresh {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
        return;
    }
    if (!_presented || self.closing) return;
    if (SGRLandscapeAboveWindow(self.view.window)) { [self closeAnimated:NO]; return; }
    if (!SGViewForegroundActive(self.view)) { [self suspend]; return; }
    BOOL wasActive = _active;
    _active = YES;
    if (self.browsingFromCover && !_gallery) {
        [self showGallery];
        return;
    }
    if (_leavingGallery && !SGRStyleTransitionsEnabled()) [_leavingGallery setMotionEnabled:NO];
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *playing = state.track;
    NSString *uri = SGURIString(playing.URI);
    NSString *uid = SGRPlayerTrackUID(playing);
    BOOL changed = !SGRTrackOccurrenceMatches(_uri, _uid, uri, uid);
    if (_readingMotion && (changed || !SGRStyleTransitionsEnabled())) [self finishReadingMotion];
    BOOL transition = wasActive && !_gallery && !_leavingGallery && !_readingMotion &&
        _uri.length && uri.length && _face.title.text.length && styleMotionAllowed();
    if (changed) {
        _seekRequest.sent = 0;
        [_face stopProgress];
        if (_face) for (UIControl *control in @[_face.seek, _face.heart, _face.previous, _face.play, _face.next])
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
    NSArray *lines = needsLyrics && track.length ? SGKaraokeLinesForTrack(track) : nil;
    if (needsLyrics && track.length && !lines && !_waiting) {
        _waiting = YES;
        if (!SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
        lines = SGKaraokeLinesForTrack(track);
    }
    BOOL newLines = lines != _lines;
    if (newLines) {
        _lines = lines;
        _lead = (SGKaraokeLeadInterval){0};
        _timed = SGKaraokePublishedTiming(lines) != SGKaraokeTimingNone;
    }
    BOOL words = !styleConservingPower() && SGEnabled(SGRKeyStyleWords);
    BOOL estimate = words && SGHidden(SGKeyLyricsSimulateWords);
    BOOL retime = _styleWords != words || _estimateWords != estimate;
    _styleWords = words;
    _estimateWords = estimate;
    if (_gallery) {
        _previousTapped = 0;
        if (changed) _saved = SGRStyleSongSaved();
        _face.moving = NO;
        [_gallery setMotionEnabled:SGRStyleTransitionsEnabled()];
        if (changed || newArt || newLines || retime || !wasActive) {
            _lineIndex = _wordIndex = NSIntegerMin;
            [_gallery reloadPreviews];
        }
        if (!wasActive || !_livePreview) [self focusGallery];
        else [self tick];
        return;
    }
    if (transition && newArt && _face.art.image) styleFadeContents(_face.art, .27);
    if (transition && (changed || newLines) && !_expanded && styleInlineLyrics(_style)) {
        styleFadeContents(_face.lyric, .20);
        styleFadeContents(_face.nextLyric, .20);
    }
    [self refreshSaved];
    [self configure:_face state:state];
    if (transition && changed) {
        [_face layoutIfNeeded];
        BOOL rtl = _face.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        BOOL backwards = _previousTapped > 0 && CACurrentMediaTime() - _previousTapped < 1.5;
        CGFloat offset = backwards != rtl ? -18 : 18;
        for (UILabel *label in @[_face.title, _face.artist, _face.album]) {
            if (label.hidden || !label.text.length || CGRectIsEmpty(label.bounds)) continue;
            CABasicAnimation *slide = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
            slide.additive = YES;
            slide.fromValue = @(offset);
            slide.toValue = @0;
            slide.duration = .29;
            slide.timingFunction = [CAMediaTimingFunction functionWithControlPoints:.2 :.8 :.25 :1];
            [label.layer addAnimation:slide forKey:@"style.song"];
            styleFadeContents(label, .2);
        }
    }
    if (changed) _previousTapped = 0;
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
    if (changed || newLines || !_lines.count || retime || !wasActive || _leavingGallery) _lineIndex = _wordIndex = NSIntegerMin;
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
    if (_timed) _lead = SGRStyleLead(_lines, _lead, ms);
    NSInteger index = _timed ? _lead.index : -1;
    NSInteger until = _timed ? _lead.until : NSIntegerMax;
    SGKaraokeLine *line = index >= 0 ? _lines[index] : nil;
    BOOL still = face.preview && !face.focusedPreview;
    BOOL bed = [face isKindOfClass:SGRStyleBed.class];
    BOOL poster = [face isKindOfClass:SGRStylePoster.class];
    // A one-line layout never draws a response. Its words must not wake the clock.
    BOOL words = line && _styleWords && (line.timing == SGKaraokeTimingWords || _estimateWords);
    SGKaraokeLine *response = (poster || _expanded) ? line.backing : nil;
    BOOL backing = response && _styleWords && (response.timing == SGKaraokeTimingWords || _estimateWords);
    NSInteger word = words ? SGRStyleWord(line.words, ms, &until) : -1;
    NSInteger echo = _styleWords ? SGRStyleResponse(response, backing, ms, &until) : -1;
    BOOL change = still || _lineIndex != index;
    if (change || _wordIndex != word || _backingWordIndex != echo) {
        BOOL animate = !still && _lineIndex != NSIntegerMin && face.moving && !_readingMotion &&
            !_seekRequest.sent && !face.seek.tracking;
        BOOL advance = animate && change && index == _lineIndex + 1 && _lineIndex >= 0;
        CGFloat rise = CGRectGetMinY(face.nextLyric.frame) - CGRectGetMinY(face.lyric.frame);
        if (line) {
            if (change || _wordIndex != word) {
                if (animate && !advance) styleFadeContents(face.lyric, change ? .19 : .11);
                if (poster && advance) styleRetireText(face.lyric);
                CGFloat size = poster ? [(SGRStylePoster *)face lyricSize] : 0;
                if (change) face.lyric.textColor = UIColor.whiteColor;
                face.lyric.attributedText = styleSungText(SGKaraokeLineText(line), line.words, word, words, size, poster && !still);
            }
            if ((poster || _expanded) && (change || _backingWordIndex != echo)) {
                if (animate && !advance) styleFadeContents(face.nextLyric, change ? .19 : .11);
                if (response && backing) {
                    face.nextLyric.attributedText = styleSungText(SGKaraokeLineText(response), response.words, echo, YES, 0, poster && !still);
                } else {
                    SGKaraokeLine *next = response ?: (index + 1 < (NSInteger)_lines.count ? _lines[index + 1] : nil);
                    face.nextLyric.textColor = [UIColor colorWithWhite:1 alpha:echo >= 0 ? 1 : .42];
                    face.nextLyric.text = next ? SGKaraokeLineText(next) : nil;
                }
            }
        } else {
            if (poster) face.lyric.font = [UIFont systemFontOfSize:[(SGRStylePoster *)face lyricSize] weight:UIFontWeightBold];
            face.lyric.textColor = UIColor.whiteColor;
            face.lyric.text = _timed ? SGKaraokeLineText(_lines.firstObject) :
                _lines.count ? SGL(@"settings.lyrics.pip.untimed", @"These lyrics are not synced") :
                (_track.length && SGKaraokeLooking(_track) ? SGL(@"settings.locallyrics.viewer.loading", @"Loading lyrics…") :
                SGL(@"immersive.unavailable", @"No synced lyrics for this song"));
            face.nextLyric.text = nil;
        }
        if (change && bed) {
            NSInteger current = MAX(0, index), start = MAX(0, current - 1);
            NSMutableArray<NSString *> *rows = [NSMutableArray arrayWithCapacity:6];
            if (_timed) for (NSInteger i = start; i <= current + 4 && i < (NSInteger)_lines.count; i++)
                [rows addObject:SGKaraokeLineText(_lines[i])];
            [(SGRStyleBed *)face setLyricRows:rows current:current - start animated:advance];
        }
        if (change) [face updateContent];
        if (advance && !bed) {
            [face layoutIfNeeded];
            CGFloat distance = MIN(38, MAX(12, rise));
            styleLiftText(face.lyric, distance, .31);
            styleLiftText(face.nextLyric, distance, .37);
        }
        if (!still) { _lineIndex = index; _wordIndex = word; _backingWordIndex = echo; }
    }
    return still || until == NSIntegerMax ? -1 : until - ms;
}

- (void)stopGalleryPreview {
    _livePreview.moving = NO;
    _livePreview.focusedPreview = NO;
    _livePreview = nil;
    [_timer invalidate];
    _timer = nil;
}

- (void)focusGallery {
    if (!_active || !_gallery || self.closing) return;
    SGRStyleSurface *preview = _gallery.focusedPreview;
    if (preview == _livePreview && _previewStyle == _gallery.selectedIndex) return;
    [self stopGalleryPreview];
    if (!preview) return;
    _livePreview = preview;
    _previewStyle = _gallery.selectedIndex;
    _livePreview.focusedPreview = YES;
    _lineIndex = _wordIndex = NSIntegerMin;
    [self tick];
}

- (void)tick {
    [_timer invalidate];
    _timer = nil;
    if (!_active || self.closing) return;
    SGRStyleSurface *target = _gallery ? _livePreview : _face;
    if (!target) return;
    SPTPlayerState *state = SGPlayerState();
    NSInteger ms = SGPlayerClockPositionMs(state);
    _sampleTime = CACurrentMediaTime();
    _rate = SGPlayerClockRate(state);
    if (!isfinite(state.duration) || state.duration <= 0 || state.duration > 86400) _seekRequest.sent = 0;
    if (_seekRequest.sent) {
        double destination = styleSeekPosition(&_seekRequest, ms / 1000., _rate, _sampleTime);
        if (_seekRequest.sent) ms = (NSInteger)llround(MIN(state.duration, destination) * 1000.);
    }
    _position = ms / 1000.;
    target.paused = !state || state.isPaused;
    BOOL conserving = styleConservingPower();
    BOOL animate = !conserving && SGRStyleTransitionsEnabled();
    target.interactionMotion = !_gallery && animate;
    target.moving = !_leavingGallery && !_readingMotion && _rate > 0 && ms >= 0 && animate;
    if (!target.seek.tracking) [target displayPosition:_position duration:state.duration rate:_rate];
    NSInteger delay = 1000 - MAX(0, ms) % 1000;
    if (_expanded ? (!_karaoke || _karaoke.renderingSuspended) : styleInlineLyrics(_gallery ? _previewStyle : _style)) {
        NSInteger next = [self showLyrics:target at:ms - SGKaraokeDelayMs()];
        if (next > 0) delay = MIN(delay, next);
    }
    BOOL stopped = _rate <= 0 || ms < 0 || !target.duration || _position >= target.duration;
    if (stopped) {
        target.moving = NO;
        if (!_seekRequest.sent) return;
    }
    NSTimeInterval interval = stopped ? .8 : delay / (1000. * _rate);
    if (_seekRequest.sent) interval = MIN(interval, MAX(.01, _seekRequest.sent + .8 - _sampleTime));
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:NO block:^(NSTimer *timer) { [weakSelf tick]; }];
    _timer.tolerance = MIN(.025, interval * .06);
}

#import "PlayerStylesPicker.inc"
@end
