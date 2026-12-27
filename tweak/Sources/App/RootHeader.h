#import <UIKit/UIKit.h>

// A single accessible heading combining the wordmark, current look and playback status.
// The DJ sends changes directly. The settings page also checks the AutoMix switch on its foreground tick.
@interface SGRootHeader : UIView
- (instancetype)initWithLook:(NSString *)look;
- (void)refresh;
@end
