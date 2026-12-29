// A weighted random race within each freshness band, followed by artist
// spacing. The standalone harness supplies the same inputs as the player.
#pragma once
#include <math.h>
#include <stdint.h>
#include <stdlib.h>

typedef struct {
    size_t index, artist, copy;
    unsigned recent;
    double rank;
} SGShuffleCandidate;

static inline SGShuffleCandidate SGShuffleMake(size_t index, size_t artist, size_t copy, size_t plays,
                                              int64_t last, int64_t now, uint32_t draw) {
    unsigned recent = !last || last <= now - 7 * 86400 ? 0 : last <= now - 86400 ? 1 : 2;
    // The logarithmic penalty keeps a favourite with hundreds of plays in the draw.
    double uniform = ((double)draw + 1) / ((double)UINT32_MAX + 2);
    return (SGShuffleCandidate){index, artist, copy, recent, -log(uniform) * (1 + log1p((double)plays))};
}

static inline int SGShuffleCompare(const void *left, const void *right) {
    const SGShuffleCandidate *a = left, *b = right;
    if (a->recent != b->recent) return a->recent < b->recent ? -1 : 1;
    if (a->copy != b->copy) return a->copy < b->copy ? -1 : 1;
    if (a->rank != b->rank) return a->rank < b->rank ? -1 : 1;
    return (a->index > b->index) - (a->index < b->index);
}

typedef struct {
    size_t head, remaining;
} SGShuffleArtist;

// Artist IDs are dense, starting at zero. Keep one linked list per artist
// in rank order. When an artist owns over half the remaining positions,
// delaying it would force an avoidable repeat later.
static inline int SGShuffleArrange(SGShuffleCandidate *songs, size_t count, size_t artists, size_t *order) {
    if (!count) return 1;
    SGShuffleArtist *groups = calloc(artists, sizeof(*groups));
    size_t *next = calloc(count, sizeof(*next));
    if (!groups || !next) { free(groups); free(next); return 0; }
    qsort(songs, count, sizeof(*songs), SGShuffleCompare);
    for (size_t i = count; i-- > 0;) {
        SGShuffleArtist *group = &groups[songs[i].artist];
        next[i] = group->head;
        group->head = i;
        group->remaining++;
    }
    size_t previous = SIZE_MAX, earlier = SIZE_MAX;
    for (size_t i = 0; i < count; ++i) {
        size_t best = SIZE_MAX;
        for (size_t g = 0; g < artists; ++g) {
            const SGShuffleCandidate *song = &songs[groups[g].head];
            if (artists > 1 && song->artist == previous) continue;
            if (groups[g].remaining > (count - i) / 2) { best = g; break; }
            if (best == SIZE_MAX) { best = g; continue; }
            const SGShuffleCandidate *choice = &songs[groups[best].head];
            // Within a band prefer another intervening artist if available.
            if ((song->recent == choice->recent && (song->artist == earlier) != (choice->artist == earlier))
                ? choice->artist == earlier : groups[g].head < groups[best].head) best = g;
        }
        size_t head = groups[best].head;
        earlier = previous;
        previous = songs[head].artist;
        order[i] = songs[head].index;
        groups[best].head = next[head];
        if (!--groups[best].remaining) groups[best] = groups[--artists];
    }
    free(next);
    free(groups);
    return 1;
}
