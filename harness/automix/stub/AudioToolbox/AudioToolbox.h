// harness/automix: the few AudioToolbox types the engine and SGTimePitch.h use, for building off Apple platforms.
#pragma once
#include <stdint.h>
typedef int32_t OSStatus;
typedef uint32_t UInt32;
typedef double Float64;
typedef struct { UInt32 mNumberChannels, mDataByteSize; void *mData; } AudioBuffer;
typedef struct { UInt32 mNumberBuffers; AudioBuffer mBuffers[1]; } AudioBufferList;
typedef void *AudioUnit;
enum { noErr = 0 };
