#import "Settings/SGVisualGallery.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"

static const CGFloat SGGalleryDotScale = .75;

typedef NS_ENUM(NSInteger, SGGalleryPaging) {
    SGGalleryAtRest, SGGalleryDragging, SGGalleryDecelerating, SGGalleryChoosingPage
};

// Keep the two-line caption, its full accessibility label and the info icon
// together as one touch target as the selected page changes.
@interface SGGalleryNoteButton : UIControl
@property (nonatomic, readonly) UILabel *caption;
@property (nonatomic, readonly) UIImageView *icon;
- (void)setText:(NSString *)text;
@end

@implementation SGGalleryNoteButton
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"info.circle"]];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.tintColor = [UIColor colorWithWhite:.78 alpha:1];
    [self addSubview:_icon];
    _caption = [UILabel new];
    _caption.textColor = _icon.tintColor;
    _caption.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote]
        scaledFontForFont:[UIFont systemFontOfSize:14] maximumPointSize:22];
    _caption.adjustsFontForContentSizeCategory = YES;
    _caption.numberOfLines = 2;
    _caption.textAlignment = NSTextAlignmentCenter;
    _caption.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_caption];
    return self;
}

- (void)setText:(NSString *)text {
    self.hidden = !text.length;
    self.accessibilityLabel = text;
    _caption.text = text;
    [self setNeedsLayout];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    _icon.alpha = _caption.alpha = highlighted ? .55 : 1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    // Use the same direction as the gallery buttons. An SF Symbol's natural
    // bounds can be fractional, so center it in a whole-point column.
    BOOL rtl = self.superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat width = floor(self.bounds.size.width), height = self.bounds.size.height;
    CGFloat icon = ceil(_icon.image.size.width), gap = 6;
    CGFloat text = MIN(MAX(0, width - icon - gap), ceil(_caption.intrinsicContentSize.width));
    CGFloat start = floor((width - text - icon - gap) / 2);
    _icon.frame = CGRectMake(rtl ? start + text + gap : start, 0, icon, height);
    _caption.frame = CGRectMake(rtl ? start : start + icon + gap, 0, text, height);
}
@end

@interface SGVisualGallery () <UIGestureRecognizerDelegate>
@end

@implementation SGVisualGallery {
    NSArray<NSString *> *_names;
    NSInteger _count;
    UILabel *_heading, *_name;
    UIButton *_back, *_edit, *_apply;
    SGGalleryNoteButton *_note;
    UIPageControl *_dots;
    UIView *_viewport;
    UIScrollView *_pages;
    UIView *_cards[3];
    __weak UIView *_focused;
    CALayer *_dim[3];
    UIViewPropertyAnimator *_zoom;
    dispatch_block_t _onDismiss;
    CGSize _phone;
    UIEdgeInsets _margins;
    CGFloat _scale, _stride;
    SGGalleryPaging _paging;
    NSInteger _targetIndex;
    BOOL _rtl, _positioning, _closing, _dirty[3];
}

- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title names:(NSArray<NSString *> *)names {
    if (!names.count || !(self = [super initWithFrame:frame])) return nil;
    _names = [names copy];
    _count = _names.count;
    self.backgroundColor = UIColor.blackColor;
    self.accessibilityViewIsModal = YES;
    self.accessibilityIdentifier = @"spotifix.visual.gallery";
    _savedIndex = -1;

    _heading = [UILabel new];
    _name = [UILabel new];
    for (UILabel *label in @[_heading, _name]) {
        label.textAlignment = NSTextAlignmentCenter;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .7;
        label.adjustsFontForContentSizeCategory = YES;
        [self addSubview:label];
    }
    _heading.text = title;
    _heading.textColor = [UIColor colorWithWhite:.7 alpha:1];
    _heading.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold] maximumPointSize:20];
    _heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    _name.textColor = UIColor.whiteColor;
    _name.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
        scaledFontForFont:[UIFont systemFontOfSize:21 weight:UIFontWeightBold] maximumPointSize:28];

    _viewport = [UIView new];
    _viewport.clipsToBounds = YES;
    _viewport.accessibilityElementsHidden = YES;
    [self addSubview:_viewport];
    _pages = [UIScrollView new];
    _pages.clipsToBounds = NO;
    _pages.pagingEnabled = YES;
    _pages.scrollsToTop = NO;
    _pages.showsHorizontalScrollIndicator = NO;
    _pages.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _pages.delegate = self;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapCard:)];
    tap.delegate = self;
    [_pages addGestureRecognizer:tap];
    [_viewport addSubview:_pages];
    for (NSInteger slot = 0; slot < 3; slot++) {
        UIView *card = _cards[slot] = [UIView new];
        card.userInteractionEnabled = NO;
        card.clipsToBounds = YES;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        card.layer.borderColor = [UIColor colorWithWhite:1 alpha:.25].CGColor;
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
    _dots.numberOfPages = _count;
    _dots.backgroundStyle = UIPageControlBackgroundStyleMinimal;
    _dots.transform = CGAffineTransformMakeScale(SGGalleryDotScale, SGGalleryDotScale);
    _dots.currentPageIndicatorTintColor = UIColor.whiteColor;
    _dots.pageIndicatorTintColor = [UIColor colorWithWhite:.53 alpha:1];
    [_dots addTarget:self action:@selector(choosePage) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_dots];

    _note = [SGGalleryNoteButton new];
    _note.hidden = YES;
    [_note addTarget:self action:@selector(showNote) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_note];

    _back = [UIButton new];
    _edit = [UIButton new];
    _apply = [UIButton new];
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
    _back.accessibilityLabel = SGL(@"common.cancel", @"Cancel");
    [_back setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIFontWeightBold]
                                forImageInState:UIControlStateNormal];
    [_back setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    [_back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_edit setTitle:SGL(@"player.styles.edit", @"Edit") forState:UIControlStateNormal];
    _edit.showsMenuAsPrimaryAction = YES;
    [_apply setTitle:SGL(@"player.styles.set", @"Set") forState:UIControlStateNormal];
    _apply.backgroundColor = UIColor.whiteColor;
    [_apply setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    [_apply setTitleColor:[UIColor colorWithWhite:0 alpha:.55] forState:UIControlStateHighlighted];
    [_apply addTarget:self action:@selector(applyChoice) forControlEvents:UIControlEventTouchUpInside];
    self.options = nil;
    self.selectedIndex = 0;
    return self;
}

- (void)setOptions:(UIMenu *)options {
    _options = options;
    _edit.menu = options;
    _edit.enabled = options.children.count > 0;
    _edit.hidden = !_edit.enabled;
    self.accessibilityElements = _edit.hidden ? @[_back, _heading, _dots, _note, _apply] : @[_back, _heading, _dots, _note, _edit, _apply];
    [self setNeedsLayout];
}

- (void)setSavedIndex:(NSInteger)index {
    if (index < 0 || index >= _count) index = NSNotFound;
    if (index == _savedIndex) return;
    if (_savedIndex >= 0 && _savedIndex < _count) [_dots setIndicatorImage:nil forPage:_savedIndex];
    _savedIndex = index;
    if (index != NSNotFound) [_dots setIndicatorImage:[UIImage systemImageNamed:@"checkmark.circle.fill"] forPage:index];
    [self updateSelectionTrait];
}

- (void)updateSelectionTrait {
    if (_selectedIndex == _savedIndex) _dots.accessibilityTraits |= UIAccessibilityTraitSelected;
    else _dots.accessibilityTraits &= ~UIAccessibilityTraitSelected;
}

- (void)setNotes:(NSArray<NSString *> *)notes {
    _notes = [notes copy];
    [self updateNote];
    [self setNeedsLayout];
}

- (void)updateNote {
    NSString *text = _selectedIndex < (NSInteger)_notes.count ? _notes[_selectedIndex] : nil;
    [_note setText:text];
}

- (void)showNote {
    if (_closing || _note.hidden) return;
    UIResponder *owner = self.nextResponder;
    while (owner && ![owner isKindOfClass:UIViewController.class]) owner = owner.nextResponder;
    UIViewController *host = (UIViewController *)owner;
    if (!host || host.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_name.text message:_note.caption.text
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [host presentViewController:alert animated:_motionEnabled completion:nil];
}

// The scroll view is one stride wide. The rest of the row, including both
// exposed neighbors and the margins on short screens, starts the same pan.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit != self && hit != _viewport) return hit;
    CGFloat y = [_viewport convertPoint:point fromView:self].y;
    return y >= 0 && y < _viewport.bounds.size.height ? _pages : hit;
}

- (void)goBack { if (!_closing && _onBack) _onBack(); }
- (BOOL)accessibilityPerformEscape { [self goBack]; return YES; }
- (void)applyChoice {
    if (_closing) return;
    if (_paging == SGGalleryChoosingPage) self.selectedIndex = _targetIndex;
    if (_onSet) _onSet(_selectedIndex);
}

// The full row accepts a pan. Only the visible part of a card accepts a tap.
// A tap to arrest a flick must never commit the item passing underneath it.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    return !_closing && _paging == SGGalleryAtRest;
}

- (void)tapCard:(UITapGestureRecognizer *)tap {
    if (_closing || _paging != SGGalleryAtRest) return;
    CGPoint point = [tap locationInView:_viewport];
    if (!CGRectContainsPoint(_viewport.bounds, point)) return;
    for (NSInteger slot = 0; slot < 3; slot++) {
        UIView *card = _cards[slot];
        if (!card.tag) continue;
        CGPoint local = [card convertPoint:point fromView:_viewport];
        if (!CGRectContainsPoint(card.bounds, local)) continue;
        if (card.tag == _selectedIndex + 1) [self applyChoice];
        else {
            _dots.currentPage = card.tag - 1;
            [self choosePage];
        }
        return;
    }
}

- (void)choosePage {
    if (_closing) return;
    NSInteger target = _dots.currentPage;
    if (!_motionEnabled || !UIView.areAnimationsEnabled || _stride <= 0 ||
        _paging != SGGalleryAtRest || labs(target - _selectedIndex) != 1) {
        self.selectedIndex = target;
        return;
    }
    _targetIndex = target;
    _paging = SGGalleryChoosingPage;
    [self publishFocus];
    [self finishZoom];
    [_pages setContentOffset:CGPointMake([self mirrored:target] * _stride, 0) animated:YES];
}

// Mirror the physical pages only. The names, page control and saved index
// all stay in the same logical order.
- (NSInteger)mirrored:(NSInteger)index {
    return _rtl ? _count - 1 - index : index;
}

- (UIView *)currentCard {
    UIView *card = _cards[[self mirrored:_selectedIndex] % 3];
    return card.tag == _selectedIndex + 1 ? card : nil;
}

- (UIView *)currentPreview {
    return self.currentCard.subviews.firstObject.subviews.firstObject;
}

// Set and Back can still use the card under the finger. Only a settled
// preview should own a clock or repeating animations.
- (UIView *)focusedPreview {
    return _paging == SGGalleryAtRest && !_closing ? self.currentPreview : nil;
}

- (void)publishFocus {
    if (_closing) return;
    UIView *next = self.focusedPreview;
    // Preview controls stay out of the accessibility tree. Forward their
    // description through the one adjustable control that changes pages.
    _dots.accessibilityHint = next.accessibilityHint;
    if (!_onFocusChanged || _focused == next) return;
    _focused = next;
    _onFocusChanged();
}

- (void)clearSlot:(NSInteger)slot {
    if (!_cards[slot].tag) return;
    [_cards[slot].subviews.firstObject.subviews.firstObject removeFromSuperview];
    _cards[slot].hidden = YES;
    _cards[slot].tag = 0;
    _dirty[slot] = NO;
}

- (void)layoutPreview:(UIView *)preview size:(CGSize)size margins:(UIEdgeInsets)margins {
    preview.frame = (CGRect){CGPointZero, size};
}

- (void)layoutPage:(NSInteger)page {
    NSInteger slot = page % 3;
    UIView *card = _cards[slot];
    UIView *sample = card.subviews.firstObject;
    sample.bounds = (CGRect){CGPointZero, _phone};
    [self layoutPreview:sample.subviews.firstObject size:_phone margins:_margins];
    card.bounds = CGRectMake(0, 0, _phone.width * _scale, _phone.height * _scale);
    _dim[slot].frame = card.bounds;
    card.center = CGPointMake((page + .5) * _stride, CGRectGetMidY(_pages.bounds));
    card.layer.cornerRadius = MIN(36, MIN(card.bounds.size.width, card.bounds.size.height) * .116);
    card.layer.borderWidth = .5;
    sample.center = CGPointMake(CGRectGetMidX(card.bounds), CGRectGetMidY(card.bounds));
    sample.transform = CGAffineTransformMakeScale(_scale, _scale);
}

- (void)mountPage:(NSInteger)page {
    NSInteger slot = page % 3, index = [self mirrored:page];
    UIView *card = _cards[slot];
    [self clearSlot:slot];
    UIView *face = _makePreview(index, _phone);
    if (!face) return;
    // The scale parent belongs to the card. Only replace the actual content.
    UIView *sample = card.subviews.firstObject;
    if (!sample) {
        sample = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, _phone}];
        [card addSubview:sample];
    }
    [sample addSubview:face];
    card.tag = index + 1;
    card.hidden = NO;
    [self layoutPage:page];
}

// The viewport is at most two strides wide. Only the nearest page and
// its immediate neighbors can intersect it. Recycle on actual entry, so
// crossing the midpoint and reversing never builds another preview.
- (void)updateCards {
    if (!_makePreview || _stride <= 0 || _closing) return;
    NSInteger center = [self mirrored:_selectedIndex];
    CGFloat x = _pages.contentOffset.x, width = _phone.width * _scale;
    CGFloat reach = (_viewport.bounds.size.width + width) / 2;
    for (NSInteger page = center - 1; page <= center + 1; page++) {
        NSInteger slot = (page + 3) % 3;
        UIView *card = _cards[slot];
        CGFloat offset = page * _stride - x;
        if (page < 0 || page >= _count || fabs(offset) >= reach) {
            if (_paging == SGGalleryAtRest) [self clearSlot:slot];
            continue;
        }
        NSInteger index = [self mirrored:page];
        if (card.tag != index + 1) {
            [self mountPage:page];
        } else if (_dirty[slot] && _paging == SGGalleryAtRest && !_zoom) {
            _dirty[slot] = NO;
            if (_refreshPreview) _refreshPreview(card.subviews.firstObject.subviews.firstObject, index);
            else [self mountPage:page];
        }
        if (!_motionEnabled) continue;
        CGFloat d = MIN(1, fabs(offset) / _stride);
        CGFloat weight = d * d * (3 - 2 * d);
        CGFloat scale = 1 - .045 * weight;
        CGFloat inset = (1 - scale) * width * .5;
        CGAffineTransform transform = CGAffineTransformMake(scale, 0, 0, scale, -copysign(inset, offset), 0);
        if (CGAffineTransformEqualToTransform(card.transform, transform)) continue;
        card.transform = transform;
        _dim[slot].opacity = .18 * weight;
    }
}

- (void)reloadPreviews {
    if (_closing) return;
    // A replacement made during the swipe already has the latest content.
    for (NSInteger slot = 0; slot < 3; slot++) _dirty[slot] = _cards[slot].tag != 0;
    if (_paging != SGGalleryAtRest || _zoom) return;
    [self updateCards];
    [self publishFocus];
}

- (void)showIndex:(NSInteger)index {
    if (_motionEnabled && _name.window && index != _selectedIndex) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = .18;
        [_name.layer addAnimation:fade forKey:@"styleName"];
    }
    _selectedIndex = MAX(0, MIN(index, _count - 1));
    _name.text = _names[_selectedIndex];
    _dots.currentPage = _selectedIndex;
    _dots.accessibilityLabel = _name.text;
    [self updateSelectionTrait];
    if (_notes.count) [self updateNote];
}

- (void)settled {
    if (_paging == SGGalleryChoosingPage) _dots.currentPage = _selectedIndex;
    _paging = SGGalleryAtRest;
    [self updateCards];
    [self publishFocus];
}

- (void)setSelectedIndex:(NSInteger)index {
    if (_closing) return;
    [self finishZoom];
    [self showIndex:index];
    if (_stride <= 0) return;
    _positioning = YES;
    [_pages setContentOffset:CGPointMake([self mirrored:_selectedIndex] * _stride, 0) animated:NO];
    _positioning = NO;
    if (_paging == SGGalleryDragging && _pages.dragging) [self updateCards];
    else [self settled];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scroll {
    if (_closing) return;
    _paging = SGGalleryDragging;
    _dots.currentPage = _selectedIndex;
    [self publishFocus];
    [self finishZoom];
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (_positioning || _closing || _stride <= 0) return;
    NSInteger page = MAX(0, MIN(_count - 1, lround(scroll.contentOffset.x / _stride)));
    if (page != [self mirrored:_selectedIndex]) [self showIndex:[self mirrored:page]];
    [self updateCards];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate {
    if (_paging != SGGalleryDragging || _closing) return;
    if (decelerate) _paging = SGGalleryDecelerating;
    else [self settled];
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll {
    if (_paging == SGGalleryDecelerating && !_closing && !_positioning) [self settled];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scroll {
    if (_paging == SGGalleryChoosingPage && !_closing && !_positioning) [self settled];
}

// Zoom the parent instead of resizing the content. The preview shares
// the underlying view's coordinate system throughout the handoff.
- (void)showCards:(BOOL)shown {
    UIView *card = self.currentCard;
    CGFloat scale = shown ? 1 : 1 / _scale;
    CGFloat dx = CGRectGetMidX(self.bounds) - _viewport.center.x;
    CGFloat dy = CGRectGetMidY(self.bounds) - _viewport.center.y;
    dx -= (card.center.x - CGRectGetMidX(_pages.bounds)) * scale;
    _viewport.transform = shown ? CGAffineTransformIdentity : CGAffineTransformMake(scale, 0, 0, scale, dx, dy);
    card.transform = CGAffineTransformIdentity;
    _dim[[self mirrored:_selectedIndex] % 3].opacity = 0;
    card.layer.cornerRadius = shown ? MIN(36, MIN(card.bounds.size.width, card.bounds.size.height) * .116) : 0;
    card.layer.borderWidth = shown ? .5 : 0;
    CGFloat travel = CGRectGetMaxY(self.bounds) - (_viewport.center.y + _viewport.bounds.size.height / 2);
    for (UIView *view in @[_back, _heading, _name, _dots, _note, _edit, _apply]) {
        view.alpha = shown ? 1 : 0;
        CGFloat size = view == _dots ? SGGalleryDotScale : 1;
        CGFloat offset = (view == _dots || view == _note || view == _edit || view == _apply) ? travel : 0;
        view.transform = CGAffineTransformMake(size, 0, 0, size, 0, shown ? 0 : offset);
    }
}

- (void)finishZoom {
    UIViewPropertyAnimator *zoom = _zoom;
    if (!zoom) return;
    // A cancelled animator can leave the viewport partially scaled. A drag
    // needs the compact coordinate system before UIKit computes its offset.
    if (zoom.state == UIViewAnimatingStateActive) [zoom stopAnimation:YES];
    if (!_closing) [UIView performWithoutAnimation:^{ [self showCards:YES]; }];
    [self finishCards];
}

- (void)setMotionEnabled:(BOOL)enabled {
    if (_motionEnabled == enabled) return;
    _motionEnabled = enabled;
    if (!enabled) {
        [_name.layer removeAnimationForKey:@"styleName"];
        [self finishZoom];
        if (_closing) return;
        for (NSInteger slot = 0; slot < 3; slot++) {
            _cards[slot].transform = CGAffineTransformIdentity;
            _dim[slot].opacity = 0;
        }
        if (_paging == SGGalleryChoosingPage) self.selectedIndex = _targetIndex;
    } else {
        [self updateCards];
    }
}

- (void)finishCards {
    _zoom = nil;
    if (_closing) {
        dispatch_block_t done = _onDismiss;
        _onDismiss = nil;
        [self removeFromSuperview];
        if (done) done();
    } else if (_paging == SGGalleryAtRest && (_dirty[0] || _dirty[1] || _dirty[2])) {
        [self updateCards];
        [self publishFocus];
    }
}

- (void)animateCards:(BOOL)match {
    __weak typeof(self) weakSelf = self;
    // On Back from a different selection, let that deck recede to reveal
    // the unchanged view. Never expand a card the listener declined.
    _zoom = [[UIViewPropertyAnimator alloc] initWithDuration:match ? .40 : .28 dampingRatio:1 animations:^{
        SGVisualGallery *view = weakSelf;
        if (!view) return;
        if (match) [view showCards:!view->_closing];
        else {
            view->_viewport.transform = CGAffineTransformMake(.91, 0, 0, .91, 0, 32);
            view.alpha = 0;
        }
    }];
    if (_closing && match) {
        // Reveal the underlying view once the preview is in place.
        [_zoom addAnimations:^{ weakSelf.alpha = 0; } delayFactor:.65];
    }
    _zoom.userInteractionEnabled = YES;
    [_zoom addCompletion:^(UIViewAnimatingPosition position) {
        SGVisualGallery *view = weakSelf;
        if (!view) return;
        if (!view->_closing && position != UIViewAnimatingPositionEnd)
            [UIView performWithoutAnimation:^{ [view showCards:YES]; }];
        [view finishCards];
    }];
    [_zoom startAnimation];
}

- (void)presentCards {
    if (_closing || _zoom) return;
    [self layoutIfNeeded];
    if (!_motionEnabled || !self.currentCard || _scale <= 0 || !UIView.areAnimationsEnabled) return;
    [UIView performWithoutAnimation:^{ [self showCards:NO]; }];
    [self animateCards:YES];
}

- (void)dismissToIndex:(NSInteger)index completion:(dispatch_block_t)completion {
    if (_closing) return;
    BOOL match = _selectedIndex == index;
    BOOL animate = _motionEnabled && self.currentCard && _scale > 0 && UIView.areAnimationsEnabled;
    if (_zoom && (!match || !animate || _zoom.state != UIViewAnimatingStateActive)) [self finishZoom];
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
    if (!animate) {
        [self finishCards];
        return;
    }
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
    if (_closing) {
        if (!CGSizeEqualToSize(_phone, self.bounds.size)) [self finishZoom];
        return;
    }
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w < 120 || h < 180) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    // Preserve the full aspect ratio. Reserve distinct hit regions for the
    // close button, cards, page control and actions even on a short screen.
    CGSize phone = self.bounds.size;
    CGFloat center = CGRectGetMidX(safe);
    CGFloat title = ceil(_heading.font.lineHeight), sub = ceil(_name.font.lineHeight);
    CGFloat header = MAX(44, title + sub + 2) + 12;
    CGFloat button = MAX(44, ceil(_apply.titleLabel.font.lineHeight + 14));
    // Keep the cards stationary while paging between long and short captions.
    CGFloat note = _notes.count ? MAX(44, ceil(_note.caption.font.lineHeight * 2 + 8)) : 0;
    CGFloat available = MAX(1, h - header - button - 44 - note - 8);
    // A neighbor gets at least 44 points plus a six-point gutter.
    CGFloat edge = MAX(w * .14, 44 + 6);
    CGFloat scale = MIN((w - 2 * edge) / phone.width, available / phone.height);
    CGFloat height = phone.height * scale;
    CGFloat top = CGRectGetMinY(safe) + floor((available - height) / 2);
    CGFloat start = top + header, end = start + height + 44 + note;
    CGFloat actions = MIN(420, w - 2 * MIN(28, w * .07));
    CGFloat half = (actions - 12) / 2;
    _back.frame = CGRectMake(rtl ? CGRectGetMaxX(safe) - 56 : CGRectGetMinX(safe) + 12, top + (header - 44) / 2, 44, 44);
    _back.layer.cornerRadius = 22;
    CGFloat headingY = top + (header - title - sub - 2) / 2;
    _heading.frame = CGRectMake(CGRectGetMinX(safe) + 60, headingY, w - 120, title);
    _name.frame = CGRectMake(CGRectGetMinX(safe) + 60, headingY + title + 2, w - 120, sub);
    _edit.frame = CGRectMake(rtl ? center + 6 : center - actions / 2, end, half, button);
    _apply.frame = _edit.hidden ? CGRectMake(center - actions / 2, end, actions, button) :
        CGRectMake(rtl ? center - actions / 2 : center + 6, end, half, button);
    _edit.layer.cornerRadius = _apply.layer.cornerRadius = button / 2;
    _dots.bounds = CGRectMake(0, 0, MIN(w / SGGalleryDotScale, 300), 44 / SGGalleryDotScale);
    _dots.center = CGPointMake(center, end - note - 22);
    if (note) {
        _note.frame = CGRectMake(center - actions / 2, end - note, actions, note);
        if (_rtl != rtl) [_note setNeedsLayout];
    }

    CGFloat cardWidth = phone.width * scale;
    CGFloat gutter = MIN(16, MAX(6, (w - cardWidth) / 2 - 44));
    CGFloat stride = floor(cardWidth + gutter);
    CGFloat viewport = MIN(w, stride * 2);
    CGRect pageFrame = CGRectMake((viewport - stride) / 2, 0, stride, height);
    if (CGSizeEqualToSize(_phone, phone) && UIEdgeInsetsEqualToEdgeInsets(_margins, self.safeAreaInsets) &&
        _scale == scale && _rtl == rtl && CGRectEqualToRect(_pages.frame, pageFrame)) {
        _viewport.center = CGPointMake(center, start + height / 2);
        return;
    }
    [self finishZoom];
    _positioning = YES;
    if (_paging == SGGalleryChoosingPage) [self showIndex:_targetIndex];
    if (_savedIndex < 0) self.savedIndex = _selectedIndex;
    _phone = phone;
    _margins = self.safeAreaInsets;
    _rtl = rtl;
    _scale = scale;
    _stride = stride;
    _viewport.frame = CGRectMake(center - viewport / 2, start, viewport, height);
    _pages.frame = pageFrame;
    _pages.contentSize = CGSizeMake(stride * _count, height);
    [_pages setContentOffset:CGPointMake([self mirrored:_selectedIndex] * stride, 0) animated:NO];
    _positioning = NO;
    // Rotation and Dynamic Type change the geometry, not the preview state.
    // Reposition the mounted surfaces without rerunning their factories.
    for (NSInteger slot = 0; slot < 3; slot++) {
        if (!_cards[slot].tag) continue;
        NSInteger page = [self mirrored:_cards[slot].tag - 1];
        if (page % 3 == slot) [self layoutPage:page];
        else [self clearSlot:slot];
    }
    if (_paging == SGGalleryDragging && _pages.dragging) [self updateCards];
    else [self settled];
}
@end
