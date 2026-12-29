// cc -std=c11 -Wall -Werror harness/album-transitions/check.c -o /tmp/album-check && /tmp/album-check
#include "../../tweak/Sources/Shared/AlbumTransitions/AlbumOrder.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    assert(!SGAlbumOrdinal(NULL));
    assert(!SGAlbumOrdinal(""));
    assert(!SGAlbumOrdinal("0"));
    assert(!SGAlbumOrdinal("3/12"));
    assert(!SGAlbumOrdinal("-1"));
    assert(!SGAlbumOrdinal("65536"));
    assert(!SGAlbumOrdinal("429496729601"));
    assert(SGAlbumOrdinal("012") == 12);
    assert(SGAlbumOrdinal("65535") == 65535);
    assert(SGAlbumOrderForNumbers(0, 1, 1, 2) == SGAlbumOrderUnknown);
    assert(SGAlbumOrderForNumbers(2, 1, 2, 0) == SGAlbumOrderUnknown);
    for (unsigned a = 1; a <= 100; ++a) {
        for (unsigned b = 1; b <= 100; ++b) {
            SGAlbumOrder result = b == a + 1 ? SGAlbumOrderConsecutive : SGAlbumOrderSeparate;
            assert(SGAlbumOrderForNumbers(1, a, 1, b) == result);
            assert(SGAlbumOrderForNumbers(2, a, 2, b) == result);
            assert(SGAlbumOrderForNumbers(1, a, 2, b) == SGAlbumOrderSeparate);
        }
    }
    puts("Album transition order passed");
}
