#pragma once
#include <math.h>
#include <stdint.h>

typedef struct { float r, g, b; } SGBarRGB;
typedef struct { SGBarRGB primary, secondary; } SGBarPalette;

// Preserve a cover's hue while lifting it enough to read on dark glass.
static inline SGBarRGB SGBarTint(SGBarRGB sum) {
    float peak = fmaxf(sum.r, fmaxf(sum.g,sum.b));
    if (peak < .001f) return (SGBarRGB){.76f,.76f,.76f};
    return (SGBarRGB){sum.r/peak, sum.g/peak, sum.b/peak};
}

// One small thumbnail per artwork change. Cluster similar hues so dark
// borders and white lettering don't wash out the cover's main colors.
static inline SGBarPalette SGBarCoverPalette(const uint8_t *pixels, unsigned count) {
    SGBarRGB sums[12] = {0};
    float weights[12] = {0};
    unsigned chromatic = 0;
    for (unsigned i=0; i<count; i++,pixels+=4) {
        if (pixels[3]<128) continue;
        float r=pixels[0], g=pixels[1], b=pixels[2];
        float peak=fmaxf(r,fmaxf(g,b)), chroma=peak-fminf(r,fminf(g,b));
        if (peak<20 || chroma<10 || chroma<.12f*peak) continue;
        float hue = peak==r ? (g-b)/chroma : peak==g ? 2+(b-r)/chroma : 4+(r-g)/chroma;
        int group = (int)floorf(hue*2+12.5f)%12;
        float weight = chroma/255.f;
        weights[group] += weight;
        sums[group].r += r*weight;
        sums[group].g += g*weight;
        sums[group].b += b*weight;
        chromatic++;
    }
    if (!chromatic || chromatic*50<count)
        return (SGBarPalette){{.82f,.82f,.82f},{1,1,1}};
    int first=0, second=-1;
    for (int i=1; i<12; i++) if (weights[i]>weights[first]) first=i;
    for (int i=0; i<12; i++) {
        if (i==first || weights[i]<weights[first]*.09f) continue;
        if (second<0 || weights[i]>weights[second]) second=i;
    }
    SGBarRGB main = SGBarTint(sums[first]);
    SGBarRGB accent = second>=0 ? SGBarTint(sums[second]) :
        (SGBarRGB){.24f+.76f*main.r,.24f+.76f*main.g,.24f+.76f*main.b};
    return (SGBarPalette){main,accent};
}
