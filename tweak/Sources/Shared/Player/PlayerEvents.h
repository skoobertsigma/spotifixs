// The full screen player's open and close, for whatever must stand still while it animates (the
// karaoke card puts its display link down, the redesign holds heavy work back). Both looks' players are
// presented by Spotify's own presentation controller, so one announcement serves both.
#import <UIKit/UIKit.h>

// Posted as the player starts to open or close, before the animation runs, and again once it is
// over; SGPlayerTransitionEnds says when it is expected to be over (as CACurrentMediaTime), 0 when none runs.
extern NSString *const SGPlayerTransitionNotification;
extern NSString *const SGPlayerTransitionEndedNotification;
CFTimeInterval SGPlayerTransitionEnds(void);
// Spotify 9.2.4 added -[SPTEsperantoPlayer seekTo:relative:options:creatorTimestampPositionMs:ingestedTimestampPositionMs:]
// and made the four-argument seek a forwarder to it (it sets the new argument to -1 and calls it), so every seek reaches
// the five-argument one and some callers reach only that. YES when this Spotify has it: a seek hook then takes the
// five-argument one and lets the four-argument one pass, so it sees every seek once. Read at load, before any hook could
// add the method to the class.
BOOL SGPlayerSeeksThroughIngested(void);
// A held dismissal still coordinates the surrounding UI, but its visible clocks must run.
CFTimeInterval SGPlayerRenderHoldEnds(void);
