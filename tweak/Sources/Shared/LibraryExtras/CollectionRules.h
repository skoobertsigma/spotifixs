#pragma once
#include <stdbool.h>

// Listen Later and tags save the URI immediately. Only the same signed-in
// session can replace a surviving placeholder with a resolved title.
static inline bool SGLibMayEnrich(bool sameSession, bool present, bool placeholder, bool resolved) {
    return sameSession && present && placeholder && resolved;
}

static inline bool SGLibValidTagLength(unsigned long length, bool hasControl) {
    return length > 0 && length <= 64 && !hasControl;
}
