// Claude plans AutoMix's handover into each song the DJ queues (Plan transitions, SGKeyMixDJTransitions): where the
// song playing is left, where the pick is joined, and how it sounds. Only while AutoMix's engine is on and a Claude key
// is there, and only for two songs the listener has not set a transition for by hand (SGAutoMixPairStored).
//
// As the pick goes in the queue, both songs' audio analysis (AutoMix's own copy, SGAutoMixStructure.h, asked here when
// AutoMix has not yet) is summed up for Claude Haiku: length, tempo, key, loudness, and the sections as a short table
// with the bar each starts on. Claude answers with an exit, an entry and the sound (MixDJClaude.m). Each time goes to the
// nearest bar start of its song's map inside its window, and whatever is outside one, unknown or missing is left to
// AutoMix. The plan goes in SGAutoMixPairs.h's planned pairs, which AutoMix reads after the listener's own, and the
// gather is timed again from its exit. Any failure leaves the transition to AutoMix, as without the switch.
//
// AutoMix reads a pair's exit each time it times the gather of the old song's end (some two minutes before the exit)
// and the rest at the boundary between the songs. The pick is queued 12 s into a song and the plan comes 10 to 40 s
// later, so the exit window starts far enough ahead of the song's place for the gather to be timed from Claude's exit.
//
// Without Claude (no key, Plan transitions off, Claude paused or giving no plan), the DJ hints AutoMix's chooser from
// what it knows of the two songs on the phone: their tempo, key (Camelot) and loudness, the vibe's mood, and the pick's
// first strong section from its map. A big lift in energy leans to a short Rise onto that section, an easing off to a
// long Fade, the same key and tempo to a long blend, keys far apart to a short one (SGAutoMixHint, SGAutoMixPairs.h).
// The chooser keeps every rule of its own and only leans among what passes them, and the listener's pair (or Claude's)
// always comes first.
#import <Foundation/Foundation.h>

// Whether transitions are planned now: the switch, AutoMix's engine on and a Claude key.
BOOL SGMixDJPlansTransitions(void);

// Plans the handover from `fromURI` (the song playing) into `toURI` (the pick just queued) while AutoMix's engine is on:
// Claude's plan when SGMixDJPlansTransitions, else (or when Claude gives none) the DJ's own hint. Once per pair: a pair
// planned already, or being planned, is not asked again. `done` (main) gets the line for the DJ's sheet once a plan or
// hint is in; it is not called when there is none.
void SGMixDJPlanTransition(NSString *fromURI, NSString *toURI, void (^done)(NSString *line));
