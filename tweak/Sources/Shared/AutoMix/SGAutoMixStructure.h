// A song's whole structure from Spotify's own audio analysis: spclient's audio-attributes service, the one the player
// core asks over hermes (hm://audio-attributes/v1/audio-analysis/ in the binary). With every section, bar and beat of
// both songs known before either plays out, AutoMix can leave one song and join the next anywhere, mid-song to
// mid-song, as Apple Music's AutoMix does from its own catalog's analysis; the engine's lookahead reads only the next
// song's first seconds.
//
// Asked for the playing and the next song as each starts; what comes back is kept for the launch and summed up in the
// AutoMix log. Main queue.
#import <Foundation/Foundation.h>

#import "SGAutoMixPlan.h"

// What is kept of the analysis for a track id (the part after spotify:track:): its "track" numbers and its "sections",
// parsed JSON (the rest goes once the map is made), nil until it came or when it was not.
NSDictionary *SGAutoMixStructureFor(NSString *trackID);
// One request per track this launch, with a cooldown before retrying transient failures.
void SGAutoMixAskStructure(NSString *trackID);
// The kept analysis of a track id as a map for the planner (SGAutoMixPlan.h); its arrays live as long as the app. NO
// until it came, or when it has no tempo, beats or bars.
BOOL SGAutoMixStructureMap(NSString *trackID, SGAutoMixSongMap *map);
// The track id of a spotify:track: URI, nil for anything else.
NSString *SGAutoMixTrackID(NSString *uri);
// AutoMixEngine.x: told when an analysis came, so a gather can be timed from the song's exit.
void SGAutoMixMapsArrived(void);
// Posted on main as each analysis comes (the editor waits on it).
extern NSNotificationName const SGAutoMixMapsArrivedNotification;
