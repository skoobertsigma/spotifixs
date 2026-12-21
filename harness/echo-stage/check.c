// From repo root: cc -std=c11 -Wall -Wextra -Werror harness/echo-stage/check.c -lm -o /tmp/echo-stage
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../../tweak/Sources/Shared/MixDJ/EchoStageDSP.h"
#include "../../tweak/Sources/Shared/AutoMix/SGEchoTransition.h"

static SGEchoRoom room;
static SGEchoDeck deck;
static float left[32768], right[32768];

static double audition(int venue, float pan, float angle, int rate) {
    SGEchoMix cfg = {.venue = venue, .amount = 1, .pan = {0, 0, pan, 0},
                     .turn = angle, .generation = room.generation + 1};
    double a = 0, b = 0;
    for (int i = 0; i < 32768; i++) left[i] = right[i] = .38f * sinf(i * 419.f * 6.2831853f / rate);
    for (int start = 0; start < 32768; start += 256)
        assert(SGEchoRender(&room, cfg, left + start, right + start, 256, rate));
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
        assert(audition(i, -1, 0, 44100) > 1.4);
        assert(audition(i, 1, 0, 48000) < .72);
        assert(audition(i, 0, .9f, 96000) > 1.4);
        assert(audition(i, 0, -.9f, 192000) < .72);
    }
    SGEchoMix cfg = {.venue = SGEchoOff, .amount = 1};
    left[0] = .5f;
    right[0] = -.25f;
    assert(!SGEchoRender(&room, cfg, left, right, 1, 44100));
    assert(left[0] == .5f && right[0] == -.25f);
    cfg.venue = SGEchoFestival;
    assert(!SGEchoRender(&room, cfg, left, right, 1, NAN));
    assert(!SGEchoRender(&room, cfg, left, left, 1, 48000));
    for (int i = 0; i < 32768; i++) left[i] = right[i] = i == 3 ? NAN : 1.6f;
    assert(SGEchoRender(&room, cfg, left, right, 32768, 48000));
    for (int i = 0; i < 32768; i++) assert(fabsf(left[i]) <= .981f && fabsf(right[i]) <= .981f);
    memset(left, 0, sizeof left);
    memset(right, 0, sizeof right);
    cfg.generation++;
    assert(SGEchoRender(&room, cfg, left, right, 32768, 48000));
    for (int i = 0; i < 32768; i++) assert(left[i] == 0 && right[i] == 0);
    puts("PASS venues, left/right placement, head turns, bypass, peak limiting and route reset");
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

int main(void) {
    venues();
    transitions();
    return 0;
}
