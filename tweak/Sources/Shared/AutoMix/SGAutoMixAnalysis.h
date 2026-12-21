// AutoMix's ear: a song's tempo, its beat grid, where its bars start, and how loud its bass and the whole of it are on
// each beat, read from a few seconds of its sound. The planner (SGAutoMixPlan.h) lines two songs' grids up with it.
//
// Plain C, no Apple framework, so the same file builds into the tweak and into harness/automix on any machine.
// It allocates: off the render thread only.
#ifndef SG_AUTOMIX_ANALYSIS_H
#define SG_AUTOMIX_ANALYSIS_H
#include <stdbool.h>
#include <stdint.h>

enum { kSGAutoMixMaxBeats = 512 };

typedef struct {
    double bpm;                         // 0 when no steady beat was found
    double period;                      // frames per beat at the sound's rate
    double firstBeat;                   // frames from the start of what was read to its first beat
    int downbeat;                       // 0-3: the first beat that starts a bar is beat `downbeat`
    double confidence;                  // 0-1: how clearly the onsets repeat at that period
    int beats;                          // whole beats from firstBeat to the end of what was read
    float low[kSGAutoMixMaxBeats];      // per beat, dB: 30-150 Hz, the kick and the bass
    float level[kSGAutoMixMaxBeats];    // per beat, dB: everything
} SGAutoMixBeats;

// `mono` is `frames` frames at `rate`. Tempos are looked for between 70 and 140 BPM, the range DJs count hip-hop, pop
// and house in (a 160 BPM song reads as 80). `near`, when not 0, is a tempo to read this one near (the other song's):
// the beat is then taken within 10% of it, in that octave. NO when the sound is too short or silent.
bool SGAutoMixAnalyze(const float *mono, uint32_t frames, double rate, double near, SGAutoMixBeats *out);

// How far, in frames, the hits of `mono` land from where `count` beats (frames into `mono`) say they are: the median
// of the steepest rise of the transient energy within 70 ms of each. 0 with fewer than four beats to read. For a beat
// grid from elsewhere (Spotify's own analysis), whose times and the frames played are a few tens of ms apart.
double SGAutoMixGridOffset(const float *mono, uint32_t frames, double rate, const double *beats, int count);

// The frame just past the last part of `mono` louder than -48 dBFS, plus `tail` frames of its decay: where a song's
// sound really ends, before its trailing silence.
uint32_t SGAutoMixSoundEnd(const float *mono, uint32_t frames, uint32_t tail);

#endif
