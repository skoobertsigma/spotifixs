// cc -std=c11 -Itweak/Sources harness/album-mode/main.c -o /tmp/album-mode && /tmp/album-mode
#include "Shared/AlbumMode/AlbumShuffle.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(SGAlbumContext("spotify:album:0123456789AbCdefGhijkL"));
    assert(!SGAlbumContext(NULL));
    assert(!SGAlbumContext("spotify:album:"));
    assert(!SGAlbumContext("spotify:album:0123456789AbCdefGhijk"));
    assert(!SGAlbumContext("spotify:album:0123456789AbCdefGhijkL:track"));
    assert(!SGAlbumContext("spotify:album:0123456789AbCdefGhijk!"));
    assert(!SGAlbumContext("spotify:playlist:0123456789AbCdefGhijkL"));
    SGAlbumShuffle lease = {0};
    assert(SGAlbumShuffleStep(&lease, false, true) == SGAlbumKeepShuffle);
    assert(SGAlbumShuffleStep(&lease, true, true) == SGAlbumShuffleOff);
    assert(SGAlbumShuffleStep(&lease, true, true) == SGAlbumKeepShuffle);
    assert(SGAlbumShuffleStep(&lease, true, false) == SGAlbumKeepShuffle);
    // The next album continues the lease, with no intervening shuffle-on.
    assert(SGAlbumShuffleStep(&lease, true, false) == SGAlbumKeepShuffle);
    assert(SGAlbumShuffleStep(&lease, false, false) == SGAlbumShuffleOn);
    assert(SGAlbumShuffleStep(&lease, false, false) == SGAlbumKeepShuffle);

    // Initially off. Even after a shuffle attempt, leave it off on exit.
    assert(SGAlbumShuffleStep(&lease, true, false) == SGAlbumKeepShuffle);
    assert(SGAlbumShuffleStep(&lease, true, true) == SGAlbumShuffleOff);
    assert(SGAlbumShuffleStep(&lease, true, false) == SGAlbumKeepShuffle);
    assert(SGAlbumShuffleStep(&lease, false, false) == SGAlbumKeepShuffle);

    // No off acknowledgement, or a new player/account: no restoration.
    assert(SGAlbumShuffleStep(&lease, true, true) == SGAlbumShuffleOff);
    assert(SGAlbumShuffleStep(&lease, false, false) == SGAlbumKeepShuffle);
    assert(SGAlbumShuffleStep(&lease, true, true) == SGAlbumShuffleOff);
    assert(SGAlbumShuffleStep(&lease, true, false) == SGAlbumKeepShuffle);
    lease = (SGAlbumShuffle){0};
    assert(SGAlbumShuffleStep(&lease, false, false) == SGAlbumKeepShuffle);
    puts("Album mode context and shuffle lifecycle checks passed");
}
