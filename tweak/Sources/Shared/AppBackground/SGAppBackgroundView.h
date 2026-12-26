#import "Settings/SGPageTheme.h"

@interface SGAppBackgroundView : UIView
- (void)refresh:(id<SGPageTheme>)theme;
- (void)coverBacking:(CALayer *)backing;
- (CALayer *)sceneIn:(UIView *)container;
@end

static NSNotificationName const SGBackgroundHostDidChange = @"SGBackgroundHostDidChange";
SGAppBackgroundView *SGBackgroundForRoot(UIView *root);
CALayer *SGBackgroundSceneIn(UIView *container);
