// Transitions the listener set by hand (AutoMixEditor.m): for one song into another, in that order, the second the old
// song hands over at, the second the new one is joined at (each a bar's start by Spotify's map of the song, -1 for
// AutoMix's own) and how it sounds (SGAutoMixPlan.h's Volume, EQ and Effect, 0 for AutoMix's own). Kept under
// SGKeyAutoMixPairs as {"<from id>><to id>": [exit, entry, volume, eq, effect]}, track ids (the part after
// spotify:track:), so a pair is used wherever the two play one after the other: any playlist, album, radio or queue,
// while AutoMix is on. Pairs saved before the sound could be set are [exit, entry]. The driver (AutoMixEngine.x) takes
// them in place of AutoMix's own choices. Main queue.
#import <Foundation/Foundation.h>

#import "SGAutoMixPlan.h"

#define SGKeyAutoMixPairs @"spotifyglass.automix.pairs"

typedef struct {
    double exit, entry;        // seconds; -1: AutoMix's own
    int volume, eq, effect;    // SGAutoMixVolume, SGAutoMixEQ, SGAutoMixEffect; 0: AutoMix's own
} SGAutoMixPair;

// AutoMix's own choice throughout.
static inline SGAutoMixPair SGAutoMixPairAutomatic(void) {
    return (SGAutoMixPair){-1, -1, 0, 0, 0};
}

// YES with the pair for `fromID` into `toID`: the editor's draft for the two, else the one the listener saved, else the
// one Claude planned (SGAutoMixPairPlanned) while Plan transitions is on.
BOOL SGAutoMixPairFor(NSString *fromID, NSString *toID, SGAutoMixPair *pair);
// Whether Claude plans transitions (the DJ's Plan transitions, off until switched on; defined in MixDJTransitions.m).
// Off, its kept plans are left alone and AutoMix's chooser plans each pair (SGAutoMixChoose).
BOOL SGMixDJPlansTransitions(void);
// The saved pair alone, without the draft: what the menu and the editor show as yours.
BOOL SGAutoMixPairStored(NSString *fromID, NSString *toID, SGAutoMixPair *pair);
// Saves it; a pair that is AutoMix's own throughout is forgotten instead.
void SGAutoMixPairSave(NSString *fromID, NSString *toID, SGAutoMixPair pair);
void SGAutoMixPairForget(NSString *fromID, NSString *toID);
NSUInteger SGAutoMixPairCount(void);
void SGAutoMixPairForgetAll(void);

// The editor's pair while it plays the transition before it is saved: SGAutoMixPairFor answers with it for those two
// songs. NULL clears it. Kept in memory only.
void SGAutoMixPairSetDraft(NSString *fromID, NSString *toID, const SGAutoMixPair *pair);

// Transitions Claude planned into the DJ's picks (Shared/MixDJ/MixDJTransitions.h), kept apart from the listener's so the
// editor's Yours and the saved count stay theirs. Kept across launches under SGKeyAutoMixPlanned as
// {"<from id>><to id>": [exit, entry, volume, eq, effect, planned at (Unix seconds), why]}, the last kSGAutoMixMostPlanned
// planned, so two songs that played one into the other before are not asked about again (each ask is a Claude request).
// A pair that is AutoMix's own throughout, or NULL, forgets the two songs' plan. `why` is Claude's line, or nil.
#define SGKeyAutoMixPlanned @"spotifyglass.automix.planned"
#define kSGAutoMixMostPlanned 500
void SGAutoMixPairSetPlanned(NSString *fromID, NSString *toID, const SGAutoMixPair *pair, NSString *why);
BOOL SGAutoMixPairPlanned(NSString *fromID, NSString *toID, SGAutoMixPair *pair);
// Claude's line for a planned pair, nil when it has none.
NSString *SGAutoMixPairPlannedWhy(NSString *fromID, NSString *toID);
NSUInteger SGAutoMixPairPlannedCount(void);
// Forgets every plan of Claude's: each pair is planned again the next time the DJ queues it.
void SGAutoMixPairForgetPlanned(void);

// The DJ's hints for a pair it queued (Shared/MixDJ/MixDJTransitions.h), made on the phone from its tempo, key and energy
// facts: a length, a preset and an entry the chooser leans to (SGAutoMixHint, SGAutoMixPlan.h), never past its rules.
// Read only for two songs with no pair of the listener's or Claude's (SGAutoMixPairFor says none), so neither is
// overridden. In memory, the last 50; NULL forgets the pair's. `line` says it in words, for the log.
void SGAutoMixHintSet(NSString *fromID, NSString *toID, const SGAutoMixHint *hint, NSString *line);
BOOL SGAutoMixHintFor(NSString *fromID, NSString *toID, SGAutoMixHint *hint);
NSString *SGAutoMixHintLine(NSString *fromID, NSString *toID);
// Every hint forgotten: the DJ was switched off, and AutoMix chooses as it does without it.
void SGAutoMixHintsClear(void);
