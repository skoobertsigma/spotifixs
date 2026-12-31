#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Player/PlayerTrackMotion.h"
#import "Redesigned/Navbar/Navbar.h"
#import <objc/runtime.h>
#import "../harness-fail.h"

static NSMutableDictionary *prefs;
static BOOL redesigned = YES;
NSInteger SGInt(NSString *key, NSInteger fallback) { return prefs[key] ? [prefs[key] integerValue] : fallback; }
BOOL SGEnabled(NSString *key) { return SGInt(key, YES); }
BOOL SGRedesignedUI(void) { return redesigned; }
double SGHapticsStrength(NSString *key) { return 1; }
UIColor *SGRAccentColor(void) { return nil; }

static void motion(void) {
    SGRMotionMode normal = SGRResolveMotion(SGRMotionPreference(), NO, NO);
    HARNESS_CHECK(normal == SGRMotionStandard);
    SGRMotionTiming press = SGRMotionToken(SGRMotionPress, normal);
    HARNESS_CHECK(press.duration == .32 && press.damping == .62);
    HARNESS_CHECK(SGRMotionToken(SGRMotionLayout, normal).duration == .45);
    HARNESS_CHECK(SGRMotionToken(SGRMotionBar, normal).duration == .26);
    HARNESS_CHECK(SGRMotionToken(SGRMotionFade, normal).duration == .35);
    prefs[SGRKeyMotionMode] = @(SGRMotionSnappy);
    SGRMotionMode quick = SGRResolveMotion(SGRMotionPreference(), NO, NO);
    press = SGRMotionToken(SGRMotionPress, quick);
    HARNESS_CHECK(press.duration == .24 && press.damping == 1);
    HARNESS_CHECK(SGRMotionToken(SGRMotionFade, quick).duration < .35);
    HARNESS_CHECK(SGRResolveMotion(quick, YES, NO) == SGRMotionReduced);
    HARNESS_CHECK(SGRResolveMotion(quick, NO, YES) == SGRMotionReduced);
    prefs[SGRKeyMotionMode] = @(SGRMotionReduced);
    HARNESS_CHECK(SGRReduceMotion());
    HARNESS_CHECK(SGRMotionToken(SGRMotionFade, SGRCurrentMotion()).duration == .35);
    for (NSNumber *role in @[@(SGRMotionLayout), @(SGRMotionPress), @(SGRMotionBar)]) {
        __block int state = 0;
        SGRAnimate(role.integerValue, ^{ state = 1; }, ^(BOOL finished) {
            HARNESS_CHECK(finished && state == 1);
            state = 2;
        });
        HARNESS_CHECK(state == 2);
    }
    __block BOOL settled = NO;
    SGRAnimateLayout(nil, ^{}, ^(BOOL finished) { settled = finished; });
    HARNESS_CHECK(settled);
}

static void trackExchange(void) {
    // A → B → A is a forward skip unless the second A is the same occurrence.
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(@"A", @"old", @"A", @"new"));
    HARNESS_CHECK(SGRTrackOccurrenceMatches(@"A", @"old", @"A", @"old"));
    HARNESS_CHECK(SGRTrackOccurrenceMatches(@"A", @"old", @"A", nil));
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(@"A", nil, @"B", nil));
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(nil, nil, nil, nil));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *art = [CALayer layer], *title = [CALayer layer];
    CGRect original = CGRectMake(0, -24, 354, 354);
    for (NSInteger i = 0; i < 4; ++i) {
        BOOL back = i & 1, rtl = (i & 2) != 0;
        CGFloat sign = back != rtl ? -1 : 1;
        CALayer *old = [CALayer layer];
        old.frame = original;
        SGRSlideTrack(art, title, old, back, rtl, i ? SGRMotionSnappy : SGRMotionStandard);
        CAAnimationGroup *entry = (id)[art animationForKey:@"retrine.track"];
        CAAnimationGroup *labels = (id)[title animationForKey:@"retrine.track"];
        CABasicAnimation *shift = (id)entry.animations.firstObject;
        CABasicAnimation *follow = (id)labels.animations.firstObject;
        HARNESS_CHECK([shift.keyPath isEqual:@"transform.translation.x"] && shift.additive);
        HARNESS_CHECK([shift.fromValue doubleValue] == sign * (354 + 2 * SGRGrid));
        HARNESS_CHECK([follow.fromValue doubleValue] == sign * SGRGrid && labels.duration < entry.duration);
        HARNESS_CHECK(entry.duration == (i ? SGRCrossfade * .75 : SGRCrossfade));
        HARNESS_CHECK(art.sublayers.count == 1 && old.superlayer == art);
        HARNESS_CHECK(CGRectEqualToRect(CGRectOffset(old.frame, [shift.fromValue doubleValue], 0), original));
        HARNESS_CHECK(CATransform3DIsIdentity(art.transform) && CATransform3DIsIdentity(title.transform));
    }
    // Interrupt before the first transaction commits. No old art or model transform may survive.
    SGRSlideTrack(art, title, nil, NO, NO, SGRMotionStandard);
    CAAnimationGroup *fallback = (id)[art animationForKey:@"retrine.track"];
    HARNESS_CHECK(!art.sublayers.count && fallback.duration == SGRMotionToken(SGRMotionRespond, SGRMotionStandard).duration);
    SGRSlideTrack(nil, title, nil, NO, NO, SGRMotionStandard);
    HARNESS_CHECK(!art.animationKeys.count && [title animationForKey:@"retrine.track"]);
    SGRSlideTrack(art, title, [CALayer layer], NO, NO, SGRMotionReduced);
    HARNESS_CHECK(!art.sublayers.count && !art.animationKeys.count && !title.animationKeys.count);
    [CATransaction commit];
}

static NSMutableArray *taps;
static void selection(id self, SEL cmd) { [taps addObject:@"selection"]; }
static void impact(id self, SEL cmd) { [taps addObject:@"impact"]; }
static void scaledImpact(id self, SEL cmd, CGFloat intensity) { [taps addObject:@(intensity)]; }

static void haptics(void) {
    taps = [NSMutableArray array];
    method_setImplementation(class_getInstanceMethod(UISelectionFeedbackGenerator.class, @selector(selectionChanged)), (IMP)selection);
    method_setImplementation(class_getInstanceMethod(UIImpactFeedbackGenerator.class, @selector(impactOccurred)), (IMP)impact);
    method_setImplementation(class_getInstanceMethod(UIImpactFeedbackGenerator.class, @selector(impactOccurredWithIntensity:)), (IMP)scaledImpact);
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackAdd);
    SGRPlayHaptic(SGRHapticImpact);
    HARNESS_CHECK(([taps isEqual:@[@"selection", @0.8, @"impact"]]));
    [taps removeAllObjects];
    prefs[SGRKeyHapticPolicy] = @(SGRHapticLight);
    SGPlayFeedback(SGFeedbackRelease);
    SGRPlayHaptic(SGRHapticImpact);
    HARNESS_CHECK(([taps isEqual:@[@"selection", @"selection"]]));
    [taps removeAllObjects];
    prefs[SGRKeyNavbarHaptics] = @NO;
    SGRPlayTabSelection();
    prefs[SGRKeyNavbarHaptics] = @YES;
    prefs[SGKeyControlHaptics] = @NO;
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackSkip);
    HARNESS_CHECK(!taps.count);
    SGRPlayHaptic(SGRHapticSelection);
    HARNESS_CHECK([taps isEqual:@[@"selection"]]);
    [taps removeAllObjects];
    prefs[SGKeyControlHaptics] = @YES;
    prefs[SGRKeyHapticPolicy] = @(SGRHapticOff);
    SGRPlayTabSelection();
    SGPlayFeedback(SGFeedbackSkip);
    SGRPlayHaptic(SGRHapticSelection);
    HARNESS_CHECK(!taps.count);
    redesigned = NO;
    SGPlayFeedback(SGFeedbackSkip);
    HARNESS_CHECK([taps isEqual:@[@1]]);
}

int main(void) {
    @autoreleasepool {
        prefs = [NSMutableDictionary dictionary];
        motion();
        trackExchange();
        haptics();
        puts("PASS motion tiers, reduced completions, feedback tiers, tab and Controls gates, native isolation");
    }
    return 0;
}
