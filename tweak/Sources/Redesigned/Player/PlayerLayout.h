#pragma once
#include <stdbool.h>

#ifdef __OBJC__
#define SGRKeyPlayerSwapOptions @"spotifyglass.redesign.player.swapOptions"
#define SGRPlayerLayoutDidChange @"SGRPlayerLayoutDidChange"
#endif

typedef enum {
    SGRLayoutNone, SGRLayoutAdd, SGRLayoutMore, SGRLayoutShuffle, SGRLayoutRepeat
} SGRLayoutItem;

typedef enum { SGRLayoutLeading, SGRLayoutTrailing, SGRLayoutHidden } SGRLayoutPosition;

static inline SGRLayoutPosition SGRLayoutDropPosition(bool right, bool rtl) {
    return right != rtl ? SGRLayoutTrailing : SGRLayoutLeading;
}

static inline SGRLayoutPosition SGRLayoutOptionPosition(SGRLayoutItem item, bool swapped, bool hidden) {
    if (hidden) return SGRLayoutHidden;
    return (item == SGRLayoutRepeat) != swapped ? SGRLayoutTrailing : SGRLayoutLeading;
}

// Both native buttons keep their own actions and hit areas. Moving one to
// the other end moves its peer back, including while that peer is hidden.
static inline bool SGRLayoutSwapFor(SGRLayoutItem item, SGRLayoutPosition position) {
    return (item == SGRLayoutRepeat) != (position == SGRLayoutTrailing);
}
