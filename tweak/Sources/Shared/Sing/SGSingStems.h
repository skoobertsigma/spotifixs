#pragma once
#import "SGSingEngine.h"
#import "SGSingComputePolicy.h"

typedef NS_ENUM(NSInteger, SGSingStemState) {
    SGSingStemsPreparing, SGSingStemsPlaying, SGSingStemsUnavailable, SGSingStemsBehind,
    SGSingStemsLoading, SGSingStemsStopped, SGSingStemsCPUOnly, SGSingStemsTimedOut, SGSingStemsDeferred
};

// Main thread. A NULL mixer returns the shared timeline to Karaoke. The status
// callback runs on main only when the effective state changes.
void SGSingUseStems(NSURL *url, const SGSingStemMixer *mixer, void (*changed)(SGSingStemState), BOOL (*defer)(void));
// The requested Core ML configuration. Core ML assigns individual operations.
BOOL SGSingGPUStems(void);
// A grant is limited to an already running Echo model. It never authorizes
// another load, prewarming or a different device route.
BOOL SGSingSetStemGPUGrant(BOOL granted);

static inline BOOL SGSingStemModel(NSURL *url) {
    return [url.lastPathComponent isEqualToString:@"EchoStems.mlmodelc"];
}
