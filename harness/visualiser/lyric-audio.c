#include "../../tweak/Sources/Shared/ShaderPort/SGPortLyricAudio.h"
#include "../../tweak/Sources/Shared/ShaderPort/SGPortLyricMotion.h"
#include <assert.h>
#include <stdio.h>

static SGPortLyricAudio sample(int fps) {
    SGPortLyricAudio light = {0};
    float bins[128] = {[127] = 1}, wave[256] = {[255] = -.5f};
    for (int i = 0; i < fps / 3; ++i)
        SGPortSmoothLyrics(&light, 1.f / fps, .75f, .5f, bins, wave);
    assert(light.bass > .7f && light.bass < .75f);
    assert(light.spectrum[127] > .95f && light.spectrum[0] == 0);
    assert(light.wave[255] < -.48f && light.wave[0] == 0);
    bins[127] = wave[255] = 0;
    for (int i = 0; i < fps / 3; ++i)
        SGPortSmoothLyrics(&light, 1.f / fps, 0, 0, bins, wave);
    return light;
}

static void verifyMotion(void) {
    assert(fabs(SGPortLyricPosition(1001, 1000, 10, 10.016, 1, false, false) - 1016) < .001);
    assert(fabs(SGPortLyricPosition(1001, 1000, 10, 10.016, 1.5, false, false) - 1024) < .001);
    assert(SGPortLyricPosition(1001, 1000, 10, 10.1, 1, false, false) == 1001);
    assert(SGPortLyricPosition(1001, 1000, 10, 10.016, 1, true, false) == 1001);
    assert(SGPortLyricPosition(9000, 1000, 10, 10.016, 1, false, false) == 9000);
    assert(SGPortLyricPosition(9000, 1000, 10, 10.016, 1, false, true) == 1000);
    assert(!SGPortLyricMoving(-1, 4, true));
    assert(SGPortLyricMoving(-.4, 4, false));
    assert(SGPortLyricMoving(.6, 4, false));
    assert(!SGPortLyricMoving(2, 4, false));
    assert(SGPortLyricMoving(2, 4, true));
    assert(SGPortLyricMoving(4.3, 4, false));
    assert(!SGPortLyricMoving(4.5, 4, true));

    for (int hz = 30; hz <= 120; hz *= 2) {
        double last = 1;
        float elapsed = 0;
        int draws = 0;
        for (int i = 1; i <= hz; i++) {
            double target = 1. + (double)i / hz;
            if (!SGPortReuseLyricBackground(last, target, 30)) {
                elapsed += SGPortLyricSampleDelta(last, target, 1.f / hz);
                draws++;
                last = target;
            }
        }
        assert(draws == 30 && fabsf(elapsed - 1) < .0001f);
    }
    assert(!SGPortReuseLyricBackground(0, 10, 30));
    assert(SGPortLyricSampleDelta(0, 10, .02f) == .02f);
    assert(SGPortLyricSampleDelta(10, 10, .02f) == .02f);
    assert(SGPortLyricSampleDelta(10, 20, .02f) == .1f);
}

static void verifyBackdrop(void) {
    for (int extent = 1; extent <= 4096; ++extent) {
        assert(SGPortLyricPixels(extent / 3., 3, 1) == (unsigned)extent);
        assert(SGPortLyricPixels(extent / 3., 3, .2f) == (unsigned)ceilf(extent * .2f));
    }
    unsigned native = SGPortLyricPixels(390, 3, 1) * SGPortLyricPixels(844, 3, 1);
    unsigned compact = SGPortLyricPixels(390, 3, .2f) * SGPortLyricPixels(844, 3, .2f);
    assert(native == 1170u * 2532 && compact == 234u * 507);
    printf("SDR lyric backdrop at 390x844 @3x: %u -> %u Metal fragments per refresh\n", native + compact, compact);
}

static void verifyRows(void) {
    SGPortLyricAudio pcm = {0}, bins = {0}, both = {0};
    float spectrum[128] = {[127] = .7f}, wave[256] = {[255] = -.4f};
    for (int i = 0; i < 30; ++i) {
        SGPortSmoothLyrics(&both, 1.f / 30, .7f, .2f, spectrum, wave);
        SGPortSmoothLyrics(&pcm, 1.f / 30, .7f, .2f, NULL, wave);
        SGPortSmoothLyrics(&bins, 1.f / 30, .7f, .2f, spectrum, NULL);
        assert(pcm.spectrum[127] == 0 && pcm.wave[255] == both.wave[255]);
        assert(bins.spectrum[127] == both.spectrum[127] && bins.wave[255] == 0);
        assert(pcm.bass == both.bass && bins.mid == both.mid);
    }
}

int main(void) {
    verifyMotion();
    verifyBackdrop();
    verifyRows();
    assert(SGPortLyricNeedsAudio(false, 1, 1, .9f));
    assert(!SGPortLyricNeedsAudio(true, 1, 1, .9f));
    assert(!SGPortLyricNeedsAudio(false, 0, 1, .9f));
    assert(!SGPortLyricNeedsAudio(false, 1, 0, .9f));
    assert(!SGPortLyricNeedsAudio(false, 1, 1, 0));
    assert(SGPortLyricNeedsAudio(false, 1, .05f, .05f));
    SGPortLyricAudio a = sample(15), b = sample(30);
    assert(a.mid > .08f && a.mid < .13f && fabsf(a.mid - b.mid) < .0001f);
    assert(fabsf(a.spectrum[127] - b.spectrum[127]) < .0001f);
    assert(fabsf(a.wave[255] - b.wave[255]) < .0001f);
    float bins[128] = {0}, wave[256] = {0};
    for (int i = 0; i < 60; ++i)
        SGPortSmoothLyrics(&a, 1.f / 30, 0, 0, bins, wave);
    assert(a.bass < .001f && a.spectrum[127] < .001f && fabsf(a.wave[255]) < .001f);
    puts("Lyric audio response passed");
    return 0;
}
