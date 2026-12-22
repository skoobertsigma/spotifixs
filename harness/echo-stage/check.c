// From repo root: cc -std=c11 -Wall -Wextra -Werror harness/echo-stage/check.c -lm -o /tmp/echo-stage
#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../../tweak/Sources/Shared/MixDJ/EchoStageBus.h"
#include "../../tweak/Sources/Shared/MixDJ/EchoStageDSP.h"
#include "../../tweak/Sources/Shared/MixDJ/EchoStageLayout.h"
#include "../../tweak/Sources/Shared/MixDJ/EchoStemPower.h"
#include "../../tweak/Sources/Shared/AutoMix/SGEchoTransition.h"
#include "../../tweak/Sources/Shared/Sing/SGSingComputePolicy.h"

static SGEchoRoom room;
static SGEchoDeck deck;
static float left[32768], right[32768];

static void coordinates(void) {
    for (int d = 0; d <= 100; d += 5) {
        assert(SGEchoDistanceAt(SGEchoListenerXY(d).y) == d);
        for (int i = 0; i <= 360; ++i) {
            SGEchoPoint p = {i - 180, i % 101, i % 181, 100 - i % 101};
            SGEchoPoint saved = SGEchoUnpackPoint(SGEchoPackPoint(p));
            assert(saved.angle == p.angle && saved.radius == p.radius);
            assert(saved.spread == p.spread && saved.level == p.level);
            SGEchoPoint drag = SGEchoPointAt(p, SGEchoPointXY(p, d), d);
            assert((drag.angle - p.angle) % 360 == 0 && drag.radius == p.radius);
            assert(drag.spread == p.spread && drag.level == p.level);
        }
    }
    SGEchoPoint side = {90, 50, 40, 100};
    assert(fabsf(SGEchoBearing(side, 0) - 1.5707963f) < .001f);
    assert(SGEchoBearing(side, 100) > 0 && SGEchoBearing(side, 100) < .5f);
    SGEchoPoint centre = SGEchoPointAt(side, SGEchoOriginXY(30), 30);
    assert(centre.angle == side.angle && centre.radius == 0);
    assert(SGEchoDistanceAt(-1) == 0 && SGEchoDistanceAt(2) == 100);
    SGEchoPoint bad = SGEchoUnpackPoint(UINT32_MAX);
    assert(bad.angle == 180 && bad.radius == 100 && bad.spread == 180 && bad.level == 100);
    assert(SGEchoPackPoint((SGEchoPoint){-181, -1, -8, -2}) == 0);
    assert(SGEchoPreset(-1, 120).venue == SGEchoOff && SGEchoPreset(100, -1).amount == 0);
    puts("PASS stage geometry, arc and fader storage, listener bearing and invalid controls");
}

static void edits(void) {
    SGEchoScene saved = SGEchoPreset(SGEchoClub, 75), drag = saved;
    saved.amount = 0;
    saved.reverb = 178;
    for (int b = 0; b < SGEchoBands; ++b) saved.point[b].level = 0;
    assert(!SGEchoHasLevels(saved));
    assert(!SGEchoApplyDrag(&saved, drag, SGEchoLead));
    drag.point[SGEchoLead].angle = 85;
    drag.point[SGEchoLead].spread = 123;
    drag.distance = 50;
    assert(SGEchoApplyDrag(&saved, drag, SGEchoLead));
    assert(saved.point[SGEchoLead].angle == 85 && saved.point[SGEchoLead].spread == 123);
    assert(saved.distance == 0 && saved.amount == 0 && !SGEchoHasLevels(saved));
    saved.point[SGEchoBass].level = 11;
    assert(SGEchoHasLevels(saved) && SGEchoApplyDrag(&saved, drag, -1));
    assert(saved.distance == 50 && saved.amount == 0 && saved.reverb == 178 && saved.point[SGEchoBass].level == 11);
    drag.venue = SGEchoStudio;
    assert(!SGEchoApplyDrag(&saved, drag, SGEchoBass));
    puts("PASS dragging a source or listener preserves the current mix, mute and venue");
}

static void snapshots(void) {
    SGEchoBus bus = {0};
    SGEchoSnapshot last = {0};
    SGEchoScene scene = SGEchoPreset(SGEchoFestival, 86);
    assert(scene.reverb == 100);
    scene.reverb = 193;
    SGEchoPublish(&bus, scene, 15);
    SGEchoRead(&bus, &last);
    assert(last.generation == 15 && last.scene.venue == scene.venue && last.scene.amount == 86);
    assert(last.scene.distance == scene.distance && last.scene.reverb == 193);
    for (int b = 0; b < SGEchoBands; ++b)
        assert(SGEchoPackPoint(last.scene.point[b]) == SGEchoPackPoint(scene.point[b]));
    // Interrupt a writer halfway between two point updates. The renderer
    // must keep both old points and the old generation until publication.
    uint32_t before = last.sequence;
    atomic_fetch_add(&bus.sequence, 1);
    atomic_store(&bus.generation, 16);
    atomic_store(&bus.points[0], 0);
    SGEchoRead(&bus, &last);
    assert(last.sequence == before && last.generation == 15 && last.scene.point[0].level == 100);
    atomic_store(&bus.points[1], 0);
    atomic_fetch_add(&bus.sequence, 1);
    SGEchoRead(&bus, &last);
    assert(last.sequence != before && last.generation == 16);
    assert(last.scene.point[0].level == 0 && last.scene.point[1].level == 0);
    scene.reverb = -1;
    SGEchoPublish(&bus, scene, 17);
    SGEchoRead(&bus, &last);
    assert(!last.scene.reverb && last.scene.amount == 86);
    scene.reverb = 999;
    SGEchoPublish(&bus, scene, 18);
    SGEchoRead(&bus, &last);
    assert(last.scene.reverb == 200 && last.scene.distance == scene.distance);
    assert(!SGEchoNeedsMotion(false, false, true, true));
    assert(!SGEchoNeedsMotion(true, true, true, true));
    assert(!SGEchoNeedsMotion(true, false, false, false));
    assert(SGEchoNeedsMotion(true, false, true, false));
    assert(SGEchoNeedsMotion(true, false, false, true));
    assert(SGEchoLightRate(true, true, false, false, false, false) == 30);
    assert(SGEchoLightRate(true, true, false, false, false, true) == 20);
    assert(!SGEchoLightRate(false, true, false, false, false, false));
    assert(!SGEchoLightRate(true, false, false, false, false, false));
    assert(!SGEchoLightRate(true, true, true, false, false, false));
    assert(!SGEchoLightRate(true, true, false, true, false, false));
    assert(!SGEchoLightRate(true, true, false, false, true, false));
    puts("PASS complete audio snapshots during edits and motion only for active consumers");
}

static SGEchoScene neutral(int venue) {
    SGEchoScene scene = {.venue = venue, .amount = 100, .reverb = SGEchoReverbDefault};
    for (int b = 0; b < SGEchoBands; ++b)
        scene.point[b] = (SGEchoPoint){.radius = 50, .spread = 40, .level = 100};
    return scene;
}

static double audition(int venue, int angle, float turn, int rate) {
    SGEchoScene scene = neutral(venue);
    scene.point[SGEchoLead].angle = angle;
    unsigned generation = room.generation + 1;
    double a = 0, b = 0;
    for (int i = 0; i < 32768; i++) left[i] = right[i] = .38f * sinf(i * 419.f * 6.2831853f / rate);
    for (int start = 0; start < 32768; start += 256)
        assert(SGEchoRenderScene(&room, scene, turn, generation, left + start, right + start, 256, rate));
    for (int j = 0; j < 32768; j++) {
        assert(isfinite(left[j]) && isfinite(right[j]));
        assert(fabsf(left[j]) <= .981f && fabsf(right[j]) <= .981f);
        if (j >= 20000) {
            a += left[j] * left[j];
            b += right[j] * right[j];
        }
    }
    return a / b;
}

static void venues(void) {
    for (int i = 1; i <= 4; ++i) {
        assert(audition(i, -71, 0, 44100) > 1.4);
        assert(audition(i, 71, 0, 48000) < .72);
        assert(audition(i, 0, .9f, 96000) > 1.4);
        assert(audition(i, 0, -.9f, 192000) < .72);
    }
    SGEchoScene scene = neutral(SGEchoOff);
    left[0] = .5f;
    right[0] = -.25f;
    assert(!SGEchoRenderScene(&room, scene, 0, 0, left, right, 1, 44100));
    scene.venue = SGEchoFestival;
    scene.amount = 0;
    assert(!SGEchoRenderScene(&room, scene, 0, 0, left, right, 1, 44100));
    assert(left[0] == .5f && right[0] == -.25f);
    scene.amount = 100;
    assert(!SGEchoRenderScene(&room, scene, 0, 0, left, right, 1, NAN));
    assert(!SGEchoRenderScene(&room, scene, 0, 0, left, left, 1, 48000));
    for (int i = 0; i < 32768; i++) left[i] = right[i] = i == 3 ? NAN : 1.6f;
    assert(SGEchoRenderScene(&room, scene, NAN, 0, left, right, 32768, 48000));
    for (int i = 0; i < 32768; i++) assert(fabsf(left[i]) <= .981f && fabsf(right[i]) <= .981f);
    memset(left, 0, sizeof left);
    memset(right, 0, sizeof right);
    assert(SGEchoRenderScene(&room, scene, 0, 1, left, right, 32768, 48000));
    for (int i = 0; i < 32768; i++) assert(left[i] == 0 && right[i] == 0);
    puts("PASS venues, left/right placement, head turns, bypass, peak limiting and route reset");
}

// A stereo bypass around the faders would leave anti-phase content playing
// even with every band down.
static double energy(SGEchoScene scene, bool side) {
    for (int i = 0; i < 8192; i++) {
        float t = i * 6.2831853f / 48000;
        float attack = (i % 1200 < 150) ? .16f * sinf(2100 * t) : 0;
        left[i] = .08f * (sinf(63 * t) + sinf(419 * t) + sinf(12000 * t)) + attack;
        right[i] = side ? -left[i] : left[i];
    }
    assert(SGEchoRenderScene(&room, scene, 0, room.generation + 1, left, right, 8192, 48000));
    double power = 0;
    for (int i = 2048; i < 8192; ++i) power += left[i] * left[i] + right[i] * right[i];
    return power;
}

static void mixer(void) {
    SGEchoScene scene = neutral(SGEchoStudio);
    room.metering = true;
    for (int b = 0; b < SGEchoBands; ++b) scene.point[b].level = 0;
    assert(energy(scene, false) == 0 && energy(scene, true) == 0);
    scene.amount = 75;
    assert(energy(scene, false) == 0 && energy(scene, true) == 0);
    left[0] = .4f; right[0] = -.8f;
    left[1] = NAN; right[1] = .6f;
    left[2] = 8.f; right[2] = -4.f;
    assert(SGEchoRenderScene(&room, scene, .5f, room.generation, left, right, 3, 48000));
    for (int i = 0; i < 3; ++i) assert(!left[i] && !right[i]);
    assert(!room.filled && !room.quick && !room.slow);
    const int amounts[] = {0, 25, 75, 100};
    for (int i = 0; i < 4; ++i) {
        scene.amount = amounts[i];
        assert(SGEchoNeedsMix(scene) && !SGEchoHasLevels(scene));
        assert(energy(scene, false) == 0 && energy(scene, true) == 0);
        for (int b = 0; b < SGEchoBands; ++b) {
            scene.point[b].level = 100;
            double mono = energy(scene, false), stereo = energy(scene, true);
            assert(mono > .01 && stereo > .01);
            for (int j = 0; j < SGEchoBands; ++j) {
                assert(room.meters[j] >= 0 && room.meters[j] <= 1);
                assert((room.meters[j] > .001f) == (j == b));
            }
            scene.point[b].level = 50;
            assert(fabs(energy(scene, false) / mono - .25) < .001);
            assert(fabs(energy(scene, true) / stereo - .25) < .001);
            if (!scene.amount) assert(!room.filled && !room.verb.state.filled);
            scene.point[b].level = 0;
        }
    }
    room.metering = false;
    SGEchoPoint *lead = &scene.point[SGEchoLead];
    lead->level = 100;
    double front = energy(scene, false);
    for (int b = 0; b < SGEchoBands; ++b) assert(room.meters[b] == 0);
    lead->angle = 180;
    assert(energy(scene, false) < .8 * front);
    lead->angle = 0;
    lead->radius = 0;
    double near = energy(scene, false);
    lead->radius = 100;
    assert(energy(scene, false) < .7 * near);
    lead->radius = 50;
    scene.distance = 100;
    assert(energy(scene, false) < .8 * front);
    scene.distance = 0;
    lead->spread = 0;
    double narrow = energy(scene, true);
    lead->spread = 180;
    assert(energy(scene, true) > 2 * narrow);
    puts("PASS four stereo faders, per-buffer meters, rear shading, radius, listener distance and spread");
}

static void bandDrags(void) {
    SGEchoScene scene = SGEchoPreset(SGEchoStudio, 0);
    assert(!SGEchoNeedsMix(scene));
    for (int b = 0; b < SGEchoBands; b++) scene.point[b].level = 50;
    for (int i = 0; i < 8192; ++i) {
        left[i] = .35f * sinf(i * .031f);
        right[i] = -.17f * cosf(i * 1.3f);
    }
    unsigned generation = room.generation + 1;
    assert(SGEchoRenderScene(&room, scene, 0, generation, left, right, 8192, 48000));
    for (int i = 0; i < 8192; ++i) {
        assert(fabsf(left[i] - .175f * sinf(i * .031f)) < 1e-6f);
        assert(fabsf(right[i] + .085f * cosf(i * 1.3f)) < 1e-6f);
    }
    // Run actual fader steps without a route change. Neither head motion
    // nor another source's edits can restart an individual mute.
    scene.amount = 75;
    for (int b = 0; b < SGEchoBands; ++b) {
        scene.point[b].level = 0;
        for (int n = 0; n < 16; ++n) {
            for (int i = 0; i < 64; ++i) { left[i] = .3f; right[i] = -.4f; }
            assert(SGEchoRenderScene(&room, scene, .01f * n, generation, left, right, 64, 48000));
        }
        assert(room.faders[b].value == 0 && !room.faders[b].remaining);
    }
    assert(!left[63] && !right[63]);
    // Drag each rail up in turn, through the real publication path. Include
    // the final move back to unity, which must not skip the last gain ramp.
    SGEchoBus bus = {0};
    SGEchoSnapshot snapshot = {0};
    for (int b = 0; b < SGEchoBands; ++b) {
        SGEchoRail rail = SGEchoRailFit(b % 2 ? 320 : 80, b % 2);
        double offset = SGEchoRailOffset(rail, 0, rail.bottom - 3);
        for (int level = 25; level <= 100; level += 25) {
            scene.point[b].level = SGEchoRailLevel(rail, SGEchoRailY(rail, level) - 3, offset);
            SGEchoPublish(&bus, scene, generation);
            SGEchoRead(&bus, &snapshot);
            for (int i = 0; i < 1024; ++i) { left[i] = .3f; right[i] = -.4f; }
            assert(SGEchoRenderScene(&room, snapshot.scene, 0, snapshot.generation, left, right, 1024, 48000));
            for (int j = 0; j < SGEchoBands; ++j)
                assert(room.faders[j].value == (j < b ? 1 : j == b ? level * .01f : 0));
        }
    }
    assert(room.unity && fabsf(left[1023]) + fabsf(right[1023]) > .01f);
    puts("PASS Bands dry stereo gain, moving 75% mix, independent mutes and recovery");
}

static void changes(void) {
    SGEchoScene scene = neutral(SGEchoFestival);
    for (int i = 0; i < 12288; i++) { left[i] = .2f; right[i] = -.1f; }
    assert(SGEchoRenderScene(&room, scene, 0, 42, left, right, 8192, 48000));
    scene.venue = SGEchoStudio;
    for (int b = 0; b < SGEchoBands; ++b) scene.point[b].level = 0;
    for (int i = 8192; i < 12288; i += 64)
        assert(SGEchoRenderScene(&room, scene, (i - 8192) * .0002f, 42, left + i, right + i, 64, 48000));
    for (int i = 8192; i < 12288; ++i) {
        assert(fabsf(left[i] - left[i - 1]) < .01f && fabsf(right[i] - right[i - 1]) < .01f);
        if (i >= 9216) assert(left[i] == 0 && right[i] == 0);
    }
    memset(left, 0, sizeof left);
    memset(right, 0, sizeof right);
    assert(SGEchoRenderScene(&room, neutral(SGEchoClub), 0, 42, left, right, 8192, 48000));
    for (int i = 0; i < 8192; ++i) assert(left[i] == 0 && right[i] == 0);
    // A brief bypass, even without a route change, must discard the room.
    scene = SGEchoPreset(SGEchoFestival, 75);
    for (int i = 0; i < 8192; ++i) left[i] = right[i] = .25f * sinf(.081f * i);
    assert(SGEchoRenderScene(&room, scene, 0, 42, left, right, 8192, 48000));
    scene.amount = 0;
    memset(left, 0, sizeof left);
    memset(right, 0, sizeof right);
    assert(!SGEchoRenderScene(&room, scene, 0, 42, left, right, 128, 48000));
    scene.amount = 75;
    assert(SGEchoRenderScene(&room, scene, 0, 42, left, right, 8192, 48000));
    for (int i = 0; i < 8192; ++i) assert(left[i] == 0 && right[i] == 0);
    puts("PASS smooth mute during venue and head movement, no stale room tail on unmute");
}

// Measure a short, centred hit with the venue defaults after fade-in.
// Integrate backwards from silence so isolated echoes cannot pass as a tail.
static int tail(int venue, bool stems, int rate) {
    SGEchoScene scene = SGEchoPreset(venue, 75);
    unsigned generation = room.generation + 1;
    double bins[200] = {0}, direct = 0, late = 0, stereo = 0;
    int frames = rate / 100;
    for (int block = -3; block < 200; ++block) {
        if (stems) SGEchoStemBegin(&room, scene, 0, generation, rate);
        for (int i = 0; i < frames; ++i) {
            float x = block == 0 ? .5f * sinf(6.2831853f * 700 * i / rate) : 0;
            if (stems) SGEchoStemFrame(&room, x, x, 0, 0, 0, 0, x, x, &left[i], &right[i]);
            else left[i] = right[i] = x;
        }
        if (!stems) assert(SGEchoRenderScene(&room, scene, 0, generation, left, right, frames, rate));
        for (int i = 0; i < frames; ++i) {
            float l = left[i], r = right[i];
            assert(isfinite(l) && isfinite(r) && fabsf(l) <= .981f && fabsf(r) <= .981f);
            if (block < 0) { assert(!l && !r); continue; }
            double power = l * l + r * r;
            bins[block] += power;
            if (!block) direct += power;
            if (block >= 10) { late += power; stereo += (l - r) * (l - r); }
        }
    }
    assert(direct > 0 && late > direct * 1e-7 && late < direct * .5 && stereo > late * .05);
    assert(bins[199] < late * 1e-6);
    int active = 0;
    double remaining = 0;
    for (int i = 199; i >= 10; --i) {
        remaining += bins[i];
        if (remaining >= .01 * late) {
            for (int j = 10; j <= i; ++j) if (bins[j] > late * .0001) ++active;
            assert(active >= (i - 9) * .8);
            return (i - 9) * 10;
        }
    }
    assert(0);
    return 0;
}

static void reverb(void) {
    for (int stems = 0; stems <= 1; ++stems) {
        int studio = tail(SGEchoStudio, stems, 48000), front = tail(SGEchoFrontRow, stems, 48000);
        int club = tail(SGEchoClub, stems, 48000), festival = tail(SGEchoFestival, stems, 48000);
        printf("%s: 20 dB energy decay after 100 ms (Studio, Front Row, Club, Festival): %d %d %d %d ms\n",
               stems ? "Stems" : "Bands", studio, front, club, festival);
        assert(studio >= 50 && front >= studio + 30 && club >= front + 30 && festival >= club + 90);
    }
    assert(tail(SGEchoFestival, false, 8000) > 250);
    assert(tail(SGEchoClub, true, 44100) > 150);
    assert(tail(SGEchoClub, true, 192000) > 150);
    puts("PASS diffuse stereo tails, ordered venue decay, silence and rate independence");
}

static double sliderBlock(SGEchoScene scene, bool stems, unsigned generation, float turn, bool hit) {
    if (stems) SGEchoStemBegin(&room, scene, turn, generation, 48000);
    for (int i = 0; i < 64; i++) {
        float x = hit ? .18f * sinf(6.2831853f * i / 64) : 0;
        if (stems) SGEchoStemFrame(&room, x, x, 0, 0, 0, 0, x, x, &left[i], &right[i]);
        else left[i] = right[i] = x;
    }
    if (!stems) assert(SGEchoRenderScene(&room, scene, turn, generation, left, right, 64, 48000));
    double power = 0;
    for (int i = 0; i < 64; i++) power += left[i] * left[i] + right[i] * right[i];
    return power;
}

static void reverbSlider(void) {
    for (int stems = 0; stems <= 1; stems++) {
        SGEchoScene scene = SGEchoPreset(SGEchoClub, 75);
        double direct[3] = {0}, tailPower[3] = {0};
        for (int level = 0; level <= 2; level++) {
            scene.reverb = level * 100;
            unsigned generation = room.generation + 1;
            for (int block = -20; block < 160; block++) {
                double power = sliderBlock(scene, stems, generation, 0, block == 0);
                if (block == 0) direct[level] = power;
                if (block > 80) tailPower[level] += power;
            }
            if (!level) assert(!room.verb.state.filled);
        }
        assert(direct[0] > 0 && direct[0] == direct[1] && direct[0] == direct[2]);
        assert(tailPower[0] < 1e-14 && tailPower[1] > 1e-8);
        assert(fabs(tailPower[2] / tailPower[1] - 4) < .001);
        // Turning off reverb mid-tail fades it out within 18 ms, even while
        // tracking. The ear delays stay active and a later unmute starts clean.
        float old = room.current.room;
        scene.reverb = 0;
        for (int i = 0; i < 14; i++) {
            sliderBlock(scene, stems, room.generation, .005f * i, false);
            if (i == 0) assert(room.current.room < old && room.current.room > .8f * old);
        }
        assert(!room.current.room && !room.verb.state.filled && room.filled);
        scene.reverb = 100;
        for (int i = 0; i < 90; i++)
            assert(sliderBlock(scene, stems, room.generation, 0, false) < 1e-14);
    }
    puts("PASS reverb gain, unchanged direct sound, smooth bypass under head motion and clean restart");
}

static void stemFaders(void) {
    // Four independent stereo sources. The fourth is present only in the
    // input mix. Include hard-left, hard-right and anti-phase signals.
    const float l[] = {.125f, 0, .25f, -.0625f}, r[] = {0, -.5f, -.25f, .125f};
    SGEchoScene scene = SGEchoPreset(SGEchoClub, 0);
    float a, b;
    room.metering = true;
    SGEchoStemBegin(&room, scene, 0, 100, 48000);
    SGEchoStemFrame(&room, .9999f, -1, 1.2f, 0, -1.4f, .5f, .03f, -.19f, &a, &b);
    assert(a == .9999f && b == -1);
    assert(room.meters[SGEchoBass] == 1 && room.meters[SGEchoAttack] == 1);
    SGEchoStemBegin(&room, scene, 0, 100, 48000);
    for (int i = 0; i < SGEchoBands; i++) assert(room.meters[i] == 0);
    for (int solo = 0; solo < SGEchoBands; ++solo) {
        for (int i = 0; i < SGEchoBands; ++i) scene.point[i].level = i == solo ? 50 : 0;
        SGEchoStemBegin(&room, scene, 0, room.generation + 1, 48000);
        SGEchoStemFrame(&room, .3125f, -.625f, l[0], r[0], l[1], r[1], l[2], r[2], &a, &b);
        assert(a == l[solo] * .5f && b == r[solo] * .5f);
        for (int i = 0; i < SGEchoBands; i++)
            assert(room.meters[i] == (i == solo ? .5f * fmaxf(fabsf(l[i]), fabsf(r[i])) : 0));
    }
    room.metering = false;
    scene = SGEchoPreset(SGEchoOff, 100);
    scene.point[SGEchoLead].level = 0;
    SGEchoStemBegin(&room, scene, 0, room.generation + 1, 48000);
    SGEchoStemFrame(&room, .3125f, -.625f, l[0], r[0], l[1], r[1], l[2], r[2], &a, &b);
    assert(a == .0625f && b == -.375f);
    assert(!room.filled && !room.quick && !room.slow);
    for (int i = 0; i < SGEchoBands; i++) assert(room.meters[i] == 0);
    puts("PASS independent stereo stem faders, residual Other, exact dry unity and peak meters");
}

static void stemSpatial(void) {
    float a, b;
    for (int muted = 0; muted < SGEchoBands; ++muted) {
        // With another fader up, muting the only playing source must still
        // silence both paths, including during the initial spatial fade-in.
        SGEchoScene scene = SGEchoPreset(SGEchoFestival, 45);
        scene.point[muted].level = 0;
        SGEchoStemBegin(&room, scene, 0, room.generation + 1, 48000);
        for (int i = 0; i < 6000; i++) {
            float x = i & 1 ? .3f : 0, y = i & 1 ? 0 : -.15f;
            SGEchoStemFrame(&room, x, y, muted == 0 ? x : 0, muted == 0 ? y : 0,
                            muted == 1 ? x : 0, muted == 1 ? y : 0,
                            muted == 2 ? x : 0, muted == 2 ? y : 0, &a, &b);
            assert(a == 0 && b == 0);
        }
    }
    SGEchoScene scene = neutral(SGEchoStudio);
    scene.point[SGEchoLead].angle = 90;
    SGEchoStemBegin(&room, scene, 0, room.generation + 1, 48000);
    for (int i = 0; i < 4096; ++i) SGEchoStemFrame(&room, .4f, 0, 0, 0, 0, 0, .4f, 0, &a, &b);
    assert(b > a * 1.4f);
    assert(!room.quick && !room.slow && room.filled == SGEchoEar && room.verb.state.filled == SGEchoRing);
    SGEchoStemBegin(&room, scene, 0, room.generation + 1, 48000);
    for (int i = 0; i < 2048; ++i) {
        SGEchoStemFrame(&room, 0, 0, 0, 0, 0, 0, 0, 0, &a, &b);
        assert(a == 0 && b == 0);
    }
    SGEchoStemFrame(&room, 4, -6, NAN, .1f, 0, 0, 0, 0, &a, &b);
    assert(fabsf(a) <= .981f && fabsf(b) <= .981f);
    puts("PASS no dry leakage on partial wet stem mutes, placement, limiter and discontinuity");
}

static void stemMotion(void) {
    float a = .25f, b = 0;
    SGEchoScene scene = SGEchoPreset(SGEchoClub, 0);
    unsigned generation = room.generation + 1;
    SGEchoStemBegin(&room, scene, 0, generation, 48000);
    scene.point[SGEchoAttack].level = 0;
    for (int i = 0; i < 2048; ++i) {
        if (i % 64 == 0) SGEchoStemBegin(&room, scene, i * .0004f, generation, 48000);
        float prev = a;
        SGEchoStemFrame(&room, .25f, 0, 0, 0, .25f, 0, 0, 0, &a, &b);
        assert(a <= prev && prev - a < .001f && b == 0);
        if (i >= 864) assert(a == 0);
    }
    scene = SGEchoPreset(SGEchoClub, 90);
    SGEchoStemBegin(&room, scene, 0, generation, 48000);
    for (int i = 0; i < 2048; ++i) SGEchoStemFrame(&room, .25f, 0, 0, 0, .25f, 0, 0, 0, &a, &b);
    scene.amount = 0;
    for (int i = 0; i < 2048; ++i) {
        if (i % 64 == 0) SGEchoStemBegin(&room, scene, i * .0004f, generation, 48000);
        SGEchoStemFrame(&room, .25f, 0, 0, 0, .25f, 0, 0, 0, &a, &b);
        if (i >= 864) assert(a == .25f && b == 0 && !room.filled);
    }
    scene.amount = 60;
    for (int i = 0; i < SGEchoBands; ++i) scene.point[i].level = 0;
    SGEchoStemBegin(&room, scene, 0, generation, 44100);
    SGEchoStemFrame(&room, .3f, -.45f, 0, 0, 0, 0, 0, 0, &a, &b);
    assert(a == 0 && b == 0 && !room.filled);
    // Switching to Bands must not bring back a muted song.
    a = .3f; b = -.45f;
    assert(SGEchoRenderScene(&room, scene, 0, generation, &a, &b, 1, 44100));
    assert(!a && !b);
    puts("PASS motion-independent stem fade and full mute in both modes");
}

static void stemUnity(void) {
    SGEchoScene scene = SGEchoPreset(SGEchoClub, 75);
    scene.point[SGEchoLead].level = 0;
    SGEchoStemBegin(&room, scene, 0, room.generation + 1, 44100);
    scene.point[SGEchoLead].level = 100;
    SGEchoStemBegin(&room, scene, 0, room.generation, 44100);
    float l, r;
    for (int i = 0; i < 2205; ++i)
        SGEchoStemFrame(&room, .25f, -.125f, 0, 0, 0, 0, .25f, -.125f, &l, &r);
    assert(!room.faders[SGEchoLead].remaining && room.faders[SGEchoLead].value == 1);
    room.metering = true;
    SGEchoStemBegin(&room, scene, 0, room.generation, 44100);
    SGEchoStemFrame(&room, .25f, -.125f, 0, 0, 0, 0, .25f, -.125f, &l, &r);
    assert(room.meters[SGEchoLead] == .25f && !room.meters[SGEchoBass] && !room.meters[SGEchoAir]);
    room.metering = false;
    puts("PASS final fader step and meters at steady stem unity");
}

static void transitions(void) {
    SGAutoMixPlan p = {.beatmatched = true, .barFrames = 4000, .introFrames = 4100, .bpmA = 120, .bpmB = 122};
    assert(SGEchoChooseMove(&p, SGEchoAuto, false) == SGEchoLoop);
    p.drop = true;
    assert(SGEchoChooseMove(&p, SGEchoAuto, true) == SGEchoSpin);
    p.drop = false;
    p.bpmB = 114;
    assert(SGEchoChooseMove(&p, SGEchoAuto, false) == SGEchoBrake);
    p.bpmA = 95;
    p.bpmB = 95;
    assert(SGEchoChooseMove(&p, SGEchoAuto, false) == SGEchoSweep);
    p.effect = SGAutoMixEffectEcho;
    assert(SGEchoChooseMove(&p, SGEchoLoop, true) == SGEchoClean);
    p.effect = 0;
    p.fallback = true;
    assert(SGEchoChooseMove(&p, SGEchoSpin, true) == SGEchoClean);
    p.fallback = false;
    p.cut = true;
    assert(SGEchoChooseMove(&p, SGEchoBrake, true) == SGEchoClean);
    p.cut = false;
    p.introFrames = 1999;
    assert(SGEchoChooseMove(&p, SGEchoLoop, true) == SGEchoClean);
    p.introFrames = 4100;
    for (int move = 0; move <= SGEchoClean; move++) {
        p.echoMove = move;
        memset(deck.buffer, 0xff, sizeof deck.buffer);
        SGEchoDeckStart(&deck, &p);
        int changed = 0;
        for (int i = 0; i < 5000; i++) {
            float dry = .5f * sinf(i * .029f), l = dry, r = -dry;
            SGEchoDeckFrame(&deck, i, &l, &r);
            assert(isfinite(l) && isfinite(r));
            if (i <= 3100 || i >= 4100) assert(l == dry && r == -dry);
            if (fabsf(l - dry) > .0001f) changed++;
        }
        if (move && move != SGEchoClean) assert(changed > 800);
        else assert(!changed);
    }
    puts("PASS tempo and drop choices, all four moves, cue boundaries and fallback protection");
}

static void rails(void) {
    for (int width = 288; width <= 460; ++width) {
        double column = width / 4., target = SGEchoRailWidth(column);
        assert(target >= 44 && column - target >= 24);
    }
    for (int full = 0; full <= 1; ++full) {
        for (int height = 330; height <= 820; height += 7) {
            SGEchoStageLayout fit = SGEchoStageFit(361, height, full, 100);
            SGEchoRail rail = SGEchoRailFit(fit.rack - (full ? 60 : 48), full);
            assert(rail.bottom - rail.top >= (full ? 190 : 48));
            for (int level = 0; level <= 100; ++level) {
                double y = SGEchoRailY(rail, level);
                for (int shift = -6; shift <= 6; ++shift) {
                    double grab = SGEchoRailOffset(rail, level, y + shift);
                    assert(SGEchoRailLevel(rail, y + shift, grab) == level);
                    assert(SGEchoRailLevel(rail, rail.top - 30, grab) == 100);
                    assert(SGEchoRailLevel(rail, rail.bottom + 30, grab) == 0);
                    assert(SGEchoRailLevel(rail, SGEchoRailY(rail, 50) + shift, grab) == 50);
                }
            }
            assert(SGEchoRailOffset(rail, 0, rail.top) == 0);
            assert(SGEchoRailOffset(rail, 100, rail.bottom) == 0);
        }
    }
    puts("PASS compact and expanded fader targets, scroll gaps, tap, off-centre grabs and end stops");
}

static void layout(void) {
    assert(!SGEchoShowRemote(true, true, false, true, false));
    assert(!SGEchoShowRemote(false, false, false, true, false));
    assert(!SGEchoShowRemote(true, false, true, true, false));
    assert(!SGEchoShowRemote(true, false, false, false, false));
    assert(!SGEchoShowRemote(true, false, false, true, true));
    assert(SGEchoShowRemote(true, false, false, true, false));
    for (int width = 288; width <= 460; width++) {
        for (int label = 70; label <= 240; label += 10) {
            for (int toggle = 75; toggle <= 115; toggle += 5) {
                SGEchoToolbar row = SGEchoToolbarFit(width, label, toggle);
                assert(row.venue >= 44 && row.tools - row.venue >= 8);
                assert(row.tools + (row.seat ? 132 : 88) + 8 <= width - toggle);
            }
        }
    }
    for (int height = 330; height <= 920; height += 5) {
        for (int width = 288; width <= 460; width += 8) {
            for (int label = 80; label <= 180; label += 100) {
                SGEchoStageLayout fit = SGEchoStageFit(width, height, false, label);
                assert(fit.sliderWidth >= 144);
                if (fit.sliderOffset) assert(fit.sliderOffset >= 66 && fit.sliderWidth == width);
                else assert(2 * fit.sliderWidth + 22 <= width && label + 62 <= fit.sliderWidth);
                assert(fit.map >= 196 && fit.map <= width && fit.rack - 48 >= 44);
                if (height >= 196 + fit.rack + fit.controls) assert(fit.map + fit.rack + fit.controls <= height);
                SGEchoStageLayout full = SGEchoStageFit(width, height, true, label);
                assert(full.rack >= 312);
                if (height >= 384 + full.sliderOffset) assert(full.rack + full.controls <= height);
            }
        }
    }
    puts("PASS paused, loading and remote playback states, compact and expanded mixer bounds");
}

static void backgroundStems(void) {
    for (int bits = 0; bits < 64; ++bits) {
        bool gpu = bits & 1, active = bits & 2, permission = bits & 4;
        bool warm = bits & 8, hot = bits & 16, saver = bits & 32;
        SGEchoPowerRoute route = SGEchoStemRoute(gpu, active, permission, warm, hot, saver);
        if (hot || saver) assert(route == SGEchoOriginal);
        else if (gpu && !active && (!permission || warm)) assert(route == SGEchoLightBands);
        else assert(route == SGEchoLive);
    }
    assert(SGEchoSongProgress(37, 237, 37, 0) == 0);
    assert(SGEchoSongProgress(37, 237, 137, 0) == 500);
    assert(SGEchoSongProgress(37, 237, 80, 500) == 500);
    assert(SGEchoSongProgress(37, 237, 2, 500) == 500);
    assert(SGEchoSongProgress(37, 237, 250, 500) == 1000);
    assert(SGEchoSongProgress(37, 37, 37, 0) < 0);
    assert(SGEchoSongProgress(37, 237, NAN, 0) < 0);
    puts("PASS lock-screen routing, GPU consent, temperature, Low Power Mode and bounded song progress");
}

int main(void) {
    backgroundStems();
    assert(SGSingRouteForMachine("iPhone15,2") == SGSingForegroundGPU);
    assert(SGSingRouteForMachine(NULL) == SGSingCPUOnly && SGSingRouteForMachine("") == SGSingCPUOnly);
    assert(SGSingRouteForMachine("iPhone15,20") == SGSingStandard && SGSingRouteForMachine("iPhone16,1") == SGSingStandard);
    layout();
    rails();
    coordinates();
    edits();
    snapshots();
    venues();
    mixer();
    bandDrags();
    changes();
    reverb();
    reverbSlider();
    stemFaders();
    stemSpatial();
    stemMotion();
    stemUnity();
    transitions();
    return 0;
}
