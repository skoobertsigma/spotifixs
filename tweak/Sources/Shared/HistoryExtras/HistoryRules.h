#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// Boundaries are local calendar starts from NSCalendar. Days may last 23 or 25 hours.
typedef struct { int64_t start, end; } SGHistoryRange;

static inline bool SGHistoryContains(SGHistoryRange range, int64_t end) {
    return range.start <= end && end < range.end;
}

static inline bool SGHistorySameDay(int month, int day, int candidateMonth, int candidateDay) {
    return month == candidateMonth && day == candidateDay;
}

// Sorted, non-overlapping ranges. A gap or an out-of-range play has no bucket.
static inline size_t SGHistoryIndex(const SGHistoryRange *ranges, size_t count, int64_t end) {
    size_t lo = 0, hi = count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        if (ranges[mid].end <= end) lo = mid + 1;
        else hi = mid;
    }
    return lo < count && SGHistoryContains(ranges[lo], end) ? lo : count;
}

static inline unsigned SGHeatLevel(size_t plays) {
    return (plays > 0) + (plays >= 5) + (plays >= 10) + (plays >= 20);
}

// Imports can arrive in any order. The original log index breaks ties, even
// for multiple occurrences of one song with a minute-resolution timestamp.
typedef struct { int64_t end, ms; size_t index; } SGSessionEntry;

static inline int SGSessionOrder(const void *lhs, const void *rhs) {
    const SGSessionEntry *a = lhs, *b = rhs;
    if (a->end != b->end) return a->end < b->end ? -1 : 1;
    return (a->index > b->index) - (a->index < b->index);
}

static inline int64_t SGSessionStart(SGSessionEntry entry) {
    return entry.end - entry.ms / 1000;
}

// Look at silence between plays rather than penalising a long song.
static inline size_t SGSessionFirst(const SGSessionEntry *entries, size_t past) {
    if (!past) return 0;
    size_t first = past - 1;
    while (first && SGSessionStart(entries[first]) - entries[first - 1].end < 30 * 60) first--;
    return first;
}

// One bit per resolved outcome, newest in the low bit. Unknowns never shift the window.
typedef struct { unsigned count, bits; } SGSkipWindow;

static inline SGSkipWindow SGSkipAppend(SGSkipWindow window, bool skipped) {
    return (SGSkipWindow){window.count < 6 ? window.count + 1 : 6, ((window.bits << 1) | skipped) & 63u};
}

static inline unsigned SGSkipThree(unsigned bits) {
    return (bits & 1) + ((bits >> 1) & 1) + ((bits >> 2) & 1);
}

static inline bool SGSkipRising(SGSkipWindow window) {
    unsigned recent = SGSkipThree(window.bits);
    return window.count == 6 && recent >= 2 && recent > SGSkipThree(window.bits >> 3);
}

static inline bool SGEarlyNext(double position, double duration, double outro) {
    return position >= 0 && position < 30 && position < duration / 2 && position + outro + 1 < duration;
}

static inline bool SGConfirmedNext(double command, double changed) {
    return command > 0 && changed >= command && changed - command <= 5;
}

// The busiest hour is the one with the most listening time. Earlier hours win ties.
static inline unsigned SGHistoryPeakHour(const int64_t hours[24]) {
    unsigned peak = 0;
    for (unsigned hour = 1; hour < 24; hour++) if (hours[hour] > hours[peak]) peak = hour;
    return peak;
}
