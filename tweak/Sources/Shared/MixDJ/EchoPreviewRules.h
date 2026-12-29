#pragma once
#include <stddef.h>
#include <stdbool.h>

enum { SGEchoPreviewSize = 5 };

// Walk the ranked pool, wrapping once. Never dislodge another edited slot
// or re-offer the song being replaced. A return of count means no spare.
static inline size_t SGEchoPreviewNext(size_t count, const size_t *indices, size_t selected, size_t slot) {
    if (slot >= selected || indices[slot] >= count || selected >= count) return count;
    for (size_t offset = 1; offset < count; ++offset) {
        size_t index = (indices[slot] + offset) % count;
        bool taken = false;
        for (size_t i = 0; i < selected; ++i) if (indices[i] == index) { taken = true; break; }
        if (!taken) return index;
    }
    return count;
}
