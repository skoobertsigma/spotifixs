#import <UIKit/UIKit.h>

// Main thread. Use every slot in SGPlayerFuture, with @"" for a placeholder.
// Success means Spotify reported the requested order or it was already in place.
void SGListeningApplyOrder(NSArray<NSString *> *before, NSArray<NSString *> *after,
                           void (^completion)(BOOL success));
// Revalidate a previously displayed queue, including occurrences of the same song.
@class SPTPlayerState;
BOOL SGListeningQueueStillCurrent(SPTPlayerState *state);
UIViewController *SGListeningToolsPage(void);
void SGShowListeningTools(void);
void SGShowSmartPlaylists(void);
