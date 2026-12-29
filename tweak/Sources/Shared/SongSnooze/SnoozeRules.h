#pragma once
#include <math.h>
#include <stdbool.h>

// A month can span 31 days plus a clock change. Reject corrupt values
// that would otherwise act like a permanent block after a settings import.
static inline bool SGSnoozeInEffect(double now, double until) {
    return isfinite(now) && isfinite(until) && until > now && until - now <= 32 * 86400;
}
