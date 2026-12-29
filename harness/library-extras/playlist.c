#include <assert.h>
#include <stdio.h>
#include "../../tweak/Sources/Shared/LibraryExtras/PlaylistRules.h"

int main(void) {
    unsigned membership[5] = {0}, merged[5], count = 0;
    const unsigned lists[][5] = {{2, 1, 1, 3, 2}, {4, 3, 4, 2, 2}};
    for (size_t side = 0; side < 2; ++side) {
        for (size_t i = 0; i < 5; ++i) {
            unsigned track = lists[side][i];
            if (!membership[track]) merged[count++] = track;
            membership[track] = SGLibMembership(membership[track], side);
        }
    }
    assert(count == 4 && merged[0] == 2 && merged[1] == 1 && merged[2] == 3 && merged[3] == 4);
    assert(membership[1] == 1 && membership[4] == 2 && membership[2] == 3 && membership[3] == 3);
    for (size_t count = 0; count < 1002; ++count) {
        size_t cursor = 0;
        while (cursor < count) {
            size_t batch = SGLibBatchLength(count, cursor);
            assert(batch > 0 && batch <= 100 && cursor + batch <= count);
            cursor += batch;
        }
        assert(cursor == count && !SGLibBatchLength(count, cursor));
    }
    puts("PASS playlist membership, order, picker batches");
    return 0;
}
