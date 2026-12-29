#include "../../tweak/Sources/Shared/LyricsSearch/LyricsSeek.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(SGSearchSeekSeconds(-1, 1000, 0, 500) == 0);
    assert(SGSearchSeekSeconds(350, -500, 0, 0) == 0);
    assert(SGSearchSeekSeconds(60000, 400, 250, -150) == 60);
    assert(SGSearchSeekSeconds(60250, 250, 1500, 1500) == 60.5);
    assert(SGSearchSeekSeconds(1000, -500, -1000, -250) == 1.25);
    puts("Saved lyric jump and per-song offset tests passed.");
    return 0;
}
