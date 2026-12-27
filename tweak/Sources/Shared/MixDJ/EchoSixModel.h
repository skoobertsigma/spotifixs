#pragma once
#include "EchoSixAudio.h"
#include "EchoSixScratch.h"

enum { SixMemoryRequired = 1450000000 };

// One serial worker owns the session. The only cross-thread call is ORT's
// RunOptionsSetTerminate, with its lifetime protected by the job.
typedef struct {
    const OrtApi *api;
    OrtEnv *env;
    OrtSession *session;
    OrtRunOptions *run;
    OrtValue *input, *output;
    SixScratch scratch;
    bool registered;
    char error[384];
} EchoSixModel;

static inline bool SixCheck(EchoSixModel *m, OrtStatus *status) {
    if (!status) return true;
    snprintf(m->error, sizeof m->error, "%s", m->api->GetErrorMessage(status));
    m->api->ReleaseStatus(status);
    return false;
}

static inline void SixClose(EchoSixModel *m) {
    const OrtApi *a = m->api;
    if (!a) return;
    a->ReleaseValue(m->output);
    a->ReleaseValue(m->input);
    a->ReleaseRunOptions(m->run);
    a->ReleaseSession(m->session);
    if (m->registered) {
        OrtStatus *status = a->UnregisterAllocator(m->env, m->scratch.info);
        if (status) a->ReleaseStatus(status);
    }
    a->ReleaseMemoryInfo(m->scratch.info);
    a->ReleaseEnv(m->env);
    SixTrim(&m->scratch);
    m->api = NULL;
}

static inline bool SixOpen(EchoSixModel *m, const ORTCHAR_T *path, EchoSixAudio *audio) {
    *m = (EchoSixModel){0};
    const OrtApi *a = m->api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
    if (!a) return false;
    OrtSessionOptions *options = NULL;
    SixScratch *pool = &m->scratch;
    pool->allocator = (OrtAllocator){ .version = ORT_API_VERSION, .Alloc = SixAlloc,
        .Free = SixFree, .Info = SixScratchInfo, .Reserve = SixAlloc };
    for (int i = 0; i < SixScratchSlots; ++i) atomic_init(&pool->spare[i], NULL);
    const int64_t in[] = {1, 2, SixWindow}, out[] = {1, SixCount, 2, SixWindow};
    // Bound CPU use, disable busy-waiting and avoid retaining large scratch
    // tensors across predictions. Preallocated outputs enforce the exact ABI.
    bool ok = SixCheck(m, a->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "EchoSix", &m->env)) &&
        SixCheck(m, a->DisableTelemetryEvents(m->env)) &&
        SixCheck(m, a->CreateSessionOptions(&options)) &&
        // Optimizing this graph can use over 4 GB during CreateSession,
        // before the first audio window. Keep the original graph on device.
        SixCheck(m, a->SetSessionGraphOptimizationLevel(options, ORT_DISABLE_ALL)) &&
        SixCheck(m, a->SetIntraOpNumThreads(options, 2)) &&
        SixCheck(m, a->SetInterOpNumThreads(options, 1)) &&
        SixCheck(m, a->AddSessionConfigEntry(options, "session.intra_op.allow_spinning", "0")) &&
        SixCheck(m, a->AddSessionConfigEntry(options, "session.inter_op.allow_spinning", "0")) &&
        SixCheck(m, a->CreateCpuMemoryInfo(OrtDeviceAllocator, OrtMemTypeDefault, &pool->info)) &&
        (m->registered = SixCheck(m, a->RegisterAllocator(m->env, &pool->allocator))) &&
        SixCheck(m, a->AddSessionConfigEntry(options, "session.use_env_allocators", "1")) &&
        SixCheck(m, a->DisableCpuMemArena(options)) &&
        SixCheck(m, a->DisableMemPattern(options)) &&
        SixCheck(m, a->CreateSession(m->env, path, options, &m->session)) &&
        SixCheck(m, a->CreateRunOptions(&m->run)) &&
        SixCheck(m, a->CreateTensorWithDataAsOrtValue(pool->info, audio->input, sizeof audio->input, in, 3,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &m->input)) &&
        SixCheck(m, a->CreateTensorWithDataAsOrtValue(pool->info, audio->output, sizeof audio->output, out, 4,
            ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT, &m->output));
    a->ReleaseSessionOptions(options);
    if (!ok) SixClose(m);
    return ok;
}

static inline bool SixPredict(EchoSixModel *m) {
    const char *input = "mix", *output = "stems";
    const OrtValue *value = m->input;
    bool ok = SixCheck(m, m->api->Run(m->session, m->run, &input, &value, 1, &output, 1, &m->output));
    SixTrim(&m->scratch);
    return ok;
}

static inline void SixInterrupt(EchoSixModel *m) {
    OrtStatus *status = m->api->RunOptionsSetTerminate(m->run);
    if (status) m->api->ReleaseStatus(status);
}
