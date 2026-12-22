#pragma once
#include "EchoStageScene.h"
#include <stdatomic.h>

// One writer on main. The audio callback reuses its last complete scene if a
// gesture or route update overlaps the read. Neither side waits for the other.
typedef struct {
    _Atomic uint32_t sequence, fields, generation, points[SGEchoBands];
} SGEchoBus;

typedef struct {
    uint32_t sequence, generation;
    SGEchoScene scene;
} SGEchoSnapshot;

static inline void SGEchoPublish(SGEchoBus *bus, SGEchoScene scene, uint32_t generation) {
    atomic_fetch_add(&bus->sequence, 1);
    atomic_store(&bus->generation, generation);
    atomic_store(&bus->fields, (uint32_t)scene.venue | (uint32_t)scene.amount << 8 | (uint32_t)scene.distance << 16
        | (uint32_t)SGEchoBound(scene.reverb, 0, SGEchoReverbMax) << 24);
    for (int i = 0; i < SGEchoBands; i++) atomic_store(&bus->points[i], SGEchoPackPoint(scene.point[i]));
    atomic_fetch_add(&bus->sequence, 1);
}

static inline void SGEchoRead(const SGEchoBus *bus, SGEchoSnapshot *last) {
    uint32_t sequence = atomic_load(&bus->sequence);
    if ((sequence & 1) || last->sequence == sequence) return;
    uint32_t fields = atomic_load(&bus->fields);
    SGEchoSnapshot next = {.sequence = sequence, .generation = atomic_load(&bus->generation),
        .scene = {.venue = fields & 255, .amount = (fields >> 8) & 255, .distance = (fields >> 16) & 255,
                  .reverb = (int)(fields >> 24)}};
    for (int i = 0; i < SGEchoBands; i++) next.scene.point[i] = SGEchoUnpackPoint(atomic_load(&bus->points[i]));
    if (atomic_load(&bus->sequence) == sequence) *last = next;
}
