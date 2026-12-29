#pragma once

#include <stdbool.h>
#include <string.h>

static inline bool SGAlbumContext(const char *uri) {
    static const char prefix[] = "spotify:album:";
    if (!uri || strncmp(uri, prefix, sizeof(prefix) - 1)) return false;
    const char *id = uri + sizeof(prefix) - 1;
    for (int i = 0; i < 22; i++) {
        char c = id[i];
        if (!(('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z') || ('0' <= c && c <= '9'))) return false;
    }
    return !id[22];
}

typedef struct {
    bool entered, restore, pending;
} SGAlbumShuffle;

typedef enum {
    SGAlbumKeepShuffle, SGAlbumShuffleOff, SGAlbumShuffleOn
} SGAlbumShuffleCommand;

// This lease belongs to one account and player. Shuffle is restored only after a
// report acknowledges the command, not from a saved preference or timer.
static inline SGAlbumShuffleCommand SGAlbumShuffleStep(SGAlbumShuffle *lease, bool active, bool shuffle) {
    if (!active) {
        bool restore = lease->restore && !lease->pending && !shuffle;
        *lease = (SGAlbumShuffle){0};
        return restore ? SGAlbumShuffleOn : SGAlbumKeepShuffle;
    }
    if (!lease->entered) {
        lease->entered = true;
        lease->restore = shuffle;
    }
    if (!shuffle) lease->pending = false;
    if (!shuffle || lease->pending) return SGAlbumKeepShuffle;
    lease->pending = true;
    return SGAlbumShuffleOff;
}
