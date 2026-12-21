// The AI DJ's tracks to come on Spotify's queue page, to reorder and remove (DJQueue.x). Either look.
#import <Foundation/Foundation.h>
#import "PlayerState.h"

#define SGKeyDJQueue @"spotifyglass.djqueue"   // on until switched off; read at launch
#define SGKeyDJQueuePickButton @"spotifyglass.djqueue.pickButton" // live, on by default
#define SGKeyDJQueueSetMode @"spotifyglass.djqueue.setMode" // live; exactly one action
#define SGDJQueueSetModeSkip 0    // default: skip the current DJ page without a request
#define SGDJQueueSetModeRequest 1 // direct neutral suggested prompt (no native jump)
// The DJ's session as the user left it (order, removed, played), so a launch in the same session goes on with it.
#define SGKeyDJQueueSession @"spotifyglass.djqueue.session"
#define SGDJContextURI @"spotify:playlist:37i9dQZF1EYkqdzj48dyYq"

// Whether Retrine's features for Spotify's own DJ run: its tracks to come on the queue page with their Next DJ Set
// button, and its artwork on the Home card (Native and Redesigned Home/DJArtwork.x). Never in Spotifix (SpotifyDJFeatures.m): it has
// a DJ of its own (Shared/MixDJ) and one DJ in its settings, so these have no page there. Each of their gates asks this
// where Retrine reads SGKeyDJQueue; the stored switch changes nothing.
BOOL SGSpotifyDJFeatures(void);

static inline BOOL SGIsDJSession(SPTPlayerState *state) {
    NSString *context = SGURIString(state.contextURI);
    return [context isEqual:SGDJContextURI] ||
           ([context hasPrefix:@"spotify:playlist:"] && state.track.metadata[@"segment"] != nil);
}

// A native DJ Pick is also a set change for a custom queue. Keep its order
// inactive while the service is working, and discard it only on an actual landing.
NSUInteger SGDJSessionGeneration(void);
NSUInteger SGDJQueueBeginPick(void);
void SGDJQueueFinishPick(NSUInteger attempt);

// Takes copies the Mix DJ put in Spotify's queue out of it again (MixDJ.x, as the DJ is switched off), each given as
// {uri, uid: Spotify's entry of that copy when it was seen}. A copy is taken out only when it is sure to be that one, as
// the Mix DJ's own skip tells it (MixDJ.x skipOwn): one of the songs Spotify queued, and the one with that entry, or the
// only copy of the song to come. Nothing is touched when the queue last told of is not the one the player reports, or in
// the AI DJ's session. The queue told of is kept with Retrine's features for that DJ left out too (DJQueue.x's
// SGMixDJQueueTold). The uris taken out; none when in doubt. Main thread.
NSArray<NSString *> *SGDJQueueRemoveCopies(NSArray<NSDictionary *> *copies);

// Main thread. Tracks are display copies in playable order; nil snapshot means
// no current, determinate DJ set. Select by index in the snapshot actually shown.
@interface SGDJPlayableSnapshot : NSObject
@property(nonatomic,copy,readonly) NSArray<SPTPlayerTrack *> *tracks;
@end
SGDJPlayableSnapshot *SGDJQueuePlayableSnapshot(void);
BOOL SGDJQueueSelectOccurrence(SGDJPlayableSnapshot *snapshot, NSUInteger index);
FOUNDATION_EXPORT NSNotificationName const SGDJQueueDidChangeNotification;
