#import <UIKit/UIKit.h>

// Main thread. Only for outcomes Retrine owns, never for forwarded menu actions.
@interface SGGlassNotice : UIView
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol;
@end

// A drawn badge uses the notice tint. A nil image falls back to the symbol. Zero uses the usual reading time.
@interface SGGlassNotice (Badge)
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail image:(UIImage *)image symbol:(NSString *)symbol;
+ (void)showIn:(UIWindow *)window title:(NSString *)title detail:(NSString *)detail image:(UIImage *)image symbol:(NSString *)symbol
          stay:(NSTimeInterval)stay;
@end

void SGShowQueueConfirmation(UIWindow *window, NSString *detail);
