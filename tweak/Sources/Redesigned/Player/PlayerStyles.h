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

// One recognizer arbitrates the existing edge-speed gesture and the style
// picker. Coordinates belong to the displayed cover, even when it is inset.
static inline BOOL SGRHoldBrowsesStyles(CGFloat x, CGFloat width, BOOL edgeSpeed) {
    return width > 0 && x >= 0 && x <= width &&
        (!edgeSpeed || (x > width / 3 && x < 2 * width / 3));
}

@interface SGRStyleController : SGRPlayerSession
@property (nonatomic) BOOL browsingFromCover;
- (BOOL)styleCanPullDown;
- (UIImageView *)styleTransitionArtwork;
- (void)coverPlayer;
@end

BOOL SGRBrowseStylesFromCover(UIView *cover);
UIAction *SGRPlayerStylesAction(UIView *source);
BOOL SGRStyleSongSaved(void);
void SGRPlayerSetStyleCover(UIWindow *window);
BOOL SGRLandscapeAboveWindow(UIWindow *window);
