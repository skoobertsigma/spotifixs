#pragma once
#include <stdbool.h>

typedef enum {
    SGLocalArtistHidden, SGLocalArtistSuggest, SGLocalArtistMatched, SGLocalArtistLinked
} SGLocalArtistMatch;

// A namesake alone is only a suggestion. A user's explicit opt-out or a link
// to a different Spotify artist takes precedence over any catalogue overlap.
static inline SGLocalArtistMatch SGLocalArtistResolve(bool hasChoice, bool linked, bool claimed,
                                                     bool sameName, bool sharedRelease) {
    if (claimed) return SGLocalArtistHidden;
    if (hasChoice) return linked ? SGLocalArtistLinked : SGLocalArtistHidden;
    if (!sameName) return SGLocalArtistHidden;
    return sharedRelease ? SGLocalArtistMatched : SGLocalArtistSuggest;
}
