#include "../../tweak/Sources/Shared/SongBookmarks/BookmarkDecision.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    // Old song, next song loading, incomplete duration, then ready.
    assert(SGDecideBookmark(false, true, false, false, 44, 210, 80) == SGBookmarkWait);
    assert(SGDecideBookmark(true, false, true, false, 44, 250, 0) == SGBookmarkWait);
    assert(SGDecideBookmark(true, false, false, false, 44, 0, 0) == SGBookmarkWait);
    assert(SGDecideBookmark(true, false, false, false, 44, 250, 0) == SGBookmarkSeek);
    assert(SGDecideBookmark(true, false, false, true, 44, 250, 0) == SGBookmarkWait);
    assert(SGDecideBookmark(true, false, false, true, 44, 250, 44.3) == SGBookmarkReached);
    // Another track took over. A late callback cannot seek it.
    assert(SGDecideBookmark(false, false, false, false, 44, 250, 0) == SGBookmarkStop);
    assert(SGDecideBookmark(false, true, false, true, 44, 250, 0) == SGBookmarkStop);
    assert(SGDecideBookmark(true, false, false, false, 44, 44, 0) == SGBookmarkStop);
    assert(SGDecideBookmark(true, false, false, false, NAN, 250, 0) == SGBookmarkStop);
    assert(SGDecideBookmark(true, false, false, false, -1, 250, 0) == SGBookmarkStop);
    assert(SGDecideBookmark(true, false, false, false, 0, 250, 10) == SGBookmarkSeek);
    puts("Song bookmark playback checks passed");
    return 0;
}
