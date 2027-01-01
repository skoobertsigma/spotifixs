- (SGRStyleSurface *)previewForStyle:(NSInteger)index size:(CGSize)size {
    SGRStyleSurface *card = SGRMakeStyle(index, size, YES);
    SPTPlayerState *state = SGPlayerState();
    [self configure:card state:state];
    NSInteger ms = SGPlayerClockPositionMs(state);
    [card displayPosition:ms / 1000. duration:state.duration];
    if (styleInlineLyrics(index)) [self showLyrics:card at:ms - SGKaraokeDelayMs()];
    return card;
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
                [owner->_gallery reloadPreviews];
            }];
        toggle.state = SGEnabled(key) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choices addObject:toggle];
    }
    return [UIMenu menuWithChildren:choices];
}

- (void)showGallery {
    if (_gallery || !_active || self.closing) return;
    [_timer invalidate];
    _timer = nil;
    _face.moving = NO;
    _face.accessibilityElementsHidden = YES;
    _gallery = [[SGRStyleGallery alloc] initWithFrame:self.view.bounds];
    _gallery.selectedIndex = _style;
    _gallery.options = [self styleOptions];
    __weak typeof(self) weakSelf = self;
    _gallery.makePreview = ^UIView *(NSInteger index, CGSize size) {
        SGRStyleController *owner = weakSelf;
        if (!owner) return nil;
        SGRStyleSurface *card = [owner previewForStyle:index size:size];
        if (index != SGRStyleCinema) return card;
        UIView *wrap = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        placeStyle(card, size, card.margins);
        [wrap addSubview:card];
        return wrap;
    };
    _gallery.onBack = ^{ [weakSelf hideGallery]; };
    _gallery.onSet = ^(NSInteger index) {
        SGRStyleController *owner = weakSelf;
        if (!owner || !owner->_gallery || index < 0 || index >= SGRStyleCount()) return;
        SGSetInt(SGRKeyPlayerStyle, index);
        if (owner->_style != index) {
            owner->_style = index;
            [owner replaceFace];
        }
        [owner hideGallery];
    };
    [self refresh];
    [self.view addSubview:_gallery];
    [_gallery layoutIfNeeded];
    if (styleMotionAllowed()) {
        _gallery.alpha = 0;
        _gallery.transform = CGAffineTransformMakeScale(1.08, 1.08);
        [UIView animateWithDuration:.22 animations:^{
            self->_gallery.alpha = 1;
            self->_gallery.transform = CGAffineTransformIdentity;
        }];
    }
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, nil);
}

- (void)hideGallery {
    SGRStyleGallery *gallery = _gallery;
    if (!gallery) return;
    gallery.userInteractionEnabled = NO;
    gallery.accessibilityElementsHidden = YES;
    _gallery = nil;
    _face.accessibilityElementsHidden = NO;
    [self refresh];
    [_face layoutIfNeeded];
    if (styleMotionAllowed()) {
        [UIView animateWithDuration:.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
            gallery.alpha = 0;
            gallery.transform = CGAffineTransformMakeScale(1.12, 1.12);
        } completion:^(BOOL finished) { [gallery removeFromSuperview]; }];
    } else [gallery removeFromSuperview];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _face.styles);
}
