// From the repository root, compile with cc harness/visualiser/clover-cues.c -o clover-cues
#include "../../tweak/Sources/Shared/ShaderPort/SGPortCue.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    // A normal position report leaves the timer alone. A seek can move the
    // song backwards relative to its clock even if the reported position grew.
    SGPortCueClock playing = {5500, 100., 1.5};
    assert(!SGPortCueMoved(playing, 104., 11500));
    assert(!SGPortCueMoved(playing, 104., 11460));
    assert(SGPortCueMoved(playing, 104., 11700));
    assert(SGPortCueMoved(playing, 104., 9000));
    assert(SGPortCueMoved(playing, 104., 1300));
    SGPortCueClock paused = {5500, 100., 0};
    assert(!SGPortCueMoved(paused, 180., 5500));
    assert(SGPortCueMoved(paused, 180., 5499));
    assert(SGPortCueMoved(paused, 180., 5900));
    SGPortCueClock loading = {-1, 100., 1};
    assert(!SGPortCueMoved(loading, 101., -1));
    assert(SGPortCueMoved(loading, 101., 0));

    // Untimed gaps, delayed intros, outro and pause do not poll.
    assert(SGPortTraceWake(-250, 1, 1000, -1) == 1.25);
    assert(SGPortTraceWake(-250, 1, -1, -1) == -1);
    assert(SGPortTraceWake(-250, 1, 0, -1) == .25);
    assert(SGPortTraceWake(0, 1, 18000, -1) == 18);
    assert(SGPortTraceWake(5000, 1, -1, -1) == -1);
    assert(SGPortTraceWake(1500, 0, 2000, 1800) == -1);
    assert(SGPortTraceWake(1500, NAN, 2000, 1800) == -1);
    // Overlap, end of phrase, then clean artwork until the next voice.
    assert(SGPortTraceEnd(3000, 3000) == 3000);
    assert(SGPortTraceEnd(3000, 3100) == 3100);
    assert(SGPortTraceEnd(3000, -1) == 3240);
    assert(SGPortTraceWake(1240, 2, 16000, 3240) == 1);
    assert(SGPortTraceWake(3240, 1, 16000, 3240) == 12.76);
    assert(SGPortTraceSliceEnd(0, 6000, 0, .5) == 3000);
    assert(SGPortTraceSliceEnd(0, 6000, 3000, .5) == 6000);
    assert(SGPortTraceSliceEnd(800, 8900, 4850, 1) == 8900);
    assert(SGPortTraceSliceEnd(800, 8900, 4849, 1) == 4850);
    assert(SGPortTraceSliceEnd(0, 6000, 6000, 1) == -1);
    assert(SGPortTraceSliceEnd(1456, 75576, 38516, .75) == 43811);
    assert(SGPortTraceWake(0, .5, -1, 3000) == 6);
    assert(SGPortTraceWake(3750, .5, -1, 6000) == 4.5);
    assert(SGPortTraceWake(6000, .5, -1, 6000) == -1);
    // A seek into a word starts partway through the highlight.
    // The same deadline applies before encoding and before publication.
    SGPortCueClock cue = {1000, 80., 1.};
    assert(SGPortTraceFresh(cue, 80.5, 2350));
    assert(!SGPortTraceFresh(cue, 80.5, 2349));
    assert(!SGPortTraceFresh(cue, 80.56, 5000));
    assert(!SGPortTraceFresh(cue, 79.9, 5000));
    assert(!SGPortTraceFresh(cue, NAN, 5000));
    assert(!SGPortTraceFresh(paused, 100., 8000));
    assert(!SGPortTraceFresh(playing, 100., 6700));
    assert(SGPortTraceFresh(playing, 100., 6900));

    assert(SGPortTraceProgress(990, 1000, 1200) == 0);
    assert(SGPortTraceProgress(1050, 1000, 1200) == .25);
    assert(SGPortTraceProgress(1800, 1000, 1200) == 1);
    assert(SGPortTraceProgress(1500, 1000, 1000) == 0);
    puts("Clover card cues passed");
    return 0;
}
