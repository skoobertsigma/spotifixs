// Keep the full-screen controller stationary, including its safe area and gesture
// coordinates. Clip the live content only for the trip to or from the player.
// There is no second set of titles or snapshots to blend over the first.
typedef struct {
    CGRect frame;
    CGFloat radius;
    CGAffineTransform content;
} SGRStyleReveal;

static SGRStyleReveal stylePull(SGRStyleReveal start, CGPoint delta, CGRect canvas) {
    CGFloat y = MAX(0, delta.y);
    CGFloat progress = MIN(1, y / MAX(1, canvas.size.height * .38));
    CGFloat scale = 1 - .12 * progress;
    CGFloat dx = delta.x * .22, dy = y * .90;
    CGRect frame = CGRectInset(start.frame, start.frame.size.width * (1 - scale) / 2, start.frame.size.height * (1 - scale) / 2);
    CGAffineTransform content = CGAffineTransformScale(start.content, scale, scale);
    // Start may already be partway to the cover. Keep the crop and its
    // contents travelling about the same pivot on a second grab.
    content.tx += dx + (1 - scale) * (CGRectGetMidX(start.frame) - CGRectGetMidX(canvas) - content.tx);
    content.ty += dy + (1 - scale) * (CGRectGetMidY(start.frame) - CGRectGetMidY(canvas) - content.ty);
    return (SGRStyleReveal){CGRectOffset(frame, dx, dy), MAX(start.radius, MIN(32, y * .55)), content};
}

@interface SGRStylePresentation : SGRStyleController <UIGestureRecognizerDelegate>
@end

@implementation SGRStylePresentation {
    CALayer *_crop;
    UIPanGestureRecognizer *_pull;
    SGRStyleReveal _origin;
    CGSize _canvas;
    NSUInteger _generation;
    BOOL _appeared, _leaving, _dragging, _followFinger;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _pull = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pullPlayer:)];
    _pull.maximumNumberOfTouches = 1;
    _pull.delegate = self;
    [self.view addGestureRecognizer:_pull];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interruptReveal)
        name:UIApplicationWillResignActiveNotification object:nil];
}

- (BOOL)closing { return _leaving || super.closing; }

// Keep the stock artwork and field visible until completely covered. In
// particular, a turntable should never reveal a dormant field behind it.
- (void)coverPlayer {
    if (_appeared && !_crop && !self.closing) [super coverPlayer];
}

- (SGRStyleReveal)fullReveal {
    return (SGRStyleReveal){self.view.bounds, 0, CGAffineTransformIdentity};
}

- (SGRStyleReveal)compactReveal {
    UIView *root = self.view;
    CGRect bounds = root.bounds;
    SGRPlayerLyricsOverlay *overlay = objc_getAssociatedObject(sg_host, &kOverlayKey);
    UIView *source = sg_open || sg_wide ? overlay.cover : SGRPlayerShowingCover();
    // Move the gallery as one sheet from the pressed album to its resting
    // position. The same crop runs in reverse when browsing is cancelled.
    if (self.browsingFromCover && self.source.window == root.window && [self.source isDescendantOfView:sg_host]) {
        UIView *anchor = source.window == root.window ? source : self.source;
        CGRect cover = [anchor convertRect:anchor.bounds toView:root];
        if (CGRectContainsRect(CGRectInset(bounds, -1, -1), cover) && MIN(cover.size.width, cover.size.height) > 36) {
            CGFloat zoom = MAX(cover.size.width / bounds.size.width, cover.size.height / bounds.size.height);
            return (SGRStyleReveal){cover, MAX(12, anchor.layer.cornerRadius), CGAffineTransformMake(zoom, 0, 0, zoom,
                CGRectGetMidX(cover) - CGRectGetMidX(bounds), CGRectGetMidY(cover) - CGRectGetMidY(bounds))};
        }
    }
    UIImageView *art = [self styleTransitionArtwork];
    if (source.window == root.window && art.window == root.window && art.image && !art.image.isSymbolImage &&
        geometryVisible(source, sg_host) && [source isDescendantOfView:sg_host]) {
        CGRect cover = [source convertRect:source.bounds toView:root];
        CGRect target = [art convertRect:art.bounds toView:root];
        // Hero artwork can expand out of the existing cover. Hardware faces,
        // rotated art and tiny thumbnails enter as a whole sheet instead.
        if (CGRectContainsRect(CGRectInset(bounds, -1, -1), cover) && MIN(cover.size.width, cover.size.height) > 36 &&
            target.size.width >= bounds.size.width * .61 && target.size.height >= bounds.size.width * .55 &&
            CGAffineTransformIsIdentity(art.superview.transform)) {
            CGFloat zoom = MAX(cover.size.width / target.size.width, cover.size.height / target.size.height);
            CGFloat x = CGRectGetMidX(cover) - CGRectGetMidX(bounds) - zoom * (CGRectGetMidX(target) - CGRectGetMidX(bounds));
            CGFloat y = CGRectGetMidY(cover) - CGRectGetMidY(bounds) - zoom * (CGRectGetMidY(target) - CGRectGetMidY(bounds));
            CGFloat radius = MAX(source.layer.cornerRadius, MIN(20, cover.size.width * .055));
            return (SGRStyleReveal){cover, radius, CGAffineTransformMake(zoom, 0, 0, zoom, x, y)};
        }
    }
    return stylePull([self fullReveal], CGPointMake(0, bounds.size.height * 1.13), bounds);
}

// Interruption samples the visible crop and content in the same coordinate
// space. A second pull can catch an unfinished spring without jumping.
- (SGRStyleReveal)currentReveal {
    if (!_crop) return [self fullReveal];
    CALayer *root = self.view.layer, *mask = _crop;
    if ([root animationForKey:@"style.reveal"]) {
        mask = mask.presentationLayer ?: mask;
        root = root.presentationLayer ?: root;
    }
    return (SGRStyleReveal){mask.frame, mask.cornerRadius, CATransform3DGetAffineTransform(root.sublayerTransform)};
}

- (void)applyReveal:(SGRStyleReveal)pose {
    if (!_crop) {
        _canvas = self.view.bounds.size;
        _crop = [CALayer layer];
        _crop.backgroundColor = UIColor.blackColor.CGColor;
        _crop.cornerCurve = kCACornerCurveContinuous;
        self.view.layer.mask = _crop;
    }
    _crop.frame = pose.frame;
    _crop.cornerRadius = pose.radius;
    self.view.layer.sublayerTransform = CATransform3DMakeAffineTransform(pose.content);
}

- (void)clearReveal {
    ++_generation;
    _dragging = NO;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.view.layer removeAnimationForKey:@"style.reveal"];
    self.view.layer.sublayerTransform = CATransform3DIdentity;
    if (self.view.layer.mask == _crop) self.view.layer.mask = nil;
    _crop = nil;
    [CATransaction commit];
}

- (void)finishReveal {
    if (_leaving) {
        [super closeAnimated:NO];
    } else {
        [self clearReveal];
        [self coverPlayer];
    }
}

- (void)interruptReveal {
    if (_crop) [self finishReveal];
}

- (void)animateFrom:(SGRStyleReveal)start to:(SGRStyleReveal)end duration:(NSTimeInterval)duration {
    if (!SGRStyleTransitionsEnabled() || !SGViewForegroundActive(self.view)) { [self finishReveal]; return; }
    duration = SGRTimingFor(SGRCurrentMotion(), duration, 0).duration;
    NSUInteger generation = ++_generation;
    __weak typeof(self) weakSelf = self;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:^{
        SGRStylePresentation *owner = weakSelf;
        if (owner && owner->_generation == generation) [owner finishReveal];
    }];
    [self applyReveal:end];
    CAMediaTimingFunction *curve = _leaving ? [CAMediaTimingFunction functionWithControlPoints:.28 :.05 :.23 :1]
                                           : [CAMediaTimingFunction functionWithControlPoints:.2 :.86 :.21 :1];
    void (^move)(CALayer *, NSString *, id) = ^(CALayer *layer, NSString *key, id value) {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:key];
        animation.fromValue = value;
        animation.duration = duration;
        animation.timingFunction = curve;
        [layer addAnimation:animation forKey:[key isEqual:@"sublayerTransform"] ? @"style.reveal" : key];
    };
    move(self.view.layer, @"sublayerTransform", [NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(start.content)]);
    move(_crop, @"position", [NSValue valueWithCGPoint:CGPointMake(CGRectGetMidX(start.frame), CGRectGetMidY(start.frame))]);
    move(_crop, @"bounds", [NSValue valueWithCGRect:(CGRect){CGPointZero, start.frame.size}]);
    move(_crop, @"cornerRadius", @(start.radius));
    [CATransaction commit];
}

- (void)viewIsAppearing:(BOOL)animated {
    [super viewIsAppearing:animated];
    if (_appeared || self.closing || !SGRStyleTransitionsEnabled()) return;
    // Install the crop before UIKit can show an unmasked first frame.
    [self.view layoutIfNeeded];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _origin = [self compactReveal];
    [self applyReveal:_origin];
    [CATransaction commit];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_appeared || self.closing) return;
    _appeared = YES;
    if (_crop) [self animateFrom:_origin to:[self fullReveal] duration:.43];
    else [self coverPlayer];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_crop && !CGSizeEqualToSize(_canvas, self.view.bounds.size)) [self interruptReveal];
}

- (void)viewDidDisappear:(BOOL)animated {
    [self clearReveal];
    _appeared = NO;
    [super viewDidDisappear:animated];
}

- (void)closeAnimated:(BOOL)animated {
    if (super.closing) return;
    if (!animated || !_appeared || !SGRStyleTransitionsEnabled()) {
        [super closeAnimated:NO];
        return;
    }
    if (_leaving) return;
    _leaving = YES;
    self.view.userInteractionEnabled = NO;
    SGRStyleReveal live = [self currentReveal];
    CGFloat remaining = CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(live.frame);
    SGRStyleReveal destination = _dragging ? stylePull(live, CGPointMake(0, remaining * 1.13), self.view.bounds) : [self compactReveal];
    [self stopRendering];
    [self animateFrom:live to:destination duration:_dragging ? .23 : .34];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (gesture != _pull) return YES;
    for (UIView *v = touch.view; v && v != self.view; v = v.superview) {
        if ([v isKindOfClass:UIControl.class] && [v viewWithTag:1701]) break;
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIScrollView.class]) return NO;
    }
    return _appeared && [self styleCanPullDown];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (gesture != _pull) return YES;
    CGPoint velocity = [_pull velocityInView:self.view];
    return velocity.y > fabs(velocity.x) * 1.15 && [self styleCanPullDown];
}

- (void)pullPlayer:(UIPanGestureRecognizer *)pan {
    if (self.closing) return;
    BOOL ended = pan.state == UIGestureRecognizerStateEnded;
    CGPoint delta = [pan translationInView:self.view];
    CGFloat h = self.view.bounds.size.height;
    CGFloat speed = [pan velocityInView:self.view].y;
    if (pan.state == UIGestureRecognizerStateBegan) {
        _origin = [self currentReveal];
        [self clearReveal];
        _dragging = YES;
        _followFinger = SGRStyleTransitionsEnabled();
        if (_followFinger) SGRPlayerSetStyleCover(nil);
    }
    if (!_dragging) return;
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        if (_followFinger) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [self applyReveal:stylePull(_origin, delta, self.view.bounds)];
            [CATransaction commit];
        }
        return;
    }
    if (ended && speed > -250 && delta.y > 8 && delta.y + MAX(0, speed) * .14 > MIN(160, h * .19)) {
        [self closeAnimated:YES];
        return;
    }
    _dragging = NO;
    if (_crop) [self animateFrom:[self currentReveal] to:[self fullReveal] duration:.32];
    else [self coverPlayer];
}
@end
