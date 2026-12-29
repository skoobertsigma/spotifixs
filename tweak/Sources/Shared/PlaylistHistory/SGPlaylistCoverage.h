// Count source entries before duplicate songs, episodes and local files are
// filtered out. Only a terminal response can authorize a new snapshot.
#pragma once
#include <stdbool.h>
#include <stddef.h>

enum { SGHistoryMaxEntries = 10000, SGHistoryMaxRequests = 128,
       SGHistoryMaxVersions = 8, SGHistoryMaxPlaylists = 24, SGHistoryMaxSongs = 80000 };

typedef struct {
    size_t requests, entries, total;
    bool hasTotal, failed, finished;
} SGPlaylistCoverage;

static inline bool SGPlaylistExpect(SGPlaylistCoverage *coverage, size_t total) {
    if (coverage->failed || coverage->finished || total > SGHistoryMaxEntries ||
        (coverage->hasTotal && coverage->total != total)) {
        coverage->failed = true;
        return false;
    }
    coverage->hasTotal = true;
    coverage->total = total;
    return true;
}

static inline bool SGPlaylistConsume(SGPlaylistCoverage *coverage, size_t entries, bool valid, bool more) {
    if (coverage->failed || coverage->finished || !valid ||
        ++coverage->requests > SGHistoryMaxRequests || (more && coverage->requests == SGHistoryMaxRequests) ||
        entries > SGHistoryMaxEntries - coverage->entries) {
        coverage->failed = true;
        return false;
    }
    coverage->entries += entries;
    // A missing page must never turn the previous playlist into a list of removals.
    if ((coverage->hasTotal && (coverage->entries > coverage->total || (!more && coverage->entries != coverage->total))) ||
        (!more && !coverage->entries && !coverage->hasTotal)) {
        coverage->failed = true;
        return false;
    }
    coverage->finished = !more;
    return true;
}

static inline bool SGPlaylistComplete(SGPlaylistCoverage coverage) {
    return coverage.finished && !coverage.failed;
}
