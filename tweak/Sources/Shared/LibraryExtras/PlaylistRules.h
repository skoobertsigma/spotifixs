#pragma once
#include <stddef.h>
#include <stdbool.h>

enum { SGLibPickerLimit = 100, SGLibMaxPages = 1000, SGLibMaxEntries = 50000 };

static inline size_t SGLibBatchLength(size_t count, size_t offset) {
    if (offset >= count) return 0;
    return count - offset > SGLibPickerLimit ? SGLibPickerLimit : count - offset;
}

// The first appearance on either side sets merge order. The second list
// may promote a song from A-only to shared, but cannot insert it again.
static inline unsigned SGLibMembership(unsigned previous, bool second) {
    return previous | (second ? 2u : 1u);
}
