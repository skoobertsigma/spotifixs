#import <UIKit/UIKit.h>
#import "Redesigned/Kit/SGRMotionPolicy.h"

#define SGRKeyPlayerStyle @"spotifyglass.redesign.player.style"
#define SGRKeyStyleMotion @"spotifyglass.redesign.player.styleMotion"
#define SGRKeyStyleAutoOpen @"spotifyglass.redesign.player.styleAutoOpen"
#define SGRKeyStyleWords @"spotifyglass.redesign.player.styleWords"

// A brief response to a tap can finish while continuous effects are parked.
// iOS accessibility, low power, serious thermal pressure and the app's Motion setting win.
static inline BOOL SGRStyleTransitionsEnabled(void) {
    return SGEnabled(SGRKeyStyleMotion) && SGRCurrentMotion() != SGRMotionReduced;
}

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
- (BOOL)styleCanPullDown;
- (UIImageView *)styleTransitionArtwork;
- (void)coverPlayer;
@end

UIAction *SGRPlayerStylesAction(UIView *source);
BOOL SGRStyleSongSaved(void);
void SGRPlayerSetStyleCover(UIWindow *window);
BOOL SGRLandscapeAboveWindow(UIWindow *window);
