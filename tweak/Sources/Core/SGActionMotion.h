#import "SGMotion.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// The full player's glyph already tracks the finger. Its press object doubles
// as the signal to skip a second animation on the underlying native button.
static inline const void *SGPressFeedbackKey(void) {
    return (const void *)sel_registerName("sg_glyphPressFeedback");
}

static inline BOOL SGHasPressFeedback(UIView *view) {
    return view && objc_getAssociatedObject(view, SGPressFeedbackKey()) != nil;
}

typedef NS_ENUM(NSInteger, SGActionKind) {
    SGActionPlay, SGActionBack, SGActionForward, SGActionToggle, SGActionAdd, SGActionSelect,
};

static NSString *const SGActionPulseKey = @"sg.action.pulse";

// Additive transforms leave the layout, hit area and any in-flight UIKit
// transition alone. A repeat tap replaces the previous pulse on this layer.
static inline void SGActionPulse(CALayer *layer, SGActionKind kind) {
    if (!layer) return;
    SGRMotionMode mode = SGEffectiveMotion();
    if (mode == SGRMotionReduced || !UIView.areAnimationsEnabled) {
        [layer removeAnimationForKey:SGActionPulseKey];
        return;
    }
    CGFloat dip = 0.90, lift = 1.035, dx = 0;
    switch (kind) {
        case SGActionBack:    dx = -3; dip = 0.96; lift = 1; break;
        case SGActionForward: dx =  3; dip = 0.96; lift = 1; break;
        case SGActionAdd:     dip = 0.86; lift = 1.09; break;
        case SGActionSelect:  dip = 0.92; lift = 1.025; break;
        case SGActionToggle:  lift = 1.055; break;
        case SGActionPlay:    break;
    }
    BOOL quick = mode == SGRMotionSnappy;
    if (quick) lift = 1;
    CATransform3D down = CATransform3DMakeScale(dip, dip, 1);
    down.m41 = dx;
    NSValue *rest = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    NSValue *press = [NSValue valueWithCATransform3D:down];
    CAKeyframeAnimation *pulse = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    pulse.additive = YES;
    CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    if (lift > 1) {
        pulse.values = @[rest, press, [NSValue valueWithCATransform3D:CATransform3DMakeScale(lift, lift, 1)], rest];
        pulse.keyTimes = @[@0, @0.24, @0.62, @1];
        pulse.timingFunctions = @[ease, ease, ease];
    } else {
        pulse.values = @[rest, press, rest];
        pulse.keyTimes = @[@0, @0.36, @1];
        pulse.timingFunctions = @[ease, ease];
    }
    pulse.duration = quick ? 0.16 : (kind == SGActionAdd ? 0.31 : 0.255);
    [layer addAnimation:pulse forKey:SGActionPulseKey];
}
