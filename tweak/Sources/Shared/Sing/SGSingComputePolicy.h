#pragma once
#include <stdbool.h>
#include <string.h>

// Keep Karaoke, prewarming and live stems off the Neural Engine on the
// iPhone 14 Pro after two dart-ane panics. Only live stems may use its GPU.
typedef enum {
    SGSingStandard,
    SGSingForegroundGPU,
    SGSingCPUOnly
} SGSingDeviceRoute;

static inline SGSingDeviceRoute SGSingRouteForMachine(const char *machine) {
    if (!machine || !machine[0]) return SGSingCPUOnly;
    return strcmp(machine, "iPhone15,2") == 0 ? SGSingForegroundGPU : SGSingStandard;
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <sys/utsname.h>
static inline SGSingDeviceRoute SGSingDevicePolicy(void) {
    static SGSingDeviceRoute route;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        struct utsname system;
        route = SGSingRouteForMachine(uname(&system) == 0 ? system.machine : NULL);
    });
    return route;
}
#endif
