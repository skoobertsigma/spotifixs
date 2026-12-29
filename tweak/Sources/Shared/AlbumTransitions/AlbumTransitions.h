#import <Foundation/Foundation.h>
@class SPTPlayerTrack, SGModRow;

#define SGKeyAlbumTransitions @"spotifyglass.automix.protectAlbumTransitions"

// Main thread. Holds off gathering for an ordered album pair, including while
// a missing track number is being resolved. Doesn't change the saved cues.
BOOL SGProtectAlbumTransition(SPTPlayerTrack *from, SPTPlayerTrack *to);
// Once audio has already been gathered, don't interrupt it on an unverified pair.
BOOL SGConfirmedAlbumTransition(SPTPlayerTrack *from, SPTPlayerTrack *to);
SGModRow *SGAlbumTransitionsRow(void);
