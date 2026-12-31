#import <UIKit/UIKit.h>
#import "Redesigned/Player/PlayerCoverCD.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "../harness-fail.h"

// PlayerCoverCD consults the shared motion preference before starting playback.
BOOL SGRReduceMotion(void) { return UIAccessibilityIsReduceMotionEnabled(); }

@interface SGRMorphAttachment : UIView
@property(nonatomic,copy) dispatch_block_t retired;
@end
@interface CoverOwner : UIView
@property(nonatomic,readonly) UIColor *fieldColor;
- (void)claim:(id)owner active:(BOOL)active;
@end
@implementation CoverOwner
- (void)claim:(id)owner active:(BOOL)active {}
@end
static CoverOwner *cityField;
static CALayer *city;
static CALayer *SGRPlayerMorphBackdrop(UIView *container, CGFloat *feather) {
    if (!cityField) return nil;
    city = [CALayer layer];
    city.bounds = (CGRect){CGPointZero,container.bounds.size};
    return city;
}
static UIImageView *sleeve;
static NSString *const SGCurrentArtworkDidChange = @"harness.art";
static CGFloat SGRPlayerCoverRadius(CGFloat side, BOOL thumbnail) { return 12 * .73; }
static CGRect SGRPlayerCoverFrameIn(UIView *host) { return [host convertRect:sleeve.bounds fromView:sleeve]; }
static CGRect SGRPlayerOpeningCoverIn(UIView *host) { return CGRectNull; }
static UIView *header;
static UIView *SGRPlayerOpeningHeaderIn(UIView *host) { return header; }
static UIView *metadata;
static UIView *SGRPlayerTrackMetadata(void) { return metadata; }
static CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) {
    *radius = 25;
    return CGRectMake(12, 720, 369, 58);
}
static CGRect SGRNowPlayingArtworkFrameIn(UIView *host, CGFloat *radius) {
    *radius = 6;
    return CGRectMake(24, 728, 42, 42);
}
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
#define SGRPlayerCoverCDFrameIn(host, phase) CGRectNull
#define SGRPlayerCoverHidden() NO
#define SGRFocus() NO
#define SGRPlayerSetCoverHidden(hiddenValue) sleeve.hidden = (hiddenValue)
static UIImage *currentArtwork;
static UIView *barCard;
static __weak UIImageView *landed;
static void SGRPlayerLandOpeningCover(UIView *host) {
    UIImageView *picture = [[UIImageView alloc] initWithImage:currentArtwork];
    picture.frame = sleeve.frame;
    [host addSubview:picture];
    landed = picture;
}
static UIView *SGRNowPlayingCardSource(UIView **glass) {
    *glass = barCard;
    return barCard;
}
#define SGCurrentArtwork() currentArtwork
#define SGRPlayerBackdropShowing() YES
#define SGRPlayerField() cityField
#define SGRInlineGlassSource(shift) nil
#define SGRCopyBarGlass(glass) [UIView new]
#define SGRExtraCovers() ((CoverOwner *)nil)
#define SGRSyncCompactStandIns(transition, bar, glass)
#define SGBelowiOS26() NO
#define SGRRetireBarStandIn(view) ((void)0)
#define SGRRestoreInlineGlass() ((void)0)
#define SGShapeGlass(view, radius, dark)
#define SGLog(...) ((void)0)
static __weak UIView *expectedOverlay;
static __weak id retiredMorph;
static NSUInteger retirements;
void SGRPlayerFieldMorphChanged(id morph, BOOL active) {
    HARNESS_CHECK(!active && sleeve.superview == expectedOverlay && !expectedOverlay.layer.mask &&
                  CATransform3DIsIdentity(expectedOverlay.layer.sublayerTransform));
    retiredMorph = morph;
    retirements++;
}
#include "morph.inc"
#include "dismiss.inc"

@protocol DismissActions
@property(nonatomic) BOOL atTop;
@property(nonatomic, readonly) UIGestureRecognizerState received;
- (void)handleDismissPan:(UIPanGestureRecognizer *)pan;
- (void)scrollPanAction:(UIPanGestureRecognizer *)pan;
@end

@interface MorphContainer : UIView
@end
@implementation MorphContainer
- (UITraitCollection *)traitCollection {
    return [UITraitCollection traitCollectionWithDisplayScale:3];
}
@end

@interface DismissFixture : UIPanGestureRecognizer
@property(nonatomic) CGFloat distance, speed;
@property(nonatomic) UIGestureRecognizerState phase;
@end
@implementation DismissFixture
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(0, self.distance); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(0, self.speed); }
@end

int main(void) { @autoreleasepool { @try {
    UIView *container = [[MorphContainer alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    UIView *overlay = [[UIView alloc] initWithFrame:container.bounds];
    [container addSubview:overlay];
    expectedOverlay = overlay;
    DismissFixture *pan = [DismissFixture new];
    [overlay addGestureRecognizer:pan];
    installCompactDismiss();
    id<DismissActions> coordinator = [NSClassFromString(@"MainUI_TabBarUIImpl.CompactGestureCoordinator") new];
    pan.phase = UIGestureRecognizerStateEnded;
    pan.distance = 45;
    [coordinator handleDismissPan:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateCancelled && pan.state == UIGestureRecognizerStateEnded);
    pan.speed = 900;
    [coordinator handleDismissPan:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateEnded);
    pan.distance = 120;
    pan.speed = 0;
    [coordinator handleDismissPan:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateEnded);
    UIGestureRecognizerState (^scroll)(CGFloat, CGFloat, CGFloat) = ^(CGFloat before, CGFloat travel, CGFloat speed) {
        pan.phase = UIGestureRecognizerStateBegan;
        pan.distance = 0;
        coordinator.atTop = NO;
        [coordinator scrollPanAction:pan];
        pan.phase = UIGestureRecognizerStateChanged;
        pan.speed = 100;
        pan.distance = before;
        [coordinator scrollPanAction:pan];
        coordinator.atTop = YES;
        [coordinator scrollPanAction:pan];
        pan.distance += travel;
        [coordinator scrollPanAction:pan];
        pan.phase = UIGestureRecognizerStateEnded;
        pan.speed = speed;
        [coordinator scrollPanAction:pan];
        return coordinator.received;
    };
    HARNESS_CHECK(scroll(0, 45, 0) == UIGestureRecognizerStateCancelled);
    HARNESS_CHECK(scroll(125, 45, 0) == UIGestureRecognizerStateCancelled);
    HARNESS_CHECK(scroll(125, 110, 0) == UIGestureRecognizerStateEnded);
    HARNESS_CHECK(scroll(125, 45, 600) == UIGestureRecognizerStateEnded);
    pan.phase = UIGestureRecognizerStateChanged;
    pan.distance = -45;
    pan.speed = -100;
    [coordinator scrollPanAction:pan];
    pan.phase = UIGestureRecognizerStateEnded;
    [coordinator scrollPanAction:pan];
    HARNESS_CHECK(coordinator.received == UIGestureRecognizerStateEnded);
    sleeve = [[UIImageView alloc] initWithFrame:CGRectMake(24, 150, 345, 345)];
    sleeve.image = [UIImage systemImageNamed:@"music.note"];
    currentArtwork = sleeve.image;
    sleeve.layer.cornerRadius = 12;
    sleeve.transform = CGAffineTransformMakeScale(0.73, 0.73);
    [overlay addSubview:sleeve];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(24, 550, 260, 24)];
    title.text = @"A long track title that is wider than its available space";
    [overlay addSubview:title];
    cityField = [[CoverOwner alloc] initWithFrame:overlay.bounds];
    [overlay insertSubview:cityField atIndex:0];
    SGRMorphRoute *route = [SGRMorphRoute new];
    route.closing = route.drag = route.live = YES;
    SGRPlayerMorph *morph = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:nil route:route];
    [morph apply:0.45 presentation:nil];
    HARNESS_CHECK(city.superlayer == cityField.layer && city.mask.bounds.size.height > 500);
    CGFloat closeHeight = city.mask.bounds.size.height;
    CGRect closeFrame = city.frame;
    [morph apply:.8 presentation:nil];
    HARNESS_CHECK(fabs(city.mask.bounds.size.height - (720 + 852 * .32) * .2) < .001);
    [morph apply:.45 presentation:nil];
    HARNESS_CHECK(city.mask.bounds.size.height == closeHeight && CGRectEqualToRect(city.frame, closeFrame));
    UIView *flyer = container.subviews.lastObject;
    HARNESS_CHECK(sleeve.hidden && flyer.frame.size.width < 200);
    currentArtwork = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
    [morph apply:0.6 presentation:nil];
    HARNESS_CHECK(!sleeve.hidden && !((UIImageView *)flyer).image);
    currentArtwork = [UIImage systemImageNamed:@"star.fill"];
    [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
    [morph apply:1 presentation:nil];
    HARNESS_CHECK(sleeve.hidden && ((UIImageView *)flyer).image == currentArtwork);
    CGRect frame = flyer.frame;
    CGPoint leading = [title convertPoint:CGPointZero toView:container];
    HARNESS_CHECK(fabs(flyer.layer.cornerRadius - 8.76) < 0.001 && flyer.alpha == 1 && !flyer.hidden);
    [morph finish];
    [morph finish];
    HARNESS_CHECK(retiredMorph == morph && retirements == 1);
    HARNESS_CHECK(!city.superlayer && !city.animationKeys.count && cityField.superview == overlay);
    [cityField removeFromSuperview];
    cityField = nil;
    HARNESS_CHECK(!sleeve.hidden && sleeve.superview == overlay && !flyer.superview);
    CGRect restored = SGRPlayerCoverFrameIn(container);
    CGFloat pixels = container.traitCollection.displayScale;
    CGAffineTransform raster = CGAffineTransformMakeScale(pixels, pixels);
    CGRect expected = CGRectMake(211, 589, 757, 757);
    HARNESS_CHECK(CGRectEqualToRect(CGRectIntegral(CGRectApplyAffineTransform(frame, raster)), expected));
    HARNESS_CHECK(CGRectEqualToRect(CGRectIntegral(CGRectApplyAffineTransform(restored, raster)), expected));
    HARNESS_CHECK(CGPointEqualToPoint(leading, CGPointMake(24, 550)) &&
                  CGPointEqualToPoint(leading, [title convertPoint:CGPointZero toView:container]));
    puts("PASS paused live dismiss cancellation: matching sleeve, corners and long-title origin");

    barCard = [[UIView alloc] initWithFrame:CGRectMake(12, 720, 369, 58)];
    barCard.traitOverrides.displayScale = 3;
    [container insertSubview:barCard belowSubview:overlay];
    header = [[UIView alloc] initWithFrame:CGRectMake(0, 56, 393, 44)];
    header.alpha = .75;
    [overlay addSubview:header];
    UIView *controls = [[UIView alloc] initWithFrame:CGRectMake(0, 550, 393, 240)];
    controls.accessibilityIdentifier = @"npv.bottomStackView";
    controls.alpha = .85;
    [overlay addSubview:controls];
    [controls addSubview:title];
    title.frame = CGRectMake(24, 0, 260, 24);
    metadata = title;
    UIImage *placeholder = sleeve.image;
    UIImage *replacement = currentArtwork;
    NSArray *resting = container.subviews;
    NSArray *native = overlay.subviews;
    void (^open)(BOOL, BOOL) = ^(BOOL deliver, BOOL cancel) {
        currentArtwork = nil;
        SGRMorphRoute *opening = [SGRMorphRoute new];
        opening.opening = YES;
        SGRPlayerMorph *flight = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:nil route:opening];
        [flight apply:.25 presentation:nil];
        CAGradientLayer *edge = (id)controls.layer.mask;
        HARNESS_CHECK([edge isKindOfClass:CAGradientLayer.class] && CGRectGetMaxY(edge.frame) <= 0);
        HARNESS_CHECK(fabs(controls.alpha - .85) < .001);
        UIView *shade = container.subviews[[container.subviews indexOfObject:barCard] + 1];
        HARNESS_CHECK(!shade.userInteractionEnabled && fabs(shade.alpha - .25 * kListShade) < .001);
        if (!deliver) {
            CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position"];
            move.duration = .4;
            move.fromValue = [NSValue valueWithCGPoint:CGPointMake(196.5, 1146)];
            move.toValue = [NSValue valueWithCGPoint:overlay.layer.position];
            [overlay.layer addAnimation:move forKey:@"harness.position"];
            [flight primeOpeningAnimations:nil];
            HARNESS_CHECK([edge animationForKey:@"sgr.morph.position"] && [shade.layer animationForKey:@"sgr.morph.opacity"]);
            [flight clearOpeningAnimations];
            [overlay.layer removeAnimationForKey:@"harness.position"];
            HARNESS_CHECK(!edge.animationKeys.count && !shade.layer.animationKeys.count);
        }
        UIImageView *art = (id)container.subviews.lastObject;
        UIView *thumbnail = nil;
        for (UIView *view in container.subviews)
            if (CGRectEqualToRect(view.frame, barCard.frame) && view != barCard) thumbnail = view.subviews.lastObject;
        HARNESS_CHECK(thumbnail && !thumbnail.hidden && !sleeve.hidden && sleeve.image == placeholder);
        HARNESS_CHECK(![flight fliesSleeve] && !art.image && !header.layer.mask);
        if (deliver) {
            currentArtwork = replacement;
            [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
            [flight apply:.75 presentation:nil];
            HARNESS_CHECK([flight fliesSleeve] && sleeve.hidden && thumbnail.hidden);
            HARNESS_CHECK(art.image == replacement && !art.hidden && art.alpha == 1 && art.bounds.size.width > 42);
            CGRect early = header.layer.mask.frame;
            CGRect partial = edge.frame;
            HARNESS_CHECK(CGRectGetMaxY(partial) > 0 && CGRectGetMaxY(partial) < controls.bounds.size.height);
            HARNESS_CHECK(header.layer.mask && CGRectGetMaxY(early) <= .001 && header.alpha == .75);
            [flight apply:.85 presentation:nil];
            HARNESS_CHECK(CGRectGetMaxY(edge.frame) > CGRectGetMaxY(partial));
            HARNESS_CHECK(CGRectContainsRect(header.layer.mask.frame, header.bounds));
            [flight apply:.75 presentation:nil];
            HARNESS_CHECK(CGRectEqualToRect(partial, edge.frame) && fabs(shade.alpha - .75 * kListShade) < .001);
            HARNESS_CHECK(CGRectEqualToRect(early, header.layer.mask.frame));
            if (cancel) {
                currentArtwork = nil;
                [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
                HARNESS_CHECK(![flight fliesSleeve] && !sleeve.hidden && !thumbnail.hidden && !art.image && !header.layer.mask);
                currentArtwork = replacement;
                [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
            }
        }
        [flight apply:1 presentation:nil];
        HARNESS_CHECK(CGRectContainsRect(edge.frame, controls.bounds) && fabs(controls.alpha - .85) < .001);
        [flight landOpeningCoverAtProgress:1 cancelled:cancel];
        NSUInteger before = retirements;
        [flight finish];
        HARNESS_CHECK(retiredMorph == flight && retirements == before + 1);
        HARNESS_CHECK(!header.layer.mask && header.alpha == .75);
        HARNESS_CHECK(!controls.layer.mask && !shade.superview);
        HARNESS_CHECK(!sleeve.hidden && !overlay.layer.mask && [container.subviews isEqual:resting]);
        if (cancel) HARNESS_CHECK([overlay.subviews isEqual:native]);
        else {
            HARNESS_CHECK(landed.image == replacement && landed.superview == overlay && overlay.subviews.count == native.count + 1);
            [landed removeFromSuperview];
        }
        currentArtwork = placeholder;
        [NSNotificationCenter.defaultCenter postNotificationName:SGCurrentArtworkDidChange object:nil];
        HARNESS_CHECK(!art.superview && art.image != placeholder && !sleeve.hidden);
    };
    open(NO, YES);
    open(YES, YES);
    open(YES, NO);
    // A delayed control stack cannot join an already-running Core Animation
    // flight. A paused tap can safely pick it up on the interactive clock.
    metadata = nil;
    SGRMorphRoute *delayed = [SGRMorphRoute new];
    delayed.opening = YES;
    SGRPlayerMorph *tap = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:nil route:delayed];
    [tap apply:0 presentation:nil];
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position"];
    move.duration = .4;
    move.fromValue = [NSValue valueWithCGPoint:CGPointMake(196.5, 1146)];
    move.toValue = [NSValue valueWithCGPoint:overlay.layer.position];
    [overlay.layer addAnimation:move forKey:@"harness.position"];
    [tap primeOpeningAnimations:nil];
    metadata = title;
    [tap apply:.75 presentation:nil];
    HARNESS_CHECK([overlay.layer animationForKey:@"sgr.morph.sublayerTransform"] && !controls.layer.mask);
    [tap clearOpeningAnimations];
    [overlay.layer removeAnimationForKey:@"harness.position"];
    [tap apply:.75 presentation:nil];
    HARNESS_CHECK(controls.layer.mask && CGRectGetMaxY(controls.layer.mask.frame) > 0);
    [tap finish];
    HARNESS_CHECK(!controls.layer.mask && !header.layer.mask && [container.subviews isEqual:resting]);
    CALayer *nativeMask = [CALayer layer];
    header.layer.mask = nativeMask;

    // On a cold open the field may arrive after the first transition tick.
    cityField = [[CoverOwner alloc] initWithFrame:overlay.bounds];
    SGRMorphRoute *cold = [SGRMorphRoute new];
    cold.opening = YES;
    SGRPlayerMorph *reveal = [[SGRPlayerMorph alloc] initWithContainer:container overlay:overlay bar:nil route:cold];
    [reveal apply:.15 presentation:nil];
    HARNESS_CHECK(!city.superlayer);
    [overlay insertSubview:cityField atIndex:0];
    [reveal apply:.5 presentation:nil];
    HARNESS_CHECK(!controls.layer.mask);
    HARNESS_CHECK(city.superlayer == cityField.layer && fabs(city.mask.bounds.size.height - (720 + 852 * .32) * .5) < .001);
    HARNESS_CHECK(city.transform.m11 == 1 && city.position.x == 0);
    [reveal apply:.25 presentation:nil];
    HARNESS_CHECK(city.transform.m11 > 1);
    [reveal apply:1 presentation:nil];
    HARNESS_CHECK(CGRectIsEmpty(city.mask.bounds));
    [reveal apply:0 presentation:nil];
    HARNESS_CHECK(city.mask.bounds.size.height > 852);
    [reveal finish];
    HARNESS_CHECK(header.layer.mask == nativeMask);
    HARNESS_CHECK(!city.superlayer && !city.animationKeys.count);
    [cityField removeFromSuperview];
    cityField = nil;
    puts("PASS Night City reveal follows reversal, late layout and cancellation");
    puts("PASS player expansion: controls reveal and list shade follow a tap, reversal and cleanup");
    puts("PASS opening without art: delayed sleeve lands once, cancellation and withdrawal restore native art");
    return 0;
} @catch (NSException *e) { HARNESS_FAIL(@"%@", e); } } }
