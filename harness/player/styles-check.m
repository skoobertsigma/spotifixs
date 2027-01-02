// Include the same factory, drawing and controls as the phone. The session
// that talks to Spotify and owns the playback clock stays outside this test.
#include <time.h>
#define SGR_STYLE_SURFACES_ONLY 1
#import "Settings/SGVisualGallery.inc"
#import "Redesigned/Player/PlayerStyles.m"
#import "Redesigned/Player/PlayerStylesTransitions.inc"
#import "../harness-fail.h"

NSString *SGL(NSString *key, NSString *english) { return english; }
void SGPresentDark(UIViewController *controller) { controller.overrideUserInterfaceStyle = UIUserInterfaceStyleDark; }
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
BOOL SGRedesignedUI(void) { return YES; }

static BOOL repeating(CALayer *layer) {
    for (NSString *key in layer.animationKeys)
        if ([layer animationForKey:key].repeatCount > 1) return YES;
    for (CALayer *child in layer.sublayers)
        if (repeating(child)) return YES;
    return NO;
}

// The seek control only asks for a point in its own coordinates.
@interface StyleTouch : NSObject
@property (nonatomic) CGPoint point;
@end
@implementation StyleTouch
- (CGPoint)locationInView:(UIView *)view { return _point; }
@end

static void checkSeek(SGRStyleSurface *view) {
    UIControl *seek = view.seek;
    HARNESS_CHECK(seek.enabled && seek.isAccessibilityElement && (seek.accessibilityTraits & UIAccessibilityTraitAdjustable));
    HARNESS_CHECK([seek.accessibilityValue isEqual:@"1:15"]);
    __block double committed = -1;
    view.commitSeek = ^(double seconds) { committed = seconds; };
    [seek accessibilityIncrement];
    HARNESS_CHECK(committed == 85);
    [seek accessibilityDecrement];
    HARNESS_CHECK(committed == 65);

    // Probe actual hit targets, including both arcs and the vertical timeline.
    CGFloat first = 2, last = -1;
    CGPoint start = CGPointZero, finish = CGPointZero;
    for (int i = 0; i <= 40; i++) for (int j = 0; j <= 12; j++) {
        CGPoint p = CGPointMake((.5 + i) * seek.bounds.size.width / 41, (.5 + j) * seek.bounds.size.height / 13);
        CGPoint point = [seek convertPoint:p toView:view];
        if ([view hitTest:point withEvent:nil] != seek) continue;
        CGFloat f = [view fractionAtPoint:point];
        HARNESS_CHECK(isfinite(f) && f >= 0 && f <= 1);
        if (f < first) { first = f; start = p; }
        if (f > last) { last = f; finish = p; }
    }
    if (first > .1 || last < .9) HARNESS_FAIL(@"%@ seek reaches %.3f to %.3f", view.class, first, last);
    committed = -1;
    StyleTouch *touch = [StyleTouch new];
    touch.point = start;
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)touch withEvent:nil]);
    HARNESS_CHECK(fabs(view.fraction - first) < .001 && committed == -1);
    touch.point = finish;
    HARNESS_CHECK([seek continueTrackingWithTouch:(id)touch withEvent:nil]);
    HARNESS_CHECK(fabs(view.fraction - last) < .001 && committed == -1);
    [seek endTrackingWithTouch:(id)touch withEvent:nil];
    HARNESS_CHECK(fabs(committed - last * 300) < .01);
    committed = -1;
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)touch withEvent:nil]);
    [seek endTrackingWithTouch:nil withEvent:nil];
    HARNESS_CHECK(committed == -1);
    // A queue occurrence change invalidates the old drag, even if UIKit
    // later delivers its final touch on the new copy of the same song.
    HARNESS_CHECK(SGRTrackOccurrenceMatches(@"song", @"a", @"song", nil));
    HARNESS_CHECK(SGRTrackOccurrenceMatches(@"song", @"a", @"song", @"a"));
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(@"song", @"a", @"song", @"b"));
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(@"song", @"a", @"other", @"a"));
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)touch withEvent:nil]);
    [seek cancelTrackingWithEvent:nil];
    [seek endTrackingWithTouch:(id)touch withEvent:nil];
    HARNESS_CHECK(committed == -1);
    [view displayPosition:-1 duration:300];
    [seek accessibilityDecrement];
    HARNESS_CHECK(committed == 0 && view.fraction == 0);
    [view displayPosition:600 duration:300];
    [seek accessibilityIncrement];
    HARNESS_CHECK(committed == 300 && view.fraction == 1);
    [view displayPosition:NAN duration:INFINITY];
    [seek accessibilityIncrement];
    HARNESS_CHECK(committed == 300 && !seek.enabled && view.fraction == 0 && [view.elapsed.text isEqual:@"0:00"]);
    [view displayPosition:75 duration:300];
}

static CABasicAnimation *playhead(CALayer *layer) {
    CABasicAnimation *sweep = (id)[layer animationForKey:@"playhead"];
    if (sweep) return sweep;
    for (CALayer *child in layer.sublayers) {
        sweep = playhead(child);
        if (sweep) return sweep;
    }
    return nil;
}

static void checkSweep(SGRStyleSurface *view) {
    view.moving = YES;
    CFTimeInterval start = CACurrentMediaTime();
    [view displayPosition:75 duration:300 rate:1.5];
    CABasicAnimation *sweep = playhead(view.layer);
    HARNESS_CHECK(sweep && sweep.duration == 150 && sweep.beginTime > 0 && sweep.repeatCount == 0);
    // A lyric boundary and a layout pass keep the original timing.
    double seconds = 75 + 1.5 * (CACurrentMediaTime() - start);
    [view displayPosition:seconds duration:300 rate:1.5];
    [view setNeedsLayout];
    [view layoutIfNeeded];
    HARNESS_CHECK(playhead(view.layer).beginTime == sweep.beginTime);
    [view displayPosition:90 duration:300 rate:2];
    HARNESS_CHECK(playhead(view.layer).duration == 105);
    [view displayPosition:150 duration:300 rate:2];
    HARNESS_CHECK(playhead(view.layer).duration == 75);
    [view displayPosition:75 duration:300];
    HARNESS_CHECK(!playhead(view.layer));
    [view displayPosition:75 duration:300 rate:1];
    view.paused = YES;
    HARNESS_CHECK(!playhead(view.layer));
    view.paused = NO;
    [view displayPosition:75 duration:300 rate:1];
    view.moving = NO;
    HARNESS_CHECK(!playhead(view.layer));
    [view displayPosition:75 duration:300 rate:1];
    HARNESS_CHECK(!playhead(view.layer));
}

static void checkArcDrag(SGRStyleSurface *view, BOOL vinyl) {
    UIControl *seek = view.seek;
    StyleTouch *finger = [StyleTouch new];
    if (vinyl) {
        CALayer *head = [view valueForKey:@"head"];
        CGPoint center = CGPointMake(CGRectGetMidX(head.bounds), CGRectGetMidY(head.bounds));
        finger.point = [head convertPoint:center toLayer:seek.layer];
        HARNESS_CHECK([seek pointInside:finger.point withEvent:nil]);
        HARNESS_CHECK([seek beginTrackingWithTouch:(id)finger withEvent:nil]);
        [seek endTrackingWithTouch:(id)finger withEvent:nil];
        HARNESS_CHECK(fabs(view.fraction - .25) < .001);
    } else {
        SGRPosterArc a = SGRPosterArcIn(view.bounds.size.width, CGRectGetMaxY(UIEdgeInsetsInsetRect(view.bounds, view.margins)) - 8, false);
        CGFloat t = a.start + .25 * (a.end - a.start);
        finger.point = [view convertPoint:CGPointMake(a.x + a.radius * sin(t), a.y + a.radius * cos(t)) toView:seek];
    }
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)finger withEvent:nil]);
    finger.point = CGPointMake(vinyl ? -2000 : 2000, -600);
    HARNESS_CHECK([seek continueTrackingWithTouch:(id)finger withEvent:nil] && view.fraction > .999);
    finger.point = CGPointMake(vinyl ? 2000 : -2000, 600);
    [seek endTrackingWithTouch:(id)finger withEvent:nil];
    HARNESS_CHECK(view.fraction < .001);
    [view displayPosition:75 duration:300];
}

// Check every control against its neighbors, not just each center point.
// A center can work while a seek steals part of the play button's hit area.
static void checkStyleTargets(SGRStyleSurface *view) {
    NSArray<UIControl *> *targets = @[view.seek, view.play, view.previous, view.next, view.styles,
                                      view.heart, view.close, view.lyricsButton];
    for (NSUInteger i = 0; i < targets.count; ++i) {
        UIControl *key = targets[i];
        if (key.hidden) continue;
        HARNESS_CHECK(key.bounds.size.width >= 44 && key.bounds.size.height >= 44);
        for (NSUInteger j = i + 1; j < targets.count; ++j) {
            UIControl *other = targets[j];
            if (!other.hidden && CGRectIntersectsRect(CGRectInset(key.frame, .5, .5), other.frame))
                HARNESS_FAIL(@"%@ overlapping targets %@ and %@", view.class, key.accessibilityLabel, other.accessibilityLabel);
        }
        UIView *hit = [view hitTest:key.center withEvent:nil];
        HARNESS_CHECK(hit == key || [hit isDescendantOfView:key]);
    }
}

static void checkCinema(SGRStyleWide *view) {
    CGRect safe = UIEdgeInsetsInsetRect(view.bounds, view.margins);
    HARNESS_CHECK(CGAffineTransformIsIdentity(view.transform));
    HARNESS_CHECK(CGRectContainsRect(view.bounds, view.art.frame));
    HARNESS_CHECK(view.styles.bounds.size.width > view.styles.bounds.size.height);
    HARNESS_CHECK(CGRectGetMaxY(view.styles.frame) < CGRectGetMinY(view.title.frame));
    for (UIView *part in @[view.close, view.heart, view.title, view.artist, view.seek,
                           view.elapsed, view.total, view.previous, view.play, view.next])
        HARNESS_CHECK(CGRectContainsRect(safe, part.frame));
    HARNESS_CHECK(CGRectGetMaxY(view.title.frame) <= CGRectGetMinY(view.artist.frame));
    HARNESS_CHECK(CGRectGetMaxY(view.artist.frame) <= CGRectGetMinY(view.seek.frame));
    HARNESS_CHECK(CGRectGetMaxY(view.total.frame) < CGRectGetMinY(view.play.frame));
    HARNESS_CHECK(fabs(view.play.center.x - view.seek.center.x) < .01);
    HARNESS_CHECK(fabs(view.play.center.x - view.title.center.x) < .01);
    if (safe.size.width > safe.size.height) {
        HARNESS_CHECK(view.fade.endPoint.x == 1 && CGRectGetMinX(view.title.frame) > CGRectGetMidX(safe));
        HARNESS_CHECK(CGRectGetHeight(view.art.frame) == CGRectGetHeight(view.bounds));
        HARNESS_CHECK(CGRectGetMaxX(view.art.frame) < CGRectGetMaxX(view.bounds));
    } else {
        HARNESS_CHECK(view.fade.endPoint.y == 1 && CGRectGetMinY(view.title.frame) > CGRectGetMidY(safe));
        HARNESS_CHECK(CGRectGetWidth(view.art.frame) == CGRectGetWidth(view.bounds));
        HARNESS_CHECK(CGRectGetMaxY(view.art.frame) < CGRectGetMaxY(view.bounds));
    }
}

static void checkStyleSlots(SGRStyleSurface *view) {
    checkStyleTargets(view);
    if ([view isKindOfClass:SGRStyleRail.class]) {
        UIView *fill = [view valueForKey:@"fill"];
        HARNESS_CHECK(fill && CGRectEqualToRect(fill.bounds, fill.superview.bounds));
        HARNESS_CHECK(fabs(CGRectGetMaxX(fill.frame) - fill.superview.bounds.size.width * view.fraction) < .01);
        HARNESS_CHECK(fabs(CGRectGetMinY(fill.frame)) < .01);
    }
    if ([view isKindOfClass:SGRStyleSleeve.class]) {
        SGRStyleSleeve *sleeve = (id)view;
        HARNESS_CHECK(!sleeve.art.layer.mask && sleeve.fade.superlayer == sleeve.art.layer);
        HARNESS_CHECK(CGRectEqualToRect(sleeve.fade.frame, sleeve.art.bounds));
    }
    if ([view isKindOfClass:SGRStyleDeck.class])
        HARNESS_CHECK([view.lyricsButton.accessibilityValue isEqual:view.lyric.text]);
    if ([view isKindOfClass:SGRStyleWide.class]) checkCinema((id)view);
    if ([view isKindOfClass:SGRStyleTimeline.class]) {
        HARNESS_CHECK(view.elapsed.superview == view.total.superview && view.elapsed.superview != view);
        for (NSNumber *second in @[@0, @50, @300]) {
            [view displayPosition:second.doubleValue duration:300];
            CGRect upper = [view.elapsed convertRect:view.elapsed.bounds toView:view];
            CGRect lower = [view.total convertRect:view.total.bounds toView:view];
            HARNESS_CHECK(fabs(CGRectGetMaxY(upper) - CGRectGetMinY(lower)) < .01);
            HARNESS_CHECK(CGRectGetMinY(upper) > CGRectGetMaxY(view.art.frame));
            HARNESS_CHECK(CGRectGetMaxY(lower) < CGRectGetMinY(view.play.frame));
            CGPoint edge = CGPointMake(CGRectGetMidX(lower), CGRectGetMinY(lower));
            HARNESS_CHECK(fabs([view fractionAtPoint:edge] - view.fraction) < .001);
        }
        [view displayPosition:75 duration:300];
    }
}

// Resize the same face to landscape, then back to the original portrait.
static void checkRotatedStyle(SGRStyleSurface *view) {
    CGSize original = view.frame.size;
    UIEdgeInsets margins = view.margins;
    for (NSValue *size in @[[NSValue valueWithCGSize:CGSizeMake(568, 320)],
                            [NSValue valueWithCGSize:CGSizeMake(852, 393)]]) {
        CGSize phone = size.CGSizeValue;
        UIEdgeInsets insets = phone.width < 600 ? UIEdgeInsetsZero : UIEdgeInsetsMake(0, 59, 21, 59);
        placeStyle(view, phone, insets);
        [view layoutIfNeeded];
        HARNESS_CHECK(CGSizeEqualToSize(view.bounds.size, phone) && UIEdgeInsetsEqualToEdgeInsets(view.margins, insets));
        checkStyleSlots(view);
        if ([view isKindOfClass:SGRStyleBed.class]) {
            HARNESS_CHECK(CGRectGetHeight(view.lyricsButton.frame) >= 220);
        }
        if ([view isKindOfClass:SGRStyleReading.class]) {
            SGRStyleReading *page = (id)view;
            HARNESS_CHECK(CGRectGetHeight(page.stage.frame) >= 200);
            HARNESS_CHECK(!CGRectIntersectsRect(page.stage.frame, page.seek.frame));
            HARNESS_CHECK(!CGRectIntersectsRect(page.stage.frame, page.upNext.frame));
            HARNESS_CHECK(CGRectGetMinY(page.upNext.frame) > CGRectGetMaxY(page.play.frame));
        }
    }
    placeStyle(view, original, margins);
    [view layoutIfNeeded];
    checkStyleSlots(view);
}

@interface StyleTurn : StyleTouch
@property (nonatomic, weak) UIView *view;
@property (nonatomic) UIGestureRecognizerState state;
@property (nonatomic) CGPoint translation;
@end
@implementation StyleTurn
- (CGPoint)translationInView:(UIView *)view { return _translation; }
@end

// The clipped wheel still passed hit tests. Render the whole layer tree so
// an opaque sibling above the controls or a cropped LCD also fails this check.
static void checkWheelInk(SGRStyleSurface *view, NSArray<UIView *> *items) {
    size_t width = ceil(view.bounds.size.width), height = ceil(view.bounds.size.height);
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, space,
        kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(context);
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, 1, -1);
    [view.layer renderInContext:context];
    CGContextRelease(context);
    const uint8_t *rgba = pixels.bytes;
    for (UIView *item in items) {
        CGRect box = [item convertRect:item.bounds toView:view];
        // Only sample the middle of a button so the bezel can't pass as ink.
        if ([item isKindOfClass:SGRStyleKey.class])
            box = CGRectInset(box, box.size.width * .27, box.size.height * .27);
        HARNESS_CHECK(CGRectContainsRect(view.bounds, box));
        unsigned ink = 0;
        for (size_t y = ceil(CGRectGetMinY(box)); y < floor(CGRectGetMaxY(box)); y++)
            for (size_t x = ceil(CGRectGetMinX(box)); x < floor(CGRectGetMaxX(box)); x++) {
                const uint8_t *p = rgba + 4 * (y * width + x);
                if (p[3] > 192 && p[0] < 155 && p[1] < 155) ink++;
            }
        if (ink < 4) HARNESS_FAIL(@"No visible Click Wheel content in %@ at %@", item, NSStringFromCGRect(box));
    }
}

static void checkClickWheel(SGRStyleSurface *view) {
    UIView *dial = view.lyricsButton.superview;
    SGRStyleWheelSeek *seek = (SGRStyleWheelSeek *)view.seek;
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)dial.gestureRecognizers.firstObject;
    HARNESS_CHECK([pan isKindOfClass:UIPanGestureRecognizer.class] && pan.delegate == seek);
    HARNESS_CHECK(view.lyricsButton.isAccessibilityElement && !dial.isAccessibilityElement);
    for (UIView *part in view.lyricsButton.subviews) HARNESS_CHECK(![part isKindOfClass:UIImageView.class]);
    CGRect safe = UIEdgeInsetsInsetRect(view.bounds, view.margins);
    CALayer *screen = [view valueForKey:@"lcd"], *hub = [view valueForKey:@"hub"];
    UILabel *now = [view valueForKey:@"now"];
    UIImageView *status = [view valueForKey:@"status"];
    HARNESS_CHECK(view.art.superview == view && CATransform3DIsIdentity(view.art.layer.transform));
    HARNESS_CHECK(!view.art.layer.mask && view.art.bounds.size.width == view.art.bounds.size.height);
    HARNESS_CHECK(CGRectContainsRect(safe, screen.frame) && CGRectContainsRect(safe, dial.frame));
    HARNESS_CHECK(!CGRectIntersectsRect(screen.frame, dial.frame));
    HARNESS_CHECK(CGRectEqualToRect(hub.frame, view.lyricsButton.frame) && hub.cornerRadius == hub.bounds.size.width / 2);
    HARNESS_CHECK(now.intrinsicContentSize.width <= now.bounds.size.width && status.image);
    HARNESS_CHECK(CGRectGetMaxX(view.art.frame) < CGRectGetMinX(view.title.frame));
    HARNESS_CHECK(CGRectGetMaxY(view.album.frame) < CGRectGetMinY(view.seek.frame));
    for (UIView *item in @[now, status, view.art, view.title, view.artist, view.album, view.elapsed, view.total]) {
        HARNESS_CHECK(!item.hidden && item.alpha == 1 && !CGRectIsEmpty(item.bounds));
        HARNESS_CHECK(CGRectContainsRect(screen.frame, item.frame));
    }
    for (UIControl *key in @[view.styles, view.previous, view.play, view.next, view.lyricsButton]) {
        HARNESS_CHECK(key.superview == dial && CGRectContainsRect(dial.bounds, key.frame));
        HARNESS_CHECK(key.bounds.size.width >= 44 && key.bounds.size.height >= 44);
        CGPoint point = [dial convertPoint:key.center toView:view];
        HARNESS_CHECK([view hitTest:point withEvent:nil] == key);
    }
    checkWheelInk(view, @[now, status, view.title, view.artist, view.album, view.elapsed, view.total,
                          view.close, view.heart, view.styles, view.previous, view.next, view.play]);
    view.art.userInteractionEnabled = YES;
    CGPoint artwork = [view.art.superview convertPoint:view.art.center toView:view];
    HARNESS_CHECK([view hitTest:artwork withEvent:nil] == view.art);

    __block NSInteger commits = 0;
    __block double destination = -1;
    view.commitSeek = ^(double seconds) { commits++; destination = seconds; };
    StyleTurn *turn = [StyleTurn new];
    turn.view = dial;
    CGPoint center = view.lyricsButton.center;
    CGFloat r = view.next.center.x - center.x;
    turn.point = center;
    HARNESS_CHECK(![seek gestureRecognizer:pan shouldReceiveTouch:(id)turn]);
    turn.point = CGPointMake(center.x + r, center.y);
    HARNESS_CHECK([seek gestureRecognizer:pan shouldReceiveTouch:(id)turn]);

    // The pan starts at the top and has advanced a quarter turn at recognition.
    turn.state = UIGestureRecognizerStateBegan;
    turn.translation = CGPointMake(r, r);
    [seek turnWheel:(id)turn];
    HARNESS_CHECK(seek.tracking && !commits && fabs(view.fraction - .5) < .001);
    turn.state = UIGestureRecognizerStateChanged;
    turn.point = CGPointMake(center.x, center.y + r);
    [seek turnWheel:(id)turn];
    HARNESS_CHECK(!commits && fabs(view.fraction - .75) < .001);
    // Re-entering the ring beyond the seam after crossing the hub must
    // preserve the selected time. Then keep turning through ±π.
    turn.point = center;
    [seek turnWheel:(id)turn];
    turn.point = CGPointMake(center.x - r, center.y + .1 * r);
    [seek turnWheel:(id)turn];
    HARNESS_CHECK(!commits && fabs(view.fraction - .75) < .001);
    turn.point = CGPointMake(center.x - r, center.y - .1 * r);
    turn.state = UIGestureRecognizerStateEnded;
    [seek turnWheel:(id)turn];
    HARNESS_CHECK(!seek.tracking && commits == 1 && fabs(destination - 300 * (.75 + atan(.1) / M_PI)) < .001);

    // A queue or visibility change cancels even if UIKit later delivers Ended.
    turn.point = CGPointMake(center.x, center.y - r);
    turn.translation = CGPointMake(-r, -r);
    turn.state = UIGestureRecognizerStateBegan;
    [seek turnWheel:(id)turn];
    HARNESS_CHECK(seek.tracking && fabs(view.fraction - (.5 + atan(.1) / M_PI)) < .001);
    [seek cancelTrackingWithEvent:nil];
    turn.state = UIGestureRecognizerStateEnded;
    [seek turnWheel:(id)turn];
    HARNESS_CHECK(!seek.tracking && commits == 1);
    view.commitSeek = nil;
    [view displayPosition:75 duration:300];
}

static void checkRecord(SGRStyleSurface *view) {
    CALayer *disc = [view valueForKey:@"disc"];
    CALayer *sheen = [view valueForKey:@"sheen"];
    CALayer *pin = [view valueForKey:@"spindle"];
    CAShapeLayer *grooves = [view valueForKey:@"grooves"];
    CALayer *tip = [view valueForKey:@"tip"];
    CGRect safe = UIEdgeInsetsInsetRect(view.bounds, view.margins);
    HARNESS_CHECK(CGRectContainsRect(safe, disc.frame) && disc.bounds.size.width == disc.bounds.size.height);
    if (safe.size.height >= safe.size.width) HARNESS_CHECK(fabs(disc.position.x - CGRectGetMidX(safe)) < .001);
    HARNESS_CHECK(CGPointEqualToPoint(view.art.center, disc.position) && CGPointEqualToPoint(pin.position, disc.position));
    HARNESS_CHECK(CGRectGetMinY(view.elapsed.frame) > CGRectGetMaxY(disc.frame));
    HARNESS_CHECK(CGRectGetMaxX(view.elapsed.frame) < disc.position.x && CGRectGetMinX(view.total.frame) > disc.position.x);
    HARNESS_CHECK(CGRectGetMaxX(view.title.frame) < CGRectGetMinX(view.heart.frame));
    HARNESS_CHECK(CGRectGetMaxY(view.artist.frame) < CGRectGetMinY(view.play.frame));
    HARNESS_CHECK(fabs(view.previous.center.y - view.play.center.y) < .01 && fabs(view.play.center.y - view.next.center.y) < .01);
    HARNESS_CHECK(view.play.bounds.size.height > view.previous.bounds.size.height);
    HARNESS_CHECK(CGRectGetMaxY(view.play.frame) < CGRectGetMinY(view.lyricsButton.frame));
    HARNESS_CHECK(CGRectContainsRect(view.lyricsButton.frame, view.lyric.frame));
    HARNESS_CHECK([view.lyricsButton.accessibilityValue isEqual:view.lyric.text]);
    for (UIView *item in @[view.title, view.artist, view.heart, view.elapsed, view.total,
                            view.previous, view.play, view.next, view.lyricsButton])
        HARNESS_CHECK(CGRectContainsRect(safe, item.frame) && !CGRectIntersectsRect(disc.frame, item.frame));
    CALayer *head = [view valueForKey:@"head"], *shaft = [view valueForKey:@"shaft"];
    CAShapeLayer *played = [view valueForKey:@"played"];
    HARNESS_CHECK(CGRectIntersectsRect(shaft.frame, head.frame));
    HARNESS_CHECK(CGRectContainsRect(view.seek.frame, played.frame));
    HARNESS_CHECK(!pin.hidden && pin.superlayer == view.layer && grooves.path);
    HARNESS_CHECK(sheen.masksToBounds && sheen.cornerRadius == disc.bounds.size.width / 2);
    HARNESS_CHECK(view.art.clipsToBounds && [view.art.layer.cornerCurve isEqual:kCACornerCurveCircular]);
    CGFloat labelRadius = view.art.bounds.size.width / 2;
    HARNESS_CHECK(fabs(labelRadius - view.art.layer.cornerRadius) < .001 && !view.art.layer.mask);
    // The pickup moves monotonically inwards, staying *on* the grooves.
    CGFloat previous = disc.bounds.size.width / 2;
    for (NSInteger i = 0; i <= 12; i++) {
        [view displayPosition:i * 25 duration:300];
        CGPoint center = CGPointMake(CGRectGetMidX(tip.bounds), CGRectGetMaxY(tip.bounds));
        CGPoint needle = [tip convertPoint:center toLayer:view.layer];
        HARNESS_CHECK(CGRectContainsPoint(played.frame, needle) && [view hitTest:needle withEvent:nil] == view.seek);
        HARNESS_CHECK(fabs([view fractionAtPoint:needle] - view.fraction) < .001);
        CGFloat distance = hypot(needle.x - disc.position.x, needle.y - disc.position.y);
        HARNESS_CHECK(distance < previous && distance > labelRadius);
        previous = distance;
    }
    [view displayPosition:75 duration:300];
    view.art.transform = CGAffineTransformMakeRotation(M_PI_4);
    [view setNeedsLayout];
    [view layoutIfNeeded];
    HARNESS_CHECK(CGPointEqualToPoint(view.art.center, disc.position));
    HARNESS_CHECK(fabs(view.art.bounds.size.width / 2 - view.art.layer.cornerRadius) < .001);
    view.art.transform = CGAffineTransformIdentity;
}

static void checkSurface(UIWindow *window, NSInteger style, CGSize phone, UIEdgeInsets margins) {
    UIView *host = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, phone}];
    [window addSubview:host];
    SGRStyleSurface *view = SGRMakeStyle(style, phone, NO);
    placeStyle(view, phone, margins);
    [host addSubview:view];
    HARNESS_CHECK(CGSizeEqualToSize(view.bounds.size, phone) && UIEdgeInsetsEqualToEdgeInsets(view.margins, margins));
    HARNESS_CHECK(fabs(view.frame.size.width - phone.width) < .01 && fabs(view.frame.size.height - phone.height) < .01);
    view.title.text = @"A long track title in a narrow space";
    view.artist.text = @"Performer and featured artist";
    view.album.text = @"Album";
    view.lyric.text = @"First line";
    view.nextLyric.text = @"Next line";
    view.art.image = [UIImage systemImageNamed:@"music.note"];
    [view updateContent];
    [view displayPosition:75 duration:300];
    [view layoutIfNeeded];
    HARNESS_CHECK(!view.preview && view.userInteractionEnabled && view.fraction == .25);
    HARNESS_CHECK([view.elapsed.text isEqual:@"1:15"]);
    HARNESS_CHECK([view.total.text isEqual:view.showsRemaining ? @"\u22123:45" : @"5:00"]);
    for (UIView *label in @[view.artist, view.title, view.elapsed, view.total]) {
        if (label.hidden || CGRectIsEmpty(label.bounds) || !CGRectIntersectsRect(view.bounds, [label convertRect:label.bounds toView:view]))
            HARNESS_FAIL(@"%@ missing label %@", view.class, label);
    }
    for (UIControl *button in @[view.play, view.previous, view.next, view.styles, view.close, view.heart, view.lyricsButton]) {
        if ((button == view.heart || button == view.lyricsButton) && button.hidden) continue;
        CGPoint point = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:host];
        HARNESS_CHECK(CGRectContainsPoint(UIEdgeInsetsInsetRect(host.bounds, margins), point));
        UIView *hit = [host hitTest:point withEvent:nil];
        if (!button.accessibilityLabel.length || !(hit == button || [hit isDescendantOfView:button]))
            HARNESS_FAIL(@"%@ %@ button missed at %@, hit %@", view.class, button.accessibilityLabel, NSStringFromCGPoint(point), hit);
    }
    view.heart.selected = YES;
    [view.heart layoutIfNeeded];
    CAShapeLayer *heart = (id)view.heart.glyphLayer;
    HARNESS_CHECK(heart.path && CGColorEqualToColor(heart.fillColor, UIColor.systemPinkColor.CGColor));
    HARNESS_CHECK(view.heart.accessibilityTraits & UIAccessibilityTraitSelected);
    view.heart.selected = NO;
    [view.heart layoutIfNeeded];
    HARNESS_CHECK(!heart.fillColor && CGColorEqualToColor(heart.strokeColor, view.heart.tintColor.CGColor));
    HARNESS_CHECK(!(view.heart.accessibilityTraits & UIAccessibilityTraitSelected));
    checkSeek(view);
    if (style == SGRStyleHero || style == SGRStyleBedside || style == SGRStyleCinema || style == SGRStyleTime)
        checkRotatedStyle(view);
    if (style == SGRStyleBedside) {
        SGRStyleBed *bed = (id)view;
        [bed setLyricRows:@[@"Previous", @"First line", @"Next line", @"After", @"Last"] current:1 animated:NO];
        [bed layoutIfNeeded];
        HARNESS_CHECK(CGRectGetMinY(bed.lyric.frame) > 0 && CGRectGetMinY(bed.nextLyric.frame) > CGRectGetMaxY(bed.lyric.frame));
        HARNESS_CHECK([bed.nextLyric.text isEqual:@"Next line"] && [bed.lyricsButton.accessibilityValue isEqual:@"First line"]);
        bed.lyric.text = @"Next line";
        [bed setLyricRows:@[@"First line", @"Next line", @"After", @"Last"] current:1 animated:YES];
        [bed layoutIfNeeded];
        HARNESS_CHECK([bed.lyric.superview.layer animationForKey:@"bedside"] && [bed.nextLyric.text isEqual:@"After"]);
        [bed setLyricRows:@[] current:0 animated:NO];
        HARNESS_CHECK(!bed.nextLyric.text.length && ![bed.lyric.superview.layer animationForKey:@"bedside"]);
    }
    if (style == SGRStyleClassic || style == SGRStyleVinyl) {
        CGSize sideways = CGSizeMake(phone.height, phone.width);
        UIEdgeInsets sideInsets = UIEdgeInsetsMake(0, margins.top, margins.bottom, margins.top);
        placeStyle(view, sideways, sideInsets);
        [view layoutIfNeeded];
        if (style == SGRStyleVinyl) checkRecord(view);
        else checkClickWheel(view);
        placeStyle(view, phone, margins);
        [view layoutIfNeeded];
    }
    if (style == SGRStyleClassic) checkClickWheel(view);
    if (style == SGRStyleVinyl) {
        checkRecord(view);
        HARNESS_CHECK(view.art.bounds.size.width == view.art.bounds.size.height && view.art.bounds.size.width < phone.width * .5);
        CALayer *weight = [view valueForKey:@"weight"];
        CGRect counterweight = [weight convertRect:weight.bounds toLayer:view.layer];
        HARNESS_CHECK(!CGRectIntersectsRect(counterweight, view.styles.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(counterweight, view.close.frame));
        HARNESS_CHECK(CGRectGetMinY(view.total.frame) > CGRectGetMaxY(view.art.frame));
        HARNESS_CHECK(CGRectGetMinY(view.elapsed.frame) == CGRectGetMinY(view.total.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(view.total.frame, view.elapsed.frame));
    }
    if (style == SGRStyleArc || style == SGRStyleVinyl) checkArcDrag(view, style == SGRStyleVinyl);
    checkSweep(view);
    view.moving = YES;
    if (style == SGRStyleVinyl) {
        HARNESS_CHECK(repeating(view.art.layer));
        view.art.contentMode = UIViewContentModeCenter;
        [view updateContent];
        HARNESS_CHECK(!repeating(view.layer) && CGAffineTransformIsIdentity(view.art.transform));
        view.art.contentMode = UIViewContentModeScaleAspectFill;
        [view updateContent];
        HARNESS_CHECK(repeating(view.art.layer));
    }
    if (style == SGRStyleArc) {
        CFTimeInterval start = 0;
        NSUInteger count = 0;
        for (CALayer *bar in view.seek.layer.sublayers) {
            CAKeyframeAnimation *wave = (id)[bar animationForKey:@"wave"];
            if (!wave) continue;
            if (!count) start = wave.beginTime;
            HARNESS_CHECK(start > 0 && wave.beginTime == start && wave.repeatCount > 1);
            HARNESS_CHECK([wave.keyPath isEqual:@"bounds.size.height"] && bar.anchorPoint.y == 0);
            HARNESS_CHECK(wave.values.count > 8 && [wave.values.firstObject isEqual:wave.values.lastObject]);
            HARNESS_CHECK([NSSet setWithArray:wave.values].count > 5 && (wave.timeOffset > 0) == (count > 0));
            count++;
        }
        HARNESS_CHECK(count == 17 && !CGRectIntersectsRect(view.lyricsButton.frame, view.play.frame));
        placeStyle(view, CGSizeMake(phone.height, phone.width), UIEdgeInsetsMake(0, margins.top, margins.bottom, margins.top));
        [view layoutIfNeeded];
        HARNESS_CHECK(!CGRectIntersectsRect(view.lyricsButton.frame, view.play.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(view.lyricsButton.frame, view.heart.frame));
        placeStyle(view, phone, margins);
        view.lyric.text = @"A different line";
        [view updateContent];
        [view layoutIfNeeded];
        for (CALayer *bar in view.seek.layer.sublayers) {
            CAAnimation *wave = [bar animationForKey:@"wave"];
            if (wave) HARNESS_CHECK(wave.beginTime == start);
        }
        HARNESS_CHECK(repeating(view.seek.layer));
    }
    view.paused = YES;
    HARNESS_CHECK([view.play.accessibilityLabel isEqual:@"Play"] && !repeating(view.layer));
    if (style == SGRStyleArc) for (CALayer *bar in view.seek.layer.sublayers) HARNESS_CHECK(![bar animationForKey:@"wave"]);
    view.paused = NO;
    if (style == SGRStyleArc) HARNESS_CHECK(repeating(view.seek.layer));
    HARNESS_CHECK([view.play.accessibilityLabel isEqual:@"Pause"]);
    view.moving = NO;
    HARNESS_CHECK(!repeating(view.layer));
    view.moving = YES;
    [view displayPosition:75 duration:300 rate:1];
    [host removeFromSuperview];
    HARNESS_CHECK(!repeating(view.layer) && !playhead(view.layer));
}

// The timing model lives in Spotify's session. Supply just its word fields
// to exercise the actual text and glow ranges in the standalone harness.
@interface StyleWord : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger start, end;
@property (nonatomic) BOOL joined;
@end
@implementation StyleWord
@end

static void checkSungText(void) {
    NSMutableArray *words = [NSMutableArray new];
    for (NSString *piece in @[@"Sun", @"rise", @"today"]) {
        StyleWord *word = [StyleWord new];
        word.text = piece;
        word.joined = words.count == 1;
        word.start = words.count * 300;
        word.end = word.start + (word.joined ? 500 : 300);
        [words addObject:word];
    }
    NSInteger until = NSIntegerMax;
    HARNESS_CHECK(SGRStyleWord(words, -1, &until) == -1 && until == 0);
    until = NSIntegerMax;
    HARNESS_CHECK(SGRStyleWord(words, 299, &until) == 0 && until == 300);
    until = NSIntegerMax;
    HARNESS_CHECK(SGRStyleWord(words, 300, &until) == 1 && until == 600);
    until = 510;
    HARNESS_CHECK(SGRStyleWord(words, 300, &until) == 1 && until == 510);
    NSAttributedString *early = styleSungText(@"Sunrise today", words, 1, YES, 24, YES);
    NSAttributedString *later = styleSungText(@"Sunrise today", words, 2, YES, 24, YES);
    NSRange glow;
    HARNESS_CHECK([early attribute:NSShadowAttributeName atIndex:3 effectiveRange:&glow] && NSEqualRanges(glow, NSMakeRange(3, 4)));
    HARNESS_CHECK(![later attribute:NSShadowAttributeName atIndex:3 effectiveRange:NULL]);
    HARNESS_CHECK([later attribute:NSShadowAttributeName atIndex:8 effectiveRange:&glow] && NSEqualRanges(glow, NSMakeRange(8, 5)));
    for (NSAttributedString *line in @[early, later]) {
        UIFont *a = [line attribute:NSFontAttributeName atIndex:3 effectiveRange:NULL];
        UIFont *b = [line attribute:NSFontAttributeName atIndex:8 effectiveRange:NULL];
        HARNESS_CHECK(a.pointSize == 24 && b.pointSize == 36);
    }
    NSAttributedString *plain = styleSungText(@"Line timing", @[], -1, NO, 24, NO);
    HARNESS_CHECK(![plain attribute:NSShadowAttributeName atIndex:0 effectiveRange:NULL]);
    HARNESS_CHECK(![plain attribute:NSForegroundColorAttributeName atIndex:5 effectiveRange:NULL]);
}

static void checkSeekReports(void) {
    SGRStyleSeekRequest request = {120, 10};
    HARNESS_CHECK(fabs(styleSeekPosition(&request, 26, 1.5, 10.2) - 120.3) < .001);
    HARNESS_CHECK(styleSeekPosition(&request, 120.45, 1.5, 10.3) == 120.45 && !request.sent);
    request = (SGRStyleSeekRequest){15, 20};
    HARNESS_CHECK(styleSeekPosition(&request, 93, 0, 20.3) == 15);
    HARNESS_CHECK(styleSeekPosition(&request, 93, 0, 20.9) == 93 && !request.sent);
    request = (SGRStyleSeekRequest){170, 30};
    HARNESS_CHECK(styleSeekPosition(&request, 170, 0, 30.1) == 170 && !request.sent);
}

// Exercise the real reversible transition without waiting on wall-clock timing.
static void checkReadingMotion(UIWindow *window, NSInteger style) {
    CGSize phone = CGSizeMake(393, 852);
    UIView *host = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, phone}];
    [window addSubview:host];
    SGRStyleSurface *player = SGRMakeStyle(style, phone, NO);
    SGRStyleReading *page = [[SGRStyleReading alloc] initWithFrame:host.bounds];
    UIEdgeInsets safe = UIEdgeInsetsMake(59, 0, 34, 0);
    placeStyle(player, phone, safe);
    placeStyle(page, phone, safe);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32)];
    player.art.image = page.art.image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.systemTealColor setFill];
        UIRectFill(CGRectMake(0, 0, 32, 32));
    }];
    [host addSubview:player];
    [host addSubview:page];
    [host layoutIfNeeded];
    NSUInteger count = page.subviews.count;
    for (NSUInteger step = 0; step < 4; step++) {
        BOOL opening = step == 0 || step == 1 || step == 3;
        BOOL cancel = step == 0;
        BOOL travel = step != 3;
        __block BOOL finished = NO, expanded = NO;
        UIViewPropertyAnimator *motion = styleReadingTransition(player, page, opening, travel, .44, ^(BOOL reading) {
            finished = YES;
            expanded = reading;
        });
        [motion startAnimation];
        [motion pauseAnimation];
        motion.fractionComplete = .42;
        if (travel && (style == SGRStyleArc || style == SGRStyleCinema)) {
            HARNESS_CHECK(player.art.hidden && page.art.hidden && page.subviews.count == count + 1);
            HARNESS_CHECK(player.play.hidden && !page.play.hidden);
        }
        if (!travel) HARNESS_CHECK(!player.art.hidden && !player.play.hidden && page.subviews.count == count);
        [motion stopAnimation:NO];
        [motion finishAnimationAtPosition:cancel ? UIViewAnimatingPositionStart : UIViewAnimatingPositionEnd];
        HARNESS_CHECK(finished && expanded == (opening != cancel));
        HARNESS_CHECK(!player.art.hidden && !page.art.hidden && !player.play.hidden && page.subviews.count == count);
        if (expanded) HARNESS_CHECK(CGAffineTransformIsIdentity(page.play.transform) && page.stage.alpha == 1);
    }
    [host removeFromSuperview];
}

static void checkReading(UIWindow *window) {
    SGRStyleReading *page = [[SGRStyleReading alloc] initWithFrame:CGRectMake(0, 0, 320, 568)];
    page.margins = UIEdgeInsetsMake(20, 0, 0, 0);
    page.nextTitle.text = @"A song in the queue";
    page.nextCover.image = [UIImage systemImageNamed:@"music.note"];
    [window addSubview:page];
    [page displayPosition:75 duration:300];
    [page layoutIfNeeded];
    HARNESS_CHECK(page.styles.hidden && !page.close.hidden && CGRectContainsRect(page.bounds, page.upNext.frame));
    HARNESS_CHECK(CGRectGetMinY(page.stage.frame) > CGRectGetMaxY(page.art.frame));
    HARNESS_CHECK(CGRectGetMaxY(page.stage.frame) <= CGRectGetMinY(page.seek.frame));
    HARNESS_CHECK(CGRectGetMinY(page.upNext.frame) > CGRectGetMaxY(page.play.frame));
    HARNESS_CHECK(CGRectContainsRect(page.upNext.bounds, page.nextTitle.frame));
    HARNESS_CHECK(!CGRectIntersectsRect(page.nextCover.frame, page.nextTitle.frame));
    HARNESS_CHECK(!CGRectIntersectsRect(page.nextCaption.frame, page.nextTitle.frame));
    page.styles.hidden = NO;
    checkRotatedStyle(page);
    checkSeek(page);
    checkSweep(page);
    CGFloat height = page.stage.bounds.size.height;
    page.upNext.hidden = YES;
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_CHECK(page.stage.bounds.size.height > height);
    [page removeFromSuperview];
}

// The Catalyst window's titlebar and height should not change the phone fixture.
@interface StyleGalleryPhone : SGRStyleGallery
@end
@implementation StyleGalleryPhone
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(47, 0, 34, 0); }
@end

@interface ChoiceGalleryPhone : SGVisualGallery<UIView *>
@end
@implementation ChoiceGalleryPhone
- (UIEdgeInsets)safeAreaInsets {
    return self.bounds.size.width > self.bounds.size.height ?
        UIEdgeInsetsMake(0, 47, 21, 47) : UIEdgeInsetsMake(20, 0, 0, 0);
}
@end

static void checkChoiceGallery(UIWindow *window, BOOL rtl) {
    SGVisualGallery *gallery = [[ChoiceGalleryPhone alloc] initWithFrame:CGRectMake(0, 0, 320, 568)
        title:@"Style" names:@[@"One", @"Two", @"Three", @"Four"]];
    gallery.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    gallery.notes = @[@"First", @"Second", @"Third", @"Fourth"];
    gallery.selectedIndex = 1;
    gallery.savedIndex = 2;
    __block NSInteger previews = 0;
    gallery.makePreview = ^UIView *(NSInteger index, CGSize size) {
        previews++;
        return [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    };
    [window addSubview:gallery];
    [gallery layoutIfNeeded];
    UIPageControl *dots = [gallery valueForKey:@"dots"];
    SGGalleryNoteButton *note = [gallery valueForKey:@"note"];
    UIButton *apply = [gallery valueForKey:@"apply"];
    UIView *focused = gallery.focusedPreview;
    HARNESS_CHECK(previews == 3 && focused && [[gallery valueForKey:@"edit"] isHidden]);
    HARNESS_CHECK([dots indicatorImageForPage:2] && !(dots.accessibilityTraits & UIAccessibilityTraitSelected));
    HARNESS_CHECK([note.caption.text isEqual:@"Second"]);
    HARNESS_CHECK(note.caption.numberOfLines == 2 && note.icon.image);
    HARNESS_CHECK([note.accessibilityLabel isEqual:note.caption.text] && (note.accessibilityTraits & UIAccessibilityTraitButton));
    for (NSValue *size in @[[NSValue valueWithCGSize:CGSizeMake(320, 568)],
                            [NSValue valueWithCGSize:CGSizeMake(844, 390)],
                            [NSValue valueWithCGSize:CGSizeMake(390, 844)]]) {
        gallery.frame = (CGRect){CGPointZero, size.CGSizeValue};
        [gallery layoutIfNeeded];
        CGRect safe = UIEdgeInsetsInsetRect(gallery.bounds, gallery.safeAreaInsets);
        CGRect card = [focused convertRect:focused.bounds toView:gallery];
        UIScrollView *pages = [gallery valueForKey:@"pages"];
        CGFloat peek = (pages.superview.bounds.size.width + card.size.width) / 2 - pages.bounds.size.width;
        HARNESS_CHECK(peek >= 43.99);
        HARNESS_CHECK(previews == 3 && gallery.focusedPreview == focused && CGSizeEqualToSize(focused.bounds.size, size.CGSizeValue));
        HARNESS_CHECK(CGRectContainsRect(safe, card) && fabs(CGRectGetMidX(card) - CGRectGetMidX(safe)) < 1);
        HARNESS_CHECK(CGRectGetMinY(dots.frame) >= CGRectGetMaxY(card) - .1);
        HARNESS_CHECK(CGRectGetMinY(note.frame) >= CGRectGetMaxY(dots.frame) - .1);
        [note layoutIfNeeded];
        CGRect label = note.caption.frame, icon = note.icon.frame;
        HARNESS_CHECK(CGRectContainsRect(note.bounds, label) && !CGRectIsEmpty(label));
        HARNESS_CHECK(CGRectContainsRect(note.bounds, icon) && !CGRectIsEmpty(icon));
        CGFloat gap = rtl ? CGRectGetMinX(icon) - CGRectGetMaxX(label) : CGRectGetMinX(label) - CGRectGetMaxX(icon);
        if (fabs(gap - 6) >= .1) NSLog(@"Gallery description rtl=%d size=%@ icon=%@ label=%@ gap=%g",
            rtl, NSStringFromCGSize(size.CGSizeValue), NSStringFromCGRect(icon), NSStringFromCGRect(label), gap);
        HARNESS_CHECK(fabs(gap - 6) < .1);
        HARNESS_CHECK(CGRectGetMinY(apply.frame) >= CGRectGetMaxY(note.frame) - .1);
        HARNESS_CHECK(CGRectContainsRect(safe, apply.frame) && fabs(apply.center.x - CGRectGetMidX(safe)) < 1);
    }
    gallery.selectedIndex = gallery.savedIndex;
    HARNESS_CHECK([note.caption.text isEqual:@"Third"] && [note.accessibilityLabel isEqual:@"Third"] && (dots.accessibilityTraits & UIAccessibilityTraitSelected));
    gallery.savedIndex = NSNotFound;
    HARNESS_CHECK(![dots indicatorImageForPage:2] && !(dots.accessibilityTraits & UIAccessibilityTraitSelected));
    gallery.notes = nil;
    [gallery layoutIfNeeded];
    HARNESS_CHECK(note.hidden && fabs(CGRectGetMinY(apply.frame) - CGRectGetMaxY(dots.frame)) < 1);
    [gallery removeFromSuperview];
}

static void checkGallery(UIWindow *window, BOOL rtl) {
    checkChoiceGallery(window, rtl);
    SGRStyleGallery *gallery = [[StyleGalleryPhone alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    gallery.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    __block NSInteger set = -1, backs = 0, previews = 0, focuses = 0, blurs = 0, refreshes = 0;
    __weak SGRStyleGallery *weakGallery = gallery;
    gallery.onFocusChanged = ^{
        if (weakGallery.focusedPreview) focuses++;
        else blurs++;
    };
    gallery.onSet = ^(NSInteger index) { set = index; };
    gallery.onBack = ^{ backs++; };
    gallery.makePreview = ^SGRStyleSurface *(NSInteger index, CGSize size) {
        previews++;
        HARNESS_CHECK(size.width == 390 && size.height == 844);
        SGRStyleSurface *sample = SGRMakeStyle(index, size, YES);
        HARNESS_CHECK(sample.preview && !sample.userInteractionEnabled && !sample.moving);
        return sample;
    };
    gallery.refreshPreview = ^(SGRStyleSurface *sample, NSInteger index) {
        HARNESS_CHECK(sample.preview && !sample.moving);
        refreshes++;
    };
    gallery.selectedIndex = SGRStyleArc;
    gallery.options = [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"Option" image:nil identifier:nil handler:^(UIAction *action) {}]]];
    [window addSubview:gallery];
    [gallery layoutIfNeeded];
    UIScrollView *pages = [gallery valueForKey:@"pages"];
    UIPageControl *dots = [gallery valueForKey:@"dots"];
    UIButton *edit = [gallery valueForKey:@"edit"];
    UIButton *apply = [gallery valueForKey:@"apply"];
    UIButton *back = [gallery valueForKey:@"back"];
    UIView *viewport = pages.superview;
    HARNESS_CHECK(gallery.accessibilityViewIsModal && pages.pagingEnabled && pages.delegate == gallery);
    HARNESS_CHECK(edit.enabled && edit.showsMenuAsPrimaryAction && edit.menu.children.count == 1);
    HARNESS_CHECK(dots.numberOfPages == SGRStyleCount() && dots.currentPage == SGRStyleArc);
    HARNESS_CHECK(previews == 3 && focuses == 1 && !repeating(pages.layer));
    HARNESS_CHECK([gallery.currentPreview isKindOfClass:SGRStylePoster.class]);
    HARNESS_CHECK(dots.transform.a >= .7 && dots.frame.size.height >= 43.9);
    HARNESS_CHECK([dots indicatorImageForPage:SGRStyleArc] && (dots.accessibilityTraits & UIAccessibilityTraitSelected));
    HARNESS_CHECK(edit.bounds.size.height >= 38 && edit.bounds.size.height <= 44);
    HARNESS_CHECK([edit pointInside:CGPointMake(12, (edit.bounds.size.height - 44) / 2 + .5) withEvent:nil]);
    for (UIButton *button in @[back, edit, apply]) {
        CGPoint edge = CGPointMake(button.center.x, button.center.y - 21);
        HARNESS_CHECK([[gallery hitTest:edge withEvent:nil] isDescendantOfView:button]);
    }
    HARNESS_CHECK([[gallery hitTest:dots.center withEvent:nil] isDescendantOfView:dots]);
    HARNESS_CHECK((edit.center.x > apply.center.x) == rtl);
    for (NSNumber *x in @[@8, @195, @382])
        HARNESS_CHECK([[gallery hitTest:CGPointMake(x.doubleValue, viewport.center.y) withEvent:nil] isDescendantOfView:pages]);
    CGRect fullWidth = viewport.frame;
    viewport.frame = CGRectInset(fullWidth, 24, 0);
    HARNESS_CHECK([gallery hitTest:CGPointMake(8, viewport.center.y) withEvent:nil] == pages);
    HARNESS_CHECK([gallery hitTest:CGPointMake(8, viewport.center.y + viewport.bounds.size.height / 2 + 8)
                         withEvent:nil] != pages);
    viewport.frame = fullWidth;
    CGFloat stride = pages.bounds.size.width;
    HARNESS_CHECK(stride > 0 && stride < gallery.bounds.size.width);
    HARNESS_CHECK(fabs(pages.contentOffset.x - stride * (rtl ? 1 : 5)) < 1);
    gallery.motionEnabled = YES;
    UIView *outgoing = gallery.currentCard;
    UIView *scaleParent = outgoing.subviews.firstObject;
    [gallery presentCards];
    [gallery scrollViewWillBeginDragging:pages];
    HARNESS_CHECK(![gallery valueForKey:@"zoom"] && CGAffineTransformIsIdentity(viewport.transform));
    HARNESS_CHECK(outgoing.layer.cornerRadius > 0 && edit.alpha == 1 && !gallery.focusedPreview && blurs == 1);
    pages.contentOffset = CGPointMake(stride * (rtl ? 1.65 : 4.35), 0);
    HARNESS_CHECK(previews == 3 && focuses == 1 && outgoing.transform.a < gallery.currentCard.transform.a);
    [gallery reloadPreviews];
    [gallery reloadPreviews];
    HARNESS_CHECK(previews == 3 && refreshes == 0);
    pages.contentOffset = CGPointMake(stride * (rtl ? 2 : 4), 0);
    HARNESS_CHECK(previews == 4 && refreshes == 0 && !gallery.focusedPreview);
    [gallery scrollViewDidEndDragging:pages willDecelerate:NO];
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleBedside && dots.currentPage == SGRStyleBedside);
    HARNESS_CHECK(previews == 4 && refreshes == 2 && set == -1 && !backs);
    HARNESS_CHECK(focuses == 2 && [gallery.currentPreview isKindOfClass:SGRStyleBed.class]);
    HARNESS_CHECK(CGAffineTransformIsIdentity(gallery.currentCard.transform) &&
                  outgoing.transform.a > .94 && outgoing.transform.a < .97);
    HARNESS_CHECK([dots indicatorImageForPage:SGRStyleArc] && !(dots.accessibilityTraits & UIAccessibilityTraitSelected));
    gallery.motionEnabled = NO;
    HARNESS_CHECK(CGAffineTransformIsIdentity(outgoing.transform));
    dots.currentPage = SGRStyleVinyl;
    [dots sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleVinyl && [dots.accessibilityLabel isEqual:SGRStyleName(SGRStyleVinyl)]);
    HARNESS_CHECK(outgoing.tag == SGRStyleCinema + 1 && outgoing.subviews.firstObject == scaleParent);
    NSInteger before = previews;
    UIView *vinyl = gallery.currentCard.subviews.firstObject;
    [gallery reloadPreviews];
    HARNESS_CHECK(previews == before && refreshes == 5 && gallery.currentCard.subviews.firstObject == vinyl);
    HARNESS_CHECK(focuses == 3 && [gallery.currentPreview isKindOfClass:SGRStyleTurntable.class]);
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleVinyl && !repeating(pages.layer));
    [apply sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(set == SGRStyleVinyl);
    for (NSInteger index = 0; index < SGRStyleCount(); index++) {
        gallery.selectedIndex = index;
        [gallery layoutIfNeeded];
        HARNESS_CHECK(dots.currentPage == index && [dots.accessibilityLabel isEqual:SGRStyleName(index)]);
        HARNESS_CHECK(gallery.focusedPreview == gallery.currentPreview);
        NSInteger previous = refreshes;
        [gallery reloadPreviews];
        HARNESS_CHECK(refreshes - previous == (index == 0 || index == SGRStyleCount() - 1 ? 2 : 3));
        UIView *card = nil;
        for (UIView *child in pages.subviews) if (child.tag == index + 1) card = child;
        HARNESS_CHECK(card.subviews.count == 1 && !card.userInteractionEnabled && card.clipsToBounds);
        HARNESS_CHECK(fabs(card.center.x - CGRectGetMidX(pages.bounds)) < 1 && !repeating(card.layer));
        SGRStyleSurface *face = (id)card.subviews.firstObject.subviews.firstObject;
        HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(face.margins, gallery.safeAreaInsets));
        if (index == SGRStyleCinema) checkCinema((id)face);
        [gallery showCards:NO];
        CGRect full = [face convertRect:face.bounds toView:gallery];
        HARNESS_CHECK(fabs(full.origin.x) < .01 && fabs(full.origin.y) < .01);
        HARNESS_CHECK(fabs(full.size.width - 390) < .01 && fabs(full.size.height - 844) < .01);
        [gallery showCards:YES];
        CGRect compact = [face convertRect:face.bounds toView:gallery];
        HARNESS_CHECK(fabs(compact.size.width - 390 * .72) < .01 && fabs(compact.size.height - 844 * .72) < .01);
        HARNESS_CHECK(fabs(dots.center.y - CGRectGetMaxY(compact) - 22) < 1);
        HARNESS_CHECK(fabs(CGRectGetMinY(edit.frame) - CGRectGetMaxY(compact) - 44) < 1);
    }
    [back sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(backs == 1 && set == SGRStyleVinyl && [gallery accessibilityPerformEscape] && backs == 2);

    // Catch a flick before it settles, cross a midpoint twice, pass the
    // final page and reverse. Every visible neighbor must be present even
    // if the previous deceleration callback arrives during the second drag.
    gallery.motionEnabled = YES;
    gallery.selectedIndex = SGRStyleClassic;
    NSInteger oldFocuses = focuses, oldBlurs = blurs, oldRefreshes = refreshes;
    before = previews;
    [gallery scrollViewWillBeginDragging:pages];
    pages.contentOffset = CGPointMake(stride * (rtl ? 2.35 : 3.65), 0);
    [gallery scrollViewDidEndDragging:pages willDecelerate:YES];
    [gallery reloadPreviews];
    HARNESS_CHECK(!gallery.focusedPreview && refreshes == oldRefreshes);
    StyleTouch *tap = [StyleTouch new];
    tap.point = CGPointMake(CGRectGetMidX(viewport.bounds), CGRectGetMidY(viewport.bounds));
    [gallery tapCard:(id)tap];
    HARNESS_CHECK(set == SGRStyleVinyl && !gallery.focusedPreview);
    [gallery scrollViewWillBeginDragging:pages];
    [gallery scrollViewDidEndDecelerating:pages];
    CGFloat reach = (viewport.bounds.size.width + gallery.currentCard.bounds.size.width) / 2;
    for (NSNumber *step in @[@3.49, @3.51, @3.49, @3.65, @3.94, @4.97, @6.03, @5.54, @4.06, @4]) {
        CGFloat position = step.doubleValue;
        pages.contentOffset = CGPointMake(stride * (rtl ? 6 - position : position), 0);
        HARNESS_CHECK(!gallery.focusedPreview && gallery.currentPreview && focuses == oldFocuses && blurs == oldBlurs + 1);
        HARNESS_CHECK(gallery.selectedIndex == lround(position) && dots.currentPage == gallery.selectedIndex);
        if (position < 3.9) HARNESS_CHECK(previews == before);
        for (NSInteger page = 0; page < SGRStyleCount(); page++) {
            if (fabs(page * stride - pages.contentOffset.x) >= reach) continue;
            NSInteger index = rtl ? SGRStyleCount() - 1 - page : page;
            UIView *visible = nil;
            for (UIView *card in pages.subviews) if (card.tag == index + 1) visible = card;
            HARNESS_CHECK(visible.subviews.count == 1 && fabs(visible.center.x - (page + .5) * stride) < 1);
        }
    }
    [gallery scrollViewDidEndDragging:pages willDecelerate:YES];
    [gallery scrollViewDidEndDecelerating:pages];
    HARNESS_CHECK(focuses == oldFocuses + 1 && gallery.focusedPreview == gallery.currentPreview);
    HARNESS_CHECK(previews == before + 3 && refreshes == oldRefreshes + 1);

    // Set while the dots are still sliding must apply the tapped choice.
    dots.currentPage = SGRStyleClassic;
    [dots sendActionsForControlEvents:UIControlEventValueChanged];
    [apply sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(set == SGRStyleClassic && gallery.selectedIndex == set && gallery.focusedPreview);
    dots.currentPage = SGRStyleCinema;
    [dots sendActionsForControlEvents:UIControlEventValueChanged];
    gallery.motionEnabled = NO;
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleCinema && gallery.focusedPreview && !repeating(pages.layer));
    HARNESS_CHECK(fabs(pages.contentOffset.x - stride * (rtl ? 4 : 2)) < 1);

    // The gutter is inert, a neighbor moves into focus, and only tapping
    // the focused preview confirms. No card owns its own touch handlers.
    set = -1;
    CGFloat middle = CGRectGetMidX(viewport.bounds), midY = CGRectGetMidY(viewport.bounds);
    tap.point = CGPointMake(middle + (rtl ? -1 : 1) * stride / 2, midY);
    [gallery tapCard:(id)tap];
    HARNESS_CHECK(set == -1 && gallery.selectedIndex == SGRStyleCinema);
    tap.point = CGPointMake(rtl ? 8 : viewport.bounds.size.width - 8, midY);
    [gallery tapCard:(id)tap];
    HARNESS_CHECK(set == -1 && gallery.selectedIndex == SGRStyleClassic);
    tap.point = CGPointMake(middle, midY);
    [gallery tapCard:(id)tap];
    HARNESS_CHECK(set == SGRStyleClassic);

    // Interrupt opening with a quick Set, then switch off motion mid-zoom.
    // The handoff must finish exactly once, including the no-animation path.
    __block NSInteger finishes = 0;
    gallery.motionEnabled = YES;
    [gallery presentCards];
    [gallery dismissToIndex:gallery.selectedIndex completion:^{ finishes++; }];
    gallery.motionEnabled = NO;
    [gallery dismissToIndex:gallery.selectedIndex completion:^{ finishes++; }];
    [apply sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(set == SGRStyleClassic && !gallery.focusedPreview);
    HARNESS_CHECK(finishes == 1 && !gallery.superview && ![gallery valueForKey:@"zoom"]);
}

// Drive the real scroll delegate synchronously. Split ordinary transform
// updates from the samples that also construct and lay out an entering card.
// This measures app-side work on Catalyst, excluding GPU display and Spotify.
static int compareSample(const void *a, const void *b) {
    double lhs = *(const double *)a, rhs = *(const double *)b;
    return (lhs > rhs) - (lhs < rhs);
}

static void measureGallery(UIWindow *window) {
    SGRStyleGallery *gallery = [[StyleGalleryPhone alloc] initWithFrame:CGRectMake(0, 0, 393, 852)];
    gallery.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
    gallery.motionEnabled = YES;
    __block NSInteger built = 0, entering = 0;
    __block double madeAt = 0;
    UIImage *art = [UIImage systemImageNamed:@"music.note"];
    gallery.makePreview = ^SGRStyleSurface *(NSInteger index, CGSize size) {
        built++;
        entering = index;
        SGRStyleSurface *face = SGRMakeStyle(index, size, YES);
        face.title.text = @"An example track";
        face.artist.text = @"An artist";
        face.art.image = art;
        [face updateContent];
        [face displayPosition:68 duration:224];
        madeAt = CACurrentMediaTime();
        return face;
    };
    [window addSubview:gallery];
    [gallery layoutIfNeeded];
    UIScrollView *pages = [gallery valueForKey:@"pages"];
    HARNESS_CHECK(built == 2 && pages.bounds.size.width > 0);
    enum { samples = 144, passes = 4 };
    // Wall time includes any period for which a shared runner preempts
    // the main thread. Report that separately from work on this thread.
    double times[2][passes * samples], cpu[2][passes * samples];
    size_t counts[2] = {0, 0};
    double create[SGRStyleEnd] = {0}, present[SGRStyleEnd] = {0};
    unsigned mounts[SGRStyleEnd] = {0};
    CGFloat travel = (SGRStyleCount() - 1) * pages.bounds.size.width;
    for (int pass = 0; pass < passes; pass++) {
        NSInteger initial = built;
        [gallery scrollViewWillBeginDragging:pages];
        for (int i = 1; i <= samples; i++) @autoreleasepool {
            CGFloat fraction = (CGFloat)i / samples;
            NSInteger last = built;
            uint64_t threadStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID);
            CFTimeInterval start = CACurrentMediaTime();
            pages.contentOffset = CGPointMake(travel * (pass % 2 ? 1 - fraction : fraction), 0);
            [gallery layoutIfNeeded];
            CFTimeInterval end = CACurrentMediaTime();
            uint64_t threadTime = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - threadStart;
            int mounting = last != built;
            cpu[mounting][counts[mounting]] = threadTime / 1e6;
            if (mounting) {
                mounts[entering]++;
                create[entering] += (madeAt - start) * 1000;
                present[entering] += (end - madeAt) * 1000;
            }
            times[mounting][counts[mounting]++] = (end - start) * 1000;
        }
        [gallery scrollViewDidEndDragging:pages willDecelerate:NO];
        HARNESS_CHECK(gallery.selectedIndex == (pass % 2 ? 0 : SGRStyleCount() - 1));
        HARNESS_CHECK(built - initial == SGRStyleCount() - 2);
    }
    for (int i = 0; i < 2; i++) {
        size_t n = counts[i];
        HARNESS_CHECK(n);
        qsort(cpu[i], n, sizeof(double), compareSample);
        printf("gallery CPU thread %s n=%zu median=%.3fms p95=%.3fms max=%.3fms\n", i ? "mount" : "scroll",
            n, cpu[i][n / 2], cpu[i][(n - 1) * 95 / 100], cpu[i][n - 1]);
        qsort(times[i], n, sizeof(double), compareSample);
        printf("gallery CPU wall %s n=%zu median=%.3fms p95=%.3fms max=%.3fms\n", i ? "mount" : "scroll",
            n, times[i][n / 2], times[i][(n - 1) * 95 / 100], times[i][n - 1]);
    }
    for (NSInteger i = 0; i < SGRStyleCount(); i++) if (mounts[i])
        printf("gallery CPU %s n=%u mean through factory=%.3fms mean attach/layout=%.3fms\n",
            SGRStyleName(i).UTF8String, mounts[i], create[i] / mounts[i], present[i] / mounts[i]);
    [gallery removeFromSuperview];
}

@interface StyleCheckScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation StyleCheckScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(SGRStyleCount() == 7);
        for (NSInteger x = 0; x <= 300; x++) {
            HARNESS_CHECK(SGRHoldBrowsesStyles(x, 300, NO));
            HARNESS_CHECK(SGRHoldBrowsesStyles(x, 300, YES) == (x > 100 && x < 200));
        }
        HARNESS_CHECK(!SGRHoldBrowsesStyles(-1, 300, NO) && !SGRHoldBrowsesStyles(301, 300, YES));
        HARNESS_CHECK(!SGRHoldBrowsesStyles(0, 0, NO));
        for (NSInteger style = 0; style < SGRStyleCount(); style++) @autoreleasepool {
            printf("Checking %s\n", SGRStyleName(style).UTF8String);
            fflush(stdout);
            checkSurface(self.window, style, CGSizeMake(320, 568), UIEdgeInsetsMake(20, 0, 0, 0));
            if (style == SGRStyleClassic || style == SGRStyleVinyl)
                checkSurface(self.window, style, CGSizeMake(393, 852), UIEdgeInsetsMake(59, 0, 34, 0));
            checkSurface(self.window, style, CGSizeMake(430, 932), UIEdgeInsetsMake(59, 0, 34, 0));
        }
        checkSungText();
        checkSeekReports();
        for (NSInteger style = 0; style < SGRStyleCount(); style++) @autoreleasepool {
            checkReadingMotion(self.window, style);
        }
        checkReading(self.window);
        checkGallery(self.window, NO);
        checkGallery(self.window, YES);
        measureGallery(self.window);
        puts("player styles: 7 surfaces, seek and gallery -- PASS");
        fflush(stdout);
        exit(0);
    });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
