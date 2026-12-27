// Portable check of the exact index used by the published clock. The
// reference follows SGKaraokeLeadLine's two scans, including on bad input.
#include "Shared/Lyrics/KaraokeTimeline.h"
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

enum { Capacity = 512 };
typedef struct {
    intptr_t start[Capacity], end[Capacity], onset[Capacity];
    size_t count;
} Sheet;

static uint32_t seed = 1957;
static uint32_t sample(void) {
    seed = seed * 1664525u + 1013904223u;
    return seed;
}

static void indexSheet(Sheet *sheet) {
    intptr_t end = INTPTR_MIN;
    for (size_t i = 0; i < sheet->count; ++i)
        end = SGKaraokeRecordLead(&sheet->onset[i], end, sheet->start[i], sheet->end[i]);
}

static intptr_t reference(const Sheet *sheet, intptr_t position) {
    intptr_t last = -1;
    while (last + 1 < (intptr_t)sheet->count && sheet->start[last + 1] <= position) ++last;
    for (intptr_t i = 0; i < last; ++i) if (sheet->end[i] > position) return i;
    return last;
}

static intptr_t indexed(const Sheet *sheet, intptr_t position) {
    return (intptr_t)SGKaraokeAfter(sheet->onset, sheet->count, position) - 1;
}

static unsigned long comparisons;
static void check(const Sheet *sheet, intptr_t position) {
    intptr_t wanted = reference(sheet, position), actual = indexed(sheet, position);
    if (wanted != actual) {
        fprintf(stderr, "Lead at %" PRIdPTR " expected %" PRIdPTR ", got %" PRIdPTR "\n", position, wanted, actual);
        exit(1);
    }
    ++comparisons;
}

static void differential(void) {
    Sheet sheet = {0};
    check(&sheet, 0);
    for (unsigned pass = 0; pass < 600; ++pass) {
        sheet.count = sample() % 160 + 1;
        intptr_t time = -1200;
        for (size_t i = 0; i < sheet.count; ++i) {
            // Include disorder, simultaneous onsets, a voice holding over
            // several starts, instrumentals and malformed negative durations.
            if (sample()%5) time += (intptr_t)(sample()%4000) - (pass%3 ? 0 : 1800);
            sheet.start[i] = time;
            sheet.end[i] = time + (intptr_t)(sample()%8000) - 500;
        }
        indexSheet(&sheet);
        check(&sheet, INTPTR_MIN);
        check(&sheet, INTPTR_MAX);
        for (size_t i = 0; i < sheet.count; ++i) {
            for (int delta = -1; delta <= 1; ++delta) {
                check(&sheet, sheet.start[i] + delta);
                check(&sheet, sheet.end[i] + delta);
                check(&sheet, sheet.onset[i] + delta);
            }
            check(&sheet, (intptr_t)(sample()%240000) - 20000);
        }
    }
    printf("Verified %lu lyric positions against the original scan.\n", comparisons);
}

// Deterministic seek workload. Include one index build per session and
// consume every answer. The ratio is diagnostic, never a timing assertion.
static void benchmark(size_t lines) {
    enum { Seeks = 8192, Sessions = 96 };
    Sheet sheet = {0};
    sheet.count = lines;
    for (size_t i = 0; i < lines; ++i) {
        sheet.start[i] = (intptr_t)i * 2000;
        sheet.end[i] = sheet.start[i] + (i%9 ? 1650 : 2900);
    }
    intptr_t seeks[Seeks];
    for (size_t i = 0; i < Seeks; ++i) seeks[i] = (intptr_t)(sample()%(lines*2000));
    uint64_t before = 0, after = 0;
    clock_t start = clock();
    for (int run = 0; run < Sessions; ++run)
        for (int i = 0; i < Seeks; ++i) before += (uint64_t)(1 + reference(&sheet, seeks[i]+run));
    clock_t split = clock();
    for (int run = 0; run < Sessions; ++run) {
        indexSheet(&sheet);
        for (int i = 0; i < Seeks; ++i) after += (uint64_t)(1 + indexed(&sheet, seeks[i]+run));
    }
    clock_t stop = clock();
    if (before != after) exit(1);
    double linear = 1000.0 * (split - start) / CLOCKS_PER_SEC;
    double lookup = 1000.0 * (stop - split) / CLOCKS_PER_SEC;
    printf("%zu lines, %d seeks, checksum %" PRIu64 ", scan %.2f ms, index %.2f ms", lines, Seeks*Sessions, after, linear, lookup);
    if (lookup > 0) printf(" (%.2fx)", linear/lookup);
    puts("");
}

int main(void) {
    differential();
    benchmark(120);
    benchmark(Capacity);
    return 0;
}
