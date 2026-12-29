#pragma once
#include <stdbool.h>

// Mode indices are persisted. An out-of-range or fractional value from an
// imported setting must never be clamped to a different, valid choice.
static inline int SGAlbumThemeMode(double value, int count) {
    return value >= 0 && value < count && (int)value == value ? (int)value : -1;
}

typedef enum {
    SGThemeNoAlbum, SGThemeTrackAlbum, SGThemeContextAlbum
} SGThemeAlbumSource;

// A hand-queued or autoplay song can have the previous album as context.
// Its own album still wins when known, including when heard in a playlist.
static inline SGThemeAlbumSource SGThemeAlbumForSong(bool song, bool hasAlbum,
                                                   bool albumContext, bool queued, bool autoplay) {
    if (!song) return SGThemeNoAlbum;
    if (hasAlbum) return SGThemeTrackAlbum;
    return albumContext && !queued && !autoplay ? SGThemeContextAlbum : SGThemeNoAlbum;
}
