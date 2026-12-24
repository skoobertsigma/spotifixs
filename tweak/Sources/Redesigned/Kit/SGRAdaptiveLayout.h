#pragma once
#import <UIKit/UIKit.h>

// A wide phone in a short landscape window still needs the compact controls.
// Use the window traits for full-screen UI and the local traits for page headers.
static inline BOOL SGRRegularPhoneCanvas(UITraitCollection *traits) {
    return traits.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        traits.horizontalSizeClass == UIUserInterfaceSizeClassRegular &&
        traits.verticalSizeClass == UIUserInterfaceSizeClassRegular;
}

static inline BOOL SGRRegularCanvas(UITraitCollection *traits) {
    return SGRRegularPhoneCanvas(traits) || (traits.userInterfaceIdiom == UIUserInterfaceIdiomPad &&
        traits.horizontalSizeClass == UIUserInterfaceSizeClassRegular);
}

// UIKit 27.1's public reserved-region API, also for builds made with the iOS 26 SDK.
// Only the kind is constant. The region frame is local to the view and can
// change without a size change when the phone is partially folded.
@protocol SGRDivisionKind
+ (id)divisionRegionKind;
@end
@protocol SGRLayoutRegion
@property (nonatomic, readonly) CGRect frame;
@end
@protocol SGRRegionQuery
- (NSArray<id<SGRLayoutRegion>> *)reservedRegionsOfKind:(id)kind options:(NSUInteger)options;
@end

static inline CGRect SGRActiveFold(UIView *view) {
    if (@available(iOS 27.1, *)) {
        if (!view.window || view.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone) return CGRectNull;
        static id kind;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            Class cls = NSClassFromString(@"UIViewReservedRegionKind");
            if ([cls respondsToSelector:@selector(divisionRegionKind)])
                kind = [(Class<SGRDivisionKind>)cls divisionRegionKind];
        });
        if (kind && [view respondsToSelector:@selector(reservedRegionsOfKind:options:)]) {
            for (id<SGRLayoutRegion> region in [(id<SGRRegionQuery>)view reservedRegionsOfKind:kind options:0]) {
                CGRect frame = region.frame;
                if (CGRectIntersectsRect(view.bounds, frame)) return frame;
            }
        }
    }
    return CGRectNull;
}

// Bars and header artwork can extend under the camera or side controls. Account
// for each edge independently, without insetting a frame the host already inset.
static inline CGRect SGRFitHorizontalSafeArea(UIView *view, CGRect frame) {
    UIEdgeInsets edges = view.safeAreaInsets;
    CGFloat left = MAX(CGRectGetMinX(frame), CGRectGetMinX(view.bounds) + edges.left);
    CGFloat right = MIN(CGRectGetMaxX(frame), CGRectGetMaxX(view.bounds) - edges.right);
    return CGRectMake(left, frame.origin.y, MAX(0, right - left), frame.size.height);
}
