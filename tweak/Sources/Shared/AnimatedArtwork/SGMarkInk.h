#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <math.h>

// Top-left RGBA pixels, premultiplied. Only retain scanned ink. A small
// connected-component filter removes isolated noise without filling gaps
// or synthesizing any strokes. Selection is a rectangle in image pixels.
static inline int SGMarkIsolate(uint8_t *p, int w, int h, int sample, float threshold) {
    if (!p || w < 12 || h < 6 || w > 2048 || h > 2048 || sample < 0 || sample >= w*h ||
        p[4*sample+3] < 200 || !(threshold >= 6 && threshold <= 145)) return 0;
    int n = w*h, kept = 0;
    int *queue = malloc(n * sizeof(int));
    uint8_t *seen = calloc(n,1);
    if (!queue || !seen) { free(queue); free(seen); return 0; }
    int r = p[4*sample], g = p[4*sample+1], b = p[4*sample+2];
    for (int i=0; i<n; i++) {
        uint8_t *pixel = p+4*i;
        int dr = pixel[0]-r, dg = pixel[1]-g, db = pixel[2]-b;
        float d = sqrtf(dr*dr + dg*dg + db*db);
        uint8_t a = pixel[3] < 200 ? 0 : (uint8_t)(255 * fminf(1, fmaxf(0,(threshold-d)/(threshold*.3f))));
        pixel[0] = pixel[1] = pixel[2] = pixel[3] = a;
    }
    int offsets[] = {-w-1,-w,-w+1,-1,1,w-1,w,w+1};
    for (int i=0; i<n; i++) {
        if (seen[i] || !p[4*i+3]) continue;
        int count = 1;
        queue[0] = i; seen[i] = 1;
        for (int j=0; j<count; j++) {
            int idx = queue[j];
            for (int k=0; k<8; k++) {
                int next = idx + offsets[k];
                if (next < 0 || next >= n || abs(idx%w-next%w)>1 || seen[next] || !p[4*next+3]) continue;
                queue[count++] = next; seen[next] = 1;
            }
        }
        if (count < 5 + n/90000) {
            for (int j=0; j<count; j++) for (int c=0; c<4; c++) p[4*queue[j]+c] = 0;
        } else kept += count;
    }
    free(queue); free(seen);
    return kept >= 32 && kept < n * .42;
}
