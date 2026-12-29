#include "Shared/SmartPlaylists/SGSmartFilter.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    SGSmartDate date;
    assert(SGSmartParseDate("", 0, &date) && SGSmartDateMatches(date, 0, 0, 0));
    assert(SGSmartParseDate("2024", 4, &date));
    assert(SGSmartDateMatches(date, 2024, 12, 31) && !SGSmartDateMatches(date, 2025, 1, 1));
    assert(SGSmartParseDate("2024-02", 7, &date));
    assert(SGSmartDateMatches(date, 2024, 2, 29) && !SGSmartDateMatches(date, 2024, 3, 1));
    assert(SGSmartParseDate("2000-02-29", 10, &date));
    assert(SGSmartDateMatches(date, 2000, 2, 29) && !SGSmartDateMatches(date, 2000, 2, 28));
    const char *bad[] = {"2023-02-29", "1900-02-29", "2024-04-31", "2024-00", "2024-13", "2024-05-00",
                         "2024-2-1", "2024-", "2024/06/30", "2023trailing", "ab12", "0000", "2024-01-01 "};
    for (size_t i = 0; i < sizeof(bad) / sizeof(*bad); ++i)
        assert(!SGSmartParseDate(bad[i], strlen(bad[i]), &date));
    assert(SGSmartNumber("", 0) == 0 && SGSmartNumber("75", 2) == 75);
    assert(SGSmartNumber("0", 1) == -1 && SGSmartNumber("3.5", 3) == -1 && SGSmartNumber("3x", 2) == -1);
    assert(SGSmartNumber("-1", 2) == -1 && SGSmartNumber("999999", 6) == 999999);
    assert(SGSmartNumber("1000000", 7) == -1 && SGSmartNumber("1\0x", 3) == -1);

    const int64_t now = 1800000000, cutoff = now - 30 * 86400;
    SGSmartPlays plays = {0};
    assert(SGSmartHeardMatches(plays, now, 30, 0));
    assert(!SGSmartHeardMatches(plays, now, 30, 1));
    SGSmartCount(&plays, cutoff);
    SGSmartCount(&plays, cutoff - 100);
    assert(plays.count == 2 && plays.last == cutoff);
    assert(SGSmartHeardMatches(plays, now, 30, 2));
    assert(!SGSmartHeardMatches(plays, now, 30, 3));
    SGSmartCount(&plays, cutoff + 1);
    assert(!SGSmartHeardMatches(plays, now, 30, 0));
    assert(SGSmartHeardMatches(plays, now + 1, 30, 3));
    assert(!SGSmartHeardMatches(plays, now, 999999, 0));
    assert(SGSmartHeardMatches(plays, now, 0, 3));
    puts("PASS Smart Playlists dates, input validation, recency and play counts");
    return 0;
}
