static void placeStyle(SGRStyleSurface *face, CGSize size, UIEdgeInsets margins);

// Keep the compact controls' visible sizes independent of their touch targets.
@interface SGRStyleGalleryButton : UIButton
@end
@implementation SGRStyleGalleryButton
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGRect hit = CGRectInset(self.bounds, MIN(0, (self.bounds.size.width - 44) / 2),
                                         MIN(0, (self.bounds.size.height - 44) / 2));
    return CGRectContainsPoint(hit, point);
}
@end

static const CGFloat SGRStyleDotScale = .56;

// One page is the card width plus the gap. Let a drag start on either
// exposed neighbor without changing UIKit's native paging distance.
@interface SGRStylePages : UIScrollView
@end

@implementation SGRStylePages
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint(self.superview.bounds, [self convertPoint:point toView:self.superview]);
}
@end

@interface SGRStyleGallery : UIView <UIScrollViewDelegate>
@property (nonatomic) NSInteger selectedIndex;
@property (nonatomic, readonly) SGRStyleSurface *currentPreview;
@property (nonatomic, copy) dispatch_block_t onFocusChanged;
@property (nonatomic) BOOL motionEnabled;
@property (nonatomic, copy) void (^onSet)(NSInteger index);
@property (nonatomic, copy) void (^onBack)(void);
@property (nonatomic, strong) UIMenu *options;
@property (nonatomic, copy) SGRStyleSurface *(^makePreview)(NSInteger index, CGSize size);
@property (nonatomic, copy) void (^refreshPreview)(SGRStyleSurface *sample, NSInteger index);
- (void)reloadPreviews;
- (void)presentCards;
- (void)dismissToIndex:(NSInteger)index completion:(dispatch_block_t)completion;
@end

@implementation SGRStyleGallery {
    UILabel *_heading, *_name;
    UIButton *_back, *_edit, *_apply;
    UIPageControl *_dots;
    UIView *_viewport;
    SGRStylePages *_pages;
    UIView *_cards[3];
    __weak SGRStyleSurface *_focused;
    CALayer *_dim[3];
    UIViewPropertyAnimator *_zoom;
    dispatch_block_t _onDismiss;
    CGSize _phone;
    UIEdgeInsets _margins;
    CGFloat _scale, _stride;
    BOOL _rtl, _positioning, _dragging, _needsRefresh, _closing;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.blackColor;
    self.accessibilityViewIsModal = YES;
    self.accessibilityIdentifier = @"spotifix.player.styles";

    _heading = [UILabel new];
    _name = [UILabel new];
    for (UILabel *label in @[_heading, _name]) {
        label.textAlignment = NSTextAlignmentCenter;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .7;
        label.adjustsFontForContentSizeCategory = YES;
        [self addSubview:label];
    }
    _heading.text = SGL(@"player.styles.title", @"Styles");
    _heading.textColor = UIColor.whiteColor;
    _heading.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
        scaledFontForFont:[UIFont systemFontOfSize:20 weight:UIFontWeightBold] maximumPointSize:28];
    _heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    _name.textColor = [UIColor colorWithWhite:.62 alpha:1];
    _name.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:12 weight:UIFontWeightMedium] maximumPointSize:20];

    _viewport = [UIView new];
    _viewport.clipsToBounds = YES;
    _viewport.accessibilityElementsHidden = YES;
    [self addSubview:_viewport];
    _pages = [SGRStylePages new];
    _pages.clipsToBounds = NO;
    _pages.pagingEnabled = YES;
    _pages.showsHorizontalScrollIndicator = NO;
    _pages.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _pages.delegate = self;
    [_viewport addSubview:_pages];
    for (NSInteger slot = 0; slot < 3; slot++) {
        UIView *card = _cards[slot] = [UIView new];
        card.userInteractionEnabled = NO;
        card.clipsToBounds = YES;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        // Dim the side cards without group-opacity rendering the whole tree.
        CALayer *dim = _dim[slot] = [CALayer layer];
        dim.backgroundColor = UIColor.blackColor.CGColor;
        dim.opacity = 0;
        dim.zPosition = 1;
        dim.actions = @{@"opacity": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null};
        [card.layer addSublayer:dim];
        [_pages addSubview:card];
    }

    _dots = [UIPageControl new];
    _dots.numberOfPages = SGRStyleCount();
    _dots.backgroundStyle = UIPageControlBackgroundStyleMinimal;
    _dots.transform = CGAffineTransformMakeScale(SGRStyleDotScale, SGRStyleDotScale);
    _dots.currentPageIndicatorTintColor = UIColor.whiteColor;
    _dots.pageIndicatorTintColor = [UIColor colorWithWhite:.31 alpha:1];
    [_dots addTarget:self action:@selector(choosePage) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_dots];

    _back = [SGRStyleGalleryButton new];
    _edit = [SGRStyleGalleryButton new];
    _apply = [SGRStyleGalleryButton new];
    for (UIButton *button in @[_back, _edit, _apply]) {
        button.backgroundColor = [UIColor colorWithWhite:button == _back ? .135 : .18 alpha:1];
        button.tintColor = UIColor.whiteColor;
        [button setTitleColor:[UIColor colorWithWhite:1 alpha:.6] forState:UIControlStateHighlighted];
        button.layer.cornerCurve = kCACornerCurveContinuous;
        button.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
            scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold] maximumPointSize:23];
        button.titleLabel.adjustsFontForContentSizeCategory = YES;
        button.titleLabel.adjustsFontSizeToFitWidth = YES;
        button.titleLabel.minimumScaleFactor = .55;
        [self addSubview:button];
    }
    _back.accessibilityLabel = SGL(@"menu.dropdown.back", @"Back");
    [_back setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIFontWeightBold]
                                forImageInState:UIControlStateNormal];
    [_back setImage:[UIImage systemImageNamed:@"chevron.backward"] forState:UIControlStateNormal];
    [_back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_edit setTitle:SGL(@"player.styles.edit", @"Edit") forState:UIControlStateNormal];
    _edit.showsMenuAsPrimaryAction = YES;
    [_apply setTitle:SGL(@"player.styles.set", @"Set") forState:UIControlStateNormal];
    [_apply addTarget:self action:@selector(applyChoice) forControlEvents:UIControlEventTouchUpInside];
    self.accessibilityElements = @[_back, _heading, _dots, _edit, _apply];
    self.selectedIndex = 0;
    return self;
}

- (void)setOptions:(UIMenu *)options {
    _options = options;
    _edit.menu = options;
    _edit.enabled = options.children.count > 0;
}

- (void)goBack { if (_onBack) _onBack(); }
- (BOOL)accessibilityPerformEscape { [self goBack]; return YES; }
- (void)applyChoice { if (_onSet) _onSet(_selectedIndex); }
- (void)choosePage {
    NSInteger target = _dots.currentPage;
    if (!_motionEnabled || labs(target - _selectedIndex) != 1) {
        self.selectedIndex = target;
        return;
    }
    [self finishZoom];
    [_pages setContentOffset:CGPointMake([self mirrored:target] * _stride, 0) animated:YES];
}

// Mirror the physical pages only. The names, page control and saved index
// all stay in the same logical order.
- (NSInteger)mirrored:(NSInteger)index {
    return _rtl ? SGRStyleCount() - 1 - index : index;
}

- (UIView *)currentCard {
    UIView *card = _cards[[self mirrored:_selectedIndex] % 3];
    return card.tag == _selectedIndex + 1 ? card : nil;
}

- (SGRStyleSurface *)currentPreview {
    return (SGRStyleSurface *)self.currentCard.subviews.firstObject.subviews.firstObject;
}

- (void)publishFocus {
    if (_closing || _dragging || !_onFocusChanged) return;
    SGRStyleSurface *next = self.currentPreview;
    if (!next || _focused == next) return;
    _focused = next;
    _onFocusChanged();
}

// Keep only the nearest three previews alive. Page turns normally update three
// transforms and a dim layer each, without relayout or artwork snapshots.
- (void)focusCards {
    if (_stride <= 0) return;
    CGFloat center = CGRectGetMidX(_pages.bounds);
    for (NSInteger slot = 0; slot < 3; slot++) {
        UIView *card = _cards[slot];
        if (!card.tag) continue;
        CGFloat delta = (card.center.x - center) / _stride;
        CGFloat d = _motionEnabled ? MIN(1, fabs(delta)) : 0;
        CGFloat weight = d * d * (3 - 2 * d);
        CGFloat scale = 1 - .004 * weight;
        CGFloat inset = (1 - scale) * card.bounds.size.width * .5;
        card.transform = weight ? CGAffineTransformMake(scale, 0, 0, scale, -copysign(inset, delta), 0) : CGAffineTransformIdentity;
        _dim[slot].opacity = .06 * weight;
    }
}

- (void)fillAroundPage:(NSInteger)center {
    if (!_makePreview || _stride <= 0) return;
    for (NSInteger page = center - 1; page <= center + 1; page++) {
        if (page < 0 || page >= SGRStyleCount()) continue;
        UIView *card = _cards[page % 3];
        NSInteger index = [self mirrored:page];
        UIView *sample = card.subviews.firstObject;
        if (card.tag == index + 1 && sample) continue;
        [sample removeFromSuperview];
        card.tag = 0;
        SGRStyleSurface *face = _makePreview(index, _phone);
        if (!face) continue;
        // A separate scale parent preserves Cinema's rotation on the face.
        sample = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, _phone}];
        placeStyle(face, _phone, _margins);
        [sample addSubview:face];
        card.tag = index + 1;
        card.bounds = CGRectMake(0, 0, _phone.width * _scale, _phone.height * _scale);
        _dim[page % 3].frame = card.bounds;
        card.center = CGPointMake((page + .5) * _stride, CGRectGetMidY(_pages.bounds));
        card.layer.cornerRadius = MIN(36, card.bounds.size.width * .116);
        sample.center = CGPointMake(CGRectGetMidX(card.bounds), CGRectGetMidY(card.bounds));
        sample.transform = CGAffineTransformMakeScale(_scale, _scale);
        [card addSubview:sample];
    }
    [self focusCards];
}

- (void)rebuildCards {
    for (NSInteger slot = 0; slot < 3; slot++) {
        [_cards[slot].subviews.firstObject removeFromSuperview];
        _cards[slot].tag = 0;
    }
    [self fillAroundPage:[self mirrored:_selectedIndex]];
    [self publishFocus];
}

- (void)reloadPreviews {
    if (_closing) return;
    if (_dragging || _pages.decelerating || _zoom) { _needsRefresh = YES; return; }
    _needsRefresh = NO;
    if (!_refreshPreview) { [self rebuildCards]; return; }
    for (NSInteger slot = 0; slot < 3; slot++) {
        UIView *card = _cards[slot];
        if (card.tag) _refreshPreview((id)card.subviews.firstObject.subviews.firstObject, card.tag - 1);
    }
}

- (void)showIndex:(NSInteger)index {
    if (_motionEnabled && _name.window && index != _selectedIndex) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = .18;
        [_name.layer addAnimation:fade forKey:@"styleName"];
    }
    _selectedIndex = MAX(0, MIN(index, SGRStyleCount() - 1));
    _name.text = SGRStyleName(_selectedIndex);
    _dots.currentPage = _selectedIndex;
    _dots.accessibilityLabel = _name.text;
}

- (void)setSelectedIndex:(NSInteger)index {
    [self finishZoom];
    [self showIndex:index];
    if (_stride <= 0) return;
    _positioning = YES;
    _pages.contentOffset = CGPointMake([self mirrored:_selectedIndex] * _stride, 0);
    _positioning = NO;
    [self fillAroundPage:[self mirrored:_selectedIndex]];
    [self publishFocus];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scroll {
    [self finishZoom];
    _dragging = YES;
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (_positioning || _closing || _stride <= 0) return;
    NSInteger page = lround(scroll.contentOffset.x / _stride);
    if (page >= 0 && page < SGRStyleCount() && page != [self mirrored:_selectedIndex]) {
        [self showIndex:[self mirrored:page]];
        // A fast second flick can overtake the previous settling pass.
        if (!_dragging || !self.currentCard) {
            [self fillAroundPage:page];
            return;
        }
    }
    [self focusCards];
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scroll withVelocity:(CGPoint)velocity
             targetContentOffset:(inout CGPoint *)target {
    // On a short, fast flick the outgoing neighbor is still peeking in.
    // Recycle it only after that edge clears, at the latest at the midpoint.
    if (_stride > 0 && !_closing && fabs(target->x - scroll.contentOffset.x) < _stride * .8)
        [self fillAroundPage:MAX(0, MIN(SGRStyleCount() - 1, lround(target->x / _stride)))];
}

- (void)settled {
    if (_closing) return;
    [self fillAroundPage:[self mirrored:_selectedIndex]];
    if (_needsRefresh) [self reloadPreviews];
    [self publishFocus];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate {
    _dragging = NO;
    if (!decelerate) [self settled];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll { [self settled]; }
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scroll { [self settled]; }

// The preview has the player's actual bounds and safe area. Zoom its parent
// so text, artwork, progress and rotated Cinema stay in the same coordinate
// system throughout the handoff. Only transforms and corners animate.
- (void)showCards:(BOOL)shown {
    UIView *card = self.currentCard;
    CGFloat scale = shown ? 1 : 1 / _scale;
    CGFloat dx = CGRectGetMidX(self.bounds) - _viewport.center.x;
    CGFloat dy = CGRectGetMidY(self.bounds) - _viewport.center.y;
    dx -= (card.center.x - CGRectGetMidX(_pages.bounds)) * scale;
    _viewport.transform = shown ? CGAffineTransformIdentity : CGAffineTransformMake(scale, 0, 0, scale, dx, dy);
    card.transform = CGAffineTransformIdentity;
    _dim[[self mirrored:_selectedIndex] % 3].opacity = 0;
    card.layer.cornerRadius = shown ? MIN(36, card.bounds.size.width * .116) : 0;
    CGFloat travel = CGRectGetMaxY(self.bounds) - (_viewport.center.y + _viewport.bounds.size.height / 2);
    for (UIView *view in @[_back, _heading, _name, _dots, _edit, _apply]) {
        view.alpha = shown ? 1 : 0;
        CGFloat size = view == _dots ? SGRStyleDotScale : 1;
        CGFloat offset = (view == _dots || view == _edit || view == _apply) ? travel : 0;
        view.transform = CGAffineTransformMake(size, 0, 0, size, 0, shown ? 0 : offset);
    }
}

- (void)finishZoom {
    UIViewPropertyAnimator *zoom = _zoom;
    if (!zoom || zoom.state != UIViewAnimatingStateActive) return;
    [zoom stopAnimation:NO];
    [zoom finishAnimationAtPosition:zoom.reversed ? UIViewAnimatingPositionStart : UIViewAnimatingPositionEnd];
}

- (void)setMotionEnabled:(BOOL)enabled {
    if (_motionEnabled == enabled) return;
    _motionEnabled = enabled;
    if (!enabled) {
        [_name.layer removeAnimationForKey:@"styleName"];
        [self finishZoom];
    }
    [self focusCards];
}

- (void)finishCards {
    _zoom = nil;
    if (_closing) {
        dispatch_block_t done = _onDismiss;
        _onDismiss = nil;
        [self removeFromSuperview];
        if (done) done();
    } else if (_needsRefresh) {
        [self reloadPreviews];
    }
}

- (void)animateCards:(BOOL)match {
    __weak typeof(self) weakSelf = self;
    // On Back from a different selection, let that deck recede to reveal
    // the unchanged player. Never expand a card the listener declined.
    _zoom = [[UIViewPropertyAnimator alloc] initWithDuration:match ? .40 : .28 dampingRatio:1 animations:^{
        SGRStyleGallery *view = weakSelf;
        if (!view) return;
        if (match) [view showCards:!view->_closing];
        else {
            view->_viewport.transform = CGAffineTransformMake(.91, 0, 0, .91, 0, 32);
            view.alpha = 0;
        }
    }];
    if (_closing && match) {
        // Hand the clock back to the moving player once the artwork is in place.
        [_zoom addAnimations:^{ weakSelf.alpha = 0; } delayFactor:.65];
    }
    [_zoom addCompletion:^(UIViewAnimatingPosition position) { [weakSelf finishCards]; }];
    [_zoom startAnimation];
}

- (void)presentCards {
    [self layoutIfNeeded];
    if (!_motionEnabled || !self.currentCard || _scale <= 0 || !UIView.areAnimationsEnabled) return;
    [UIView performWithoutAnimation:^{ [self showCards:NO]; }];
    [self animateCards:YES];
}

- (void)dismissToIndex:(NSInteger)index completion:(dispatch_block_t)completion {
    if (_closing) return;
    _closing = YES;
    _onDismiss = [completion copy];
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    [_pages setContentOffset:_pages.contentOffset animated:NO];
    if (_zoom) {
        // A quick Back or Set can reverse the inward zoom at its current
        // presentation fraction without first snapping to the page.
        _zoom.reversed = YES;
        return;
    }
    UIView *card = self.currentCard;
    if (!_motionEnabled || !card || _scale <= 0 || !UIView.areAnimationsEnabled) {
        [self finishCards];
        return;
    }
    BOOL match = _selectedIndex == index;
    // If Set lands during deceleration, the selected card can start partly
    // outside the viewport. Let it clear that edge as it settles to center.
    if (match) _viewport.clipsToBounds = NO;
    if (match && _refreshPreview) {
        _refreshPreview(self.currentPreview, index);
        [card layoutIfNeeded];
    }
    [self animateCards:match];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w < 120 || h < 180) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat title = ceil(_heading.font.lineHeight), sub = ceil(_name.font.lineHeight);
    CGFloat header = MAX(42, title + sub + 3), button = MAX(38, ceil(_apply.titleLabel.font.lineHeight + 14));
    CGSize phone = self.bounds.size;
    CGFloat center = CGRectGetMidX(safe);
    // On a 384 × 834 screen the card spans y=91…692 with the dots just below.
    // Expand the title area when Dynamic Type or a taller sensor inset needs it.
    CGFloat start = MAX(CGRectGetMinY(safe) + header, round(phone.height * .109));
    CGFloat top = start - header;
    CGFloat available = MAX(1, CGRectGetMaxY(safe) - start - button - 44);
    CGFloat scale = MIN(w * .72 / phone.width, available / phone.height);
    CGFloat height = phone.height * scale;
    CGFloat end = round(start + height + 36);
    CGFloat margin = MIN(44, w * .075), half = floor((w - 2 * margin - 8) / 2);
    _back.frame = CGRectMake(rtl ? CGRectGetMaxX(safe) - 52 : CGRectGetMinX(safe) + 20, top + (header - 32) / 2, 32, 32);
    _back.layer.cornerRadius = 16;
    CGFloat headingY = top + (header - title - sub) / 2;
    _heading.frame = CGRectMake(CGRectGetMinX(safe) + 58, headingY, w - 116, title);
    _name.frame = CGRectMake(CGRectGetMinX(safe) + 58, headingY + title, w - 116, sub);
    _edit.frame = CGRectMake(rtl ? center + 4 : center - half - 4, end, half, button);
    _apply.frame = CGRectMake(rtl ? center - half - 4 : center + 4, end, half, button);
    _edit.layer.cornerRadius = _apply.layer.cornerRadius = button / 2;
    _dots.bounds = CGRectMake(0, 0, MIN(w / SGRStyleDotScale, 240), 44 / SGRStyleDotScale);
    _dots.center = CGPointMake(center, round(start + height + 14));

    CGFloat stride = round(phone.width * scale + MIN(18, w * .045));
    CGFloat viewport = MIN(w, stride * 1.32);
    CGRect pageFrame = CGRectMake((viewport - stride) / 2, 0, stride, height);
    if (CGSizeEqualToSize(_phone, phone) && UIEdgeInsetsEqualToEdgeInsets(_margins, self.safeAreaInsets) &&
        _scale == scale && _rtl == rtl && CGRectEqualToRect(_pages.frame, pageFrame)) return;
    [self finishZoom];
    if (_closing) return;
    _positioning = YES;
    _phone = phone;
    _margins = self.safeAreaInsets;
    _rtl = rtl;
    _scale = scale;
    _stride = stride;
    _viewport.frame = CGRectMake(center - viewport / 2, start, viewport, height);
    _pages.frame = pageFrame;
    _pages.contentSize = CGSizeMake(stride * SGRStyleCount(), height);
    _pages.contentOffset = CGPointMake([self mirrored:_selectedIndex] * stride, 0);
    _positioning = NO;
    [self rebuildCards];
}
@end
