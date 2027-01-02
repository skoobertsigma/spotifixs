// cc -O2 -std=c11 -DSG_SHORTCUT_STANDALONE shortcut-grid.c -o shortcut-grid && ./shortcut-grid --bench
#include "../../tweak/Sources/App/SGShortcutGrid.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { MaxTiles = 64, MaxHeight = 8 };
static unsigned layouts;

#define CHECK(expr) do { if (!(expr)) { \
    fprintf(stderr, "Shortcut layout %u failed at line %d: %s\n", layouts, __LINE__, #expr); \
    exit(1); \
} } while (0)

// Use a literal cell map as an independent reference. Scan one cell at a time
// to catch unnecessary gaps as well as collisions and changes in reading order.
static void verify(const SGShortcutSlot *input, size_t count, unsigned columns) {
    unsigned char used[MaxTiles * MaxHeight][SGShortcutMaxColumns] = {{0}};
    SGShortcutSlot tiles[MaxTiles];
    memcpy(tiles, input, count * sizeof(*tiles));
    unsigned rows = SGPackShortcuts(tiles, count, columns);
    if (!columns) columns = 1;
    if (columns > SGShortcutMaxColumns) columns = SGShortcutMaxColumns;
    unsigned cursor = 0, extent = 0;
    for (size_t i = 0; i < count; ++i) {
        SGShortcutSlot t = tiles[i];
        unsigned w = input[i].width ? input[i].width : 1;
        if (w > columns) w = columns;
        CHECK(t.height == (input[i].height ? input[i].height : 1));
        CHECK(t.column < columns && t.line <= MaxTiles * MaxHeight - t.height);
        for (;;) {
            unsigned x = cursor % columns, y = cursor / columns;
            CHECK(y <= MaxTiles * MaxHeight - t.height);
            int fits = x + w <= columns;
            for (unsigned dy = 0; fits && dy < t.height; ++dy)
                for (unsigned dx = 0; dx < w; ++dx)
                    if (used[y + dy][x + dx]) fits = 0;
            if (fits) break;
            ++cursor;
        }
        CHECK(t.column == cursor % columns && t.line == cursor / columns);
        if (!input[i].width && i + 1 == count)
            while (t.column + w < columns && !used[t.line][t.column + w]) ++w;
        CHECK(t.width == w && t.column + w <= columns);
        for (unsigned y = t.line; y < t.line + t.height; ++y) {
            for (unsigned x = t.column; x < t.column + w; ++x) {
                CHECK(!used[y][x]);
                used[y][x] = 1;
            }
            if (extent <= y) extent = y + 1;
        }
        ++cursor;
    }
    CHECK(rows == extent);
    ++layouts;
}

static uint32_t seed = 1;
static unsigned nextValue(void) {
    seed = seed * UINT32_C(1664525) + UINT32_C(1013904223);
    return seed >> 8;
}

void checkShortcutGrid(void) {
    SGShortcutSlot tiles[MaxTiles] = {{0}};
    CHECK(SGPackShortcuts(NULL, 0, 4) == 0);
    for (unsigned cols = 0; cols <= SGShortcutMaxColumns + 1; ++cols) {
        for (size_t n = 0; n <= MaxTiles; ++n) verify(tiles, n, cols);
    }
    for (unsigned cols = 1; cols <= SGShortcutMaxColumns; ++cols) {
        // Every combination of three tiles with automatic, explicit or
        // oversized widths, including tall neighbours of the last tile.
        unsigned choices = (cols + 2) * 3;
        for (unsigned code = 0; code < choices * choices * choices; ++code) {
            unsigned rest = code;
            for (unsigned i = 0; i < 3; ++i, rest /= choices) {
                tiles[i].width = (rest % choices) / 3;
                tiles[i].height = 1 + rest % 3;
            }
            verify(tiles, 3, cols);
        }
        for (unsigned trial = 0; trial < 4000; ++trial) {
            size_t count = 1 + nextValue() % MaxTiles;
            for (size_t i = 0; i < count; ++i) {
                tiles[i].width = nextValue() % (cols + 2);
                tiles[i].height = nextValue() % (MaxHeight + 1);
            }
            verify(tiles, count, cols);
        }
    }
    printf("Passed %u shortcut layouts\n", layouts);
}

#ifdef SG_SHORTCUT_STANDALONE
static void benchmark(const char *name, SGShortcutSlot *tiles, size_t count, unsigned columns) {
    // Keep the actual packer call observable even under whole-file optimization.
    unsigned (*volatile pack)(SGShortcutSlot *, size_t, unsigned) = SGPackShortcuts;
    unsigned checksum = 0;
    const unsigned repeats = 1000000;
    clock_t start = clock();
    for (unsigned i = 0; i < repeats; ++i) {
        tiles[count - 1].width = 0;
        checksum += pack(tiles, count, columns);
    }
    double ns = (double)(clock() - start) * 1e9 / CLOCKS_PER_SEC / repeats;
    printf("%s (%zu tiles, %u columns): %.1f ns per layout (%u)\n", name, count, columns, ns, checksum);
}

int main(int argc, char **argv) {
    checkShortcutGrid();
    SGShortcutSlot tiles[MaxTiles];
    if (argc == 2 && !strcmp(argv[1], "--bench")) {
        memset(tiles, 0, sizeof(tiles));
        benchmark("Default", tiles, 6, 2);
        for (size_t i = 0; i < 35; ++i) {
            tiles[i].width = 1 + (i % 5 == 0) + (i % 11 == 0);
            tiles[i].height = 1 + (i % 4 == 0);
        }
        benchmark("Mixed", tiles, 35, 4);
    }
    return 0;
}
#endif
