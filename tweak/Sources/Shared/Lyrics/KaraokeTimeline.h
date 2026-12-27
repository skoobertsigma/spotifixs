#pragma once
#include <stddef.h>
#include <stdint.h>

// The first instant a line can lead is its start or the latest end of all
// earlier voices, whichever is later. Several lines can turn over at once.
// Keep the running maximum even for malformed lines shorter than zero.
static inline intptr_t SGKaraokeRecordLead(intptr_t *onset, intptr_t previousEnd,
                                           intptr_t start, intptr_t sungEnd) {
    *onset = previousEnd > start ? previousEnd : start;
    return *onset > sungEnd ? *onset : sungEnd;
}

// First entry strictly after the position. Equal entries are skipped together,
// including an overlapping verse that finished before it could take the lead.
static inline size_t SGKaraokeAfter(const intptr_t *times, size_t count, intptr_t position) {
    size_t lo = 0, hi = count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        if (times[mid] <= position) lo = mid + 1;
        else hi = mid;
    }
    return lo;
}
