#pragma once
#include <stdbool.h>

typedef enum { SGCreditNone, SGCreditByName, SGCreditByID } SGCreditMatch;

// A conclusive identity comparison always wins over equal display names.
static inline SGCreditMatch SGCreditCompare(bool bothHaveID, bool sameID, bool sameName) {
    if (bothHaveID) return sameID ? SGCreditByID : SGCreditNone;
    return sameName ? SGCreditByName : SGCreditNone;
}

static inline bool SGCreditStop(int status) {
    return status == 0 || status == 401 || status == 403 || status == 429 || status >= 500;
}
