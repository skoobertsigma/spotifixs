#include "Shared/PlaylistHistory/SGPlaylistCoverage.h"
#include <stdio.h>

#define CHECK(condition) do { if (!(condition)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); return 1; } } while (0)

int main(void) {
    SGPlaylistCoverage c = {0};
    CHECK(!SGPlaylistComplete(c));
    CHECK(SGPlaylistExpect(&c, 4));
    CHECK(SGPlaylistConsume(&c, 1, true, true));
    CHECK(!SGPlaylistComplete(c));
    CHECK(SGPlaylistExpect(&c, 4));
    CHECK(SGPlaylistConsume(&c, 3, true, false) && SGPlaylistComplete(c));
    CHECK(!SGPlaylistConsume(&c, 0, true, false) && !SGPlaylistComplete(c));

    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistConsume(&c, 0, true, true));
    CHECK(SGPlaylistConsume(&c, 5, true, false) && SGPlaylistComplete(c));
    c = (SGPlaylistCoverage){0};
    CHECK(!SGPlaylistConsume(&c, 0, true, false));
    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistExpect(&c, 0) && SGPlaylistConsume(&c, 0, true, false) && SGPlaylistComplete(c));
    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistExpect(&c, 100) && SGPlaylistConsume(&c, 10, true, true));
    CHECK(!SGPlaylistConsume(&c, 89, true, false) && !SGPlaylistComplete(c));
    CHECK(!SGPlaylistConsume(&c, 1, true, false));
    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistExpect(&c, 100) && !SGPlaylistExpect(&c, 101));
    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistExpect(&c, 1) && !SGPlaylistConsume(&c, 2, true, false));
    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistConsume(&c, 12, true, true) && !SGPlaylistConsume(&c, 0, false, false));
    CHECK(!SGPlaylistComplete(c));
    c = (SGPlaylistCoverage){0};
    CHECK(!SGPlaylistExpect(&c, SGHistoryMaxEntries + 1));
    c = (SGPlaylistCoverage){0};
    CHECK(SGPlaylistConsume(&c, SGHistoryMaxEntries - 1, true, true));
    CHECK(!SGPlaylistConsume(&c, 2, true, false) && !SGPlaylistComplete(c));
    c = (SGPlaylistCoverage){0};
    for (size_t i = 1; i < SGHistoryMaxRequests; i++) CHECK(SGPlaylistConsume(&c, 1, true, true));
    CHECK(!SGPlaylistConsume(&c, 1, true, true) && !SGPlaylistComplete(c));
    puts("PASS playlist history coverage gate");
    return 0;
}
