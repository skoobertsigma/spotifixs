// The DJ's own words, with no model: a line for each pick from what the DJ already knows about it (where it came from,
// how it blends with the song before, how often the listener plays it, the time of day), a set's intro, and what the
// DJ says between songs in a vibe's mood. Used whenever no brain writes the line (no Claude key and no Apple
// Intelligence), and whenever the brain fails, times out or answers with something that won't do.
//
// Two forms of each thought: `text` for the card, the Dynamic Island and the iPhone's voice, which may carry the vibe's
// name and a number; and `segue`, the same thought from a fixed bank with no song, artist or vibe name and no digit, so
// ElevenLabs records each sentence once per voice and says it again for free. Main thread only.
#import <Foundation/Foundation.h>

// Where a candidate came from; one song can come from several.
typedef NS_OPTIONS(NSUInteger, SGMixDJFrom) {
    SGMixDJFromRadio = 1 << 0,      // the song's mix
    SGMixDJFromVibe = 1 << 1,
    SGMixDJFromDiscover = 1 << 2,   // Discover Weekly: songs new to the listener
    SGMixDJFromReleases = 1 << 3,   // Release Radar: new songs of artists they follow
    SGMixDJFromDaily = 1 << 4,      // a Daily Mix: what they play, by genre
};

// What the DJ knows about one pick, filled in by MixDJ.x from its ranking.
@interface SGMixDJLineFacts : NSObject
@property (nonatomic, copy) NSString *vibeName;   // nil while following the song
@property (nonatomic, copy) NSString *family;     // the vibe's mood (SGMixDJFamily, MixDJVoice.h)
@property (nonatomic) NSUInteger from;            // SGMixDJFrom
@property (nonatomic) NSUInteger artistPlays, songPlays;   // the listener's plays over 90 days, 0 when few
@property (nonatomic) NSInteger popularity;       // 0 unknown
@property (nonatomic) NSInteger keySteps;         // Camelot steps from the song before, -1 unknown
@property (nonatomic) double gap;                 // tempo gap from the song before after halving or doubling, NAN unknown
@property (nonatomic) double tempoShift;          // signed: 0.08 is 8% faster than the song before; NAN unknown
@property (nonatomic) double loudnessDelta;       // dB against the song before, NAN unknown
@property (nonatomic) BOOL inVibe, vibeArtist, firstOfMood;
@property (nonatomic) NSInteger hour, weekday;    // local; weekday 1 is Sunday
@end

@interface SGMixDJLine : NSObject
@property (nonatomic, copy) NSString *text;       // never names the song (its name is a sentence of its own)
@property (nonatomic, copy) NSString *segue;      // the fixed sentence, nil when no fact has one
@property (nonatomic, copy) NSString *kind;       // which fact, for the log
@end

// The line for one pick. A fact used in the last two picks gives way to another, and a phrasing said in the last six is
// not said again, so an hour of picks does not repeat itself.
SGMixDJLine *SGMixDJLocalLine(SGMixDJLineFacts *facts);
// Why the DJ picked it, for the card: up to three short tags joined by " · " ("your Discover Weekly · same tempo"),
// nil when nothing is known.
NSString *SGMixDJWhyTags(SGMixDJLineFacts *facts);
// A set's intro, from a fixed bank: `arc` 1 builds, -1 eases off, 0 holds steady. No names, so each is recorded once.
NSString *SGMixDJLocalIntro(NSString *family, NSInteger arc, NSInteger hour);
// What the DJ says between songs in a mood, eight fixed sentences for each family (the DJ's first eight for "generic").
NSArray<NSString *> *SGMixDJFamilySegues(NSString *family);
// A family's tease, said after the DJ names the new vibe ("Let's get loud."); nil for "generic".
NSString *SGMixDJFamilyTease(NSString *family);
// Every fixed sentence of the banks above, for the cost note in the log.
NSArray<NSString *> *SGMixDJFixedSentences(void);

// A title as it is said: no "(Remastered 2011)" or " - Radio Edit", and no symbols the voice would read out.
NSString *SGMixDJSpokenTitle(NSString *title);
// A vibe's name as it is said; "this playlist" for none.
NSString *SGMixDJSpokenVibe(NSString *name);
