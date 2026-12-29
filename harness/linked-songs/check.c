// cc -std=c11 -Wall -Werror harness/linked-songs/check.c -o /tmp/linked-check && /tmp/linked-check
#include "../../tweak/Sources/Shared/LinkedSongs/LinkedOrder.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

// Two links A → B → C and D → E. Other letters are independent tracks.
static SGLinkedRow track(char c) {
    if ('A' <= c && c <= 'C') return (SGLinkedRow){ .group = 1, .rank = c - 'A' };
    if ('D' <= c && c <= 'E') return (SGLinkedRow){ .group = 2, .rank = c - 'D' };
    return (SGLinkedRow){0};
}

static void reorder(const char *input, char *output, char current) {
    SGLinkedRow rows[64], playing = track(current);
    size_t count = strlen(input), used[64] = {0};
    assert(count <= 64);
    for (size_t i = 0; i < count; ++i) rows[i] = track(input[i]);
    SGLinkOrder(rows, count, playing.group, playing.rank);
    size_t next = 0;
    for (size_t i = 0; i < count; ++i) {
        size_t j = rows[i].source;
        assert(j < count && !used[j]++);
        if (!rows[i].group) {
            assert(j >= next); // Other songs retain their relative order.
            next = j + 1;
        }
        output[i] = input[j];
    }
    output[count] = 0;
}

static void check(const char *input, char current, const char *want) {
    char first[65], second[65];
    reorder(input, first, current);
    if (want) assert(!strcmp(first, want));
    reorder(first, second, current);
    assert(!strcmp(first, second)); // A second player report must not issue a new order.
}

int main(void) {
    check("", 0, "");
    check("X", 'B', "X");
    check("XYZ", 0, "XYZ");
    check("XCZAYB", 0, "XABCZY");
    check("XECAZYDB", 0, "XDEABCZY");
    check("XBYA", 0, "XABY");
    check("XCXA", 0, "XACX");
    check("XBXAYAB", 0, "XABXYAB");
    check("BXBYAC", 0, "ABCXBY");
    check("XCZYB", 'A', "BCXZY");
    check("XACBY", 'B', "CXABY");
    check("XACBY", 'C', "XABCY");
    check("XBAZYCBCA", 'A', "BCXABCZYA");
    srand(42);
    for (unsigned i = 0; i < 5000; ++i) {
        char input[65];
        size_t count = rand() % 65;
        for (size_t j = 0; j < count; ++j) input[j] = "ABCDEXYZ"[rand() % 8];
        input[count] = 0;
        check(input, "ABCDEXYZ"[rand() % 8], NULL);
    }
    puts("Linked Songs order passed");
}
