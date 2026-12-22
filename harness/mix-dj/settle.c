#include "../../tweak/Sources/Shared/MixDJ/MixDJSettle.h"
#include "../../tweak/Sources/Shared/MixDJ/MixDJAnnouncement.h"
#include "../../tweak/Sources/Shared/MixDJ/MixDJBrain.h"
#include "../../tweak/Sources/Shared/MixDJ/MixDJChoice.h"
#undef NDEBUG
#include <assert.h>
#include <stdio.h>

static void checkPlaylistAndPick(void) {
    const char *playlist = "spotify:playlist:1234567890abcdefghijkl";
    assert(SGMixDJResolveVibe(false, false) == SGMixDJVibeAutomatic);
    assert(SGMixDJResolveVibe(false, true) == SGMixDJVibeSong);
    assert(SGMixDJResolveVibe(true, false) == SGMixDJVibePinned);
    assert(SGMixDJResolveVibe(true, true) == SGMixDJVibePinned);
    assert(SGMixDJPlaylistForTrack(playlist, true, false, false) == SGMixDJUsePlaylist);
    assert(SGMixDJPlaylistForTrack("spotify:album:1234567890abcdefghijkl", true, false, false) == SGMixDJNoPlaylist);
    assert(SGMixDJPlaylistForTrack(playlist, false, false, false) == SGMixDJNoPlaylist);
    assert(SGMixDJPlaylistForTrack(NULL, true, false, false) == SGMixDJNoPlaylist);
    assert(SGMixDJPlaylistForTrack(NULL, true, false, true) == SGMixDJKeepPlaylist);
    assert(SGMixDJPlaylistForTrack(playlist, true, false, true) == SGMixDJKeepPlaylist);
    assert(SGMixDJPlaylistForTrack(playlist, true, true, true) == SGMixDJNoPlaylist);
    assert(!SGMixDJPlaylistContext(SGSpotifyDJPlaylist));
    assert(!SGMixDJPlaylistContext("spotifix:vibe:late"));
    assert(!SGMixDJPlaylistContext("spotify:playlist:short"));
    assert(!SGMixDJPlaylistContext("spotify:playlist:1234567890abcdefghijk!"));
    assert(!SGMixDJPlaylistContext("spotify:playlist:1234567890abcdefghijklm"));
    assert(fabs(SGMixDJTempoShift(122.423, 123.011) - 0.004803) < 0.00001);
    assert(SGMixDJTempoShift(60, 120) == 0 && SGMixDJTempoShift(120, 60) == 0);
    assert(isnan(SGMixDJTempoShift(0, 120)) && isnan(SGMixDJTempoShift(120, NAN)));
    assert(SGMixDJCamelot(0, 1, .2) == 8 && SGMixDJCamelot(9, 0, NAN) == 8);
    assert(!SGMixDJCamelot(0, 0, .19) && !SGMixDJCamelot(-1, 0, NAN) && !SGMixDJCamelot(0, -1, .9));
}

int main(void) {
    checkPlaylistAndPick();
    assert(SGMixDJGainForLevel(-1) == 0 && SGMixDJGainForLevel(0) == 0);
    assert(SGMixDJGainForLevel(50) == .5f && SGMixDJGainForLevel(140) == 1);
    // Time the title against the first audible overlap, even when the player
    // reports the incoming song several seconds before its first beat.
    assert(fabs(SGMixDJAnnouncementDelay(5.65, 3.0) - .65) < .001);
    assert(SGMixDJAnnouncementDelay(4.8, 3.0) == 0);
    assert(SGMixDJAnnouncementDelay(4.4, 3.0) < 0);
    assert(SGMixDJAnnouncementDelay(15, 8) < 0);
    assert(SGMixDJAnnouncementDelay(-1, 2) < 0);
    assert(SGMixDJAnnouncementDelay(NAN, 2) < 0);
    assert(SGMixDJAnnouncementDelay(3, INFINITY) < 0);
    assert(SGMixDJResolveBrain(0, false, false, false) == SGMixDJBrainAutomatic);
    assert(SGMixDJResolveBrain(0, false, true, false) == SGMixDJBrainOpenAI);
    assert(SGMixDJResolveBrain(0, true, false, true) == SGMixDJBrainClaude);
    assert(SGMixDJResolveBrain(0, true, true, true) == SGMixDJBrainOpenAI);
    assert(SGMixDJResolveBrain(0, true, true, false) == SGMixDJBrainClaude);
    assert(SGMixDJResolveBrain(1, true, true, true) == SGMixDJBrainDevice);
    assert(SGMixDJResolveBrain(2, false, true, true) == SGMixDJBrainClaude);
    assert(SGMixDJResolveBrain(3, true, false, false) == SGMixDJBrainOpenAI);
    SGMixDJSettle state = SGMixDJSettleWaiting;
    // A restored paused song, play, a pause one second in, then a full interval.
    state = SGMixDJSettleNext(state,1,1,0,0,1,0,0);
    assert(state == SGMixDJSettleWaiting);
    state = SGMixDJSettleNext(state,1,1,0,1,0,0,0);
    assert(state == SGMixDJSettleListening);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,0,0) == state);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,1,1) == SGMixDJSettleWaiting);
    assert(SGMixDJSettleNext(state,0,0,0,1,0,0,1) == SGMixDJSettleWaiting);
    assert(SGMixDJSettleNext(state,1,0,0,1,0,0,1) == SGMixDJSettleOff);
    state = SGMixDJSettleNext(state,1,1,0,1,1,0,1);
    assert(state == SGMixDJSettleWaiting);
    state = SGMixDJSettleNext(state,1,1,0,1,0,0,0);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,0,1) == SGMixDJSettlePick);
    // Clearing Repeat One resumes only a deferred automatic pick.
    state = SGMixDJSettleNext(state,1,1,1,1,0,0,1);
    assert(state == SGMixDJSettleRepeat);
    assert(SGMixDJSettleNext(state,1,1,0,1,0,0,0) == SGMixDJSettleListening);
    assert(SGMixDJSettleNext(SGMixDJSettleOff,1,1,0,1,0,0,0) == SGMixDJSettleOff);
    puts("DJ settling checks passed");
}
