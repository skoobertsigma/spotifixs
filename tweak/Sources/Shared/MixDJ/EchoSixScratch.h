#pragma once
#include <stdatomic.h>
#include <stdint.h>
#include <stdlib.h>
#include <onnxruntime_c_api.h>
#ifdef __APPLE__
#include <sys/mman.h>
#elif defined(_WIN32)
#include <malloc.h>
#endif

// Only the six-source worker opts in. Its fixed graph requests thousands of
// 1–4 MiB intermediates per window, interleaved with transient 220 MiB scores.
// Keep three small, one medium and one larger mapping (36 MiB of payload at
// most). Return the big tensors directly to the OS, even between predictions.
enum { SixMiB = 1024 * 1024, SixScratchSlots = 5, SixAlignment = 64 };
typedef struct {
    OrtAllocator allocator; // must be first for ORT callbacks
    OrtMemoryInfo *info;
    _Atomic(void *) spare[SixScratchSlots];
} SixScratch;

static inline void SixDiscard(void *raw) {
    if (!raw) return;
#ifdef __APPLE__
    if (*(size_t *)raw >= SixMiB) {
        munmap(raw, SixAlignment + *(size_t *)raw);
        return;
    }
#endif
#ifdef _WIN32
    _aligned_free(raw);
#else
    free(raw);
#endif
}

static inline void SixTrim(SixScratch *scratch) {
    for (int i = 0; i < SixScratchSlots; ++i)
        SixDiscard(atomic_exchange(&scratch->spare[i], NULL));
}

static inline int SixSlot(size_t bytes) {
    if (bytes < SixMiB || bytes > 16 * SixMiB) return -1;
    return bytes <= 4 * SixMiB ? 0 : bytes <= 8 * SixMiB ? 3 : 4;
}

static inline int SixSlotEnd(int slot) { return slot ? slot + 1 : 3; }

static void *ORT_API_CALL SixAlloc(OrtAllocator *allocator, size_t bytes) {
    if (!bytes || bytes > SIZE_MAX - 2 * SixAlignment) return NULL;
    SixScratch *scratch = (SixScratch *)allocator;
    int slot = SixSlot(bytes);
    if (slot >= 0) {
        bytes = (slot == 0 ? 4 : slot == 3 ? 8 : 16) * SixMiB;
        for (int i = slot; i < SixSlotEnd(slot); ++i) {
            void *cached = atomic_exchange(&scratch->spare[i], NULL);
            if (cached) {
#ifdef SIX_SCRATCH_OBSERVE
                SIX_SCRATCH_OBSERVE(bytes, 1, true);
#endif
                return (uint8_t *)cached + SixAlignment;
            }
        }
    } else if (bytes >= 64 * SixMiB) {
        // Give back all spares before attention's largest allocations.
        SixTrim(scratch);
    }
    size_t total = SixAlignment + bytes;
    void *raw = NULL;
#ifdef __APPLE__
    if (bytes >= SixMiB) {
        raw = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        if (raw == MAP_FAILED) return NULL;
    } else
#endif
    {
#ifdef _WIN32
        raw = _aligned_malloc(total, SixAlignment);
        if (!raw) return NULL;
#else
        raw = aligned_alloc(SixAlignment, (total + SixAlignment - 1) & ~(size_t)(SixAlignment - 1));
        if (!raw) return NULL;
#endif
    }
    // Keep the exact capacity before an aligned payload. It determines the
    // matching free path even when a later allocation needs fewer bytes.
    *(size_t *)raw = bytes;
#ifdef SIX_SCRATCH_OBSERVE
    SIX_SCRATCH_OBSERVE(bytes, 1, false);
#endif
    return (uint8_t *)raw + SixAlignment;
}

static void ORT_API_CALL SixFree(OrtAllocator *allocator, void *ptr) {
    if (!ptr) return;
    void *raw = (uint8_t *)ptr - SixAlignment;
    SixScratch *scratch = (SixScratch *)allocator;
#ifdef SIX_SCRATCH_OBSERVE
    SIX_SCRATCH_OBSERVE(*(size_t *)raw, -1, false);
#endif
    int slot = SixSlot(*(size_t *)raw);
    if (slot >= 0) {
        for (int i = slot; i < SixSlotEnd(slot); ++i) {
            void *empty = NULL;
            if (atomic_compare_exchange_strong(&scratch->spare[i], &empty, raw)) return;
        }
    }
    SixDiscard(raw);
}

static const OrtMemoryInfo *ORT_API_CALL SixScratchInfo(const OrtAllocator *allocator) {
    return ((const SixScratch *)allocator)->info;
}
