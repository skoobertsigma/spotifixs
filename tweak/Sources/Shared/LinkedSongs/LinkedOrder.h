// A group occupies the position of its first appearance. Its second copies cluster
// separately, and so on. The current song can head an already-started group.
#pragma once
#include <stdlib.h>

typedef struct {
    size_t group, rank;       // group 0 is unlinked
    size_t source, copy, anchor;
} SGLinkedRow;

static inline int SGLinkCompare(size_t a, size_t b) {
    return (a > b) - (a < b);
}

static int SGLinkByRank(const void *lhs, const void *rhs) {
    const SGLinkedRow *a = lhs, *b = rhs;
    if (a->group != b->group) return SGLinkCompare(a->group, b->group);
    if (a->rank != b->rank) return SGLinkCompare(a->rank, b->rank);
    return SGLinkCompare(a->source, b->source);
}

static int SGLinkByCopy(const void *lhs, const void *rhs) {
    const SGLinkedRow *a = lhs, *b = rhs;
    if (a->group != b->group) return SGLinkCompare(a->group, b->group);
    if (a->copy != b->copy) return SGLinkCompare(a->copy, b->copy);
    return SGLinkCompare(a->rank, b->rank);
}

static int SGLinkByAnchor(const void *lhs, const void *rhs) {
    const SGLinkedRow *a = lhs, *b = rhs;
    if (a->anchor != b->anchor) return SGLinkCompare(a->anchor, b->anchor);
    return SGLinkCompare(a->rank, b->rank);
}

static inline void SGLinkOrder(SGLinkedRow *rows, size_t count, size_t currentGroup, size_t currentRank) {
    for (size_t i = 0; i < count; ++i) rows[i].source = i;
    if (count < 2) return;
    qsort(rows, count, sizeof(*rows), SGLinkByRank);
    for (size_t i = 0; i < count; ++i) {
        SGLinkedRow *row = rows + i;
        if (!row->group) row->copy = row->source + 1;
        else if (i && row[-1].group == row->group && row[-1].rank == row->rank) row->copy = row[-1].copy + 1;
        else row->copy = row->group == currentGroup && row->rank > currentRank ? 0 : 1;
    }
    qsort(rows, count, sizeof(*rows), SGLinkByCopy);
    for (size_t i = 0; i < count;) {
        size_t end = i + 1, anchor = rows[i].source + 1;
        while (end < count && rows[end].group == rows[i].group && rows[end].copy == rows[i].copy) {
            if (rows[end].source + 1 < anchor) anchor = rows[end].source + 1;
            ++end;
        }
        for (; i < end; ++i) rows[i].anchor = rows[i].copy ? anchor : 0;
    }
    qsort(rows, count, sizeof(*rows), SGLinkByAnchor);
}
