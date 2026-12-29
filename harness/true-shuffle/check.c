// cc -std=c11 -Wall -Wextra -Werror harness/true-shuffle/check.c -lm -o /tmp/shuffle && /tmp/shuffle
#include "../../tweak/Sources/Shared/TrueShuffle/TrueShuffleRules.h"
#include <assert.h>
#include <stdio.h>

static const int64_t now = 1800000000, day = 86400;

static void priorities(void) {
    size_t order[6];
    SGShuffleCandidate songs[] = {
        SGShuffleMake(0, 0, 0, 1, now - day + 1, now, UINT32_MAX),
        SGShuffleMake(1, 1, 0, 1, now - 7 * day + 1, now, UINT32_MAX),
        SGShuffleMake(2, 2, 0, 500, now - 7 * day, now, 0),
        SGShuffleMake(3, 3, 0, 1, now - 8 * day, now, 0),
        SGShuffleMake(4, 4, 0, 0, 0, now, 0),
        SGShuffleMake(5, 5, 0, 1, now - day, now, 0),
    };
    assert(SGShuffleArrange(songs, 6, 6, order));
    size_t expected[] = {4, 3, 2, 1, 5, 0};
    for (size_t i = 0; i < 6; ++i) assert(order[i] == expected[i]);

    // Two copies of a URI and a different song by the same artist.
    SGShuffleCandidate oneArtist[] = {
        SGShuffleMake(0, 0, 0, 0, 0, now, UINT32_MAX),
        SGShuffleMake(1, 0, 1, 0, 0, now, UINT32_MAX),
        SGShuffleMake(2, 0, 0, 0, 0, now, 0),
    };
    assert(SGShuffleArrange(oneArtist, 3, 1, order));
    assert(order[0] == 0 && order[1] == 2 && order[2] == 1);

    SGShuffleCandidate equal[] = {SGShuffleMake(0, 0, 0, 0, 0, now, 0),
                                  SGShuffleMake(1, 1, 0, 0, 0, now, 1)};
    assert(SGShuffleArrange(equal, 2, 2, order) && order[0] == 1);
}

// Every distribution of 1..8 songs across one to four artists, in several
// random orders. The only unavoidable adjacencies are the excess of the
// largest artist over the number of available gaps.
static void spacing(size_t counts[4], size_t artists) {
    SGShuffleCandidate songs[32];
    size_t artist[32], order[32], largest = 0, count = 0;
    for (size_t g = 0; g < artists; ++g) {
        if (largest < counts[g]) largest = counts[g];
        for (size_t n = 0; n < counts[g]; ++n) artist[count++] = g;
    }
    uint32_t draw = 43;
    for (size_t trial = 0; trial < 8; ++trial) {
        for (size_t i = 0; i < count; ++i) {
            draw = 1664525u * draw + 1013904223u;
            songs[i] = SGShuffleMake(i, artist[i], 0, draw % 13, now - (draw % 10) * day, now, draw);
        }
        assert(SGShuffleArrange(songs, count, artists, order));
        int seen[32] = {0};
        size_t repeats = 0;
        for (size_t i = 0; i < count; ++i) {
            assert(order[i] < count && !seen[order[i]]);
            seen[order[i]] = 1;
            if (i && artist[order[i]] == artist[order[i - 1]]) repeats++;
        }
        size_t gaps = count - largest + 1;
        assert(repeats == (largest > gaps ? largest - gaps : 0));
    }
}

int main(void) {
    assert(SGShuffleArrange(NULL, 0, 0, NULL));
    priorities();
    for (size_t artists = 1; artists <= 4; ++artists) {
        for (size_t i = 0; i < (1u << (3 * artists)); ++i) {
            size_t counts[4];
            for (size_t g = 0; g < artists; ++g) counts[g] = 1 + ((i >> (3 * g)) & 7);
            spacing(counts, artists);
        }
    }
    puts("True Shuffle priorities, duplicates and 37,440 permutation/artist-spacing cases passed");
    return 0;
}
