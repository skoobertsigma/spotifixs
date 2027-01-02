#ifndef SGShortcutGrid_h
#define SGShortcutGrid_h

#include <stddef.h>

enum { SGShortcutMaxColumns = 8 };

typedef struct {
    unsigned width, height, column, line;
} SGShortcutSlot;

// Feed the saved spans into a scratch array on each layout. Width zero asks
// for one column, with the last automatic tile filling any adjoining space.
// Coordinates are logical, so only the final conversion to points needs RTL.
static inline unsigned SGPackShortcuts(SGShortcutSlot *slots, size_t count, unsigned columns) {
    if (!count) return 0;
    if (columns == 0) columns = 1;
    if (columns > SGShortcutMaxColumns) columns = SGShortcutMaxColumns;
    unsigned bottom[SGShortcutMaxColumns] = {0};
    unsigned line = 0, column = 0, tallEnd = 0;
    for (size_t i = 0; i < count; ++i) {
        SGShortcutSlot *slot = &slots[i];
        unsigned span = slot->width ? slot->width : 1;
        if (span > columns) span = columns;
        if (!slot->height) slot->height = 1;

        // The cursor moves forward in reading order. Only tall tiles can
        // extend into later rows, so a grid of short tiles skips the scan.
        for (;;) {
            if (column + span > columns) {
                column = 0;
                ++line;
            }
            if (line >= tallEnd) break;
            unsigned x = column;
            while (x < column + span && bottom[x] <= line) ++x;
            if (x == column + span) break;
            column = x + 1;
        }
        if (!slot->width && i + 1 == count) {
            while (column + span < columns && bottom[column + span] <= line) ++span;
        }
        slot->width = span;
        slot->column = column;
        slot->line = line;
        if (slot->height > 1) {
            unsigned end = line + slot->height;
            if (end > tallEnd) tallEnd = end;
            for (unsigned x = column; x < column + span; ++x) bottom[x] = end;
        }
        column += span;
    }
    return tallEnd > line ? tallEnd : line + 1;
}

#endif
