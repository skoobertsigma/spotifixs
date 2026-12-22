// AutoMix's plan for one transition, the way a DJ (and Apple Music's AutoMix) does it: the next song comes in a few
// bars before its cue, its bass held back, while the old song is time-stretched to the new one's tempo so their beats
// and bars line up; over the last bars before the cue the old song's bass goes, and on the cue (the next song's drop,
// when it has one) the new song's bass comes back in full and the old song fades out over a beat or two.
//
// Plain C, like SGAutoMixAnalysis.h. Positions are the engine's ring indexes (pulled frames, SGAutoMixEngine.h).
#ifndef SG_AUTOMIX_PLAN_H
#define SG_AUTOMIX_PLAN_H
#include <stdbool.h>
#include <stdint.h>
#include "SGAutoMixAnalysis.h"

// How a transition sounds, set by hand for a pair of songs (SGAutoMixPairs.h); 0 is AutoMix's own choice throughout, a
// preset of Spotify's (SGAutoMixPreset). Each set part takes the place of the preset's own:
// Volume: Rise, both songs at full volume over the overlap, the new one eased in by its filter (or, with no filter on it,
// rising over the first half), the old one gone in the last sixteenth of a bar (Spotify's Fast at End and Fast at Start);
// Fade, the new song up over the first half and the old one down over the second (Spotify's Slow); Crossfade, Spotify's
// Cross Shape, an S-curve with both near full in the middle; Cut, the new song in whole on the bar.
typedef enum { SGAutoMixVolumeAuto, SGAutoMixVolumeRise, SGAutoMixVolumeFade, SGAutoMixVolumeCrossfade, SGAutoMixVolumeCut } SGAutoMixVolume;
// EQ: Bass Swap, the basses change hands in a sixteenth of a bar, landing on the downbeat (Spotify's Bass Fast); Filter
// Sweep, that and the old song thinned by a rising high-pass while a low-pass opens over the new one; Full, no EQ or
// filters at all (both basses play together).
typedef enum { SGAutoMixEQAuto, SGAutoMixEQBassSwap, SGAutoMixEQFilter, SGAutoMixEQFull } SGAutoMixEQ;
// Effect on the old song as it goes, its tail ringing on over the new one: Echo Out, a ping-pong echo a beat long;
// Reverb Wash, a large room. AutoMix adds none of its own: Spotify's presets have none.
typedef enum { SGAutoMixEffectNone, SGAutoMixEffectEcho, SGAutoMixEffectReverb } SGAutoMixEffect;

// Spotify's transition presets, the six its app ships in its preset bundle (decoded from 9.2.4's binary: each a volume,
// an EQ and a filter curve over the overlap), less Slam (its centre cut, only a Cut set by hand here), and its fallback.
// Rise: both songs full over the overlap, the new one low-passed open over the first half with its bass held 20 dB down,
// the old one high-passed as it goes; the basses swap on the cue, at the overlap's end. Blend: both full, a 3 band fade
// (the voices cross, the highs over the first half), the basses swap on the cue in the middle. Wave: both full, the new
// song low-passed open over the first half and the old one closed over the second, the basses swap in the middle. Fade:
// Spotify's Cross Shape S-curves, the basses swap in the middle. Melt: the new song in over the first half and the old one
// out over the second, each high-passed, the basses swap in the middle. Fallback: what Spotify does when the beats cannot
// be matched, a crossfade of a few seconds centred on both songs' cue points, its bass handed over in the middle.
typedef enum { SGAutoMixPresetNone, SGAutoMixPresetRise, SGAutoMixPresetBlend, SGAutoMixPresetWave, SGAutoMixPresetFade,
               SGAutoMixPresetMelt, SGAutoMixPresetFallback } SGAutoMixPreset;
// "Rise", "Blend"..., "fallback crossfade"; "none" for 0.
const char *SGAutoMixPresetName(int preset);
// Spotify's fallback's length, seconds (core-automix's auto_transition_fallback_transition_length_milliseconds).
#define kSGAutoMixFallbackSeconds 5.0

typedef struct {
    uint64_t aFrom;            // the earliest old-song frame the mix may start at: what plays now, and a margin
    uint64_t aAnalyzed;        // the first frame the old song's analysis read
    uint64_t aTo;              // the end of the old song's sound
    uint64_t bFrom;            // the new song's first frame, where its analysis read from
    uint64_t bTo;              // the end of what the ring holds of the new song (0: not checked); a plan's new song
                               // starts before it, or the engine would have to read through the rest at once
    double rate;
    double longestIntro;       // seconds of the new song to layer before its cue, at most (the Transition length)
    bool canStretch;           // a time-stretch unit is there for the old song
    bool canGlide;             // and one for the new song: both can move to meet (`glide`)
    bool cutOnly;              // a cut on the bar however close the tempos (SGAutoMixVolumeCut; the maps' plan only)
    // The maps' plan, from the chooser (SGAutoMixChoose): its preset (0: Rise, or Blend without a drop), and the seconds of
    // the old song past the cue, the overlap's second half (0: the overlap ends on the cue, as Rise's does).
    int preset;
    double after;
} SGAutoMixPlanInput;

typedef struct {
    bool beatmatched;          // the old song is stretched to the new one's tempo and their bars line up
    bool drop;                 // the cue is a drop: the new song's bass comes in at once there
    bool cut;                  // not beat-matched but cut on the old song's downbeat (a Cut set by hand)
    // Both songs move, locked beat for beat: over the ramp the old song goes from 1 to aRate and the new one from
    // 1 / aRate to 1, so each is at its own tempo while it is the louder (a DJ's tempo blend, Apple's too). Without it
    // only the old song moves and the new one is held back until it is done.
    bool glide;
    uint64_t aStart;           // the old-song frame the mix starts at
    double aRate;              // old-song frames per output frame once the ramp is over (1 when not beatmatched)
    uint32_t rampFrames;       // output frames over which that rate goes from 1 to aRate
    uint64_t bStart;           // the new-song frame that plays with the mix's first output frame
    uint32_t bIntroFrames;     // new-song frames from bStart to the cue (introFrames unless gliding)
    uint32_t introFrames;      // output frames from the start to the cue
    uint32_t outroFrames;      // output frames after the cue over which the old song goes (a preset's second half)
    uint32_t barFrames;        // a bar of the new song, output frames
    uint32_t aBeatFrames;      // a cut's: a beat of the old song, output frames (its echo repeats at that), else 0
    // How it sounds (SGAutoMixVolume, SGAutoMixEQ, SGAutoMixEffect): set by SGAutoMixPlanStyle from the pair, 0 left to
    // the preset.
    uint8_t volume, eq, effect;
    uint8_t echoMove;          // Final beat of an automatic Echo transition, zero for an ordinary mix.
    // Spotify's way (every plan but a cut): the preset (SGAutoMixPreset); whether the overlap's halves lie either side of
    // the cue (its middle on the cue, where the basses swap) rather than all of it before; whether it is Spotify's
    // fallback; and how long the basses take to change hands and the old song to go at the end, a sixteenth of the new
    // song's bar (a fallback's: a sixteenth of it).
    uint8_t preset;
    bool split, fallback;
    uint32_t stepFrames;
    // A cut eased in (SGAutoMixPlanStyle): the new song rises over half a bar from the downbeat and the old one's dry
    // sound goes over half a beat, its effect ringing on. `sound` says how it sounds, for the log (NULL: nothing).
    bool eased;
    const char *sound;
    // For the log.
    double bpmA, bpmB, cueSeconds, skipSeconds;
    double outroSkipped;       // seconds of the old song's end left out
    int introBeats;
    const char *how;
} SGAutoMixPlan;

// Where the old song's outro starts (SGAutoMixPlan.m), as a ring index, read from its analysis of the frames from
// `analyzed`; 0 when it plays on full to its end. The driver plans before then, so the outro can be left out.
double SGAutoMixOutroStart(const SGAutoMixBeats *a, uint64_t analyzed);

// Always makes a plan when there is any of the old song left after aFrom: beat-matched (Rise, the new song's bass in on
// its cue) when both songs have a clear beat within 7% of each other's tempo and the old song has the bars to spare;
// else Spotify's fallback, a crossfade centred on a phrase's downbeat of the old song and the new one's cue when both
// have a beat, or over the old song's last seconds when one has none.
bool SGAutoMixMakePlan(const SGAutoMixPlanInput *in, const SGAutoMixBeats *a, const SGAutoMixBeats *b, SGAutoMixPlan *out);

// How a plan sounds, from the pair's volume, EQ and effect (0: the plan's preset), and `sound` for the log. A cut is one
// set by hand and stays a hard cut; a cut plan with another volume (none is made now) would be eased: an Echo Out on the
// old song unless an effect was set, the new song rising in over half a bar from the downbeat.
void SGAutoMixPlanStyle(SGAutoMixPlan *plan, int volume, int eq, int effect);

// A song's whole map from Spotify's own analysis (SGAutoMixStructure.h): seconds from its start. The arrays belong to
// whoever made the map.
typedef struct {
    double tempo, duration;
    int beats, bars, sections, segments;
    const double *beat, *bar;
    const double *sectionStart, *sectionLoudness;
    // Each segment (a note or a hit, a fraction of a second): its start, its loudness there (dB), its loudest and when
    // that comes, seconds after its start.
    const double *segmentStart, *segmentLoudness, *segmentPeak, *segmentPeakAt;
    // The track's key (0 C to 11 B, -1 unknown), mode (1 major, 0 minor) and the analysis' confidence in it (0 to 1, -1
    // unknown); its loudness (dB) and its confidence in the tempo (-1 unknown); where its fade-in ends and its fade-out
    // starts (seconds, -1 unknown). Each bar's confidence, `bars` of them (NULL: unknown).
    double key, mode, keyConfidence, loudness, tempoConfidence, endOfFadeIn, startOfFadeOut;
    const double *barConfidence;
} SGAutoMixSongMap;

// Where the old song is left, in seconds (a bar's start): where its last loud section ends, so a quieter outro is left
// out, not before the middle of the song; when it is loud to its end, its last bar that leaves `fade` seconds.
double SGAutoMixExitTime(const SGAutoMixSongMap *a, double fade);
// Where the new song is joined, in seconds (a bar's start): the start of its first section past 8 s as loud as its
// loudest within 2 dB, so its intro is left out; else its second section; 0 without one.
double SGAutoMixEntryTime(const SGAutoMixSongMap *b);
// Whether the section the new song is joined at comes in 4 dB louder than the one before it: its drop.
bool SGAutoMixEntryIsDrop(const SGAutoMixSongMap *b, double entry);

// AutoMix's own choice of a transition, Spotify's way (its core-automix: a scorer, not a guess): every overlap of a cue of
// the old song (where its last loud section ends, a section start in its second half, its fade-out) with a cue of the new
// one (its first full section, a section start in its first 40%, the end of its fade-in), each a few lengths long (16,
// 12, 8, 6, 4 or 2 of the new song's bars, within 16 bars, 35 s, a fifth of the shorter song, the Transition length before
// the cue and what the engine holds), is scored: the cues (Spotify's 1 for the best, 0.95 for the rest, less when it skips
// over 15% of a song or 90 s), the keys (Camelot: the same, one step round or the relative key match; a clash is allowed
// but scores 0.9, 0.8 or 0.6 as the overlap is short, medium or long), the loudness (two full sections on top of each
// other score less), the tempo gap and how sure the analysis is of the bars. Each overlap's preset comes from the songs
// (SGAutoMixPreset). The best wins; under 0.40, or with tempos too far apart to glide (16%) or stretch (7%), or no steady
// beat in either, it is Spotify's fallback, a crossfade on the best cues. Deterministic: the same songs choose the same.
//
// A hint (the DJ's, from its tempo, key and energy facts about the two songs: SGAutoMixHintFor) only leans among the
// overlaps that pass every rule above and score at least 0.40: an overlap of the hinted length, on the hinted entry, or
// in the hinted preset (never in place of Wave over clashing keys, nor Rise over a loose grid) ranks a little higher.
// It never makes an overlap the rules leave out, and the 0.40 floor is the real score's.
typedef struct {
    bool on;
    int preset;                // SGAutoMixPreset leaned to (Rise, Blend, Fade or Melt); 0: the chooser's own
    int bars;                  // the overlap's length leaned to, in bars (16, 12, 8, 6, 4 or 2); 0: none
    double entry;              // the new song's cue leaned to, seconds (a bar start in its first 40%); -1: none
    const char *why;           // a static string, for the log; NULL: none
} SGAutoMixHint;

static inline SGAutoMixHint SGAutoMixNoHint(void) {
    SGAutoMixHint hint = {false, 0, 0, -1, 0};
    return hint;
}

typedef struct {
    double exit, entry;        // the listener's (seconds, bar starts), -1: chosen
    double earliestExit;       // no exit before this (the old song's place and the gather's time)
    double longestBefore;      // seconds of the overlap before the cue at most (the Transition length)
    double longestOverlap;     // and in all (what the engine can hold); 0: no limit of its own
    double longestAfter;       // seconds of the old song past the cue at most (its skip out timed already); -1: any
    bool canStretch, canGlide;
    double latestEnd;          // the old song's skip out (exit + SGAutoMixTailPast) by this at the latest; 0: its end less 1 s
    double tailLeast;          // seconds the engine keeps past an exit at the least (its fade), for latestEnd
    SGAutoMixHint hint;        // last, so inputs written without it are zeroed: no hint
} SGAutoMixChoiceInput;

// How long the old song plays past its exit before the skip out (AutoMixEngine.x songEnd): its fade or a bar at the least,
// else the overlap's second half at up to the glide's pace (16% faster), and a second to spare. The chooser keeps to the
// same, so what it picks is never thrown away for running past the song.
static inline double SGAutoMixTailPast(double after, double bar, double least) {
    return fmax(fmax(least, bar), after * 1.17) + 1;
}

typedef struct {
    double exit, entry;        // the cues: where the basses swap (Rise's overlap ends there, the rest are centred on it)
    int preset;                // SGAutoMixPreset
    int bars;                  // the overlap's length in the new song's bars (0: the fallback, by seconds)
    double before, after;      // seconds of it before and after the cue
    bool beatmatch;            // the tempos are matched (else the fallback)
    double score;              // 0 to 1: the product of the parts below (and the length's)
    double cueScore, keyScore, energyScore, tempoScore, gridScore;
    double gap;                // the tempo gap, a fraction, in the nearest octave
    double gridA, gridB;       // the bars' mean confidence over each song's part of the overlap (-1 unknown)
    char keyA[4], keyB[4];     // Camelot codes ("8A"), "" unknown
    const char *why;           // why this preset, or why the fallback
    bool hinted;               // the hint (SGAutoMixChoiceInput.hint) changed what was chosen
} SGAutoMixChoice;

// false when either map has no tempo or bars, or no exit is possible (then the song plays to its end).
bool SGAutoMixChoose(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, const SGAutoMixChoiceInput *in, SGAutoMixChoice *out);

// A late start or a changed next song can leave too little time to build the chosen overlap.
// Move an automatic exit along the old song's grid only if the same blend still scores there.
bool SGAutoMixFitGather(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, SGAutoMixChoiceInput in,
                        double pulled, double held, double target, double ratio, SGAutoMixChoice *choice);
// Recheck what actually arrived. A blend from the very start needs no seek or landing wait.
bool SGAutoMixChooseHeld(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, SGAutoMixChoiceInput in,
                         double untilExit, bool fastLookahead, SGAutoMixChoice *out);

// Whether the two songs' tempos (in the nearest octave) are close enough to beat-match: else the mix is Spotify's
// fallback crossfade.
bool SGAutoMixMapsBeatMatch(const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, bool canStretch, bool canGlide);
// Where to seek the new song to so it is joined at `entry` with up to `intro` seconds of it layered before: the latest
// bar start that leaves that much; 0 when that is under 3 s (it plays from its start).
double SGAutoMixEntrySeek(const SGAutoMixSongMap *b, double entry, double intro);

// Where a song's second 0 is, in frames into `mono`: the place from `lo` to `hi` (frames into `mono`, 10 ms steps) that
// best lines the loudness of `mono` up with the map's segments over the song's seconds [from, from + seconds). `score`
// is that correlation, -1 to 1 (0 with no segments or no place where all of those seconds are in `mono`, and `lo` is
// returned). Pins a song's map to the frames that play to within 10 ms; SGAutoMixGridOffset then takes it to the hits.
double SGAutoMixMapZero(const float *mono, uint32_t frames, double rate, const SGAutoMixSongMap *m, double lo, double hi,
                        double from, double seconds, double *score);

// The plan from both maps: the old song's bar at `exit` seconds and the new song's at `entry` land together, beat-
// matched (the new song's bars before `entry` layered under the old song, up to in->longestIntro, within what is in the
// ring, and in->after seconds of the old song past it) in in->preset's way when the tempos can meet, else Spotify's
// fallback crossfade centred there (a cut only when in->cutOnly). `aZero` and `bZero` are the ring indexes of each
// song's second 0 (the new song's as it plays after any seek). false when what the ring holds does not reach.
bool SGAutoMixMakeMapPlan(const SGAutoMixPlanInput *in, const SGAutoMixSongMap *a, double aZero, double exit,
                          const SGAutoMixSongMap *b, double bZero, double entry, SGAutoMixPlan *out);

// How the maps were pinned to the ring, for the log: each song's second 0 moved by `shift` ms from the guess by the
// loudness (with `score`, its correlation) and then by `grid` ms to the hits.
typedef struct { double aShift, aScore, aGrid, bShift, bScore, bGrid, aZero, bZero; } SGAutoMixPinning;

// SGAutoMixMakeMapPlan with both songs' second 0 found in what was read first: `aMono` is the old song from in->aAnalyzed
// to in->aTo, `bMono` the new one from in->bFrom to in->bTo; each guess (a ring index, from the player's clock) is
// searched 150 ms either way by loudness and then taken to the hits.
bool SGAutoMixPlanFromMaps(const SGAutoMixPlanInput *in, const float *aMono, const SGAutoMixSongMap *a, double aZeroGuess,
                           double exit, const float *bMono, const SGAutoMixSongMap *b, double bZeroGuess, double entry,
                           SGAutoMixPlan *out, SGAutoMixPinning *pinning);

#endif
