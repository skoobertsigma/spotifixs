#pragma once
#include <stdbool.h>
#include <string.h>

// Two device panics in dart-ane while the first Sing load was outstanding.
// Apply the exclusion before compilation, including background preparation.
static inline bool SGSingNeedsCPU(const char *machine) {
    return !machine || !machine[0] || strcmp(machine, "iPhone15,2") == 0;
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <sys/utsname.h>
static inline BOOL SGSingCPUOnlyDevice(void) {
    static BOOL restricted;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        struct utsname system;
        restricted = uname(&system) != 0 || SGSingNeedsCPU(system.machine);
    });
    return restricted;
}
#endif
