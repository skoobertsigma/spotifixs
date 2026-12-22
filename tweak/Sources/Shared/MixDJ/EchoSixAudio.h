#pragma once
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdbool.h>
#include <string.h>

// StemSplit HTDemucs 6s export. Rows are source-major, then left and right.
enum { SixDrums, SixBass, SixOther, SixVocals, SixGuitar, SixPiano, SixCount };
enum { SixRate = 44100, SixWindow = 343980, SixOverlap = SixRate, SixHop = SixWindow - SixOverlap };
static const char *const SixFiles[SixCount] = {"Drums.wav", "Bass.wav", "Other.wav", "Vocals.wav", "Guitar.wav", "Piano.wav"};

typedef struct {
    float input[2][SixWindow];
    float output[SixCount][2][SixWindow];
    float tail[SixCount][2][SixOverlap];
    int16_t pcm[2 * SixWindow];
    uint64_t written;
    bool pending;
} EchoSixAudio;

static inline int16_t SixSample(float x) {
    return (int16_t)lrintf(fminf(32767, fmaxf(-32768, x * 32768)));
}

// Each output is a little-endian 16-bit stereo WAV. Only complete sets become
// visible to the library. Update header sizes once, after the final short hop.
static inline bool SixHeader(FILE *file, uint64_t frames) {
    if (frames > (UINT32_MAX - 36) / 4) return false;
    uint32_t bytes = (uint32_t)frames * 4;
    uint32_t header[] = {0x46464952, bytes + 36, 0x45564157, 0x20746D66, 16, 0x00020001,
                         SixRate, SixRate * 4, 0x00100004, 0x61746164, bytes};
    return !fseek(file, 0, SEEK_SET) && fwrite(header, sizeof header, 1, file) == 1;
}

// The decoder supplies only new samples. Keep one second of context for
// overlap-add. Short final windows are zero-padded, never written past EOF.
static inline void SixPrepare(EchoSixAudio *audio, const float *samples, int count, int channels) {
    int start = audio->pending ? SixOverlap : 0;
    for (int c = 0; c < 2; c++) {
        float *x = audio->input[c];
        if (start) memcpy(x, x + SixHop, start * sizeof(float));
        for (int i = 0; i < count; i++) {
            float v = samples[i * channels + (channels == 1 ? 0 : c)];
            x[start + i] = isfinite(v) ? fmaxf(-1, fminf(1, v)) : 0;
        }
        memset(x + start + count, 0, (SixWindow - start - count) * sizeof(float));
    }
}

static inline bool SixWrite(EchoSixAudio *audio, int fresh, FILE *files[SixCount]) {
    int count = fresh + (audio->pending ? SixOverlap : 0);
    if (!count || count > SixWindow) return false;
    bool more = count == SixWindow;
    int emit = more ? SixHop : count;
    if (fresh) {
        for (int c = 0; c < 2; c++) for (int i = 0; i < count; i++) {
            float sum = 0;
            for (int s = 0; s < SixCount; s++) {
                float value = audio->output[s][c][i];
                if (!isfinite(value) || fabsf(value) > 16) return false;
                sum += value;
            }
            // Assign the reconstruction error to Other, before the crossfade.
            audio->output[SixOther][c][i] += audio->input[c][i] - sum;
        }
    }
    for (int s = 0; s < SixCount; s++) {
        for (int c = 0; c < 2; c++) {
            float *out = audio->output[s][c], *tail = audio->tail[s][c];
            for (int i = 0; i < emit; i++) {
                float v = fresh ? out[i] : tail[i];
                if (fresh && audio->pending && i < SixOverlap)
                    v = tail[i] + (v - tail[i]) * ((float)i / (SixOverlap - 1));
                audio->pcm[2 * i + c] = SixSample(v);
            }
            if (more) memcpy(tail, out + SixHop, SixOverlap * sizeof(float));
        }
        if (fwrite(audio->pcm, 4, emit, files[s]) != (size_t)emit) return false;
    }
    audio->pending = more;
    audio->written += emit;
    return true;
}
