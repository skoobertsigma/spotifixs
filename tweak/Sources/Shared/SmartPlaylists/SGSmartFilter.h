#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

// Zero for a missing optional number, -1 for malformed input.
static inline int SGSmartNumber(const char *text, size_t length) {
    if (!text || length > 6) return -1;
    int value = 0;
    for (size_t i = 0; i < length; ++i) {
        if (text[i] < '0' || text[i] > '9') return -1;
        value = value * 10 + text[i] - '0';
    }
    return length && !value ? -1 : value;
}

// YYYY, YYYY-MM or YYYY-MM-DD in the local Gregorian calendar. A zero
// component is a wildcard only when its whole field was left out.
typedef struct { int year, month, day; } SGSmartDate;
static inline bool SGSmartParseDate(const char *text, size_t length, SGSmartDate *result) {
    *result = (SGSmartDate){0};
    if (!length) return true;
    if (!text || (length != 4 && length != 7 && length != 10)) return false;
    int year = SGSmartNumber(text, 4);
    if (year < 1000) return false;
    result->year = year;
    if (length == 4) return true;
    int month = SGSmartNumber(text + 5, 2);
    if (text[4] != '-' || month < 1 || month > 12) return false;
    result->month = month;
    if (length == 7) return true;
    static const int days[] = {31,28,31,30,31,30,31,31,30,31,30,31};
    bool leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);
    int day = SGSmartNumber(text + 8, 2);
    if (text[7] != '-' || day < 1 || day > days[month - 1] + (month == 2 && leap)) return false;
    result->day = day;
    return true;
}

static inline bool SGSmartDateMatches(SGSmartDate filter, int year, int month, int day) {
    return (!filter.year || filter.year == year) && (!filter.month || filter.month == month) &&
           (!filter.day || filter.day == day);
}

typedef struct { int64_t last; unsigned int count; } SGSmartPlays;
static inline void SGSmartCount(SGSmartPlays *plays, int64_t end) {
    if (end > plays->last) plays->last = end;
    ++plays->count;
}

static inline bool SGSmartHeardMatches(SGSmartPlays plays, int64_t now, int days, unsigned int minimum) {
    return plays.count >= minimum && (!days || !plays.count || plays.last <= now - (int64_t)days * 86400);
}
