// harness/automix/analyze.c: SGAutoMixAnalyze on a range of a 16-bit WAV.
//   analyze file.wav from_seconds to_seconds
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "Shared/AutoMix/SGAutoMixAnalysis.h"

float *readWav(const char *path, uint32_t *frames, double *rate) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    unsigned char header[12];
    fread(header, 1, 12, f);
    int channels = 2; *rate = 44100;
    short *pcm = NULL; uint32_t bytes = 0;
    for (;;) {
        char id[4]; uint32_t size;
        if (fread(id, 1, 4, f) != 4 || fread(&size, 4, 1, f) != 1) break;
        if (!memcmp(id, "fmt ", 4)) {
            unsigned char fmt[64]; fread(fmt, 1, size, f);
            channels = fmt[2] | fmt[3] << 8; *rate = fmt[4] | fmt[5] << 8 | fmt[6] << 16 | fmt[7] << 24;
        } else if (!memcmp(id, "data", 4)) {
            pcm = malloc(size); bytes = (uint32_t)fread(pcm, 1, size, f); break;
        } else fseek(f, size, SEEK_CUR);
    }
    fclose(f);
    *frames = bytes / 2 / channels;
    float *mono = malloc(sizeof(float) * *frames);
    for (uint32_t i = 0; i < *frames; i++) {
        float s = 0; for (int c = 0; c < channels; c++) s += pcm[i * channels + c] / 32768.0f;
        mono[i] = s / channels;
    }
    free(pcm);
    return mono;
}

#ifndef NO_MAIN
int main(int argc, char **argv) {
    uint32_t frames; double rate;
    float *mono = readWav(argv[1], &frames, &rate);
    uint32_t a = (uint32_t)(atof(argv[2]) * rate), b = (uint32_t)(atof(argv[3]) * rate);
    if (b > frames) b = frames;
    SGAutoMixBeats beats;
    if (!SGAutoMixAnalyze(mono + a, b - a, rate, argc > 4 ? atof(argv[4]) : 0, &beats)) { puts("no beat"); return 1; }
    printf("%.2f BPM, confidence %.2f, first beat %.3f s, bar starts on beat %d of %d beats\n", beats.bpm, beats.confidence,
           beats.firstBeat / rate + atof(argv[2]), beats.downbeat, beats.beats);
    printf("per beat low dB:"); for (int i = 0; i < beats.beats; i++) printf(" %.0f", beats.low[i]); puts("");
    return 0;
}
#endif
