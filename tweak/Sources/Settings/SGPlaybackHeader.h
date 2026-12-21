#import <UIKit/UIKit.h>

// A title and a short explanation above the playback settings. The mark lights up with the switch.
@interface SGPlaybackHeader : UIView
- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail
                         mark:(UIImage *(^)(BOOL on, CGFloat height))mark
                      enabled:(BOOL (^)(void))enabled;
- (void)refresh;
@end
