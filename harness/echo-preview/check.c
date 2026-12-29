#include "../../tweak/Sources/Shared/MixDJ/EchoPreviewRules.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    size_t picks[] = {0, 1, 2, 3, 4};
    assert(SGEchoPreviewSize == 5);
    assert(SGEchoPreviewNext(0, NULL, 0, 0) == 0);
    assert(SGEchoPreviewNext(5, picks, 5, 2) == 5);
    assert(SGEchoPreviewNext(9, picks, 5, 5) == 9);
    assert(SGEchoPreviewNext(9, picks, 5, 2) == 5);
    picks[2] = 8;
    assert(SGEchoPreviewNext(9, picks, 5, 2) == 2);
    picks[2] = 9;
    assert(SGEchoPreviewNext(9, picks, 5, 2) == 9);
    for (size_t n = 1; n <= 24; ++n) {
        size_t selected = n < SGEchoPreviewSize ? n : SGEchoPreviewSize;
        for (size_t i = 0; i < selected; ++i) picks[i] = i;
        for (size_t turn = 0; turn < 120; ++turn) {
            size_t slot = (turn * 7 + 1) % selected;
            size_t next = SGEchoPreviewNext(n, picks, selected, slot);
            if (selected == n) { assert(next == n); continue; }
            assert(next < n);
            for (size_t i = 0; i < selected; ++i) assert(picks[i] != next);
            picks[slot] = next;
        }
    }
    puts("Echo preview replacement checks passed");
    return 0;
}
