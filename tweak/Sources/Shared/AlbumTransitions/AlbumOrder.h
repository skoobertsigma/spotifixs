#pragma once

// A missing number is unknown. Don't interpret malformed tags as disc one.
static inline unsigned SGAlbumOrdinal(const char *number) {
    if (!number || !*number) return 0;
    unsigned value = 0;
    for (; *number; ++number) {
        if (*number < '0' || *number > '9') return 0;
        value = value * 10 + (*number - '0');
        if (value > 65535) return 0;
    }
    return value;
}

typedef enum {
    SGAlbumOrderUnknown, SGAlbumOrderSeparate, SGAlbumOrderConsecutive
} SGAlbumOrder;

static inline SGAlbumOrder SGAlbumOrderForNumbers(unsigned discA, unsigned a, unsigned discB, unsigned b) {
    if (!discA || !discB || !a || !b) return SGAlbumOrderUnknown;
    return discA == discB && a + 1 == b ? SGAlbumOrderConsecutive : SGAlbumOrderSeparate;
}
