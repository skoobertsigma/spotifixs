#import <UIKit/UIKit.h>

// A navigation title view while the device player owns playback.
@interface SGLocalMusicControls : UIView
- (instancetype)initWithOwner:(UIViewController *)owner;
@end
