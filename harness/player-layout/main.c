#include "Redesigned/Player/PlayerLayout.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    for (int rtl = 0; rtl <= 1; ++rtl) {
        for (int right = 0; right <= 1; ++right) {
            SGRLayoutPosition side = SGRLayoutDropPosition(right, rtl);
            assert(side == (right == rtl ? SGRLayoutLeading : SGRLayoutTrailing));
            for (SGRLayoutItem item = SGRLayoutShuffle; item <= SGRLayoutRepeat; ++item) {
                bool swap = SGRLayoutSwapFor(item, side);
                SGRLayoutItem peer = item == SGRLayoutShuffle ? SGRLayoutRepeat : SGRLayoutShuffle;
                assert(SGRLayoutOptionPosition(item, swap, false) == side);
                assert(SGRLayoutOptionPosition(peer, swap, false) != side);
                assert(SGRLayoutOptionPosition(peer, swap, true) == SGRLayoutHidden);
                assert(SGRLayoutOptionPosition(item, swap, true) == SGRLayoutHidden);
            }
        }
    }
    assert(SGRLayoutOptionPosition(SGRLayoutShuffle, false, false) == SGRLayoutLeading);
    assert(SGRLayoutOptionPosition(SGRLayoutRepeat, false, false) == SGRLayoutTrailing);
    puts("player layout choices passed");
}
