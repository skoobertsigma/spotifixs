#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum { SGDuplicateUnreadable, SGDuplicateDifferent, SGDuplicateIdentical } SGDuplicateComparison;

// Only a complete comparison through both EOFs is positive. Start with a
// small block for unrelated files whose lengths happen to be the same.
static inline SGDuplicateComparison SGDuplicateBytes(FILE *left, FILE *right, uint64_t bytes,
                                                     bool (*cancelled)(void *), void *context) {
    if (!left || !right || left == right || !bytes) return SGDuplicateUnreadable;
    const size_t block = 65536;
    unsigned char *buffer = malloc(2 * block);
    if (!buffer) return SGDuplicateUnreadable;
    SGDuplicateComparison result = SGDuplicateUnreadable;
    size_t length = 4096;
    while (bytes) {
        if (cancelled && cancelled(context)) goto done;
        if (bytes < length) length = (size_t)bytes;
        if (fread(buffer, 1, length, left) != length ||
            fread(buffer + block, 1, length, right) != length) goto done;
        if (memcmp(buffer, buffer + block, length) != 0) {
            result = SGDuplicateDifferent;
            goto done;
        }
        bytes -= length;
        length = block;
    }
    if (fgetc(left) == EOF && fgetc(right) == EOF && !ferror(left) && !ferror(right))
        result = SGDuplicateIdentical;
done:
    free(buffer);
    return result;
}

// Durations in local metadata are whole seconds. Never group unknown lengths
// or very short clips by tags alone. Compare the shortest and longest, not a
// chain of neighbouring lengths.
static inline bool SGDuplicateSimilarLengths(int64_t shortest, int64_t longest) {
    return shortest >= 15 && longest >= shortest && longest - shortest <= 3;
}
