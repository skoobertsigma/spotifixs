#import "PageZoom.h"
#import "Core/SGCore.h"
#import "Core/SGMotion.h"
#import "Redesigned/Kit/SGRField.h"

@interface UIViewController (SGRPageZoomPage)
- (NSURL *)URI;
@end

// Also compile with SDKs predating the full-width back gesture.
@interface UINavigationController (SGRPageZoomGestures)
- (UIGestureRecognizer *)interactiveContentPopGestureRecognizer;
@end

@interface SGRPageZoomSource : NSObject
@property (nonatomic, weak) UIImageView *artwork;
@property (nonatomic, weak) UIImage *image;
@property (nonatomic, weak) UIView *cell;
@property (nonatomic, strong) id generation;
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic) BOOL album;
@property (nonatomic) CFTimeInterval capturedAt;
- (UIView *)visibleArtwork;
@end

static char reuseKey;
static char sourceKey;
static char proxyKey;
static char activeAnimatorKey;
static char chromeKey;
static NSMapTable<UIView *, UIBarButtonItem *> *barItems;
static SGRPageZoomSource *pending;
static const CGFloat pageZoomBackgroundDimmingAlpha = 0.17;
static const NSTimeInterval pageZoomReadinessIntervalSeconds = 1.0 / 30.0;

@interface SGRPageZoomChrome : NSObject
@property (nonatomic, strong) UIView *view;
@property (nonatomic) CGFloat alpha;
@property (nonatomic) BOOL revealing;
@end
@implementation SGRPageZoomChrome
@end

// A moving fade at the bottom of the jacket lets the native title emerge
// as the card gets taller. At thumbnail size the fade sits outside the crop.
@interface SGRPageZoomEdge : UIView
@end
@implementation SGRPageZoomEdge
+ (Class)layerClass { return CAGradientLayer.class; }
@end

void SGRPageZoomRecordBarButton(UIView *button, UIBarButtonItem *item) {
    if (!barItems) barItems = [NSMapTable weakToWeakObjectsMapTable];
    [barItems setObject:item forKey:button];
}

CGFloat SGRPageZoomChromeAlpha(UIView *chrome, CGFloat alpha) {
    SGRPageZoomChrome *state = objc_getAssociatedObject(chrome, &chromeKey);
    return state && !state.revealing ? 0 : alpha;
}

// These are destination content, not the navigation bar or PageLoader.LoadingView.
static SGRArtworkField *albumField(UIView *view) {
    if ([view respondsToSelector:@selector(sgr_readyForPageZoom)]) return (SGRArtworkField *)view;
    for (UIView *child in view.subviews) {
        SGRArtworkField *field = albumField(child);
        if (field) return field;
    }
    return nil;
}

static BOOL pageContentLaidOut(UIView *view) {
    if (view.hidden || CGRectIsEmpty(view.bounds)) return NO;
    if ([view isKindOfClass:UICollectionView.class]) {
        UICollectionView *list = (UICollectionView *)view;
        if (list.visibleCells.count) return YES;
    }
    if ([NSStringFromClass(view.class) isEqualToString:@"_TtCO19LegacyUI_ECMCoreKit5Views10HeaderView"]) return YES;
    for (UIView *child in view.subviews) if (pageContentLaidOut(child)) return YES;
    return NO;
}

static CGFloat artworkCornerRadius(UIView *artwork) {
    CGFloat radius = artwork.layer.cornerRadius;
    for (UIView *view = artwork.superview; view; view = view.superview) {
        CGRect rect = [artwork convertRect:artwork.bounds toView:view];
        if (!CGRectEqualToRect(rect, view.bounds)) break;
        if (view.clipsToBounds) radius = MAX(radius, view.layer.cornerRadius);
    }
    return radius;
}

@implementation SGRPageZoomSource
- (UIView *)visibleArtwork {
    UIImageView *artwork = self.artwork;
    UIWindow *window = artwork.window;
    if (!window || !self.image || artwork.image != self.image) return nil;
    if (self.generation && (!self.cell || objc_getAssociatedObject(self.cell, &reuseKey) != self.generation)) return nil;
    CGRect visible = [artwork convertRect:artwork.bounds toView:window];
    for (UIView *view = artwork; view; view = view.superview) {
        if (view.hidden || view.alpha < 0.01) return nil;
        if (view.clipsToBounds) visible = CGRectIntersection(visible, [view convertRect:view.bounds toView:window]);
    }
    return CGRectIsEmpty(CGRectIntersection(visible, window.bounds)) ? nil : artwork;
}
@end

@interface SGRPageZoomAnimator : NSObject <UIViewControllerAnimatedTransitioning>
@property (nonatomic, strong) SGRPageZoomSource *source;
@property (nonatomic) BOOL pushing;
@property (nonatomic, strong) CADisplayLink *readinessLink;
@property (nonatomic) CFTimeInterval startedAtSeconds;
@property (nonatomic) CFTimeInterval lastInspectionAtSeconds;
@property (nonatomic, weak) UINavigationController *navigation;
@property (nonatomic, strong) UINavigationItem *destinationItem;
@property (nonatomic, strong) UIBarButtonItem *backItem;
@property (nonatomic, strong) NSMutableArray<SGRPageZoomChrome *> *chrome;
@property (nonatomic) BOOL revealing;
@property (nonatomic, strong) UIImageView *snapshot;
@property (nonatomic) NSTimeInterval duration;
@property (nonatomic, strong) UIView *page;
@property (nonatomic) BOOL springFinished;
@property (nonatomic) BOOL revealFinished;
@property (nonatomic, copy) void (^completion)(void);
- (void)captureChrome:(UIView *)view;
@end

void SGRPageZoomLayoutChrome(UIView *chrome) {
    for (UIResponder *responder = chrome; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UINavigationController.class]) continue;
        SGRPageZoomAnimator *animator = objc_getAssociatedObject(responder, &activeAnimatorKey);
        [animator captureChrome:chrome];
        break;
    }
}

static BOOL ownedBarItems(UIView *view, UINavigationItem *destination, UIBarButtonItem *back, BOOL *found) {
    for (UIBarButtonItem *custom in destination.leftBarButtonItems)
        if (custom.customView == view) *found = YES;
    for (UIBarButtonItem *custom in destination.rightBarButtonItems)
        if (custom.customView == view) *found = YES;
    UIBarButtonItem *item = [barItems objectForKey:view];
    if (item) {
        if (item != back && ![destination.leftBarButtonItems containsObject:item] &&
            ![destination.rightBarButtonItems containsObject:item]) return NO;
        *found = YES;
    }
    for (UIView *child in view.subviews)
        if (!ownedBarItems(child, destination, back, found)) return NO;
    return YES;
}

@implementation SGRPageZoomAnimator
- (void)captureChrome:(UIView *)view {
    if (!view || self.revealing || !self.chrome || objc_getAssociatedObject(view, &chromeKey)) return;
    if (view != self.destinationItem.titleView) {
        NSString *name = NSStringFromClass(view.class);
        if (![name isEqualToString:@"_UINavigationBarPlatterView"] && ![name isEqualToString:@"UIKit.NavigationBarPlatterContainer"]) return;
        BOOL found = NO;
        if (!ownedBarItems(view, self.destinationItem, self.backItem, &found) || !found) return;
    }
    SGRPageZoomChrome *state = [SGRPageZoomChrome new];
    state.view = view;
    state.alpha = view.alpha;
    [self.chrome addObject:state];
    objc_setAssociatedObject(view, &chromeKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.alpha = 0;
}
- (void)captureChromeIn:(UIView *)view {
    [self captureChrome:view];
    for (UIView *child in view.subviews) [self captureChromeIn:child];
}
- (void)restoreChrome {
    objc_setAssociatedObject(self.navigation, &activeAnimatorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (SGRPageZoomChrome *state in self.chrome) {
        objc_setAssociatedObject(state.view, &chromeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state.view.alpha = state.alpha;
    }
    self.chrome = nil;
}
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    return self.duration;
}
- (void)finishIfReady {
    if (!self.springFinished || !self.revealFinished || !self.completion) return;
    [self.readinessLink invalidate];
    self.readinessLink = nil;
    [self restoreChrome];
    void (^completion)(void) = self.completion;
    self.completion = nil;
    completion();
    self.page = nil;
    self.snapshot = nil;
}
- (void)checkContent:(CADisplayLink *)link {
    CFTimeInterval now = CACurrentMediaTime();
    NSTimeInterval elapsed = now - self.startedAtSeconds;
    // The page is already growing. Keep the tapped image through the initial lift,
    // then let the live artwork take over before the corners finish unrolling.
    BOOL waiting = elapsed < self.duration * 0.55;
    if (waiting && (elapsed < self.duration * 0.18 ||
                    now - self.lastInspectionAtSeconds < pageZoomReadinessIntervalSeconds)) return;
    self.lastInspectionAtSeconds = now;
    SGRArtworkField *field = self.source.album ? albumField(self.page) : nil;
    [self captureChromeIn:self.navigation.navigationBar];
    if (waiting && !(self.source.album ? field.sgr_readyForPageZoom : pageContentLaidOut(self.page))) return;
    [self.readinessLink invalidate];
    self.readinessLink = nil;
    [field sgr_revealImmediately];
    self.revealing = YES;
    for (SGRPageZoomChrome *state in self.chrome) state.revealing = YES;
    NSTimeInterval fade = MAX(0, MIN(self.duration * 0.38, self.duration - elapsed));
    [UIView animateWithDuration:fade delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.snapshot.alpha = 0;
        for (SGRPageZoomChrome *state in self.chrome) state.view.alpha = state.alpha;
    } completion:^(BOOL finished) {
        self.revealFinished = YES;
        [self finishIfReady];
    }];
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *container = context.containerView;
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    UIView *fromView = [context viewForKey:UITransitionContextFromViewKey];
    UIView *toView = [context viewForKey:UITransitionContextToViewKey];
    toView.frame = [context finalFrameForViewController:to];
    if (self.pushing) [container addSubview:toView];
    else [container insertSubview:toView belowSubview:fromView];
    [toView layoutIfNeeded];

    UIView *page = self.pushing ? toView : fromView;
    CGRect pageFrame = page.frame;
    UIView *artwork = self.source.visibleArtwork;
    CGRect sourceFrame = artwork ? [artwork convertRect:artwork.bounds toView:container] : CGRectZero;
    BOOL zoom = !CGRectIsEmpty(sourceFrame) && !CGRectIsEmpty(pageFrame) &&
                CGAffineTransformIsIdentity(page.transform) && SGEffectiveMotion() != SGRMotionReduced;
    self.startedAtSeconds = CACurrentMediaTime();
    // A clipping carrier handles Encore's CATransformLayer root. Keep the page at its
    // final layout size throughout so rows never reflow or change their scroll position.
    UIView *carrier = [[UIView alloc] initWithFrame:pageFrame];
    carrier.clipsToBounds = YES;
    carrier.layer.cornerCurve = kCACornerCurveContinuous;
    [container addSubview:carrier];
    UIViewAutoresizing pageAutoresizing = page.autoresizingMask;
    CGAffineTransform originalTransform = page.transform;
    page.autoresizingMask = UIViewAutoresizingNone;
    [carrier addSubview:page];
    page.center = CGPointMake(CGRectGetMidX(carrier.bounds), CGRectGetMidY(carrier.bounds));

    UIView *shade = [[UIView alloc] initWithFrame:container.bounds];
    shade.backgroundColor = UIColor.blackColor;
    shade.userInteractionEnabled = NO;
    shade.accessibilityElementsHidden = YES;
    [container insertSubview:shade belowSubview:carrier];
    shade.alpha = self.pushing ? 0 : pageZoomBackgroundDimmingAlpha;

    self.revealFinished = YES;
    self.completion = ^{
        BOOL completed = !context.transitionWasCancelled;
        page.transform = originalTransform;
        [container insertSubview:page aboveSubview:carrier];
        page.center = CGPointMake(CGRectGetMidX(pageFrame), CGRectGetMidY(pageFrame));
        page.autoresizingMask = pageAutoresizing;
        [carrier removeFromSuperview];
        [shade removeFromSuperview];
        if (!completed) [toView removeFromSuperview];
        [context completeTransition:completed];
    };

    if (!zoom) {
        // The source may have scrolled away, been reused or disappeared during the visit.
        carrier.alpha = self.pushing ? 0 : 1;
        [UIView animateWithDuration:0.16 animations:^{
            carrier.alpha = self.pushing ? 1 : 0;
            shade.alpha = 0;
        } completion:^(BOOL finished) {
            self.springFinished = YES;
            [self finishIfReady];
        }];
        return;
    }

    self.snapshot = [[UIImageView alloc] initWithImage:self.source.artwork.image];
    self.snapshot.contentMode = UIViewContentModeScaleAspectFill;
    self.snapshot.clipsToBounds = YES;
    self.snapshot.accessibilityElementsHidden = YES;
    self.snapshot.userInteractionEnabled = NO;
    SGRPageZoomEdge *edge = [SGRPageZoomEdge new];
    CAGradientLayer *gradient = (CAGradientLayer *)edge.layer;
    gradient.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
    gradient.startPoint = CGPointMake(0.5, 0.68);
    gradient.endPoint = CGPointMake(0.5, 1);
    self.snapshot.maskView = edge;
    [carrier addSubview:self.snapshot];

    // The live page scales uniformly from the top of the cover in both directions.
    // Only the clipping window changes aspect ratio. Never crop a square into a tall
    // full-screen poster on the way back.
    CGFloat width = CGRectGetWidth(pageFrame);
    CGFloat scale = MAX(CGRectGetWidth(sourceFrame) / width,
                        CGRectGetHeight(sourceFrame) / CGRectGetHeight(pageFrame));
    CGFloat radius = artworkCornerRadius(artwork);
    void (^setCompact)(BOOL) = ^(BOOL compact) {
        carrier.frame = compact ? sourceFrame : pageFrame;
        page.transform = compact ? CGAffineTransformMakeScale(scale, scale) : CGAffineTransformIdentity;
        page.center = CGPointMake(CGRectGetMidX(carrier.bounds), CGRectGetHeight(pageFrame) * (compact ? scale : 1) / 2);
        self.snapshot.frame = compact ? carrier.bounds : CGRectMake(0, 0, width, width);
        CGRect mask = self.snapshot.bounds;
        if (compact) mask.size.height /= gradient.startPoint.y;
        edge.frame = mask;
    };
    setCompact(self.pushing);
    if (self.pushing) {
        self.page = page;
        self.navigation = to.navigationController;
        self.destinationItem = to.navigationItem;
        self.backItem = [context viewControllerForKey:UITransitionContextFromViewControllerKey].navigationItem.backBarButtonItem;
        self.chrome = [NSMutableArray array];
        objc_setAssociatedObject(self.navigation, &activeAnimatorKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self captureChrome:self.destinationItem.titleView];
        [self captureChromeIn:self.navigation.navigationBar];
        self.revealFinished = NO;
        self.readinessLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(checkContent:)];
        [self.readinessLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    } else {
        // Keep the live list visible until the closing crop reaches the jacket.
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0;
        fade.toValue = @1;
        fade.beginTime = [self.snapshot.layer convertTime:self.startedAtSeconds fromLayer:nil] + self.duration * 0.32;
        fade.duration = self.duration * 0.33;
        fade.fillMode = kCAFillModeBackwards;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.snapshot.layer addAnimation:fade forKey:@"opacity"];
    }

    // Let the expanding surface keep rounded shoulders until it meets the screen.
    NSNumber *small = @(radius), *lifted = @(MIN(32, width * 0.075));
    CAKeyframeAnimation *corners = [CAKeyframeAnimation animationWithKeyPath:@"cornerRadius"];
    corners.values = self.pushing ? @[small, lifted, @0] : @[@0, lifted, small];
    corners.keyTimes = @[@0, @0.23, @1];
    corners.calculationMode = kCAAnimationCubic;
    corners.duration = self.duration;
    carrier.layer.cornerRadius = self.pushing ? 0 : radius;
    [carrier.layer addAnimation:corners forKey:@"sgr.pageCorners"];
    [UIView animateWithDuration:self.duration delay:0 usingSpringWithDamping:0.97 initialSpringVelocity:0
        options:UIViewAnimationOptionCurveEaseInOut animations:^{
            setCompact(!self.pushing);
            shade.alpha = self.pushing ? pageZoomBackgroundDimmingAlpha : 0;
        } completion:^(BOOL finished) {
            self.springFinished = YES;
            [self finishIfReady];
        }];
}
@end

@interface SGRPageZoomDelegateProxy : NSProxy <UINavigationControllerDelegate>
@property (nonatomic, weak) id<UINavigationControllerDelegate> original;
@end

static BOOL draggingBack(UIGestureRecognizer *gesture) {
    return gesture.state == UIGestureRecognizerStateBegan || gesture.state == UIGestureRecognizerStateChanged;
}

static BOOL interactiveBack(UINavigationController *navigation) {
    if (draggingBack(navigation.interactivePopGestureRecognizer) || navigation.transitionCoordinator.isInteractive) return YES;
    if (@available(iOS 26.0, *)) return draggingBack([navigation interactiveContentPopGestureRecognizer]);
    return NO;
}

@implementation SGRPageZoomDelegateProxy
- (BOOL)respondsToSelector:(SEL)selector {
    return selector == @selector(navigationController:animationControllerForOperation:fromViewController:toViewController:) ||
           [self.original respondsToSelector:selector];
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    return [(NSObject *)self.original methodSignatureForSelector:selector];
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [invocation invokeWithTarget:self.original];
}
- (id<UIViewControllerAnimatedTransitioning>)navigationController:(UINavigationController *)navigation
        animationControllerForOperation:(UINavigationControllerOperation)operation
        fromViewController:(UIViewController *)from toViewController:(UIViewController *)to {
    SGRPageZoomSource *source = objc_getAssociatedObject(operation == UINavigationControllerOperationPush ? to : from, &sourceKey);
    BOOL pushing = operation == UINavigationControllerOperationPush && source.page == from;
    BOOL returning = operation == UINavigationControllerOperationPop && source.page == to;
    BOOL eligible = source && source.navigation == navigation && (pushing || returning) &&
                    SGEnabled(SGRKeyPageZoom) && UIView.areAnimationsEnabled && !(returning && interactiveBack(navigation));
    SGRMotionMode motion = eligible ? SGEffectiveMotion() : SGRMotionReduced;
    if (motion != SGRMotionReduced) {
        SGRPageZoomAnimator *animator = [SGRPageZoomAnimator new];
        animator.source = source;
        animator.pushing = pushing;
        animator.duration = (pushing ? 0.425 : 0.335) * (motion == SGRMotionSnappy ? 0.76 : 1);
        return animator;
    }
    if ([self.original respondsToSelector:_cmd])
        return [self.original navigationController:navigation animationControllerForOperation:operation fromViewController:from toViewController:to];
    return nil;
}
@end

id<UINavigationControllerDelegate> SGRPageZoomDelegate(UINavigationController *navigation, id<UINavigationControllerDelegate> delegate) {
    SGRPageZoomDelegateProxy *proxy = objc_getAssociatedObject(navigation, &proxyKey);
    if (!proxy || delegate == (id)proxy) return delegate;
    proxy.original = delegate;
    return (id)proxy;
}

static BOOL artworkHolder(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    return [identifier isEqualToString:SGRPageZoomArtworkID] ||
           [identifier isEqualToString:@"Encore.ImageView"] ||
           [identifier isEqualToString:@"Artwork.Row.Library"] ||
           [identifier isEqualToString:@"Components.UI.CardLibrary.Artwork"];
}

// Use the rendered cover on Home, skipping Spotify's concealed loading view and action glyphs.
static UIImageView *artworkIn(UIView *view, BOOL insideHolder) {
    if (view.hidden || view.alpha < 0.01) return nil;
    insideHolder |= artworkHolder(view);
    if (insideHolder && [view isKindOfClass:UIImageView.class]) {
        UIImageView *image = (UIImageView *)view;
        if (image.image && !image.image.isSymbolImage && MIN(CGRectGetWidth(view.bounds), CGRectGetHeight(view.bounds)) >= 20)
            return image;
    }
    for (UIView *child in view.subviews) {
        UIImageView *image = artworkIn(child, insideHolder);
        if (image) return image;
    }
    return nil;
}

void SGRPageZoomCapture(UIView *sender) {
    pending = nil;
    if (!sender.window || !SGEnabled(SGRKeyPageZoom)) return;
    UIView *container = sender;
    while (container && ![container isKindOfClass:UIControl.class] &&
           ![container isKindOfClass:UICollectionViewCell.class] &&
           ![container isKindOfClass:UITableViewCell.class]) container = container.superview;
    if (!container) return;
    UIImageView *image = artworkIn(container, NO);
    if (!image || SGEffectiveMotion() == SGRMotionReduced) return;
    SGRPageZoomSource *source = [SGRPageZoomSource new];
    source.capturedAt = CACurrentMediaTime();
    source.artwork = image;
    source.image = image.image;
    for (UIView *view = image; view; view = view.superview) {
        if ([view isKindOfClass:UICollectionViewCell.class] || [view isKindOfClass:UITableViewCell.class]) {
            source.cell = view;
            // Multiple targets can report the same activation. Only reuse should
            // invalidate a previously recorded destination's way back to this cell.
            source.generation = objc_getAssociatedObject(view, &reuseKey);
            if (!source.generation) {
                source.generation = [NSObject new];
                objc_setAssociatedObject(view, &reuseKey, source.generation, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            break;
        }
    }
    for (UIResponder *responder = sender; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class]) continue;
        UINavigationController *nav = ((UIViewController *)responder).navigationController;
        if (!nav) continue;
        source.navigation = nav;
        source.page = nav.topViewController;
        break;
    }
    if (source.navigation && source.visibleArtwork) pending = source;
}

void SGRPageZoomReuse(UIView *cell) {
    if (objc_getAssociatedObject(cell, &reuseKey)) objc_setAssociatedObject(cell, &reuseKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGRPageZoomPrepare(UINavigationController *navigation, UIViewController *page, BOOL animated) {
    SGRPageZoomSource *source = pending;
    pending = nil;
    // A retained page can next open via a link with no associated artwork.
    if (objc_getAssociatedObject(page, &sourceKey))
        objc_setAssociatedObject(page, &sourceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!animated || !source || CACurrentMediaTime() - source.capturedAt > 0.85 || !SGEnabled(SGRKeyPageZoom) ||
        SGEffectiveMotion() == SGRMotionReduced || !UIView.areAnimationsEnabled ||
        source.navigation != navigation || source.page != navigation.topViewController ||
        !source.visibleArtwork || ![page respondsToSelector:@selector(URI)]) return;
    // IdentifiedPageHostingViewController has its URI before the push; spt_pageURI is still nil then.
    NSURL *uri = [page URI];
    if (![uri isKindOfClass:NSURL.class]) return;
    NSString *value = uri.absoluteString;
    source.album = [value hasPrefix:@"spotify:album:"];
    if (!source.album && ![value hasPrefix:@"spotify:playlist:"]) return;
    if (@available(iOS 26.0, *)) {
        objc_setAssociatedObject(page, &sourceKey, source, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRPageZoomDelegateProxy *proxy = objc_getAssociatedObject(navigation, &proxyKey);
        if (!proxy) {
            proxy = [SGRPageZoomDelegateProxy alloc];
            proxy.original = navigation.delegate;
            objc_setAssociatedObject(navigation, &proxyKey, proxy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            navigation.delegate = (id)proxy;
        }
    }
}
