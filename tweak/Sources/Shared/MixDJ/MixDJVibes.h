// Vibes Claude makes from the listener's own listening (MixDJVibes.m), beside the Made For You mixes: the songs
// played most lately (Listening stats' log, and the DJ's own history), the top artists, the mixes Spotify already
// gives, and the song playing now go to Claude once; it answers with six vibes, the first the genre of the song
// playing, each named, described and seeded with songs of the listener's. A made vibe plays like a mix: its songs
// are its seeds and the seeds' own song mixes. Main thread only.
#import <Foundation/Foundation.h>

#define SGKeyMixDJMadeVibes @"spotifyglass.mixdj.madeVibes"   // {at: Unix seconds, vibes: [{uri, name, detail, seeds, family?}], local: made on the iPhone}

// spotifix:vibe:<name in lowercase letters and digits>, so a vibe made again under the same name keeps its DJ (a name
// mostly in another script: spelled in Latin letters with its hash; a group by sound: sound<group>).
BOOL SGMixDJIsMadeVibe(NSString *uri);

// The vibes last made, [{uri, name, detail, seeds}], and when; empty and nil before any.
NSArray<NSDictionary *> *SGMixDJMadeVibes(void);
NSDate *SGMixDJMadeVibesAt(void);

// Asks Claude for new vibes (the model chosen for the DJ); `done` with nil, or why not. The vibes are kept and
// SGMixDJChangedNotification posted. A request already on its way is not sent twice.
BOOL SGMixDJMakingVibes(void);
void SGMixDJMakeVibes(void (^done)(NSString *error));

// Without a Claude key, vibes made on this iPhone instead, from Listening stats' log and with no model: More Like Now
// (the song playing's artist and what is played with them), up to three groups by sound (the songs whose tempo,
// loudness and key the DJ keeps, MixDJSources.h: Up Tempo, In the Groove, Slow Burn, Minor Moods, Soft Focus, named
// again for the night or the morning when most of their plays are then, each under a URI of its group's that stays
// the same as its songs change), On Repeat Lately, "<top artist> & Co.", Rediscover, Late Nights and Mornings, seven
// at most, each with at least four of the listener's songs as seeds. Each carries its mood family ("family": dance,
// chill, night, sad, pop or generic) from its seeds' sound when enough of it is known, which the DJ's voice reads
// (MixDJVoice.h). The sound of the log's most played songs not known yet is asked for once a launch, and the vibes made
// again when some came. Kept as Claude's are, marked local, and made again when asked once they are a day old (or there
// are none); nothing is made while Claude's are kept. SGMixDJChangedNotification is posted when they change.
void SGMixDJMakeLocalVibes(void);
// The same now, whatever their age, when the vibes kept are the phone's (or there are none).
void SGMixDJMakeLocalVibesAgain(void);
// Whether the vibes kept were made on this iPhone (SGMixDJMakeLocalVibes) rather than by Claude.
BOOL SGMixDJMadeVibesLocal(void);

// A made vibe's songs, up to 100: its seeds first, then the seeds' song mixes in turn. Nil when it is unknown.
void SGMixDJMadeVibeTracks(NSString *uri, void (^done)(NSArray<NSString *> *tracks, NSString *name));
