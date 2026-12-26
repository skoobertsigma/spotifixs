#import <UIKit/UIKit.h>

@interface SGRModeTabSurface : UIView
@end

@interface SGRLegacyLens : UIView
@property(nonatomic, readonly) CALayer *accentMask;
@property(nonatomic, weak) UIView *normalInk, *selectedInk;
- (void)place:(CGRect)rect raised:(BOOL)raised animate:(BOOL)animate;
- (void)stop;
@end
