#pragma once
#include <stdbool.h>
#include <math.h>

typedef enum {
    SGEchoOriginal, SGEchoLightBands, SGEchoLive
} SGEchoPowerRoute;

// The GPU session belongs to one explicit foreground selection. The CPU-only
// setting and models on other devices retain their existing playback policy.
static inline SGEchoPowerRoute SGEchoStemRoute(bool gpu, bool foreground, bool granted,
                                              bool warm, bool hot, bool lowPower) {
    if (hot || lowPower) return SGEchoOriginal;
    if (!gpu || foreground || (granted && !warm)) return SGEchoLive;
    return SGEchoLightBands;
}

// A finite task reports only the remaining part of the song. A seek cannot
// extend the grant by rewinding the progress indicator.
static inline int SGEchoSongProgress(double start, double end, double now, int previous) {
    if (!isfinite(start) || !isfinite(end) || !isfinite(now) || start < 0 || end <= start) return -1;
    if (now >= end) return 1000;
    if (now <= start) return previous;
    int value = (int)(1000 * ((now - start) / (end - start)));
    return value > previous ? value : previous;
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>
void SGEchoArmStemJob(void (*refresh)(void));
BOOL SGEchoUpdateStemJob(BOOL eligible, BOOL ready);
void SGEchoStemJobProgress(void);
NSString *SGEchoLockHelp(void);
#endif
