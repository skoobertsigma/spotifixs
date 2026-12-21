// AutoMix's engine: a DJ's two decks made out of one Spotify player.
//
// Spotify plays one song after the other; the engine sits between Spotify's mixer and the rest of the chain
// (SGPlayerSetMixStage, Shared/Player/SpeedPitch.h) and pulls the mixer at the pace it chooses, keeping what it pulled
// ahead in a ring indexed by pulled frame. Over the last part of a song it pulls faster than it plays (gather), so the
// song's end is held here when Spotify's decoder moves on to the next song. From that boundary the engine plays the
// held end alone while it pulls the next song quickly (lookahead), so the driver can read both songs' beats and make a
// plan (SGAutoMixPlan.h). When the old song reaches the plan's start, both play together (mix): the old song through a
// time-stretch unit at the new song's tempo, their bars lined up, each through its own filter and fade; then the new
// song plays on from the ring while the engine pulls slower than it plays until nothing is held (drain).
//
// Spotify's clock is then off by what is held, and by the new song's intro when the plan skips into it: the engine says
// which frame of each song is audible (SGAutoMixEngineAudible), and the driver hooks the player's position with it.
//
// Threading: SGAutoMixEngineStage runs on the render thread and touches only atomics and its own state; it never
// allocates, locks, logs or sends a message. The rest is for other threads and sets requests the next render takes.
#ifndef SG_AUTOMIX_ENGINE_H
#define SG_AUTOMIX_ENGINE_H
#include <AudioToolbox/AudioToolbox.h>
#include <stdbool.h>
#include <stdint.h>
#include "SGAutoMixPlan.h"

// The same shape as SGPlayerPull and SGPlayerMixStage (Shared/Player/SpeedPitch.h), without their header's UIKit.
typedef OSStatus (*SGAutoMixPull)(void *context, UInt32 frames, AudioBufferList *data, UInt32 *sounding);

// Allocates the ring (32 MB, once). Off the render thread. false when it could not be.
bool SGAutoMixEngineSetUp(void);
bool SGAutoMixEngineIsSetUp(void);
// The ring's length in frames.
uint64_t SGAutoMixEngineCapacity(void);

OSStatus SGAutoMixEngineStage(UInt32 frames, AudioBufferList *data, UInt32 *sounding, SGAutoMixPull pull, void *context);

// The music output's client format: float, non-interleaved, two channels is taken, anything else passes as it is. A
// change drops what is held. Any thread but the render one.
void SGAutoMixEngineSetFormat(double sampleRate, bool takes);
// Makes the old song's time-stretch unit for `sampleRate` when there is none for it yet. Main thread: making an audio
// unit on Spotify's audio thread, under Shared/Player's lock, could hold its output up.
void SGAutoMixEngineMakeStretch(double sampleRate);
double SGAutoMixEngineRate(void);   // 0 while the format is not taken
bool SGAutoMixEngineCanStretch(void);
// And one for the new song too, so both can move to meet (SGAutoMixPlan's glide).
bool SGAutoMixEngineCanGlide(void);

// Pull 1 + ratio frames per frame played until `leadSeconds` are held.
void SGAutoMixEngineGather(double ratio, double leadSeconds);
// The next song starts at this pulled frame: play the old song's held end, and pull the new one up to `aheadSeconds`
// ahead at 1 + ratio frames per frame played.
void SGAutoMixEngineBoundary(int64_t index, double ratio, double aheadSeconds);
// The plan for the boundary given last. Refused when its start has already played (the old song then plays out).
void SGAutoMixEngineSubmitPlan(const SGAutoMixPlan *plan);
void SGAutoMixEngineFlush(void);
void SGAutoMixEngineSetHold(bool hold);
// While set, the lookahead pulls nothing of the new song (the old song's held end plays on): the driver seeks the new
// song meanwhile, so the first frame pulled after it is the seek's, at SGAutoMixEnginePulled.
void SGAutoMixEngineSetLookaheadPaused(bool paused);

// A slow or metered network: nothing is read ahead past what Spotify has ready. The first pull of a gather or a
// lookahead that Spotify answers short or slowly stops the read-ahead there, and gives the blend up when too little is
// read by then for one. Any thread.
void SGAutoMixEngineSetGentle(bool gentle);
// Why the blend of the transition under way was given up: what is held then plays out, gapless, into what Spotify
// hands over next, and nothing more is pulled ahead. Set by the render thread (Spotify ran short, on any network),
// cleared by the next gather or a flush.
typedef enum {
    SGAutoMixKept = 0,
    SGAutoMixGaveUpUnbuffered = 2,   // gentle: Spotify did not have the songs ready
    SGAutoMixGaveUpStarved = 3,      // the ring ran out during the gather or the lookahead: a gap was heard
    SGAutoMixGaveUpShort = 4,        // Spotify answered the gather short again and again: its buffer kept running dry
    SGAutoMixGaveUpReleased = 5,     // SGAutoMixEngineRelease (AutoMix was switched off)
} SGAutoMixGiveUp;
SGAutoMixGiveUp SGAutoMixEngineGivenUp(void);
// Gives the blend under way up from another thread for `why`, as the render thread does on its own, even once
// committed: what is held plays out, gapless, and then the sound passes as it is. Unlike SGAutoMixEngineFlush, which
// drops what is held and so jumps what plays ahead by it (up to half a minute). A reason already set stays. Any thread
// but the render one; taken at the next render.
void SGAutoMixEngineGiveUp(SGAutoMixGiveUp why);
// The same, for AutoMix switched off (SGAutoMixGaveUpReleased).
void SGAutoMixEngineRelease(void);
// Before a step of the driver's that cannot be undone (its skip out of the song, the new song's seek): from then on
// the engine does not give the blend up on its own. false when it already has, and the step is not to be taken.
bool SGAutoMixEngineCommit(void);

// `count` frames of the ring from pulled frame `from`, mixed to mono, for the analysis. false when they are not all
// in the ring (not pulled yet, or written over). Any thread but the render one.
bool SGAutoMixEngineCopyMono(uint64_t from, uint32_t count, float *mono);

typedef enum { SGAutoMixIdle, SGAutoMixGathering, SGAutoMixHolding, SGAutoMixLookahead, SGAutoMixMixing } SGAutoMixPhase;
SGAutoMixPhase SGAutoMixEnginePhase(void);
int64_t SGAutoMixEnginePulled(void);       // the next frame the mixer will hand over
int64_t SGAutoMixEngineBoundaryIndex(void);
// How far into the mix playing now, 0 to 1; -1 when none plays.
double SGAutoMixEngineMixProgress(void);
double SGAutoMixEngineLeadSeconds(void);   // pulled and not played yet
// The audible frame of the old song (what plays, or during a mix the stretched deck's) and of the new one (its deck
// during a mix, what plays after it, the boundary before it), and the host time (mach) of the render they are from.
void SGAutoMixEngineAudible(int64_t *old, int64_t *fresh, uint64_t *host);

typedef struct {
    uint64_t mixes, refused, starved;
    uint64_t backoffs;             // times pulling ahead was put off because Spotify was slow to hand sound over
    uint64_t shortPulls;           // pulls Spotify answered with less than asked: its decoded buffer ran dry
    uint64_t silentRenders;        // renders the engine output silent while it held something (heard as a stop)
    uint64_t heldRenders;          // of those, renders silent because Spotify said it was paused
    uint64_t droppedFrames;        // frames of Spotify's unmarked silence not kept
    bool lastBeatmatched;
    uint64_t limitedFrames;        // frames of mixes the limiter held down by over 1 dB
    double slowestRender;          // the longest a render of a mix took, of the time it plays for (1 or over: a dropout)
} SGAutoMixEngineStats;
SGAutoMixEngineStats SGAutoMixEngineReadStats(void);

#endif
