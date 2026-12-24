#import "SGShaderPort.h"

// Only the real, visible glass can host the second viewport of the tab scene.
// The renderer owns both drawables and submits them on the same command buffer.
@protocol SGPortBarLighting <NSObject>
- (UIView *)sg_miniPlayerGlass;
@end
