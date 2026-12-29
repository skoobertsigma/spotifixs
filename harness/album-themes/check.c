#include "../../tweak/Sources/Shared/AlbumThemes/AlbumThemeRules.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

int main(void) {
    const int count = 29;
    assert(SGAlbumThemeMode(-1, count) == -1);
    assert(SGAlbumThemeMode(0, count) == 0);
    assert(SGAlbumThemeMode(count - 1, count) == count - 1);
    assert(SGAlbumThemeMode(count, count) == -1);
    assert(SGAlbumThemeMode(1.5, count) == -1);
    assert(SGAlbumThemeMode(INFINITY, count) == -1);
    assert(SGAlbumThemeMode(NAN, count) == -1);
    assert(SGThemeAlbumForSong(true, true, false, false, false) == SGThemeTrackAlbum);
    assert(SGThemeAlbumForSong(true, true, true, true, false) == SGThemeTrackAlbum);
    assert(SGThemeAlbumForSong(true, false, true, false, false) == SGThemeContextAlbum);
    assert(SGThemeAlbumForSong(true, false, true, true, false) == SGThemeNoAlbum);
    assert(SGThemeAlbumForSong(true, false, true, false, true) == SGThemeNoAlbum);
    assert(SGThemeAlbumForSong(false, true, true, false, false) == SGThemeNoAlbum);
    assert(SGThemeAlbumForSong(true, false, false, false, false) == SGThemeNoAlbum);
    puts("Album theme mode and album identity checks passed.");
    return 0;
}
