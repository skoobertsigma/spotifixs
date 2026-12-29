// cc -std=c11 -Itweak/Sources harness/echo-journey/main.c -lm -o /tmp/echo-journey && /tmp/echo-journey
#include "Shared/MixDJ/EchoJourneyCurve.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    SGEchoJourneyClock c = {0};
    assert(isnan(SGEchoJourneyLevel(c, 100, 0)));
    assert(SGEchoJourneyFit(NAN, 120, -10) == 0);
    assert(SGEchoJourneyFit(1, NAN, -4) == 0);
    c.duration = 1800;
    SGEchoJourneyTick(&c, 100, true);
    assert(SGEchoJourneyLevel(c, 100, 0) == 0);
    assert(SGEchoJourneyLevel(c, 100, 900) == 0.5);
    assert(SGEchoJourneyLevel(c, 100, 1900) == 1);
    assert(SGEchoJourneyFit(SGEchoJourneyLevel(c, 100, 0), 75, -15) >
           SGEchoJourneyFit(SGEchoJourneyLevel(c, 100, 0), 138, -4));
    assert(SGEchoJourneyFit(SGEchoJourneyLevel(c, 100, 1700), 75, -15) <
           SGEchoJourneyFit(SGEchoJourneyLevel(c, 100, 1700), 138, -4));
    assert(SGEchoJourneyFit(0.5, 108, NAN) == 1);
    SGEchoJourneyTick(&c, 550, false);
    assert(SGEchoJourneyLevel(c, 5550, 0) == 0.25);
    SGEchoJourneyTick(&c, 5550, true);
    assert(SGEchoJourneyLevel(c, 6000, 0) == 0.5);
    c.shape = SGEchoWindDown;
    assert(SGEchoJourneyLevel(c, 5550, 0) == 0.75);
    assert(SGEchoJourneyLevel(c, 6000, 450) == 0.25);
    c.shape = SGEchoRiseAndFall;
    assert(SGEchoJourneyLevel(c, 6000, 0) == 1);
    assert(SGEchoJourneyLevel(c, 6000, 450) == 0.5);
    assert(SGEchoJourneyLevel(c, 6000, 900) == 0);
    SGEchoJourneyTick(&c, 6900, true);
    assert(!c.running && c.elapsed == 1800);
    assert(isnan(SGEchoJourneyLevel(c, 6900, 0)));
    puts("Echo Journey clock, pause, score and trajectory checks passed");
}
