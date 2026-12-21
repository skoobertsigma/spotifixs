#import <UIKit/UIKit.h>

// A small waveform next to the playback status. It rises once when a feature switches on.
@interface SGBrandLightView : UIView
- (void)setLive:(BOOL)live animated:(BOOL)animated;
@end
