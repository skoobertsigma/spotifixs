// The DJ's memory of how the listener takes its picks, kept between launches (SGKeyMixDJTaste) and fading: each score
// halves every two weeks, so a skip last month weighs little and an artist is forgiven in time. Per artist (by the
// hex gid SGMixDJTrackInfo gives, with a name for Claude) and per song (by track URI), 300 of each at most, the
// faintest let go first. The DJ's ranking adds it to each candidate (MixDJ.x's gather), and Claude is told the
// strongest few in one or two short lines (SGMixDJTasteHint), so it costs no request of its own.
//
// What counts: a pick of the DJ's skipped within 30 s (a little against; much more against once the artist's picks were
// skipped before within two weeks, a pattern), played to its end (a little for), played again (for), "More like this"
// (for), and "Not this artist", which keeps the artist out of the DJ's picks for 30 days.
// Main thread only.
#import <Foundation/Foundation.h>

#define SGKeyMixDJTaste @"spotifyglass.mixdj.taste"   // {artists: {id: {s, t, n, ban?}}, songs: {uri: {s, t}}}

typedef NS_ENUM(NSInteger, SGMixDJTasteSignal) {
    SGMixDJTasteSkipped,     // a pick of the DJ's skipped within 30 s
    SGMixDJTastePlayedOut,   // a pick of the DJ's played to its end
    SGMixDJTasteReplayed,    // a pick of the DJ's played again (skipped back to, or tapped)
    SGMixDJTasteMoreLike,    // the listener asked for more like it
};

// `artistNames` lines up with `artistIDs` where known (nil or shorter is fine).
void SGMixDJTasteNote(SGMixDJTasteSignal signal, NSString *trackURI, NSArray<NSString *> *artistIDs, NSArray<NSString *> *artistNames);
// The artists' standing now, summed (0 for none known), and the song's own.
double SGMixDJTasteOfArtists(NSArray<NSString *> *artistIDs);
double SGMixDJTasteOfSong(NSString *trackURI);
// "Not this artist": none of the DJ's picks is by them for 30 days. An artist banned already loses nothing more.
void SGMixDJTasteBan(NSArray<NSString *> *artistIDs, NSArray<NSString *> *artistNames);
BOOL SGMixDJTasteBanned(NSArray<NSString *> *artistIDs);
// The artists said not to play, still out, the newest ban first: {id, name, days} (the days left, rounded up; the name
// "An artist" when none was kept).
NSArray<NSDictionary *> *SGMixDJTasteBans(void);
// A ban taken back (Undo, or the list in DJ Settings): the artist may be picked again, and what the ban took from its
// standing (no more than it really took, the score being capped) is given back, as much as is left of it after fading.
void SGMixDJTasteUnban(NSString *artistID);
// For Claude's prompt: one line each for the artists whose picks they skip, those they let play or play again, and
// those they asked not to hear, the strongest five of each; "" when nothing stands out.
NSString *SGMixDJTasteHint(void);
// For DJ Settings: the artists it leans toward and those it plays less of (only after a pattern of skips), in a
// sentence or two; how many artists and songs it remembers (bans aside); and forgetting all of it but the bans in force.
NSString *SGMixDJTasteLearned(void);
NSUInteger SGMixDJTasteRemembered(void);
void SGMixDJTasteReset(void);
// Called only after validating a Files backup and confirming replacement with the listener.
void SGMixDJTasteRestore(NSDictionary *memory);
// For the log: how many artists and songs it remembers, and the strongest of each side.
NSString *SGMixDJTasteSummary(void);
