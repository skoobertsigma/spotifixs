// cc -std=c11 -Wall -Werror harness/local-artists/check.c -o /tmp/artist-check && /tmp/artist-check
#include "../../tweak/Sources/Shared/LocalArtists/ArtistMatch.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(SGLocalArtistResolve(false, false, false, true, true) == SGLocalArtistMatched);
    assert(SGLocalArtistResolve(false, false, false, true, false) == SGLocalArtistSuggest);
    assert(SGLocalArtistResolve(false, false, false, false, true) == SGLocalArtistHidden);
    assert(SGLocalArtistResolve(false, false, false, false, false) == SGLocalArtistHidden);
    // A manual link survives an alias or different edition. Unlinking suppresses automatic re-linking.
    assert(SGLocalArtistResolve(true, true, false, false, false) == SGLocalArtistLinked);
    assert(SGLocalArtistResolve(true, false, false, true, true) == SGLocalArtistHidden);
    for (unsigned inputs = 0; inputs < 16; ++inputs)
        assert(SGLocalArtistResolve(inputs & 1, inputs & 2, true, inputs & 4, inputs & 8) == SGLocalArtistHidden);
    puts("Artist matching and override rules passed");
}
