// Player redesign: Playing Next, the tracks the player has to come (SPTPlayerState.future), as a dark sheet opened
// from the player's ⋯ menu (PlayerMenu.m), the footer's queue glyph where Spotify's row has no queue button
// (PlayerFooter.x) and the iPad mini player's queue button (NowPlayingBar.x), and as the iPad two column player's side
// column (PlayerLyrics.x). Spotify's own Queue button in the footer stays Spotify's, unless the Music app's queue style is
// picked (SGRKeyPlayerQueueStyle): then the footer's glyph opens the Music app's page in the player.
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

// The queue sheet's view after placement, nil as it leaves (never the embedded list).
extern NSNotificationName const SGRQueueSheetPlacedNotification;

// Opens the sheet over what `from` (the ⋯, a glyph) is in, once a menu it was picked from has gone; nothing while it is
// open already.
void SGRPlayerShowQueue(UIView *from, BOOL fromBar);
// Built at presentation time for the queue sheet, inline queue and Focus mini-player.
UIMenu *SGRPlayerSleepMenu(void);
// The same list for the two column player's side column (PlayerLyrics.x): no Close and no sheet, a pick skips ahead
// and the list stays. Added as a child of the player's controller by its caller.
UIViewController *SGRPlayerQueueList(void);
// The Music app's queue as a page in the player (SGRKeyPlayerQueueStyle, PlayerLyrics.x puts it under the cover's
// thumbnail): shuffle, repeat, sleep timer and AutoMix toggles over the list drawn its way, its songs to come moved by
// their grips. A pick skips ahead and the page stays.
// Added as a child of the player's controller by its caller.
UIViewController *SGRPlayerQueuePage(void);
// The thumbnail and title follow the list's shift from rest (positive up) and fade at its visible edges.
// The list ends above search and the keyboard, so it can be shorter than the page.
typedef void (^SGRQueuePageScroll)(CGFloat shift, CGFloat listHeight);
// A new height for the thumbnail and title above the toggles returns the list to rest.
void SGRPlayerQueuePageConfigure(UIViewController *page, CGFloat headHeight, SGRQueuePageScroll scrolled);
// An ancestor of a queue page or list (SGRPlayerQueuePage, SGRPlayerQueueList) changed its `hidden`, which UIKit does
// not tell the views under it: the queue stops while out of sight and syncs its list, covers and toggles once back.
void SGRPlayerQueueVisibilityChanged(UIViewController *queue);
