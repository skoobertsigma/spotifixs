#import "Redesigned/Kit/SGRTokens.h"

// A repeat in a queue can have the same URI as the previous song. Preserve
// positions when both sources identify them, falling back for URI-only tracks.
static inline BOOL SGRTrackOccurrenceMatches(NSString *uri, NSString *uid, NSString *otherURI, NSString *otherUID) {
    return uri.length && [uri isEqual:otherURI] && (!uid.length || !otherUID.length || [uid isEqual:otherUID]);
}

// The mini player owns its own motion, independent of the full-screen cover pager.
static inline void SGRTrackMotion(UIView *cover, UIView *metadata, BOOL fadeCover) {
    static __weak CALayer *lastCover, *lastMetadata;
    NSString *key = @"retrine.track";
    [lastCover removeAnimationForKey:key];
    [lastMetadata removeAnimationForKey:key];
    lastCover = lastMetadata = nil;
    if (!cover.window || metadata.window != cover.window || !UIView.areAnimationsEnabled || SGRReduceMotion()) return;
    CABasicAnimation *enter = [CABasicAnimation animationWithKeyPath:@"transform.translation.y"];
    enter.additive = YES;
    enter.fromValue = @(SGRGrid);
    enter.toValue = @0;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @1;
    CAAnimationGroup *motion = [CAAnimationGroup animation];
    motion.animations = @[enter, fade];
    motion.duration = SGRMotionToken(SGRMotionFade, SGRCurrentMotion()).duration;
    motion.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    lastCover = cover.layer;
    lastMetadata = metadata.layer;
    [lastMetadata addAnimation:motion forKey:key];
    if (!fadeCover) motion.animations = @[enter];
    [lastCover addAnimation:motion forKey:key];
}

// A native swipe already carries both covers. For a stationary pager, move the
// new sleeve and its shadow together, with the old still one gutter behind.
// Both run on the same layer, so the gutter stays fixed throughout the ease.
static inline void SGRSlideTrack(CALayer *tilt, CALayer *title, CALayer *leaving,
                                 BOOL backwards, BOOL rtl, SGRMotionMode mode) {
    static __weak CALayer *lastTilt, *lastTitle, *lastStill;
    NSString *key = @"retrine.track";
    [lastTilt removeAnimationForKey:key];
    [lastTitle removeAnimationForKey:key];
    [lastStill removeFromSuperlayer];
    lastTilt = lastTitle = lastStill = nil;
    if (!title || mode == SGRMotionReduced) return;

    CGFloat sign = backwards != rtl ? -1 : 1;
    CGFloat travel = sign * (leaving ? CGRectGetWidth(leaving.bounds) + 2 * SGRGrid : 2 * SGRGrid);
    NSTimeInterval duration = SGRMotionToken(leaving ? SGRMotionFade : SGRMotionRespond, mode).duration;
    CAMediaTimingFunction *ease = [CAMediaTimingFunction functionWithControlPoints:.22 :.73 :.24 :1];
    CABasicAnimation *shift = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    shift.additive = YES;
    shift.fromValue = @(travel);
    shift.toValue = @0;
    shift.duration = duration;
    shift.timingFunction = ease;
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @(tilt.opacity);
    fade.duration = duration * .85;
    CAAnimationGroup *entry = [CAAnimationGroup animation];
    entry.animations = leaving ? @[shift] : @[shift, fade];
    entry.duration = duration;

    lastTilt = tilt;
    lastTitle = title;
    lastStill = leaving;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (leaving) {
        leaving.frame = CGRectOffset(leaving.frame, -travel, 0);
        [tilt addSublayer:leaving];
        CAKeyframeAnimation *exit = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        exit.values = @[@1, @1, @0];
        exit.keyTimes = @[@0, @.46, @1];
        exit.duration = duration;
        leaving.opacity = 0;
        [leaving addAnimation:exit forKey:key];
        [CATransaction setCompletionBlock:^{ [leaving removeFromSuperlayer]; }];
    }
    [tilt addAnimation:entry forKey:key];
    // Title and artist share a much shorter travel, leaving heart and More still.
    shift = [shift copy];
    fade = [fade copy];
    shift.fromValue = @(sign * SGRGrid);
    shift.duration = duration * .83;
    fade.duration = duration * .72;
    fade.toValue = @(title.opacity);
    entry.animations = @[shift, fade];
    entry.duration = shift.duration;
    [title addAnimation:entry forKey:key];
    [CATransaction commit];
}
