#include "../../tweak/Sources/Shared/MixDJ/EchoSixAudio.h"
#undef NDEBUG
#include <assert.h>
#ifdef SIX_MODEL
#include <pthread.h>
#include <stdatomic.h>
static void observed(size_t bytes, int direction, bool reused);
#define SIX_SCRATCH_OBSERVE observed
#include "../../tweak/Sources/Shared/MixDJ/EchoSixModel.h"
#ifdef __APPLE__
#include <sys/resource.h>
#endif
#endif

static void render(int total, int channels) {
    EchoSixAudio *audio = calloc(1, sizeof *audio);
    float *samples = calloc(SixWindow * 2, sizeof(float));
    FILE *files[SixCount];
    assert(audio && samples);
    for (int s = 0; s < SixCount; s++) {
        files[s] = tmpfile();
        assert(files[s] && SixHeader(files[s], 0));
    }
    int consumed = 0;
    do {
        int request = audio->pending ? SixHop : SixWindow, fresh = total - consumed;
        if (fresh > request) fresh = request;
        for (int i = 0; i < fresh; i++) {
            samples[channels * i] = (float)((consumed + i) % 1000) / 2000;
            if (channels == 2) samples[channels * i + 1] = -0.2f;
        }
        if (fresh) {
            SixPrepare(audio, samples, fresh, channels);
            for (int s = 0; s < SixCount; s++)
                for (int c = 0; c < 2; c++)
                    for (int i = 0; i < SixWindow; i++)
                        audio->output[s][c][i] = (s + 1) * 0.005f + (consumed > 0 ? 0.01f : 0);
        }
        assert(SixWrite(audio, fresh, files));
        consumed += fresh;
    } while (audio->pending);
    assert(audio->written == (uint64_t)total);
    for (int s = 0; s < SixCount; s++) {
        assert(ftell(files[s]) == 44 + 4 * total && SixHeader(files[s], total));
        rewind(files[s]);
        uint32_t header[11];
        assert(fread(header, sizeof header, 1, files[s]) == 1);
        assert(header[10] == 4u * total && header[6] == SixRate);
    }
    int last = 0;
    for (int i = 0; i < total; i++) {
        int l = 0, r = 0;
        for (int s = 0; s < SixCount; s++) {
            int16_t frame[2];
            assert(fread(frame, 4, 1, files[s]) == 1);
            l += frame[0]; r += frame[1];
            if (s == SixGuitar) {
                if (i) assert(abs(frame[0] - last) <= 1);
                last = frame[0];
            }
        }
        assert(abs(l - SixSample((float)(i % 1000) / 2000)) <= 4);
        assert(abs(r - (channels == 1 ? l : SixSample(-0.2f))) <= 4);
    }
    audio->output[SixDrums][0][0] = NAN;
    assert(!SixWrite(audio, 1, files));
    for (int s = 0; s < SixCount; s++) fclose(files[s]);
    free(audio);
    free(samples);
}

#ifdef SIX_MODEL
// Stop once, inside a real prediction, after ORT requests a large tensor.
// The control thread must be able to interrupt without touching the session.
static _Atomic size_t liveBytes, hits;
static atomic_bool armed;
static pthread_mutex_t gate = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t changed = PTHREAD_COND_INITIALIZER;
static bool paused, resume, finished, prediction;

static void observed(size_t bytes, int direction, bool reused) {
    if (direction < 0) {
        assert(atomic_fetch_sub(&liveBytes, bytes) >= bytes);
        return;
    }
    atomic_fetch_add(&liveBytes, bytes);
    if (reused) atomic_fetch_add(&hits, 1);
    if (bytes < SixMiB || !atomic_exchange(&armed, false)) return;
    pthread_mutex_lock(&gate);
    paused = true;
    pthread_cond_broadcast(&changed);
    while (!resume) pthread_cond_wait(&changed, &gate);
    pthread_mutex_unlock(&gate);
}

static void *runPrediction(void *context) {
    prediction = SixPredict(context);
    pthread_mutex_lock(&gate);
    finished = true;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&gate);
    return NULL;
}

static void interruptPrediction(EchoSixModel *model) {
    pthread_t worker;
    atomic_store(&armed, true);
    assert(!pthread_create(&worker, NULL, runPrediction, model));
    pthread_mutex_lock(&gate);
    while (!paused && !finished) pthread_cond_wait(&changed, &gate);
    assert(paused && !finished);
    SixInterrupt(model, false);
    resume = true;
    pthread_cond_broadcast(&changed);
    pthread_mutex_unlock(&gate);
    assert(!pthread_join(worker, NULL));
    assert(!prediction);
    puts("PASS interrupting a six-source prediction in flight");
}

static void checkEmpty(SixScratch *scratch) {
    for (int i = 0; i < SixScratchSlots; ++i) assert(!atomic_load(&scratch->spare[i]));
}

static void checkScratch(void) {
    SixScratch scratch = {0};
    OrtAllocator *allocator = &scratch.allocator;
    assert(!SixAlloc(allocator, 0) && !SixAlloc(allocator, SIZE_MAX));
    SixFree(allocator, NULL);
    size_t sizes[] = {SixMiB, 2 * SixMiB, 4 * SixMiB, 6 * SixMiB, 10 * SixMiB};
    void *buffers[SixScratchSlots];
    for (int i = 0; i < SixScratchSlots; ++i) {
        buffers[i] = SixAlloc(allocator, sizes[i]);
        assert(buffers[i] && (uintptr_t)buffers[i] % SixAlignment == 0);
        for (int j = 0; j < i; ++j) assert(buffers[j] != buffers[i]);
    }
    for (int i = 0; i < SixScratchSlots; ++i) SixFree(allocator, buffers[i]);
    for (int i = 0; i < SixScratchSlots; ++i) {
        size_t size = (i < 3 ? 4 : i == 3 ? 8 : 16) * SixMiB;
        void *reused = SixAlloc(allocator, size);
        assert(reused == buffers[i]);
        ((volatile uint8_t *)reused)[size - 1] = 42;
    }
    checkEmpty(&scratch);
    for (int i = 0; i < SixScratchSlots; ++i) SixFree(allocator, buffers[i]);
    void *large = SixAlloc(allocator, 64 * SixMiB);
    assert(large);
    checkEmpty(&scratch);
    SixFree(allocator, large);
    checkEmpty(&scratch);
    assert(!atomic_load(&liveBytes));
    assert(atomic_exchange(&hits, 0) == SixScratchSlots);
    puts("PASS bounded six-source scratch reuse, alignment and large tensor release");
}

static void checkPeak(const char *phase) {
#ifdef __APPLE__
    // The Mac model test runs in its own process. Darwin reports bytes and
    // includes transient allocations that have gone by the time SixLoad returns.
    struct rusage usage;
    assert(getrusage(RUSAGE_SELF, &usage) == 0);
    fprintf(stderr, "Echo Six peak RSS after %s: %ld bytes\n", phase, usage.ru_maxrss);
    assert(usage.ru_maxrss > 0 && usage.ru_maxrss <= SixMemoryRequired);
#else
    (void)phase;
#endif
}

static void checkOutput(EchoSixAudio *audio) {
    for (int s = 0; s < SixCount; s++) {
        double energy = 0;
        for (int c = 0; c < 2; c++) for (int i = 0; i < SixWindow; i++) {
            float v = audio->output[s][c][i];
            energy += v * v;
        }
        assert(isfinite(energy) && energy > 0);
        printf("%s has finite stereo output, energy %.4f\n", SixFiles[s], energy);
    }
}

static void checkClosed(EchoSixModel *model) {
    assert(SixClose(model));
    checkEmpty(&model->scratch);
    assert(!atomic_load(&liveBytes));
    assert(!model->api && SixClose(model));
}

static void predict(const ORTCHAR_T *path) {
    EchoSixAudio *audio = calloc(1, sizeof *audio);
    EchoSixModel model = {0};
    assert(audio);
    assert(!SixHasHeadroom(0) && !SixHasHeadroom(SixMemoryRequired - 1) && SixHasHeadroom(SixMemoryRequired));
    const ORTCHAR_T missing[] = {0};
    assert(SixConfigure(&model) && !SixLoad(&model, missing, audio));
    assert(model.error[0]);
    checkClosed(&model);
    assert(SixConfigure(&model));
    SixInterrupt(&model, true);
    // Loading can complete before ORT observes a cancellation request. The
    // worker discards the session in either case before retrying the window.
    SixLoad(&model, path, audio);
    checkClosed(&model);
    puts("PASS six-source memory guard, partial load cleanup and load cancellation");

    if (!SixConfigure(&model) || !SixLoad(&model, path, audio)) {
        fprintf(stderr, "%s\n", model.error);
        exit(1);
    }
    checkPeak("session creation");
    for (int i = 0; i < SixWindow; i++) {
        audio->input[0][i] = 0.2f * sinf(0.01311f * i);
        audio->input[1][i] = 0.2f * sinf(0.03135f * i);
    }
    atomic_store(&hits, 0);
    if (!SixPredict(&model)) { fprintf(stderr, "%s\n", model.error); exit(1); }
    checkPeak("prediction");
    checkEmpty(&model.scratch);
    checkOutput(audio);
    assert(atomic_exchange(&hits, 0));
    // Require every output to be rewritten after the cache has been drained.
    memset(audio->output, 0xff, sizeof audio->output);
    if (!SixPredict(&model)) { fprintf(stderr, "%s\n", model.error); exit(1); }
    checkPeak("second prediction");
    checkEmpty(&model.scratch);
    checkOutput(audio);
    size_t reuse = atomic_load(&hits);
    assert(reuse);
    printf("PASS %zu tensor buffer reuses during second prediction\n", reuse);
    interruptPrediction(&model);
    checkEmpty(&model.scratch);
    checkClosed(&model);
    checkPeak("interruption and close");
    assert(SixConfigure(&model) && SixLoad(&model, path, audio));
    checkClosed(&model);
    checkPeak("reopen");
    free(audio);
}
#endif

#if defined(SIX_MODEL) && defined(_WIN32)
int wmain(int argc, wchar_t **argv) {
#else
int main(int argc, char **argv) {
#endif
    render(123, 1);
    render(SixWindow, 2);
    render(SixWindow + 1, 1);
    render(SixWindow + SixHop + 813, 2);
    assert(!SixHeader(NULL, UINT32_MAX));
    puts("PASS six WAVs, exact length, mono, stereo, seam fades, residual, invalid output and size limit");
#ifdef SIX_MODEL
    assert(argc == 2);
    checkScratch();
    predict(argv[1]);
#else
    (void)argc; (void)argv;
#endif
    return 0;
}
