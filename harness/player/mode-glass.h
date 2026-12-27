#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Focused title and menu fixtures omit the glass renderer. Record which
// controls requested a backing, at the dimensions supplied by the player.
UIView *SGRPlaybackGlassInside(UIView *control, const void *key, CGSize size) {
    UIView *shape = objc_getAssociatedObject(control, key);
    if (!shape) {
        shape = [UIView new];
        shape.accessibilityIdentifier = @"fixture.player.glass";
        shape.userInteractionEnabled = NO;
        objc_setAssociatedObject(control, key, shape, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (control.subviews.firstObject != shape) [control insertSubview:shape atIndex:0];
    shape.bounds = (CGRect){CGPointZero, size};
    shape.center = CGPointMake(CGRectGetMidX(control.bounds), CGRectGetMidY(control.bounds));
    return shape;
}
