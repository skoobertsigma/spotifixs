// World coordinates shared by the stage and the stereo mixer. The listener looks
// up the screen. Pulling the listener back shrinks the band into the front arc.
#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

enum { SGEchoOff, SGEchoClub, SGEchoFestival, SGEchoStudio, SGEchoFrontRow };
enum { SGEchoBass, SGEchoAttack, SGEchoLead, SGEchoAir, SGEchoBands };
enum { SGEchoReverbDefault = 100, SGEchoReverbMax = 200 };
typedef struct {
    int angle, radius, spread, level;
} SGEchoPoint;
typedef struct {
    int venue, amount, distance, reverb;
    SGEchoPoint point[SGEchoBands];
} SGEchoScene;
typedef struct { float x, y; } SGEchoXY;

// The map works from a snapshot taken on touch-down. A drag owns only the
// listener distance or the selected source's geometry, never the mix levels.
static inline bool SGEchoApplyDrag(SGEchoScene *scene, SGEchoScene drag, int selection) {
    if (scene->venue != drag.venue || selection < -1 || selection >= SGEchoBands) return false;
    if (selection < 0) {
        if (scene->distance == drag.distance) return false;
        scene->distance = drag.distance;
    } else {
        SGEchoPoint *p = &scene->point[selection], next = drag.point[selection];
        if (p->angle == next.angle && p->radius == next.radius && p->spread == next.spread) return false;
        p->angle = next.angle;
        p->radius = next.radius;
        p->spread = next.spread;
    }
    return true;
}

static inline bool SGEchoHasLevels(SGEchoScene scene) {
    for (int b = 0; b < SGEchoBands; ++b) if (scene.point[b].level > 0) return true;
    return false;
}

// Music effect controls spatial placement and reverb. The four volume
// controls also apply when the user wants an otherwise unprocessed mix.
static inline bool SGEchoNeedsMix(SGEchoScene scene) {
    if (scene.amount > 0) return true;
    for (int b = 0; b < SGEchoBands; ++b) if (scene.point[b].level != 100) return true;
    return false;
}

static inline int SGEchoBound(int value, int low, int high) {
    return value < low ? low : value > high ? high : value;
}

static inline SGEchoXY SGEchoListenerXY(int distance) {
    return (SGEchoXY){0, .0084f * distance};
}

static inline SGEchoXY SGEchoOriginXY(int distance) {
    return (SGEchoXY){0, -.0042f * distance};
}

static inline int SGEchoDistanceAt(float y) {
    return SGEchoBound((int)lroundf(y / .0084f), 0, 100);
}

static inline SGEchoXY SGEchoPointXY(SGEchoPoint p, int distance) {
    float offset = -SGEchoOriginXY(distance).y;
    float r = (.4f + .006f * p.radius) * (1 - offset);
    float a = p.angle * .01745329252f;
    return (SGEchoXY){r * sinf(a), -offset - r * cosf(a)};
}

static inline SGEchoPoint SGEchoPointAt(SGEchoPoint p, SGEchoXY xy, int distance) {
    float offset = -SGEchoOriginXY(distance).y;
    float y = xy.y + offset, r = hypotf(xy.x, y);
    if (r > .001f) p.angle = (int)lroundf(atan2f(xy.x, -y) * 57.29577951f);
    p.radius = SGEchoBound((int)lroundf((r / (1 - offset) - .4f) / .006f), 0, 100);
    return p;
}

static inline float SGEchoBearing(SGEchoPoint p, int distance) {
    SGEchoXY xy = SGEchoPointXY(p, distance);
    return atan2f(xy.x, SGEchoListenerXY(distance).y - xy.y);
}

static inline SGEchoScene SGEchoPreset(int venue, int amount) {
    static const SGEchoScene layouts[] = {
        [SGEchoClub] = {.distance = 0, .point = {
            {180, 75, 64, 100}, {-62, 65, 42, 100}, {0, 36, 28, 100}, {68, 68, 48, 100}}},
        [SGEchoFestival] = {.distance = 88, .point = {
            {-72, 94, 48, 100}, {0, 100, 52, 100}, {0, 2, 32, 100}, {72, 94, 40, 100}}},
        [SGEchoStudio] = {.distance = 0, .point = {
            {180, 40, 40, 100}, {-88, 48, 32, 100}, {0, 40, 24, 100}, {88, 48, 36, 100}}},
        [SGEchoFrontRow] = {.distance = 27, .point = {
            {-108, 90, 42, 100}, {-24, 94, 48, 100}, {16, 6, 30, 100}, {92, 76, 54, 100}}}
    };
    if (venue < SGEchoClub || venue > SGEchoFrontRow) venue = SGEchoOff;
    SGEchoScene layout = layouts[venue ? venue : SGEchoClub];
    layout.venue = venue;
    layout.amount = SGEchoBound(amount, 0, 100);
    layout.reverb = SGEchoReverbDefault;
    return layout;
}

// One integer per source, shared by the preference store and the audio snapshot.
static inline uint32_t SGEchoPackPoint(SGEchoPoint p) {
    return (uint32_t)(SGEchoBound(p.angle, -180, 180) + 180)
        | (uint32_t)SGEchoBound(p.radius, 0, 100) << 9
        | (uint32_t)SGEchoBound(p.spread, 0, 180) << 16
        | (uint32_t)SGEchoBound(p.level, 0, 100) << 24;
}

static inline SGEchoPoint SGEchoUnpackPoint(uint32_t value) {
    return (SGEchoPoint){SGEchoBound((int)(value & 511) - 180, -180, 180),
        SGEchoBound((value >> 9) & 127, 0, 100), SGEchoBound((value >> 16) & 255, 0, 180),
        SGEchoBound(value >> 24, 0, 100)};
}

static inline bool SGEchoNeedsMotion(bool enabled, bool system, bool music, bool voice) {
    return enabled && !system && (music || voice);
}

static inline int SGEchoLightRate(bool visible, bool playing, bool reduced, bool lowPower, bool hot, bool warm) {
    if (!visible || !playing || reduced || lowPower || hot) return 0;
    return warm ? 20 : 30;
}
