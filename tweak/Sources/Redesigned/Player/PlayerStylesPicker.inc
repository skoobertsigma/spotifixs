- (void)configurePreview:(SGRStyleSurface *)card index:(NSInteger)index {
    SPTPlayerState *state = SGPlayerState();
    [self configure:card state:state];
    NSInteger ms = SGPlayerClockPositionMs(state);
    [card displayPosition:ms / 1000. duration:state.duration rate:card.focusedPreview ? SGPlayerClockRate(state) : 0];
    if (styleInlineLyrics(index)) [self showLyrics:card at:ms - SGKaraokeDelayMs()];
}

- (UIMenu *)styleOptions {
    NSMutableArray *choices = [NSMutableArray new];
    __weak typeof(self) weakSelf = self;
    for (NSString *key in @[SGRKeyStyleMotion, SGRKeyStyleWords]) {
        BOOL motion = [key isEqual:SGRKeyStyleMotion];
        NSString *label = motion ? SGL(@"settings.appearance.motion.title", @"Motion") :
            SGL(@"player.styles.highlight", @"Highlight sung words");
        UIAction *toggle = [UIAction actionWithTitle:label image:[UIImage systemImageNamed:motion ? @"move.3d" : @"text.quote"]
            identifier:nil handler:^(UIAction *action) {
                SGRStyleController *owner = weakSelf;
                if (!owner || !owner->_gallery) return;
                SGSetEnabled(key, !SGEnabled(key));
                owner->_gallery.options = [owner styleOptions];
                [owner refresh];
            }];
        toggle.state = SGEnabled(key) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choices addObject:toggle];
    }
    return [UIMenu menuWithChildren:choices];
}

- (void)showGallery {
    if (_gallery || _leavingGallery || _readingMotion || _expanded || !_active || self.closing) return;
    if (_face.seek.tracking) [_face.seek cancelTrackingWithEvent:nil];
    [_timer invalidate];
    _timer = nil;
    _face.moving = NO;
    _face.interactionMotion = NO;
    _face.accessibilityElementsHidden = YES;
    _gallery = [[SGRStyleGallery alloc] initWithFrame:self.view.bounds];
    _gallery.motionEnabled = SGRStyleTransitionsEnabled();
    _gallery.selectedIndex = _style;
    _gallery.options = [self styleOptions];
    __weak typeof(self) weakSelf = self;
    _gallery.onFocusChanged = ^{ [weakSelf focusGallery]; };
    _gallery.makePreview = ^SGRStyleSurface *(NSInteger index, CGSize size) {
        SGRStyleController *owner = weakSelf;
        if (!owner) return nil;
        SGRStyleSurface *card = SGRMakeStyle(index, size, YES);
        [owner configurePreview:card index:index];
        // Seed a new record once. Refreshes must preserve its own rotation.
        if (index == SGRStyleVinyl && owner->_style == index && owner->_face &&
            card.art.image && card.art.image == owner->_face.art.image)
            card.art.layer.transform = owner->_face.art.layer.transform;
        return card;
    };
    _gallery.refreshPreview = ^(SGRStyleSurface *card, NSInteger index) {
        [weakSelf configurePreview:card index:index];
    };
    _gallery.onBack = ^{ [weakSelf cancelGallery]; };
    _gallery.onSet = ^(NSInteger index) {
        SGRStyleController *owner = weakSelf;
        if (!owner || !owner->_gallery || index < 0 || index >= SGRStyleCount()) return;
        SGSetInt(SGRKeyPlayerStyle, index);
        owner.browsingFromCover = NO;
        if (!owner->_face || owner->_style != index) {
            owner->_style = index;
            [owner replaceFace];
        }
        [owner hideGallery];
    };
    [self refresh];
    [self.view addSubview:_gallery];
    // A cover entry already has a single matched reveal in the presentation.
    if (self.browsingFromCover) [_gallery layoutIfNeeded];
    else [_gallery presentCards];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
}

- (void)cancelGallery {
    if (self.browsingFromCover) [self closeAnimated:SGRStyleTransitionsEnabled()];
    else [self hideGallery];
}

- (void)hideGallery {
    SGRStyleGallery *gallery = _gallery;
    if (!gallery) return;
    [self stopGalleryPreview];
    _leavingGallery = gallery;
    _gallery = nil;
    _face.userInteractionEnabled = NO;
    _face.accessibilityElementsHidden = YES;
    [self refresh];
    [_face layoutIfNeeded];
    if (_style == SGRStyleVinyl && gallery.selectedIndex == _style && _face.art.image && gallery.currentPreview.art.image == _face.art.image)
        _face.art.layer.transform = gallery.currentPreview.art.layer.transform;
    gallery.motionEnabled = _active && SGRStyleTransitionsEnabled();
    __weak typeof(self) weakSelf = self;
    [gallery dismissToIndex:_style completion:^{
        SGRStyleController *owner = weakSelf;
        if (!owner) return;
        owner->_leavingGallery = nil;
        owner->_face.userInteractionEnabled = YES;
        owner->_face.accessibilityElementsHidden = NO;
        if (owner->_active && !owner.closing) {
            [owner tick];
            UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, owner->_face.styles);
        }
    }];
}
