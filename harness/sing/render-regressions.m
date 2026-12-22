// Deterministic render-contract checks with a stand-in for AUReverb2 (unavailable on macOS).
#ifndef SG_SING_ENGINE_SOURCE
#define SG_SING_ENGINE_SOURCE "../../tweak/Sources/Shared/Sing/SGSingEngine.m"
#endif
#import <pthread.h>
#import <Foundation/Foundation.h>
#import <CoreML/CoreML.h>
static int handoffLock(pthread_mutex_t *lock);
static int handoffUnlock(pthread_mutex_t *lock);
#define pthread_mutex_lock handoffLock
#define pthread_mutex_unlock handoffUnlock
#import SG_SING_ENGINE_SOURCE
#undef pthread_mutex_unlock
#undef pthread_mutex_lock
#include <stdio.h>

struct SGDSPReverb { uint64_t rendered; double rate; };
SGDSPReverb *SGDSPReverbCreate(double rate, int preset, float amount) {
    SGDSPReverb *room = calloc(1, sizeof *room);
    room->rate = rate;
    return room;
}
void SGDSPReverbSetSend(SGDSPReverb *room, int preset) {}
void SGDSPReverbReset(SGDSPReverb *room) { room->rendered = 0; }
void SGDSPReverbFree(void *room) { free(room); }
// A unity wet return makes the sum independently predictable and records actual DSP activity.
void SGDSPReverbRun(void *state, float *left, float *right, uint32_t frames) {
    ((SGDSPReverb *)state)->rendered += frames;
}

static int failures;
#define CHECK(condition, message) do { \
    if (!(condition)) { fprintf(stderr, "FAIL: %s\n", message); failures++; } \
    else printf("ok: %s\n", message); \
} while (0)

static OSStatus pullVocal(void *context, UInt32 frames, float *left, float *right, UInt32 *sounding) {
    float amplitude = *(float *)context;
    for (UInt32 i = 0; i < frames; i++) left[i] = right[i] = amplitude;
    if (sounding) *sounding = frames;
    return noErr;
}

static SGSingEngine *fixture(float amplitude, float angle, float room) {
    SGSingEngine *engine = SGSingEngineCreate();
    if (!engine) { fprintf(stderr, "engine allocation failed\n"); exit(1); }
    pthread_mutex_lock(&engine->lock);
    atomic_store(&engine->alive, false);
    pthread_cond_signal(&engine->wake);
    pthread_mutex_unlock(&engine->lock);
    pthread_join(engine->worker, NULL);
    engine->worker = NULL;
    // A centered vocal is all of the original mix; three seconds are buffered and separated.
    for (unsigned i = 0; i < kRing; i++)
        engine->left[i] = engine->right[i] = engine->vocalsLeft[i] = engine->vocalsRight[i] = amplitude;
    atomic_store(&engine->written, 3 * kSGSingRate);
    atomic_store(&engine->ready, 3 * kSGSingRate);
    atomic_store(&engine->hasSeparator, true);
    atomic_store(&engine->on, true);
    atomic_store(&engine->mixing, true);
    atomic_store(&engine->targetLead, 3 * kSGSingRate);
    engine->running = engine->wasWorking = engine->established = true;
    engine->amount = 1;
    engine->voiceAngle = angle;
    engine->sendGain = room / 2;
    SGSingEngineSetVoiceAngle(engine, angle);
    SGSingEngineSetSpatial(engine, true, 1, room, 1);
    return engine;
}

// One model pass that returns the input as bass, silence elsewhere. Exercise real STFT and
// Core ML feature decoding without depending on downloaded weights.
@interface StemModel : MLModel
@property unsigned predictions;
@property BOOL missingDrums, badDrums;
@end
@implementation StemModel
- (id<MLFeatureProvider>)predictionFromFeatures:(id<MLFeatureProvider>)input error:(NSError **)error {
    _predictions++;
    MLMultiArray *spectrum = [input featureValueForName:@"spectrum"].multiArrayValue;
    MLMultiArray *zero = [[MLMultiArray alloc] initWithShape:spectrum.shape dataType:MLMultiArrayDataTypeFloat32 error:error];
    if (!zero) return nil;
    [zero getMutableBytesWithHandler:^(void *bytes, NSInteger size, NSArray<NSNumber *> *strides) { memset(bytes, 0, size); }];
    NSMutableDictionary *outputs = [@{@"vocals_spectrum": zero, @"bass_spectrum": spectrum} mutableCopy];
    if (!_missingDrums) outputs[@"drums_spectrum"] = zero;
    if (_badDrums) {
        MLMultiArray *bad = [[MLMultiArray alloc] initWithShape:spectrum.shape dataType:MLMultiArrayDataTypeFloat16 error:error];
        if (!bad) return nil;
        [bad getMutableBytesWithHandler:^(void *bytes, NSInteger size, NSArray<NSNumber *> *strides) {
            memset(bytes, 0, size);
            ((_Float16 *)bytes)[0] = NAN;
        }];
        outputs[@"drums_spectrum"] = bad;
    }
    return [[MLDictionaryFeatureProvider alloc] initWithDictionary:outputs error:error];
}
@end

static void stemPrediction(void) {
    StemModel *cpu = [StemModel alloc], *fast = [StemModel alloc];
    NSError *error = nil;
    fast.missingDrums = YES;
    CHECK([SGSingSeparator warmUp:fast error:NULL] >= 0 && [SGSingSeparator warmUp:fast stems:YES error:&error] < 0
          && error.code == 1, "only stem warm-up requires the additional outputs");
    fast.missingDrums = NO;
    fast.badDrums = YES;
    CHECK([SGSingSeparator warmUp:fast stems:YES error:&error] < 0 && error.code == 2, "warm-up rejects non-finite drums");
    SGSingSeparator *separator = [[SGSingSeparator alloc] initWithModel:cpu];
    [separator setFastModel:fast named:@"test"];
    fast.predictions = 0;
    float (*samples)[kSGSingWindowFrames] = calloc(8, sizeof *samples);
    samples[0][21000] = 0.25f;
    samples[1][42000] = -0.5f;
    BOOL ok = [separator separateLeft:samples[0] right:samples[1] vocalsLeft:samples[2] vocalsRight:samples[3]
                              bassLeft:samples[4] bassRight:samples[5] drumsLeft:samples[6] drumsRight:samples[7] error:&error];
    CHECK(ok && fast.predictions == 1 && cpu.predictions == 1 && separator.stats.fallbacks == 1
          && fabsf(samples[4][21000] - 0.25f) < 1e-5 && fabsf(samples[5][42000] + 0.5f) < 1e-5
          && !samples[2][21000] && !samples[7][42000], "one shared prediction per copy, failed drums retry the whole window");
    SGSingSeparator *fastOnly = [[SGSingSeparator alloc] initWithModel:nil];
    fast.badDrums = NO;
    fast.predictions = 0;
    [fastOnly setFastModel:fast named:@"test"];
    memset(samples[4], 0, sizeof *samples);
    ok = [fastOnly separateLeft:samples[0] right:samples[1] vocalsLeft:samples[2] vocalsRight:samples[3]
                        bassLeft:samples[4] bassRight:samples[5] drumsLeft:samples[6] drumsRight:samples[7] error:NULL];
    CHECK(ok && fast.predictions == 1 && !fastOnly.stats.fallbacks && fabsf(samples[4][21000] - 0.25f) < 1e-5,
          "fast-only stem loader can predict without a CPU copy");
    free(samples);
}

static struct {
    unsigned begins, frames, ends, generation;
    float input, bass, drums, vocals;
} probe;
static bool beginStems(double rate, unsigned generation) {
    probe.begins++;
    probe.generation = generation;
    return true;
}
static void mixStems(float x, float y, float b, float d, float p, float q, float v, float w, float *outL, float *outR) {
    probe.frames++;
    probe.input = x;
    probe.bass = b;
    probe.drums = q;
    probe.vocals = v;
    *outL = x / 2;
    *outR = y / 2;
}
static void endStems(void) { probe.ends++; }
static const SGSingStemMixer stemMixer = {beginStems, mixStems, endStems};

static void stemPlayback(void) {
    float left[8192], right[8192], amplitude = 0.75f;
    SGSingEngine *engine = fixture(amplitude, M_PI_2, 1);
    CHECK(!engine->extra && SGSingEngineSetStemMixer(engine, &stemMixer) && engine->extra,
          "extra channels allocated only for stem playback");
    SGSingEngineSetLevel(engine, 0.5f);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(!probe.begins && left[1023] == amplitude && right[0] == amplitude && SGSingEngineLead(engine) == 3,
          "enabling stems preserves the lead, rejects stale vocals and starts at full dry gain");
    for (unsigned i = 0; i < 3 * kSGSingRate; i++) {
        engine->vocalsLeft[i] = engine->vocalsRight[i] = 0.25f;
        engine->extra[kBass].ring[0][i] = 0.125f;
        engine->extra[kDrums].ring[1][i] = 0.0625f;
    }
    atomic_store(&engine->ready, 3 * kSGSingRate);
    SGSingEngineRender(engine, 8192, left, right, pullVocal, &amplitude);
    CHECK(probe.begins == 1 && probe.ends == 1 && probe.frames == 8192 && probe.input == 0.625f
          && probe.vocals == 0.125f && probe.bass == 0.125f && probe.drums == 0.0625f
          && !engine->room->rendered && left[0] > 0.749f && left[8191] == 0.3125f,
          "one render pass fades into leveled stems, without a second spatial or room pass");
    SGSingEngineSetLevel(engine, 1);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(probe.input == amplitude && probe.vocals == 0.25f, "as sung preserves the original stereo sum");
    SGSingEngineSetLevel(engine, 1.5f);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(probe.input == 0.5f && probe.vocals == 0.25f && probe.bass == 0.0625f && probe.drums == 0.03125f,
          "above unity, accompaniment and residual fall together");
    unsigned generation = probe.generation;
    atomic_store(&engine->ready, atomic_load(&engine->played));
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(left[0] == amplitude && probe.begins == 3, "no stale stems or ducking when the worker falls behind");
    atomic_store(&engine->ready, 3 * kSGSingRate);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(probe.generation != generation && probe.ends == 4, "resuming after starvation starts fresh DSP state");
    SGSingEngineSetStemMixer(engine, NULL);
    SGSingEngineSetStemMixer(engine, &stemMixer);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(left[1023] == amplitude && probe.begins == 4 && SGSingEngineLead(engine) == 3,
          "switching away and back discards old stems without dropping held input");
    atomic_store(&engine->ready, 3 * kSGSingRate);
    SGSingEngineFlush(engine);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(right[1023] == amplitude && probe.begins == 4, "seek leaves no old stems or quiet startup");
    SGSingEngineDestroy(engine);
}

static void headroom(void) {
    float left[1024], right[1024], amplitude = 0.9f;
    SGSingEngine *engine = fixture(amplitude, M_PI_2, 0);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    // Equal-power right pan: 0.9 * sqrt(2) * sin(3*pi/8), followed by output gain 0.5.
    CHECK(fabsf(right[1023] * 0.5f - 0.587953334f) < 1e-6f,
          "spatial near-ear peak survives downstream attenuation");
    SGSingEngineDestroy(engine);
    engine = fixture(amplitude, 0, 1);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(fabsf(left[1023] * 0.5f - 0.675f) < 1e-6f &&
          fabsf(right[1023] * 0.5f - 0.675f) < 1e-6f,
          "dry plus wet return survives downstream attenuation");
    SGSingEngineDestroy(engine);
}

static void missingFirstMix(void) {
    float left[1024], right[1024], amplitude = 0.75f;
    SGSingEngine *engine = fixture(amplitude, 0, 0);
    SGSingEngineFlush(engine);
    SGSingEngineHoldBudget(engine, true);
    for (unsigned i = 0; i < 12 * kSGSingRate; i += 1024)
        SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    SGSingEngineHoldBudget(engine, false);
    SGSingEngineSetPlaybackPaused(engine, true);
    for (unsigned i = 0; i < 12 * kSGSingRate; i += 1024)
        SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    SGSingEngineSetPlaybackPaused(engine, false);
    CHECK(!SGSingEngineGaveUp(engine), "preparation and parked playback do not exhaust initial separation");
    for (unsigned i = 0; i < 12 * kSGSingRate; i += 1024)
        SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(SGSingEngineGaveUp(engine) && !SGSingEngineSeparating(engine) && left[1023] == amplitude,
          "a separator that never delivers its first mix stops and plays dry");
    SGSingEngineDestroy(engine);
}

static void tail(void) {
    float left[1024], right[1024], amplitude = 0.9f;
    SGSingEngine *engine = fixture(amplitude, 0, 1);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(engine->room->rendered > 0, "Room processes a feeding voice");
    SGSingEngineSetOn(engine, false);
    bool continuous = true;
    bool ringing = false;
    // More than the 100 ms vocal fade plus the four-second tail, retaining the buffered lead.
    for (unsigned frame = 0; frame < 5 * kSGSingRate; frame += 1024) {
        uint64_t before = engine->room->rendered;
        SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
        if (frame >= 3 * kSGSingRate && frame < 3 * kSGSingRate + 1024)
            ringing = engine->room->rendered > before;
        if (frame > kSGSingRate)
            for (unsigned i = 0; i < 1024; i++)
                continuous &= fabsf(left[i] - 0.9f) < 1e-6f && fabsf(right[i] - 0.9f) < 1e-6f;
    }
    CHECK(continuous && SGSingEngineLead(engine) > 2, "Sing off keeps buffered dry output continuous");
    CHECK(ringing, "Room continues ringing during its four-second tail");
    uint64_t rendered = engine->room->rendered;
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(engine->room->rendered == rendered, "Room is inactive after voice stops and tail expires");
    SGSingEngineDestroy(engine);
}

static void clientSpatial(void) {
    SGSingEngine *engine = fixture(0, 0, 1);
    float left[4800], right[4800], silence = 0;
    for (NSNumber *rate in @[@44100, @48000, @88200, @96000]) {
        unsigned hz = rate.unsignedIntValue;
        SGSingEngineChangeOutput(engine, hz);
        uint64_t first = atomic_load(&engine->written);
        atomic_store(&engine->written, first + 3 * hz);
        atomic_store(&engine->ready, first + 3 * hz);
        atomic_store(&engine->targetLead, 3 * hz);
        engine->running = true;
        engine->amount = 1;
        engine->voiceAngle = M_PI_2;
        SGSingEngineSetVoiceAngle(engine, M_PI_2);
        SGSingEngineSetSpatial(engine, true, 1, 0, 1);
        engine->sendGain = 0;
        unsigned index = (first + 100) % kRing;
        engine->vocalsLeft[index] = engine->vocalsRight[index] = 1;
        SGSingEngineRender(engine, 256, left, right, pullVocal, &silence);
        unsigned arrival = 100 + floor(0.00065 * hz);
        CHECK(left[arrival-1] == 0 && left[arrival] > 0 &&
              fabs(left[arrival+2] / left[arrival+1] - pow(0.65, 44100.0 / hz)) < 1e-5,
              "far ear delay and head shadow follow client time");
        engine->voiceAngle = M_PI / 6;
        SGSingEngineSetVoiceAngle(engine, M_PI / 6);
        index = (first + 256 + 100) % kRing;
        engine->vocalsLeft[index] = engine->vocalsRight[index] = 1;
        SGSingEngineRender(engine, 256, left, right, pullVocal, &silence);
        arrival = 100 + floor(0.000325 * hz);
        CHECK(fabs(left[arrival+2] / left[arrival+1] - pow(0.325, 44100.0 / hz)) < 1e-5,
              "30 degree shadow preserves the angle-dependent pole");
        engine->voiceAngle = M_PI_2;
        SGSingEngineSetVoiceAngle(engine, 0);
        unsigned glide = hz / 20;
        index = (first + 512 + glide - 1) % kRing;
        engine->left[index] = engine->right[index] = 1;
        engine->vocalsLeft[index] = engine->vocalsRight[index] = 1;
        SGSingEngineRender(engine, glide, left, right, pullVocal, &silence);
        CHECK(fabs(right[glide-1] - M_SQRT2 * sin((1 + 0.5 * sin(M_PI_2 / M_E)) * M_PI_4)) < 1e-5,
              "voice glides one time constant in 50 ms");
        SGSingEngineSetSpatial(engine, true, 1, 1, 1);
        index = (index + 1) % kRing;
        engine->vocalsLeft[index] = engine->vocalsRight[index] = 1;
        SGSingEngineRender(engine, 256, left, right, pullVocal, &silence);
        SGDSPReverb *room = engine->room;
        CHECK(room->rate == hz && room->rendered, "wet send uses client-rate room");
        SGSingEngineChangeOutput(engine, 32000);
        float dry = 0.75;
        SGSingEngineRender(engine, 256, left, right, pullVocal, &dry);
        CHECK(!room->rendered && left[0] == dry && right[255] == dry, "disconnect clears room and passes dry samples");
    }
    SGSingEngineDestroy(engine);
}

static dispatch_semaphore_t workerInside, switchEntered;
static _Thread_local bool switching;
static atomic_int stopAt;

static void waitForSignal(dispatch_semaphore_t event) {
    if (dispatch_semaphore_wait(event, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) {
        fprintf(stderr, "FAIL: timed out waiting for format handoff\n");
        exit(1);
    }
}

static int handoffLock(pthread_mutex_t *lock) {
    if (switching) dispatch_semaphore_signal(switchEntered);
    return pthread_mutex_lock(lock);
}

// Pause just before the worker releases the window copy or hop publication.
// The output change starts while the critical section is still occupied.
static int handoffUnlock(pthread_mutex_t *lock) {
    if (!pthread_main_np() && atomic_load(&stopAt) && atomic_fetch_sub(&stopAt, 1) == 1) {
        dispatch_semaphore_signal(workerInside);
        waitForSignal(switchEntered);
    }
    return pthread_mutex_unlock(lock);
}

@interface IdentitySeparator : SGSingSeparator
@property (nonatomic, strong) dispatch_semaphore_t entered, resume;
@end
@implementation IdentitySeparator
- (BOOL)separateLeft:(const float *)left right:(const float *)right vocalsLeft:(float *)l vocalsRight:(float *)r error:(NSError **)error {
    memcpy(l, left, kSGSingWindowFrames * sizeof(float));
    memcpy(r, right, kSGSingWindowFrames * sizeof(float));
    return YES;
}
- (BOOL)separateLeft:(const float *)left right:(const float *)right vocalsLeft:(float *)vl vocalsRight:(float *)vr
            bassLeft:(float *)bl bassRight:(float *)br drumsLeft:(float *)dl drumsRight:(float *)dr error:(NSError **)error {
    dispatch_semaphore_signal(_entered);
    waitForSignal(_resume);
    for (unsigned i = 0; i < kSGSingWindowFrames; i++) {
        vl[i] = left[i] / 2; vr[i] = right[i] / 2;
        bl[i] = left[i] / 4; br[i] = right[i] / 4;
        dl[i] = left[i] / 8; dr[i] = right[i] / 8;
    }
    return YES;
}
@end

static void staleStems(void) {
    SGSingEngine *engine = SGSingEngineCreate();
    IdentitySeparator *separator = [[IdentitySeparator alloc] initWithModel:nil];
    separator.entered = dispatch_semaphore_create(0);
    separator.resume = dispatch_semaphore_create(0);
    SGSingEngineSetPlaybackPaused(engine, true);
    SGSingEngineSetSeparator(engine, separator);
    SGSingEngineSetStemMixer(engine, &stemMixer);
    SGSingEngineSetOn(engine, true);
    SGSingEngineChangeOutput(engine, 48000);
    float left[1024], right[1024], amplitude = 0.5f;
    for (int n = 0; n < 3 * 48000; n += 1024) SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    SGSingEngineSetPlaybackPaused(engine, false);
    waitForSignal(separator.entered);
    SGSingEngineSetStemMixer(engine, NULL);
    SGSingEngineSetStemMixer(engine, &stemMixer);
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    dispatch_semaphore_signal(separator.resume);
    waitForSignal(separator.entered);
    SGSingEngineStats stats = SGSingEngineReadStats(engine);
    CHECK(stats.windows == 0 && stats.ready <= 0 && stats.lead > 3, "in-flight result rejected across a rapid mixer toggle");
    dispatch_semaphore_signal(separator.resume);
    for (int i = 0; i < 500 && SGSingEngineReadStats(engine).ready < 1; i++) usleep(10000);
    unsigned before = probe.begins;
    SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
    CHECK(probe.begins == before + 1 && fabsf(probe.vocals - 0.25f) < 1e-5f &&
          fabsf(probe.bass - 0.125f) < 1e-5f && fabsf(probe.drums - 0.0625f) < 1e-5f,
          "replacement window publishes three aligned, resampled outputs at 48 kHz");
    SGSingEngineDestroy(engine);
}

static void concurrentHandoff(void) {
    float left[1024], right[1024], amplitude = 0.75;
    bool isolated = true;
    for (int phase = 1; phase <= 2; phase++) {
        SGSingEngine *engine = SGSingEngineCreate();
        SGSingEngineSetPlaybackPaused(engine, true);
        SGSingEngineSetSeparator(engine, [[IdentitySeparator alloc] initWithModel:nil]);
        SGSingEngineSetOn(engine, true);
        SGSingEngineChangeOutput(engine, 48000);
        for (int n = 0; n < 3 * 48000; n += 1024) SGSingEngineRender(engine, 1024, left, right, pullVocal, &amplitude);
        workerInside = dispatch_semaphore_create(0);
        switchEntered = dispatch_semaphore_create(0);
        atomic_store(&stopAt, phase);
        SGSingEngineSetPlaybackPaused(engine, false);
        waitForSignal(workerInside);
        switching = true;
        SGSingEngineChangeOutput(engine, 96000);
        switching = false;
        SGSingEngineSetPlaybackPaused(engine, true);
        SGSingEngineStats stats = SGSingEngineReadStats(engine);
        float vocals, rest;
        SGSingEngineReadLevels(engine, &vocals, &rest, 1);
        isolated &= !stats.lead && !stats.ready && !stats.mixing && !vocals && !rest;
        SGSingEngineDestroy(engine);
    }
    CHECK(isolated, "switches during input copy and hop publication discard old lead, levels and vocals");
}

// Exercise the compiled bundle with the production STFT and the same single
// model setup the phone uses. The test runner can lack a Neural Engine.
static void bundledStems(NSString *path, MLComputeUnits units) {
    MLModelConfiguration *config = [MLModelConfiguration new];
    config.computeUnits = units;
    NSError *error = nil;
    MLModel *model = [MLModel modelWithContentsOfURL:[NSURL fileURLWithPath:path] configuration:config error:&error];
    SGSingSeparator *separator = [[SGSingSeparator alloc] initWithModel:nil];
    [separator setFastModel:model named:@"compiled stems"];
    static float samples[8][kSGSingWindowFrames];
    for (int i = 0; i < kSGSingWindowFrames; i++) {
        samples[0][i] = 0.25f * sinf(i * 2 * M_PI * 65 / kSGSingRate);
        samples[1][i] = samples[0][i] + 0.1f * sinf(i * 2 * M_PI * 440 / kSGSingRate);
    }
    BOOL valid = model && [SGSingSeparator warmUp:model stems:YES error:&error] >= 0 &&
        [separator separateLeft:samples[0] right:samples[1] vocalsLeft:samples[2] vocalsRight:samples[3]
                      bassLeft:samples[4] bassRight:samples[5] drumsLeft:samples[6] drumsRight:samples[7] error:&error];
    if (!valid) NSLog(@"Compiled stem validation failed: %@", error.localizedDescription);
    for (int c = 2; c < 8; c++) {
        double energy = 0;
        for (int i = 0; i < kSGSingWindowFrames; i++) energy += samples[c][i] * samples[c][i];
        valid &= isfinite(energy) && energy > 0;
    }
    CHECK(valid && [separator stats].windows[1] == 1, "compiled model returns three finite stereo sources in one prediction");
    SGSingSeparator *primary = [[SGSingSeparator alloc] initWithModel:model];
    CHECK([primary separateLeft:samples[0] right:samples[1] vocalsLeft:samples[2] vocalsRight:samples[3]
                  bassLeft:samples[4] bassRight:samples[5] drumsLeft:samples[6] drumsRight:samples[7] error:&error]
          && [primary stats].windows[0] == 1 && ![primary stats].windows[1], "live stems run without a second copy");
}

int main(int argc, char **argv) {
    if (argc == 2) {
        @autoreleasepool { bundledStems([NSString stringWithUTF8String:argv[1]], MLComputeUnitsCPUOnly); }
        @autoreleasepool { bundledStems([NSString stringWithUTF8String:argv[1]], MLComputeUnitsCPUAndGPU); }
        return failures ? 1 : 0;
    }
    @autoreleasepool { headroom(); missingFirstMix(); tail(); clientSpatial(); concurrentHandoff(); stemPrediction(); stemPlayback(); staleStems(); }
    return failures ? 1 : 0;
}
