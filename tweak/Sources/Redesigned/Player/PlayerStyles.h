#import <UIKit/UIKit.h>

#define SGRKeyPlayerStyle @"spotifyglass.redesign.player.style"
#define SGRKeyStyleMotion @"spotifyglass.redesign.player.styleMotion"
#define SGRKeyStyleWords @"spotifyglass.redesign.player.styleWords"

// Presented by PlayerLyrics over its existing player. Share dismissal, artwork
// handoff and restoration of the underlying queue/lyrics with Immersive mode.
@interface SGRPlayerSession : UIViewController
@property (nonatomic, weak) UIView *source;
@property (nonatomic, copy) NSString *openingURI;
@property (nonatomic, strong) UIImage *openingCover;
@property (nonatomic, readonly) BOOL closing;
- (void)closeAnimated:(BOOL)animated;
- (void)restorePlayer;
- (void)stopRendering;
@end

@interface SGRStyleController : SGRPlayerSession
@end

UIAction *SGRPlayerStylesAction(UIView *source);
BOOL SGRStyleSongSaved(void);
void SGRPlayerSetStyleCover(UIWindow *window);
BOOL SGRLandscapeAboveWindow(UIWindow *window);
