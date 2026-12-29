#include "Shared/LocalDuplicates/DuplicateBytes.h"

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #test); return 1; } } while (0)

static bool stop(void *context) {
    return ++*(int *)context == 2;
}

static SGDuplicateComparison compare(FILE *left, FILE *right, size_t length) {
    rewind(left);
    rewind(right);
    return SGDuplicateBytes(left, right, length, NULL, NULL);
}

int main(void) {
    FILE *a = tmpfile(), *b = tmpfile();
    CHECK(a && b);
    const size_t length = 2 * 65536 + 4096 + 17;
    for (size_t i = 0; i < length; ++i) {
        int byte = i % 251;
        CHECK(fputc(byte, a) == byte && fputc(byte, b) == byte);
    }
    CHECK(compare(a, b, length) == SGDuplicateIdentical);
    CHECK(compare(a, a, length) == SGDuplicateUnreadable);
    CHECK(compare(a, b, 0) == SGDuplicateUnreadable);
    CHECK(compare(a, b, length - 1) == SGDuplicateUnreadable);
    CHECK(compare(a, b, length + 1) == SGDuplicateUnreadable);
    rewind(a);
    rewind(b);
    int checks = 0;
    CHECK(SGDuplicateBytes(a, b, length, stop, &checks) == SGDuplicateUnreadable && checks == 2);
    CHECK(fseek(b, -1, SEEK_END) == 0 && fputc(255, b) == 255);
    CHECK(compare(a, b, length) == SGDuplicateDifferent);
    fclose(a);
    fclose(b);

    CHECK(SGDuplicateSimilarLengths(15, 15));
    CHECK(SGDuplicateSimilarLengths(200, 203));
    CHECK(!SGDuplicateSimilarLengths(200, 204));
    CHECK(!SGDuplicateSimilarLengths(0, 0));
    CHECK(!SGDuplicateSimilarLengths(14, 15));
    CHECK(!SGDuplicateSimilarLengths(200, 199));
    puts("PASS Duplicate Finder byte comparisons, cancellation and duration boundaries");
    return 0;
}
