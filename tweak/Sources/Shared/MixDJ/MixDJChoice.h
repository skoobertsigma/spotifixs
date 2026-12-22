#pragma once

#include <math.h>
#include <stdbool.h>
#include <string.h>

#define SGSpotifyDJPlaylist "spotify:playlist:37i9dQZF1EYkqdzj48dyYq"

// Accept only a playlist's own URI. The DJ's generated spotifix:vibe: seeds, radio
// contexts and Spotify's own DJ are never automatic playlist recommendations.
static inline bool SGMixDJPlaylistContext(const char *uri) {
    static const char prefix[] = "spotify:playlist:";
    if (!uri || strncmp(uri, prefix, sizeof(prefix) - 1) || !strcmp(uri, SGSpotifyDJPlaylist)) return false;
    const char *identifier = uri + sizeof(prefix) - 1;
    for (int i = 0; i < 22; ++i) {
        char c = identifier[i];
        if (!(('a' <= c && c <= 'z') || ('A' <= c && c <= 'Z') || ('0' <= c && c <= '9'))) return false;
    }
    return !identifier[22];
}

// Pinning takes precedence, even if an import also carried the song-only preference.
typedef enum {
    SGMixDJVibeAutomatic, SGMixDJVibeSong, SGMixDJVibePinned
} SGMixDJVibeMode;

static inline SGMixDJVibeMode SGMixDJResolveVibe(bool pinned, bool followSong) {
    return pinned ? SGMixDJVibePinned : followSong ? SGMixDJVibeSong : SGMixDJVibeAutomatic;
}

typedef enum {
    SGMixDJNoPlaylist, SGMixDJUsePlaylist, SGMixDJKeepPlaylist
} SGMixDJPlaylistAction;

// A queued Echo pick can report a new (or absent) context of its own.
static inline SGMixDJPlaylistAction SGMixDJPlaylistForTrack(const char *context, bool song, bool spotifyDJ, bool echoPick) {
    if (!song || spotifyDJ) return SGMixDJNoPlaylist;
    if (echoPick) return SGMixDJKeepPlaylist;
    return SGMixDJPlaylistContext(context) ? SGMixDJUsePlaylist : SGMixDJNoPlaylist;
}

// Use exactly the same half/double-time comparison for ranking and for the card.
static inline double SGMixDJTempoShift(double from, double to) {
    if (!(from > 0 && to > 0)) return NAN;
    double ratio = to / from;
    if (!isfinite(ratio) || ratio <= 0) return NAN;
    while (ratio >= 1.5) ratio /= 2;
    while (ratio < 0.75) ratio *= 2;
    return ratio - 1;
}

// An absent confidence is allowed. A low-confidence key, or one without a
// major/minor mode, cannot give a reliable distance on the Camelot wheel.
static inline int SGMixDJCamelot(int key, int mode, double confidence) {
    if (key < 0 || key > 11 || (mode != 0 && mode != 1) || confidence < 0.2) return 0;
    return ((key * 7) % 12 + (mode == 0 ? 4 : 7)) % 12 + 1;
}
