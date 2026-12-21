// A queue refresh can leave an empty slot. Keep Spotify's queue order unless the DJ explicitly picked a later track.
#import "Shared/Player/PlayerState.h"

static inline SPTPlayerTrack *SGAutoMixNextIn(NSArray *queue, NSString *wanted) {
    Class trackClass = NSClassFromString(@"SPTPlayerTrack");
    id first = queue.firstObject;
    if (![first isKindOfClass:trackClass]) first = nil;
    if (!wanted.length) return first;
    NSUInteger looked = 0;
    for (SPTPlayerTrack *track in queue) {
        if (++looked > 30) break;
        if ([track isKindOfClass:trackClass] && [SGURIString(track.URI) isEqualToString:wanted]) return track;
    }
    return first;
}
