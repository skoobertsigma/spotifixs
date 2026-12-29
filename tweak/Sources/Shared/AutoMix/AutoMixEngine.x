// The driver of AutoMix's engine (SGAutoMixEngine.h): when to gather, where the next song starts, the analysis and
// the plan, what the player shows as its position, and when to let go of what is held.
//
// A song is mixed into the next when the switch is on, the speed is 1x, a song follows it in the queue, neither is an
// episode or an ad, the track is not on repeat, and it is long enough. Then, when the time left reaches the gather
// window (lead x (1 + ratio) / ratio, about a minute), the engine starts pulling ahead. The player reports the next
// song as its first frames are pulled: the boundary is the engine's pulled count then, less the position the player
// gives the new song by now. From the boundary the engine plays the old song's held end and pulls the new song four
// times as fast as it plays, up to kAhead seconds of it; once it is in (or the old song's end runs short) both are
// read on a background queue (SGAutoMixAnalysis.h), the plan made (SGAutoMixPlan.h) and handed to the engine.
//
// Spotify's clock runs on from its last report, which is ahead of what plays by what the engine holds whenever the
// player reports during a gather (the scrubber jumped by it), and on the new song is off by the intro a plan skips.
// So -[SPTPlayerState position] and -positionAsOfTimestamp answer, for the two songs the engine knows, from the frame
// it says is audible (SGAutoMixEngineAudible) and each song's first pulled frame: the scrubber, the lyrics, the Live
// Activity and the lock screen follow what is heard.
//
// With Spotify's maps of both songs (SGAutoMixStructure.h), a mix goes mid-song to mid-song, as Apple Music's AutoMix
// does: the old song is left at its exit (the end of its last loud section, SGAutoMixExitTime) by a skip of the
// driver's own once Spotify has handed over its frames to there and the fade, and the new one is seeked to a bar
// before its entry (its first full section, SGAutoMixEntryTime) while the lookahead pulls nothing, so the seek's first
// frame is known. Both maps are then pinned to the frames read (SGAutoMixPlanFromMaps) and the plan made from them.
// Without the old song's map the song plays to its end as before; without the new one's, the plan comes from the sound.
//
// What is held is let go (SGAutoMixEngineFlush) on a seek, a skip, a stop, a new output or format, and a track
// change that is not the song's natural end (a song picked by hand, another context). The driver's own skip and seek
// are not.
//
// Threading: main, except the output watcher (the engine's format), the analysis (a serial background queue) and the
// position hooks (any thread, under sg_mapLock).
#import <mach/mach_time.h>
#import <os/lock.h>
#import <stdatomic.h>
#import "Core/SGCore.h"
#import "Core/SGOptionalWork.h"
#import "Shared/AlbumMode/AlbumMode.h"
#import "Shared/AlbumTransitions/AlbumTransitions.h"
#import "Shared/Player/PlaybackLog.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "AutoMix.h"
#import "SGAutoMixAnalysis.h"
#import "SGAutoMixEngine.h"
#import "SGAutoMixPairs.h"
#import "SGAutoMixPlan.h"
#import "SGAutoMixQueue.h"
#import "Shared/MixDJ/EchoStage.h"
#import "SGAutoMixStructure.h"

// While gathering the engine pulls 1.33x. Spotify keeps only so much decoded ahead: pulled 2x it ran dry and stalled to
// fill up again, heard as the song pausing over the last minute, and at 1.5x it still came up short 20 times in a minute
// (device, 2026-12-03). The engine also stops pulling
// ahead for a second whenever Spotify hands over less than asked (SGAutoMixEngine.m).
static const double kRatio = 1.0 / 3;
// From the boundary the new song is pulled 4x (1 + kAheadRatio), up to kAhead seconds of it: far enough to find a drop
// a typical intro of eight bars ends in (at 80 BPM 24 s) with a bar after it. 6x made Spotify's decoder wait on the network on the render
// thread (the sound stopped); the engine also backs off on its own when a pull is slow (SGAutoMixEngine.m).
static const double kAheadRatio = 3, kAhead = 30;
// Gentle mode: the least of the new song read for a blend (the engine's own, SGAutoMixEngine.m, is the same).
static const double kGentleRead = 6;
// Held past what the mix needs, so the old song's outro is in what is read and its cue can land before it: a song is
// left where it winds down rather than played to its last second.
static const double kOutroRoom = 12;
// The most held of the old song: at 1.33x a 30 s hold takes the last two minutes of the song to build.
static const double kLongestLead = 30;
// The old song's fade after the cue, and what the lookahead and the plan take before the mix can start.
static const double kOutro = 3, kSpare = 6;
// The shortest song mixed out of: shorter ones are interludes and skits, which play as they are.
static const double kShortestSong = 90;
// A transition the editor plays now (SGAutoMixPlayTransition) gathers at the lookahead's pace, which Spotify keeps up with for
// half a minute (kAheadRatio), so it starts some 30 s before the exit and not the minute and a half a normal one does.
static const double kPreviewRatio = 3;
// Seconds of the old song's held end, past the outro, below which the plan is made with whatever of the new song is in.
static const double kDeadline = 5;
// The plan's start comes at least this far after what plays when it is made, for the engine to adopt it in time.
static const double kAdoption = 0.35;

static NSString *sg_track;          // the URI of the song now playing, as last reported
static SPTPlayerTrack *sg_oldTrack, *sg_freshTrack;   // the two songs of the transition under way, for the badge
static SPTPlayerState *sg_last;     // its last state, to read how much of it was left when the next one came
// Only one pending wake, even when Spotify reports progress many times per second.
// The transition generation is separate so a position update cannot invalidate an active mix.
static NSTimer *sg_gatherWake;
static void cancelGatherWake(void) {
    [sg_gatherWake invalidate];
    sg_gatherWake = nil;
}
static NSUInteger sg_transition;
static BOOL sg_gathering;           // a gather was asked for this song and has not met its boundary yet
static double sg_leadTarget;
static NSString *sg_lastRefusal;    // logged once per reason per song
// The editor's transition, played now: from its seek until the boundary the gather is the quick one. sg_previewAt is
// the second it seeked to, which the player has to report before the gather is timed.
static BOOL sg_preview;
static double sg_previewAt;
static CFAbsoluteTime sg_previewAsked;
static BOOL sg_previewLanded;
// The listener's pair for the transition under way (SGAutoMixPairs.h), read at the boundary.
static SGAutoMixPair sg_pair;
static BOOL sg_preserveTransition;
// When the planned mix plays, for the Live Activity: 0 while none is planned.
static CFAbsoluteTime sg_mixStart, sg_mixEnd;
// The planned mix's two songs where their cues meet, for the DJ (SGAutoMixPlannedBlend): the old song's second (-1 when
// the plan came from the sound alone) and the new song's, and the overlap's seconds before and after the cues.
static double sg_plannedExit = -1, sg_plannedEntry = -1, sg_plannedBefore, sg_plannedAfter;

// Mid-song mixes from Spotify's maps.
static SGAutoMixSongMap sg_aMap, sg_bMap;
static BOOL sg_aMapped;             // the old song's map, read as its gather started
static double sg_exit, sg_exitEnd;  // the old song's exit and where it is skipped out of, its seconds; 0: played to its end
static NSString *sg_exitNext;       // the song that skip goes to
static BOOL sg_skippedOut;          // the skip was asked and its song has not come yet
static BOOL sg_nextChanged;         // the song after this one changed during the gather (nextChanged)
// A song played to its end into one Spotify has further on than next (the DJ's pick) is skipped out of this far from
// its end, to that one.
static const double kSkipBeforeEnd = 0.5;
static double sg_entry, sg_seekPoint;   // the new song's entry and where it was seeked to, its seconds
static SGAutoMixChoice sg_choice;   // the chooser's last pick (SGAutoMixChoose): at the gather the old song's exit, at the
static BOOL sg_chosen;              // boundary the new song's entry and the preset
static double sg_exitAfter;         // seconds of the old song the pick plays past its exit (the overlap's second half)
static int64_t sg_landing = -1;     // the ring index of the new song's first frame after the seek (the boundary without one)
static CFAbsoluteTime sg_boundaryAt;    // when the last boundary was asked: the render thread takes it at its next render
static int64_t sg_bFrom;            // where the new song is read from for the plan: the landing, else the boundary
// Until these host times the player's seeks and skips are the driver's own, not the listener's.
static _Atomic uint64_t sg_ownSkipUntil, sg_ownSeekUntil;
// Gentle mode: AutoMix is on and the network is slow or metered (cellular, a hotspot, Low Data Mode, or none). On a
// train Spotify's buffer runs dry, and reading ahead of it stalled the song (heard as a pause) and skipping out of a
// song before the next one was in left a gap (heard as a skip). So then: nothing is read ahead past what Spotify has
// ready (SGAutoMixEngineSetGentle), the lookahead goes at the gather's pace and not 4x, no song is left early at its
// map's exit or seeked into, and a transition whose next song is not ready plays as it is.
static BOOL sg_gentle;
// The transition's blend was given up and the log has said so (gaveUp).
static BOOL sg_gaveUpNoted;
// Moved by each gather and each release: the watch on the engine's guard (watchGuard) with another stops.
static NSUInteger sg_guardWatch;

// The AutoMix lines of this session, for the page's Copy AutoMix log (no Mac needed to read the device's log).
static NSMutableArray<NSString *> *sg_lines;

static void note(NSString *line) {
    SGLog(@"automix: %@", line);
    dispatch_block_t keep = ^{
        if (!sg_lines) sg_lines = [NSMutableArray array];
        static NSDateFormatter *clock;
        if (!clock) { clock = [NSDateFormatter new]; clock.dateFormat = @"HH:mm:ss"; }
        [sg_lines addObject:[NSString stringWithFormat:@"%@ %@", [clock stringFromDate:NSDate.date], line]];
        if (sg_lines.count > 300) [sg_lines removeObjectsInRange:NSMakeRange(0, sg_lines.count - 300)];
    };
    if (NSThread.isMainThread) keep();
    else dispatch_async(dispatch_get_main_queue(), keep);
}
#define NOTE(fmt, ...) note([NSString stringWithFormat:(fmt), ##__VA_ARGS__])

void SGAutoMixNote(NSString *line) {
    note(line);
}

NSString *SGAutoMixLog(void) {
    SGAutoMixEngineStats stats = SGAutoMixEngineReadStats();
    NSString *head = [NSString stringWithFormat:@"Spotifix AutoMix log. Mixes %llu, refused plans %llu, starved renders %llu, "
                      "pulls put off %llu, short pulls %llu, silent renders %llu (%llu paused), %.1f s held now, phase %d. "
                      "Limiter over 1 dB for %.2f s; slowest mix render %.0f%% of its time.\n", stats.mixes,
                      stats.refused, stats.starved, stats.backoffs, stats.shortPulls, stats.silentRenders, stats.heldRenders,
                      SGAutoMixEngineLeadSeconds(), (int)SGAutoMixEnginePhase(),
                      SGAutoMixEngineRate() > 0 ? stats.limitedFrames / SGAutoMixEngineRate() : 0, 100 * stats.slowestRender];
    return [head stringByAppendingString:[sg_lines componentsJoinedByString:@"\n"] ?: @"(nothing yet)"];
}
static dispatch_queue_t sg_analysis;

#pragma mark - what the player shows

// The two songs the engine knows: the one whose audible frame is the old one (what plays, or the stretched deck), and
// the next, whose audible frame is the fresh one. Each with its first frame as the engine counts them.
static NSString *sg_curURI, *sg_nextURI;
static int64_t sg_curFirst, sg_nextFirst;
static os_unfair_lock sg_mapLock = OS_UNFAIR_LOCK_INIT;
static double sg_secondsPerTick;

static void markOwn(_Atomic uint64_t *until) {
    atomic_store(until, mach_absolute_time() + (uint64_t)(1.5 / sg_secondsPerTick));
}

static BOOL isOwn(_Atomic uint64_t *until) {
    uint64_t deadline = atomic_load(until);
    return deadline && mach_absolute_time() < deadline;
}

static void forget(void) {
    os_unfair_lock_lock(&sg_mapLock);
    sg_curURI = sg_nextURI = nil;
    os_unfair_lock_unlock(&sg_mapLock);
}

// Seconds into `state`'s song that are heard now, when the engine knows the song.
static BOOL heard(SPTPlayerState *state, double *seconds) {
    NSString *uri = SGURIString(state.track.URI);
    if (!uri) return NO;
    int64_t first = 0;
    BOOL next = NO, known = NO;
    // Never waits: os_unfair_lock kills the app when a thread takes it twice, and a read of the position under the lock
    // (any of Spotify's or the mod's) would come back through this hook. Busy, Spotify's own clock answers.
    if (!os_unfair_lock_trylock(&sg_mapLock)) return NO;
    if (sg_nextURI && [uri isEqualToString:sg_nextURI]) { first = sg_nextFirst; next = known = YES; }
    else if (sg_curURI && [uri isEqualToString:sg_curURI]) { first = sg_curFirst; known = YES; }
    os_unfair_lock_unlock(&sg_mapLock);
    double rate = SGAutoMixEngineRate();
    if (!known || rate <= 0) return NO;
    int64_t old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    double since = state.isPaused ? 0 : fmin(0.25, fmax(0, (mach_absolute_time() - host) * sg_secondsPerTick));
    *seconds = fmax(0, (double)((next ? fresh : old) - first) / rate + since);
    if (state.duration > 0) *seconds = fmin(*seconds, state.duration);
    return YES;
}

%hook SPTPlayerState
- (double)position {
    double position = %orig;
    double audible;
    return position >= 0 && heard(self, &audible) ? audible : position;
}
- (double)positionAsOfTimestamp {
    double position = %orig;
    double audible;
    if (position < 0 || !heard(self, &audible)) return position;
    double since = self.isPaused ? 0 : -[self.timestamp timeIntervalSinceNow] * self.playbackSpeed;
    return audible - fmax(0, since);
}
%end

#pragma mark - the engine's state

BOOL SGAutoMixEngineOn(void) {
    return SGFlag(SGKeyAutoMix, NO);
}

static double transition(void) {
    return (double)SGInt(SGKeyAutoMixBlendSeconds, kSGAutoMixDefaultBlend);
}

NSNotificationName const SGAutoMixPlanChanged = @"SGAutoMixPlanChanged";

static void clearMixTime(void) {
    BOOL upcoming = sg_mixEnd > CFAbsoluteTimeGetCurrent();
    sg_mixStart = sg_mixEnd = 0;
    if (upcoming) [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixPlanChanged object:nil];
}

static void letGo(NSString *why) {
    cancelGatherWake();
    sg_transition++;
    // Only fixed labels belong in the saved log. The full reason can contain a track URI.
    if (sg_gathering) {
        if ([why isEqualToString:@"seek"]) SGPlaybackTransition(@"Read-ahead reset by a seek");
        else if ([why isEqualToString:@"skip"] || [why isEqualToString:@"skip back"]) SGPlaybackTransition(@"Read-ahead reset by a skip");
        else if ([why isEqualToString:@"stop"]) SGPlaybackTransition(@"Read-ahead reset by a stop");
        else SGPlaybackTransition(@"Read-ahead reset by a track change or preview");
    }
    BOOL held = sg_gathering || (SGAutoMixEngineIsSetUp() && SGAutoMixEnginePhase() != SGAutoMixIdle);
    sg_gathering = NO;
    sg_exit = sg_exitEnd = 0;
    sg_exitAfter = 0;
    sg_chosen = NO;
    sg_skippedOut = NO;
    sg_nextChanged = NO;
    sg_landing = -1;
    sg_preview = NO;
    clearMixTime();
    sg_plannedExit = sg_plannedEntry = -1;
    sg_gaveUpNoted = NO;
    SGAutoMixEngineSetLookaheadPaused(false);
    forget();
    SGAutoMixBadgeHide();
    if (!held) return;
    SGAutoMixEngineFlush();
    NOTE(@"let go (%@), %.1f s held dropped", why, SGAutoMixEngineLeadSeconds());
    SGPlaybackNote([NSString stringWithFormat:@"AutoMix let go (%@): the %.1f s it held is dropped", why, SGAutoMixEngineLeadSeconds()]);
}

// AutoMix switched off: like letGo, but what is held is not dropped. A flush there jumped what plays ahead by it, up to
// half a minute of the song: heard as a skip. The engine gives the blend up (SGAutoMixEngineRelease), nothing more is
// read ahead, what is held plays out, gapless, into what Spotify hands over, and then the sound passes as it is. What
// the player shows keeps following what is heard until then (the report while off, below).
static void release(NSString *why) {
    cancelGatherWake();
    sg_transition++;
    if (sg_gathering) SGPlaybackTransition(@"Read-ahead released when AutoMix switched off");
    sg_guardWatch++;
    BOOL held = sg_gathering || (SGAutoMixEngineIsSetUp() && SGAutoMixEnginePhase() != SGAutoMixIdle);
    sg_gathering = NO;
    sg_exit = sg_exitEnd = 0;
    sg_exitAfter = 0;
    sg_chosen = NO;
    sg_skippedOut = NO;
    sg_nextChanged = NO;
    sg_landing = -1;
    sg_preview = NO;
    clearMixTime();
    sg_plannedExit = sg_plannedEntry = -1;
    sg_gaveUpNoted = YES;
    SGAutoMixEngineSetLookaheadPaused(false);
    SGAutoMixBadgeHide();
    if (!held) {
        forget();
        return;
    }
    SGAutoMixEngineRelease();
    NOTE(@"released (%@): nothing more is read ahead, and the %.1f s held plays out, then the sound passes as it is", why,
         SGAutoMixEngineLeadSeconds());
    SGPlaybackNote([NSString stringWithFormat:@"AutoMix released (%@): the %.1f s it holds plays out, then the sound is Spotify's as it is",
                    why, SGAutoMixEngineLeadSeconds()]);
}

static BOOL isSong(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return NO;
    NSString *uri = SGURIString(((SPTPlayerTrack *)track).URI);
    return [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"];
}

// The song the transition goes into: Spotify's next, or the DJ's pick when Spotify has it further on (SGMixDJWantedNext:
// the skip out of the song goes to it, skipOut).
static SPTPlayerTrack *nextSong(NSArray *future) {
    // The editor's transition is the one into Spotify's next (SGAutoMixPlayTransition).
    return SGAutoMixNextIn(future, sg_preview ? nil : SGMixDJWantedNext());
}

// Why this song is not mixed into the next, or nil when it is.
static NSString *refusal(SPTPlayerState *state, SPTPlayerTrack *next) {
    if (!SGAutoMixEngineIsSetUp()) return @"the engine could not be set up";
    if (SGAutoMixEngineRate() <= 0) return @"Spotify's output is not in a format the engine takes";
    if (!state || !state.isPlaying || state.isPaused) return @"not playing";
    if (fabs(SGPlayerSpeed() - 1) > 0.001) return @"Speed is not 1x";
    if (!isSong(state.track)) return @"not a song";
    if (state.options.repeatingTrack) return @"the song is on repeat";
    if (state.duration < kShortestSong) return @"the song is short";
    if (!isSong(next)) return @"no song follows it";
    if (!sg_preview && SGProtectAlbumTransition(state.track, next)) return @"consecutive album tracks";
    // Turned on again in Settings > Playback: Spotify would overlap the songs itself and the engine's lead with them.
    SGTransitionSettings spotify;
    if (SGTransitionSettingsRead(&spotify) && (spotify.crossfade || spotify.automix)) return @"Spotify's own Crossfade or Automix is on";
    return nil;
}

static void schedule(SPTPlayerState *state);

// A track's map, when it came and is of this recording (a relink to another one under the same id would put every bar
// in the wrong place). `duration` 0: not checked.
static BOOL mapFor(id track, double duration, SGAutoMixSongMap *map) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return NO;
    if (!SGAutoMixStructureMap(SGAutoMixTrackID(SGURIString(((SPTPlayerTrack *)track).URI)), map)) return NO;
    return duration <= 0 || fabs(map->duration - duration) < 2;
}

// The listener's own transition from `from` into `to` (SGAutoMixPairs.h): AutoMix's own throughout when none is set.
static SGAutoMixPair yourPair(id from, id to, BOOL *configured) {
    if (configured) *configured = NO;
    SGAutoMixPair pair = SGAutoMixPairAutomatic();
    if (isSong(from) && isSong(to)) {
        BOOL found = SGAutoMixPairFor(SGAutoMixTrackID(SGURIString(((SPTPlayerTrack *)from).URI)),
                                      SGAutoMixTrackID(SGURIString(((SPTPlayerTrack *)to).URI)), &pair);
        if (configured) *configured = found;
    }
    return pair;
}

// The DJ's hint for `from` into `to` (SGAutoMixHintFor): none while the listener or Claude has a pair for the two.
static SGAutoMixHint hintFor(id from, id to) {
    SGAutoMixHint hint = SGAutoMixNoHint();
    if (isSong(from) && isSong(to)
        && !SGAutoMixHintFor(SGAutoMixTrackID(SGURIString(((SPTPlayerTrack *)from).URI)), SGAutoMixTrackID(SGURIString(((SPTPlayerTrack *)to).URI)), &hint))
        hint = SGAutoMixNoHint();
    return hint;
}

static NSString *styleText(SGAutoMixPair pair) {
    if (!pair.volume && !pair.eq && !pair.effect) return @"AutoMix's sound";
    NSArray *volume = @[@"auto", @"rise", @"fade", @"crossfade", @"cut"], *eq = @[@"auto", @"bass swap", @"filter sweep", @"full"],
            *effect = @[@"none", @"echo", @"reverb"];
    return [NSString stringWithFormat:@"your sound: volume %@, EQ %@, effect %@", volume[pair.volume], eq[pair.eq], effect[pair.effect]];
}

// The listener's sound on a plan about to go to the engine, and AutoMix's own where it is left to it (an eased cut).
static void style(SGAutoMixPlan *plan) {
    SGAutoMixPlanStyle(plan, sg_pair.volume, sg_pair.eq, sg_pair.effect);
    // A draft, manual cue or saved sound always wins over an Echo flourish.
    plan->echoMove = sg_preserveTransition ? 0 : SGEchoStageMove(plan);
}

// The sound for the log: the preset (Spotify's, or its fallback), the pair's, and what AutoMix chose on this plan.
static NSString *soundText(const SGAutoMixPlan *plan) {
    NSString *pair = [NSString stringWithFormat:@"%s; %@", plan->cut ? "a cut" : SGAutoMixPresetName(plan->preset), styleText(sg_pair)];
    return plan->sound ? [NSString stringWithFormat:@"%@; %s", pair, plan->sound] : pair;
}

// The mix's times for the Live Activity, from a plan just handed to the engine: its start by what plays now, and its end
// at the start's intro and fade.
// `exit` and `entry` are the seconds of the old and new song on the cues (-1: not known), kept for the DJ.
static void timeMix(const SGAutoMixPlan *plan, int64_t nowOld, double exit, double entry) {
    double rate = SGAutoMixEngineRate();
    if (rate <= 0) return;
    sg_mixStart = CFAbsoluteTimeGetCurrent() + fmax(0, ((double)plan->aStart - nowOld) / rate);
    sg_mixEnd = sg_mixStart + (double)(plan->introFrames + plan->outroFrames) / rate;
    sg_plannedExit = exit;
    sg_plannedEntry = entry;
    sg_plannedBefore = (double)plan->introFrames / rate;
    sg_plannedAfter = (double)plan->outroFrames / rate;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixPlanChanged object:nil];
    SGPlaybackTransition(@"AutoMix submitted the blend");
    SGPlaybackNote([NSString stringWithFormat:@"AutoMix planned a blend, %.1f s long, starting in %.1f s", sg_mixEnd - sg_mixStart,
                    sg_mixStart - CFAbsoluteTimeGetCurrent()]);
}

static BOOL sg_yourExit;            // songEnd's exit was the listener's own

// Seconds of the overlap the held end can take, before and after the cues: what is held, less the 6 s of the new song
// read first, the seek and the time to take the plan (harness/automix, MAPS).
static double longestOverlap(void) {
    double rate = SGAutoMixEngineRate();
    double room = rate > 0 ? (double)SGAutoMixEngineCapacity() / rate / 2 : 0;
    return MAX(0, MIN(kLongestLead, room) - 9);
}

// The chooser's pick in a line, for the log.
static NSString *choiceText(const SGAutoMixChoice *c) {
    return [[NSString stringWithFormat:@"%s, %d bars (%.1f s before the cues, %.1f s after), score %.2f (cue %.2f, key %.2f %s>%s, "
                                       "energy %.2f, tempo %.2f, grid %.2f), tempo gap %.1f%%: %s",
                                      SGAutoMixPresetName(c->preset), c->bars, c->before, c->after, c->score, c->cueScore, c->keyScore,
                                      c->keyA[0] ? c->keyA : "?", c->keyB[0] ? c->keyB : "?", c->energyScore, c->tempoScore,
                                      c->gridScore, c->gap * 100, c->why ?: "no reason"]
           stringByAppendingString:c->hinted ? @" (the DJ's hint leaned it)" : @""];
}

// Where the song is left: its exit by its map (or the listener's, for the song that follows) and the second it is
// skipped out of, past the fade (`*exit` 0 and the song's end when it is loud to its end, has no map yet, or is past
// its exit already). With the next song's map too, the chooser picks the exit, Spotify's way, and how much of this song
// plays past it; without it, enough is kept for Spotify's fallback (its 5 s crossfade, half past the cue).
static double songEnd(SPTPlayerState *state, SPTPlayerTrack *next, double *exit) {
    *exit = 0;
    sg_yourExit = NO;
    sg_chosen = NO;
    sg_exitAfter = 0;
    // Gentle: the song plays to its end, so the next one is not asked for early (the editor's transition, asked for
    // now, still leaves at its exit).
    if (sg_gentle && !sg_preview) return state.duration;
    SGAutoMixSongMap a, b;
    if (!mapFor(state.track, state.duration, &a)) return state.duration;
    double at = SGAutoMixExitTime(&a, kOutro);
    SGAutoMixPair pair = yourPair(state.track, next, NULL);
    double yours = pair.exit;
    if (yours > 0 && yours < state.duration - kOutro - 2) {
        at = yours;
        sg_yourExit = YES;
    }
    double after = kSGAutoMixFallbackSeconds / 2;
    if (pair.volume != SGAutoMixVolumeCut && mapFor(next, 0, &b)) {
        BOOL stretch = SGEnabled(SGKeyAutoMixMatchTempo) && SGAutoMixEngineCanStretch();
        SGAutoMixChoiceInput in = {sg_yourExit ? at : -1, pair.entry >= 0 && pair.entry < b.duration - 10 ? pair.entry : -1,
                                   state.position + 10, transition(), longestOverlap(), -1, stretch,
                                   stretch && SGAutoMixEngineCanGlide(), state.duration - 1.5, kOutro};
        in.hint = hintFor(state.track, next);
        if (SGAutoMixChoose(&a, &b, &in, &sg_choice)) {
            if (!sg_preview && sg_choice.beatmatch && !sg_yourExit) {
                double rate = SGAutoMixEngineRate();
                double pulled = sg_gathering && rate > 0 ? (double)(SGAutoMixEnginePulled() - sg_curFirst) / rate : state.position;
                double held = sg_gathering ? SGAutoMixEngineLeadSeconds() : 0;
                double target = sg_gathering ? sg_leadTarget : kLongestLead;
                double original = sg_choice.exit;
                if (SGAutoMixFitGather(&a, &b, in, pulled, held, target, kRatio, &sg_choice))
                    NOTE(@"moved exit %.2f → %.2f s to gather %d bars at normal read-ahead", original, sg_choice.exit, sg_choice.bars);
            }
            sg_chosen = YES;
            at = sg_choice.exit;
            after = sg_choice.after;
        }
    } else if (pair.volume == SGAutoMixVolumeCut) {
        after = 0;
    }
    // Past the exit: the fade, a bar, or the overlap's second half at up to the glide's pace (16% faster).
    double end = at + SGAutoMixTailPast(after, 4 * 60 / a.tempo, kOutro);
    if (end > state.duration - 1.5 || at < state.position + 10) {
        sg_chosen = NO;
        return state.duration;
    }
    *exit = at;
    sg_exitAfter = after;
    return end;
}

static NSString *givenUpText(SGAutoMixGiveUp why) {
    switch (why) {
        case SGAutoMixGaveUpUnbuffered: return @"gentle mode, and Spotify did not have the songs ready";
        case SGAutoMixGaveUpStarved: return @"Spotify handed over nothing while nothing was held: the sound ran out";
        case SGAutoMixGaveUpShort: return @"Spotify answered the gather short 3 times in 20 s: its buffer kept running dry";
        case SGAutoMixGaveUpReleased: return @"AutoMix was switched off";
        default: return @"no reason";
    }
}

// The engine gave the blend of this transition up (SGAutoMixEngineGivenUp): no plan from here, and no early skip out
// of the song at its map's exit; what is held plays out into the next song, gapless. A skip at the song's end to the
// DJ's pick further on in Spotify's queue (sg_exit 0) stays: it takes no commit, and what is held drains into the pick.
// Said once.
static void gaveUp(void) {
    SGAutoMixGiveUp why = SGAutoMixEngineGivenUp();
    if (why == SGAutoMixKept || sg_gaveUpNoted) return;
    sg_gaveUpNoted = YES;
    SGPlaybackTransition(@"AutoMix dropped the blend");
    if (sg_exit > 0) sg_exitEnd = 0;
    clearMixTime();
    sg_plannedExit = sg_plannedEntry = -1;
    SGAutoMixBadgeHide();
    SGAutoMixEngineStats stats = SGAutoMixEngineReadStats();
    NOTE(@"blend given up (%@): nothing more is read ahead, and the %.1f s held plays out into the next song as it is. "
         "So far: short pulls %llu, slow pulls %llu, starved renders %llu", givenUpText(why), SGAutoMixEngineLeadSeconds(),
         stats.shortPulls, stats.backoffs, stats.starved);
    SGPlaybackNote([NSString stringWithFormat:@"AutoMix gave up a blend (%@): the %.1f s it holds plays out into the next song",
                    givenUpText(why), SGAutoMixEngineLeadSeconds()]);
}

// From the gather on, every half second while it or the lookahead runs: says so as soon as the engine gives up.
static void watchGuard(NSUInteger watch) {
    if (watch != sg_guardWatch) return;
    if (SGAutoMixEngineGivenUp() != SGAutoMixKept) {
        gaveUp();
        return;
    }
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (!sg_gathering && phase != SGAutoMixGathering && phase != SGAutoMixLookahead) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ watchGuard(watch); });
}

static void skipOut(void) {
    id player = SGPlayer();
    if (![player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) {
        NOTE(@"the player takes no skip; the song plays to its end");
        sg_exitEnd = 0;
        return;
    }
    // The song the gather goes into, when Spotify has it further on than next (the DJ's pick): skipped to by name.
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *target = nil;
    NSArray *queue = SGPlayerFuture(state);
    id first = queue.firstObject;
    if (sg_exitNext.length && !([first isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]
                                && [SGURIString(((SPTPlayerTrack *)first).URI) isEqualToString:sg_exitNext])) {
        for (id track in queue) {
            if ([track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] && [SGURIString(((SPTPlayerTrack *)track).URI) isEqualToString:sg_exitNext]) {
                target = track;
                break;
            }
        }
        if (!target) NOTE(@"%@, the song the transition was planned into, is not among Spotify's songs to come; the skip goes to its next", sg_exitNext);
    }
    if (target && ![player respondsToSelector:@selector(skipToNextTrackWithOptions:track:)]) target = nil;
    // Left at its map's exit, the song cannot be played to its end any more: the engine may not give the blend up from
    // here, and when it already has, the song plays on to its end.
    if (sg_exit > 0 && !SGAutoMixEngineCommit()) {
        gaveUp();
        sg_exitEnd = 0;
        return;
    }
    sg_skippedOut = YES;
    SGPlaybackTransition(target ? @"AutoMix requested the DJ pick" : @"AutoMix requested the next track");
    markOwn(&sg_ownSkipUntil);
    NOTE(@"leaving the song at %.1f s (its exit %.1f s and the fade), %.1f s held%@", sg_exitEnd, sg_exit, SGAutoMixEngineLeadSeconds(),
         target ? [NSString stringWithFormat:@"; skipping to %@ past Spotify's next", sg_exitNext] : @"");
    SGPlaybackCause(sg_exit > 0 ? @"AutoMix (leaving the song at its map's exit)" : @"AutoMix (to the DJ's pick, at the song's end)");
    if (target) {
        // The skip goes to the song named, ahead of what Spotify has before it.
        sg_exitNext = SGURIString(target.URI);
        [(id<SPTPlayer>)player skipToNextTrackWithOptions:nil track:target];
    } else {
        [(id<SPTPlayer>)player skipToNextTrackWithOptions:nil];
    }
}

static double gatherRatio(void);

// From the gather: once Spotify has handed over the song to past its exit and the fade, the skip. Looked at every 50 ms
// near it only: further off, again after most of the time the pull could take to get there (it runs at no more than
// 1 + the gather's ratio frames per frame played), at most 5 s on, so a minute and a half of gather is some thirty
// wakes, not 1,800.
// Moved by each watch started: an exit moved earlier starts a new one, and the one asleep on the old timing stops.
static NSUInteger sg_watch;

static void watchExit(NSUInteger generation, NSUInteger watch) {
    if (generation != sg_transition || watch != sg_watch || !sg_gathering || sg_exitEnd <= 0 || sg_skippedOut) return;
    if (SGAutoMixEngineGivenUp() != SGAutoMixKept) {
        gaveUp();
        // Only the skip to the DJ's pick at the song's end is still watched for (gaveUp keeps it).
        if (sg_exitEnd <= 0) return;
    }
    // Gentle came on during the gather: the song plays to its end.
    if (sg_gentle && !sg_preview && sg_exit > 0) {
        NOTE(@"gentle mode: no skip out of the song at %.1f s; it plays to its end", sg_exitEnd);
        sg_exitEnd = 0;
        return;
    }
    double rate = SGAutoMixEngineRate();
    double wait = 0.05;
    if (rate > 0) {
        double left = sg_exitEnd - (double)(SGAutoMixEnginePulled() - sg_curFirst) / rate;
        if (left <= 0) {
            skipOut();
            return;
        }
        wait = MIN(5, MAX(0.05, 0.75 * left / (1 + gatherRatio()) - 0.1));
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ watchExit(generation, watch); });
}

// The old song's end to hold: the transition, the outro and the time the lookahead takes, within half the ring (the
// other half is the new song's lookahead).
static double wantedLead(void) {
    double rate = SGAutoMixEngineRate();
    double room = rate > 0 ? (double)SGAutoMixEngineCapacity() / rate / 2 : 0;
    // A preview leaves the outro room out: its exit is set, so there is no outro to find past it.
    // The overlap's part past the exit is held too (the skip comes after it).
    double want = sg_preview ? transition() + kOutro + kSpare + 2 : transition() + kOutro + kSpare + kOutroRoom;
    return MIN(MIN(want + sg_exitAfter, kLongestLead + sg_exitAfter), room);
}

static double gatherRatio(void) {
    return sg_preview ? kPreviewRatio : kRatio;
}

static void gather(SPTPlayerState *state, SPTPlayerTrack *next, BOOL further, double remaining, double exit, double end) {
    // A gather started late (a seek near the end, a resume) builds what the time left allows.
    double possible = MAX(0, remaining - 1) * gatherRatio() / (1 + gatherRatio());
    double rate = SGAutoMixEngineRate();
    sg_leadTarget = MIN(wantedLead(), possible);
    if (sg_leadTarget < 4) return;
    sg_gathering = YES;
    SGPlaybackTransition(@"AutoMix started reading ahead");
    // Where this song's first frame is in the engine's count: known from the last mix when it was the new song, else
    // read off Spotify's clock now, which is what plays while nothing is held. Read before the lock is taken: the
    // position comes through heard(), which takes it too (the crash of 2026-12-03, 87 s before the end of a song).
    NSString *uri = SGURIString(state.track.URI);
    double position = MAX(0, state.position);
    int64_t pulled = SGAutoMixEnginePulled();
    os_unfair_lock_lock(&sg_mapLock);
    if (sg_nextURI && [uri isEqualToString:sg_nextURI]) {
        sg_curURI = sg_nextURI;
        sg_curFirst = sg_nextFirst;
    } else if (!sg_curURI || ![uri isEqualToString:sg_curURI]) {
        sg_curURI = uri;
        sg_curFirst = pulled - (int64_t)llround(position * rate);
    }
    sg_nextURI = nil;
    os_unfair_lock_unlock(&sg_mapLock);
    SGAutoMixEngineGather(gatherRatio(), sg_leadTarget);
    sg_aMapped = mapFor(state.track, state.duration, &sg_aMap);
    sg_exit = exit;
    sg_skippedOut = NO;
    sg_nextChanged = NO;
    sg_exitNext = SGURIString(next.URI);
    // Played to its end into a song Spotify has further on (the DJ's pick): skipped out of just before its end, to it.
    sg_exitEnd = exit > 0 ? end : further && !sg_preview ? state.duration - kSkipBeforeEnd : 0;
    NOTE(@"gathering %.1f s ahead%@, %.1f s of %@ left; next %@%@; %@", sg_leadTarget, sg_preview ? @" for the editor, at 4x" : @"",
         remaining, uri, sg_exitNext, further ? @" (the DJ's pick, further on in Spotify's queue)" : @"",
         exit > 0 ? [NSString stringWithFormat:@"%@ leaves it at %.1f s of %.1f", sg_yourExit ? @"your transition" : @"its map", exit,
                                                state.duration]
                  : sg_aMapped ? @"its map plays it to its end" : @"no map of it");
    if (exit > 0) NOTE(@"chooser at the gather: %@", sg_chosen ? choiceText(&sg_choice) : @"no map of the next song yet, room kept for Spotify's fallback");
    SGPlaybackNote([NSString stringWithFormat:@"AutoMix reads %.1f s ahead at %.2fx, %.1f s before the song ends%@", sg_leadTarget,
                    1 + gatherRatio(), remaining, sg_gentle ? @" (gentle mode)" : @""]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixGatherTargetChanged object:nil];
    sg_gaveUpNoted = NO;
    NSUInteger guardWatch = ++sg_guardWatch;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ watchGuard(guardWatch); });
    if (sg_exitEnd > 0) {
        NSUInteger generation = sg_transition, watch = ++sg_watch;
        dispatch_async(dispatch_get_main_queue(), ^{ watchExit(generation, watch); });
    }
}

// The song after this one changed while this one's end was gathered: the DJ's pick went in the queue (or a song queued
// by hand, or the mix's songs were refreshed). What is held is this song's either way, so the gather goes on; the exit
// is chosen again for the new song (songEnd) while the skip out of this one is still ahead of what is pulled, and the
// skip goes to the new song. At the boundary the new song's entry is chosen with its own map (beginFromMaps). Before a
// gather schedule() does this on every report.
static void nextChanged(SPTPlayerState *state, NSString *next, NSString *why) {
    NSString *was = sg_exitNext;
    sg_exitNext = next;
    sg_nextChanged = YES;
    NSString *trackID = SGAutoMixTrackID(next);
    if (trackID) SGAutoMixAskStructure(trackID);
    double rate = SGAutoMixEngineRate();
    double pulled = rate > 0 ? (double)(SGAutoMixEnginePulled() - sg_curFirst) / rate : state.duration;
    // songEnd sets the chooser's pick: put back when its exit is not taken.
    SGAutoMixChoice choice = sg_choice;
    BOOL chosen = sg_chosen, yourExit = sg_yourExit;
    double exitAfter = sg_exitAfter;
    NSArray *future = SGPlayerFuture(state);
    SPTPlayerTrack *target = nextSong(future);
    double exit, end = songEnd(state, target, &exit);
    BOOL further = target && target != future.firstObject;
    double exitEnd = exit > 0 ? end : further ? state.duration - kSkipBeforeEnd : 0;
    NSString *outcome;
    if (exitEnd > 0 && exitEnd > pulled + 1) {
        sg_exit = exit;
        sg_exitEnd = exitEnd;
        outcome = exit > 0 ? [NSString stringWithFormat:@"%@ leaves this song at %.1f s now, skipping out at %.1f s; chooser: %@",
                              sg_yourExit ? @"your transition" : @"its map", exit, exitEnd,
                              sg_chosen ? choiceText(&sg_choice) : @"no map of the new song yet"]
                           : @"this song plays to its end and skips to the new one there";
        // A new watch every time: one already asleep on the old exit could wake up to 5 s after an earlier one.
        NSUInteger generation = sg_transition, watch = ++sg_watch;
        dispatch_async(dispatch_get_main_queue(), ^{ watchExit(generation, watch); });
    } else {
        sg_choice = choice;
        sg_chosen = chosen;
        sg_yourExit = yourExit;
        sg_exitAfter = exitAfter;
        outcome = sg_exitEnd > 0 ? [NSString stringWithFormat:@"the exit stays at %.1f s (%@); the skip goes to the new song", sg_exit,
                                   exitEnd > 0 ? @"the new one's is pulled past already" : @"no exit for the new one yet"]
                : further ? @"too late to skip to it; NOT the song Spotify plays next"
                          : @"this song plays to its end into the new one";
    }
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixGatherTargetChanged object:nil];
    NOTE(@"the next song changed during the gather (%@): %@ → %@, %.1f s of this song pulled; %@", why, was ?: @"none", next, pulled, outcome);
}

static void wakeForGather(double seconds) {
    if (!isfinite(seconds) || seconds <= 0) {
        cancelGatherWake();
        return;
    }
    if (sg_gatherWake) {
        // A seek, new queue or revised map can move the deadline. Ordinary position
        // reports usually predict the same instant, so leave the run loop alone.
        if (fabs(sg_gatherWake.fireDate.timeIntervalSinceNow - seconds) > 0.025)
            sg_gatherWake.fireDate = [NSDate dateWithTimeIntervalSinceNow:seconds];
        return;
    }
    sg_gatherWake = [NSTimer timerWithTimeInterval:seconds repeats:NO block:^(NSTimer *timer) {
        if (timer != sg_gatherWake) return;
        sg_gatherWake = nil;
        schedule(SGPlayerState());
    }];
    [NSRunLoop.mainRunLoop addTimer:sg_gatherWake forMode:NSRunLoopCommonModes];
}

static void askForMap(SPTPlayerTrack *track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return;
    NSString *trackID = SGAutoMixTrackID(SGURIString(track.URI));
    if (trackID) SGAutoMixAskStructure(trackID);
}

static void schedule(SPTPlayerState *state) {
    if (sg_gathering || !SGAutoMixEngineOn() || SGAlbumModeActive()) { cancelGatherWake(); return; }
    // A boundary just asked is not in the phase yet: a gather now would be of the new song, before its mix.
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (CFAbsoluteTimeGetCurrent() - sg_boundaryAt < 1 || phase == SGAutoMixLookahead || phase == SGAutoMixMixing) {
        cancelGatherWake();
        return;
    }
    // Resolve the DJ's pick once per report. A later report can reorder the queue,
    // including replacing a track with a different instance of the same URI.
    NSArray *future = SGPlayerFuture(state);
    SPTPlayerTrack *next = nextSong(future);
    askForMap(state.track);
    askForMap(next);
    NSString *why = refusal(state, next);
    if (why) {
        NSString *refused = [NSString stringWithFormat:@"%@ %@", sg_track, why];
        if (![refused isEqualToString:sg_lastRefusal] && state.isPlaying) NOTE(@"no mix out of %@: %@", sg_track, why);
        sg_lastRefusal = refused;
        cancelGatherWake();
        return;
    }
    // The editor's seek: timed once the player reports the second it went to (a report from before it still has the
    // second before, which could be past the exit), for up to 4 s. One that was near it anyway times the same.
    if (sg_preview && !sg_previewLanded
        && (fabs(state.position - sg_previewAt) < 3 || fabs(state.positionAsOfTimestamp - sg_previewAt) < 3)) {
        sg_previewLanded = YES;
    }
    if (sg_preview && !sg_previewLanded) {
        if (CFAbsoluteTimeGetCurrent() - sg_previewAsked > 4) {
            NOTE(@"the player did not seek for the preview; it times as usual");
            sg_preview = NO;
            schedule(state);
            return;
        }
        wakeForGather(0.25);
        return;
    }
    // songEnd first: what it plays past the exit is held too.
    double exit, end = songEnd(state, next, &exit);
    double window = wantedLead() * (1 + gatherRatio()) / gatherRatio();
    double remaining = end - state.position;
    double wait = remaining - window;
    if (wait <= 0.05) {
        cancelGatherWake();
        gather(state, next, next != future.firstObject, remaining, exit, end);
        return;
    }
    wakeForGather(wait);
}

#pragma mark - the plan

// Both songs read on the analysis queue, then the plan made on main from what plays by then.
static void plan(NSUInteger generation) {
    SGPlaybackTransition(@"AutoMix analysing audio");
    double rate = SGAutoMixEngineRate();
    int64_t boundary = SGAutoMixEngineBoundaryIndex(), pulled = SGAutoMixEnginePulled(), old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    int64_t aFrom = MAX(old, boundary - (int64_t)(50 * rate)), bFrom = MAX(boundary, sg_bFrom);
    uint32_t aCount = (uint32_t)MAX(0, boundary - aFrom), bCount = (uint32_t)MAX(0, pulled - bFrom);
    double longest = transition();
    BOOL stretch = SGEnabled(SGKeyAutoMixMatchTempo) && SGAutoMixEngineCanStretch();
    dispatch_async(sg_analysis, ^{
        float *a = malloc(sizeof(float) * MAX(1u, aCount)), *b = malloc(sizeof(float) * MAX(1u, bCount));
        SGAutoMixBeats aBeats = {0}, bBeats = {0};
        BOOL copied = a && b && SGAutoMixEngineCopyMono((uint64_t)aFrom, aCount, a) && SGAutoMixEngineCopyMono((uint64_t)bFrom, bCount, b);
        // The new song is read near the old one's tempo: a double-time reading of the same groove (142 for 71) is
        // then the tempo the old one counts (device, 2026-12-03: 74 and 142, "too far apart").
        BOOL aRead = copied && SGAutoMixAnalyze(a, aCount, rate, 0, &aBeats);
        BOOL bRead = copied && SGAutoMixAnalyze(b, bCount, rate, aRead ? aBeats.bpm : 0, &bBeats);
        uint64_t aTo = (uint64_t)aFrom + (copied ? SGAutoMixSoundEnd(a, aCount, (uint32_t)(0.15 * rate)) : aCount);
        free(a);
        free(b);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != sg_transition || SGAutoMixEnginePhase() != SGAutoMixLookahead || SGAutoMixEngineGivenUp() != SGAutoMixKept) return;
            int64_t nowOld, nowFresh;
            uint64_t nowHost;
            SGAutoMixEngineAudible(&nowOld, &nowFresh, &nowHost);
            SGAutoMixPlanInput input = {(uint64_t)(nowOld + (int64_t)(kAdoption * rate)), (uint64_t)aFrom, aTo, (uint64_t)bFrom, 0,
                                        rate, longest, stretch};
            SGAutoMixPlan made;
            if (!SGAutoMixMakePlan(&input, aRead ? &aBeats : NULL, bRead ? &bBeats : NULL, &made)) {
                NOTE(@"no plan, the old song's end has played; it plays out into the next");
            } else {
                style(&made);
                SGAutoMixEngineSubmitPlan(&made);
                SGAutoMixBadgeArm(sg_oldTrack, sg_freshTrack);
                // Its cue counts from where the new song is read: the seek's landing (the maps' plan fell back to
                // this one), else the song's start. Spotify's fallback names no cue: the new song is at full by the
                // crossfade's end.
                double cue = made.cueSeconds > 0 ? made.cueSeconds : made.skipSeconds + (double)made.introFrames / rate;
                timeMix(&made, nowOld, -1, cue + (bFrom == sg_landing ? sg_seekPoint : 0));
                NOTE(@"%s. Old %.2f BPM (%.2f), new %.2f BPM (%.2f), old song at %.4fx; %d beats of intro, cue %.2f s "
                      "into the new song (%.2f s of it skipped), %@; %.1f s of the old song's end left out; starts in %.2f s; %.1f s of the "
                      "new song read, %.1f s of the old held; pulls put off %llu",
                      made.how, aBeats.bpm, aBeats.confidence, bBeats.bpm, bBeats.confidence, made.aRate, made.introBeats,
                      made.cueSeconds, made.skipSeconds, made.drop ? @"a drop" : @"no drop", made.outroSkipped,
                      ((double)made.aStart - nowOld) / rate, bCount / rate, (double)(boundary - nowOld) / rate,
                      SGAutoMixEngineReadStats().backoffs);
                SGAutoMixEngineStats stats = SGAutoMixEngineReadStats();
                NOTE(@"so far: short pulls %llu, silent renders %llu (%llu of them paused), %.1f s of Spotify's silence dropped; "
                     "sound: %@", stats.shortPulls, stats.silentRenders, stats.heldRenders, stats.droppedFrames / rate, soundText(&made));
            }
        });
    });
}

// Every quarter second from the boundary: plan once the lookahead is in, once the old song's held end is down to what an
// intro of half the Transition length and the outro need, or once Spotify has handed over nothing of the new song for
// 4 s. Spotify supplies a song it is fetching at about 1.25x (device), so a hold of 36 s reads some 20 s of the next.
// Raised once the old song's outro is found (findOutro): the plan has to come before it, with time for an intro.
static double sg_outroDeadline;

// The old song's held end read at the boundary, for where its outro starts: a song Spotify hands over slowly would
// otherwise be read until its outro had begun, and the outro could not be left out (harness/automix, UNDERRUN).
static void findOutro(NSUInteger generation) {
    double rate = SGAutoMixEngineRate();
    int64_t boundary = SGAutoMixEngineBoundaryIndex(), old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    int64_t from = MAX(old, boundary - (int64_t)(50 * rate));
    uint32_t count = (uint32_t)MAX(0, boundary - from);
    double intro = MIN(transition() / 2, 8);
    dispatch_async(sg_analysis, ^{
        float *a = malloc(sizeof(float) * MAX(1u, count));
        SGAutoMixBeats beats;
        double outro = 0;
        if (SGAutoMixEngineCopyMono((uint64_t)from, count, a) && SGAutoMixAnalyze(a, count, rate, 0, &beats)) {
            outro = SGAutoMixOutroStart(&beats, (uint64_t)from);
        }
        free(a);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != sg_transition || outro <= 0) return;
            // Held seconds left when the outro starts, plus an intro's and a margin's worth.
            sg_outroDeadline = ((double)boundary - outro) / rate + intro + 1.5;
            NOTE(@"the old song's outro starts %.1f s before its end; the plan comes by %.1f s held", ((double)boundary - outro) / rate, sg_outroDeadline);
        });
    });
}

static void waitForLookahead(NSUInteger generation, double deadline, double held, int64_t lastPulled, CFAbsoluteTime lastGrowth) {
    if (generation != sg_transition || SGAutoMixEnginePhase() != SGAutoMixLookahead) return;
    if (SGAutoMixEngineGivenUp() != SGAutoMixKept) {
        gaveUp();
        return;
    }
    // Before the outro, but never so soon that the first 6 s of reading the new song are lost: planned at once, the
    // intro came to a single beat (harness/automix).
    deadline = MAX(deadline, MIN(sg_outroDeadline, held - 6));
    double rate = SGAutoMixEngineRate();
    int64_t boundary = SGAutoMixEngineBoundaryIndex(), pulled = SGAutoMixEnginePulled(), old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    double ahead = (pulled - boundary) / rate, left = (boundary - old) / rate;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (pulled != lastPulled) lastGrowth = now;
    // Gentle, the engine stops reading the new song at what Spotify had ready: a second of nothing is all of it.
    double wait = sg_gentle ? 1 : 4;
    BOOL stalled = now - lastGrowth > wait;
    if (ahead >= kAhead - 0.5 || left < deadline || stalled) {
        if (stalled) NOTE(@"Spotify handed over nothing more of the new song for %.0f s, %.1f s of it read", wait, ahead);
        // Gentle: blended only with the new song's start in. Spotify, not ready, also hands over silence it does not mark,
        // which the engine leaves out without counting it short; planned on less, the new song came in over gaps.
        if (sg_gentle && ahead < kGentleRead) {
            NOTE(@"gentle mode: only %.1f s of the new song came; no blend", ahead);
            SGAutoMixEngineGiveUp(SGAutoMixGaveUpUnbuffered);
            gaveUp();
            return;
        }
        plan(generation);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
        waitForLookahead(generation, deadline, held, pulled, lastGrowth);
    });
}

// A boundary request takes effect on the next audio render. Without a seek there is no player callback to wait
// for, so the first poll can still see the gather and the old boundary. Never block playback while waiting.
static void afterBoundary(NSUInteger generation, dispatch_block_t ready) {
    if (generation != sg_transition) return;
    if (SGAutoMixEngineGivenUp() != SGAutoMixKept) {
        gaveUp();
        return;
    }
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (phase == SGAutoMixLookahead) {
        ready();
    } else if (phase == SGAutoMixGathering && CFAbsoluteTimeGetCurrent() - sg_boundaryAt < 1) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{
            afterBoundary(generation, ready);
        });
    } else {
        NOTE(@"no lookahead after the track change (phase %d); no mix", (int)phase);
    }
}

#pragma mark - from the maps

// Both maps pinned to what was read and the plan made from them; the plan from the sound when it does not fit.
static void planFromMaps(NSUInteger generation) {
    SGPlaybackTransition(@"AutoMix aligning beat maps");
    double rate = SGAutoMixEngineRate();
    int64_t boundary = SGAutoMixEngineBoundaryIndex(), pulled = SGAutoMixEnginePulled(), old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    int64_t aFrom = MAX(old, boundary - (int64_t)(50 * rate)), landing = sg_landing;
    uint32_t aCount = (uint32_t)MAX(0, boundary - aFrom), bCount = (uint32_t)MAX(0, pulled - landing);
    SGAutoMixSongMap aMap = sg_aMap, bMap = sg_bMap;
    double exit = sg_exit, entry = sg_entry, aGuess = (double)sg_curFirst, bGuess = landing - sg_seekPoint * rate;
    // The plan's start comes after what plays once the pinning is done, with time for the engine to take it. The chooser's
    // preset and bars (beforehand, the overlap's first half; Spotify's fallback takes its 5 s within the Transition length).
    BOOL chosen = sg_chosen && sg_choice.preset;
    double longest = chosen && sg_choice.beatmatch ? sg_choice.before : transition();
    SGAutoMixPlanInput input = {(uint64_t)(old + (int64_t)((kAdoption + 0.5) * rate)), (uint64_t)aFrom, (uint64_t)boundary,
                                (uint64_t)landing, (uint64_t)pulled, rate, longest,
                                SGEnabled(SGKeyAutoMixMatchTempo) && SGAutoMixEngineCanStretch(),
                                SGEnabled(SGKeyAutoMixMatchTempo) && SGAutoMixEngineCanGlide(), sg_pair.volume == SGAutoMixVolumeCut,
                                chosen ? sg_choice.preset : 0, chosen ? sg_choice.after : 0};
    dispatch_async(sg_analysis, ^{
        float *a = malloc(sizeof(float) * MAX(1u, aCount)), *b = malloc(sizeof(float) * MAX(1u, bCount));
        SGAutoMixPlan made = {0};
        SGAutoMixPinning pinned = {0};
        BOOL copied = a && b && SGAutoMixEngineCopyMono(input.aAnalyzed, aCount, a) && SGAutoMixEngineCopyMono(input.bFrom, bCount, b);
        BOOL planned = copied && SGAutoMixPlanFromMaps(&input, a, &aMap, aGuess, exit, b, &bMap, bGuess, entry, &made, &pinned);
        free(a);
        free(b);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != sg_transition || SGAutoMixEnginePhase() != SGAutoMixLookahead || SGAutoMixEngineGivenUp() != SGAutoMixKept) return;
            if (!planned) {
                NOTE(@"the maps' plan does not fit what is held (%@); the plan comes from the sound", copied ? @"no room" : @"not read");
                plan(generation);
                return;
            }
            // `made` is the block's own copy, so the sound goes on a copy of it.
            SGAutoMixPlan styled = made;
            style(&styled);
            SGAutoMixEngineSubmitPlan(&styled);
            SGAutoMixBadgeArm(sg_oldTrack, sg_freshTrack);
            timeMix(&styled, old, exit, entry);
            // What the player shows follows the pinned maps from now.
            os_unfair_lock_lock(&sg_mapLock);
            sg_curFirst = llround(pinned.aZero);
            if (sg_nextURI) sg_nextFirst = llround(pinned.bZero);
            os_unfair_lock_unlock(&sg_mapLock);
            NOTE(@"%s. Old %.2f BPM, new %.2f BPM, old song at %.4fx; leaves it at %.2f s (%.1f s of it left out), joins the new one "
                 "at %.2f s with %d beats of it before; starts in %.2f s. Pinned: old %+.0f ms by its hits (%.2f), %+.1f ms by its beats; "
                 "new %+.0f ms (%.2f), %+.1f ms; %.1f s of the new song read",
                 made.how, made.bpmA, made.bpmB, made.aRate, exit, made.outroSkipped, entry, made.introBeats,
                 ((double)made.aStart - old) / rate, pinned.aShift, pinned.aScore, pinned.aGrid, pinned.bShift, pinned.bScore,
                 pinned.bGrid, bCount / rate);
            NOTE(@"sound: %@; %.1f s before the cues and %.1f s after", soundText(&styled),
                 (double)styled.introFrames / rate, (double)styled.outroFrames / rate);
        });
    });
}

// Every quarter second from the landing: plan once 6 s of the new song is read past it, when the mix is 2.5 s off, or
// once Spotify has handed over nothing of it for 4 s.
static void waitForMapPlan(NSUInteger generation, int64_t lastPulled, CFAbsoluteTime lastGrowth) {
    if (generation != sg_transition || SGAutoMixEnginePhase() != SGAutoMixLookahead) return;
    if (SGAutoMixEngineGivenUp() != SGAutoMixKept) {
        gaveUp();
        return;
    }
    double rate = SGAutoMixEngineRate();
    int64_t pulled = SGAutoMixEnginePulled(), old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    double read = (double)(pulled - sg_landing) / rate;
    double intro = MIN(sg_entry - sg_seekPoint, transition());
    double mixIn = ((double)sg_curFirst + (sg_exit - intro * 1.1) * rate - old) / rate;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (pulled != lastPulled) lastGrowth = now;
    // Not before 4 s of it is read unless the mix is all but due: planned with 1.2 s read, its pinning had nothing to go
    // on and the beats were left as the map put them, audibly apart (device, 2026-12-08). Late, the plan takes fewer
    // bars of intro.
    if (read >= 6 || (mixIn < 2.5 && read >= 4) || mixIn < 0.75 || now - lastGrowth > 4) {
        if (now - lastGrowth > 4) NOTE(@"Spotify handed over nothing of the new song for 4 s, %.1f s of it read", read);
        planFromMaps(generation);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
        waitForMapPlan(generation, pulled, lastGrowth);
    });
}

// The new song's first frame after the seek is the next one pulled: what the player shows of it counts from there.
static void land(NSUInteger generation, NSString *track, int64_t landing) {
    double rate = SGAutoMixEngineRate();
    sg_landing = landing;
    sg_bFrom = landing;
    SGAutoMixEngineSetLookaheadPaused(false);
    os_unfair_lock_lock(&sg_mapLock);
    sg_nextURI = track;
    sg_nextFirst = landing - (int64_t)llround(sg_seekPoint * rate);
    os_unfair_lock_unlock(&sg_mapLock);
    afterBoundary(generation, ^{
        waitForMapPlan(generation, SGAutoMixEnginePulled(), CFAbsoluteTimeGetCurrent());
    });
}

// Every 50 ms from the seek: once the player puts the new song at the seek, and 150 ms more, the lookahead goes on.
static void waitForLanding(NSUInteger generation, NSString *track, CFAbsoluteTime asked, CFAbsoluteTime seen) {
    if (generation != sg_transition) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (SGAutoMixEnginePhase() != SGAutoMixLookahead) {
        // The render thread takes the boundary at its next render, so the first look (made as the seek goes out) still
        // sees the gather. Quitting there left every mix of 5196e7e unmade: the old end played out and the new song
        // came in at the seek, a hard cut (device, 2026-12-04).
        if (now - asked < 1) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{
                waitForLanding(generation, track, asked, seen);
            });
            return;
        }
        NOTE(@"the engine did not take the boundary in 1 s (phase %d); no mix", (int)SGAutoMixEnginePhase());
        SGAutoMixEngineSetLookaheadPaused(false);
        return;
    }
    SPTPlayerState *state = SGPlayerState();
    if (!seen && [SGURIString(state.track.URI) isEqualToString:track] && fabs(state.position - sg_seekPoint) < 1.5) seen = now;
    if ((seen && now - seen >= 0.15) || now - asked > 2.5) {
        NOTE(@"%@ seeked to %.2f s%@", track, sg_seekPoint, seen ? [NSString stringWithFormat:@" in %.2f s", seen - asked]
                                                                : @"; the player did not say so in 2.5 s, going on");
        land(generation, track, SGAutoMixEnginePulled());
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{
        waitForLanding(generation, track, asked, seen);
    });
}

// At the boundary, with both maps: where the new song is joined, and the seek there.
static void beginFromMaps(NSUInteger generation, NSString *track, int64_t boundary) {
    double rate = SGAutoMixEngineRate();
    int64_t old, fresh;
    uint64_t host;
    SGAutoMixEngineAudible(&old, &fresh, &host);
    // The gather's pick, or the map's exit when the song played to its end.
    double held = sg_exitEnd > 0 ? sg_exitEnd : sg_aMap.duration;
    if (sg_exit <= 0) sg_exit = sg_chosen ? sg_choice.exit : SGAutoMixExitTime(&sg_aMap, kOutro);
    // The listener's own entry for these two, when it leaves a song to join (a pair saved against another recording of
    // the new song could point past its end).
    BOOL yours = sg_pair.entry >= 0 && sg_pair.entry < sg_bMap.duration - 10;
    double untilExit = ((double)sg_curFirst + sg_exit * rate - old) / rate, bar = 4 * 60 / sg_bMap.tempo;
    BOOL stretch = SGEnabled(SGKeyAutoMixMatchTempo) && SGAutoMixEngineCanStretch();
    BOOL glide = stretch && SGAutoMixEngineCanGlide();
    BOOL cut = sg_pair.volume == SGAutoMixVolumeCut;
    // The chooser again, the exit now fixed: the new song's entry and the preset, with as much of the new song before
    // its cue as the Transition length and the time to the exit leave (6 s of it read first), and of the old one past its
    // exit as was held.
    SGAutoMixChoiceInput in = {sg_exit, yours ? sg_pair.entry : -1, 0, transition(), longestOverlap(),
                               MAX(0, (held - sg_exit - 1) / 1.17), stretch, glide};
    in.hint = hintFor(sg_oldTrack, sg_freshTrack);
    sg_chosen = !cut && SGAutoMixChooseHeld(&sg_aMap, &sg_bMap, in, untilExit, !sg_gentle, &sg_choice);
    sg_entry = sg_chosen ? sg_choice.entry : yours ? sg_pair.entry : SGAutoMixEntryTime(&sg_bMap);
    // The seek: a bar before the cue for a cut, the chosen bars for a beat-match, and Spotify's fallback's first half.
    double intro = cut ? bar
                 : sg_chosen ? (sg_choice.beatmatch ? sg_choice.before : MAX(sg_choice.before, 3))
                 : SGAutoMixMapsBeatMatch(&sg_aMap, &sg_bMap, stretch, glide) ? MIN(transition(), untilExit - 6) : MAX(bar, 3);
    sg_seekPoint = SGAutoMixEntrySeek(&sg_bMap, sg_entry, MAX(intro, bar));
    NOTE(@"maps: the old song's exit %.2f s (%.1f s off), the new song's entry %.2f s%@%@; %@", sg_exit, untilExit, sg_entry,
         yours ? @" (yours)" : @"",
         SGAutoMixEntryIsDrop(&sg_bMap, sg_entry) ? @" (a drop)" : @"",
         sg_seekPoint > 0 ? [NSString stringWithFormat:@"seeking it to %.2f s", sg_seekPoint] : @"it plays from its start");
    NOTE(@"chooser: %@", cut ? @"your transition is a cut" : sg_chosen ? choiceText(&sg_choice) : @"nothing fits; the plan picks");
    id player = SGPlayer();
    if (sg_seekPoint <= 0 || ![player respondsToSelector:@selector(seekTo:)]) {
        sg_seekPoint = 0;
        land(generation, track, boundary);
        return;
    }
    // Seeked, the new song cannot start from its beginning any more: the engine may not give the blend up from here.
    if (!SGAutoMixEngineCommit()) {
        gaveUp();
        return;
    }
    SGAutoMixEngineSetLookaheadPaused(true);
    markOwn(&sg_ownSeekUntil);
    SGPlaybackCause(@"AutoMix (the new song to where the blend joins it)");
    [(id<SPTPlayer>)player seekTo:sg_seekPoint];
    waitForLanding(generation, track, CFAbsoluteTimeGetCurrent(), 0);
}

#pragma mark - the network

// Main thread, once Core's path monitor is started (SGAutoMixEngineStart): gentle mode from the path and the switch.
static BOOL sg_watchingNetwork;

static void networkChanged(void) {
    if (!sg_watchingNetwork) return;
    SGNetworkPath path = SGOptionalWorkPath();
    BOOL poor = path.known && (!path.satisfied || path.constrained || path.expensive);
    BOOL gentle = poor && SGAutoMixEngineOn();
    SGAutoMixEngineSetGentle(gentle);
    if (gentle == sg_gentle) return;
    sg_gentle = gentle;
    NSString *network = !path.known ? @"not known yet" : !path.satisfied ? @"none" : path.constrained ? @"Low Data Mode"
                      : path.expensive ? @"cellular or a hotspot" : @"unmetered";
    if (gentle) NOTE(@"gentle mode on (network: %@): nothing is read ahead past what Spotify has ready, the next song is read at "
                     "%.2fx, no song is left early or seeked into, and a transition whose songs are not ready plays as it is",
                     network, 1 + kRatio);
    else NOTE(@"gentle mode off (%@)", SGAutoMixEngineOn() ? [NSString stringWithFormat:@"network: %@", network] : @"AutoMix is off");
    SGPlaybackNote([NSString stringWithFormat:@"AutoMix gentle mode %@ (%@)", gentle ? @"on" : @"off",
                    SGAutoMixEngineOn() ? [@"network: " stringByAppendingString:network] : @"AutoMix is off"]);
}

#pragma mark - the player

@interface SGAutoMixDriver : NSObject <SGPlayerStateObserver>
@end

@implementation SGAutoMixDriver

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!SGAutoMixEngineOn() || SGAlbumModeActive()) {
        // Off, what was held when it was switched off plays out (release), and waits while Spotify is paused.
        SGAutoMixEngineSetHold(state.isPaused);
        SGAutoMixPhase phase = SGAutoMixEnginePhase();
        if (sg_gathering || (phase != SGAutoMixIdle && SGAutoMixEngineGivenUp() == SGAutoMixKept)) release(@"switched off");
        NSString *track = SGURIString(state.track.URI);
        if (track && ![track isEqualToString:sg_track]) {
            double left = sg_last ? sg_last.duration - sg_last.position : -1;
            if (phase != SGAutoMixIdle && left > -2 && left < SGAutoMixEngineLeadSeconds() + 4) {
                // Spotify moved on at the song's end while its held end still plays: the new song counts from there.
                int64_t boundary = SGAutoMixEnginePulled() - (int64_t)llround(MAX(0, state.position) * SGAutoMixEngineRate());
                os_unfair_lock_lock(&sg_mapLock);
                sg_nextURI = track;
                sg_nextFirst = boundary;
                os_unfair_lock_unlock(&sg_mapLock);
            } else if (phase != SGAutoMixIdle) {
                // Another song picked, or another context: what is held is not what comes next.
                letGo([NSString stringWithFormat:@"%@ came with %.1f s of the last song left", track, left]);
            }
            sg_track = track;
        }
        // All played: what the player shows is Spotify's own clock again.
        if (phase == SGAutoMixIdle && (sg_curURI || sg_nextURI)) forget();
        sg_last = state;
        return;
    }
    SGAutoMixEngineSetHold(state.isPaused);
    static BOOL wasPaused, wasLoading;
    if ((state.isPaused != wasPaused || state.isLoading != wasLoading) && SGAutoMixEnginePhase() != SGAutoMixIdle) {
        NOTE(@"Spotify %@%@ with %.1f s held (short pulls so far %llu)", state.isPaused ? @"paused" : @"playing",
             state.isLoading ? @", loading" : @"", SGAutoMixEngineLeadSeconds(), SGAutoMixEngineReadStats().shortPulls);
    }
    wasPaused = state.isPaused;
    wasLoading = state.isLoading;
    NSString *track = SGURIString(state.track.URI);
    if (track && ![track isEqualToString:sg_track]) {
        // How much of the song before was left by the clock that plays: about the lead at a natural end, since the
        // player reports the next song as its first frames are pulled while the old end is still held.
        double left = sg_last ? sg_last.duration - sg_last.position : -1;
        BOOL ours = sg_skippedOut && [track isEqualToString:sg_exitNext];
        BOOL natural = sg_gathering && (ours || (left > -2 && left < sg_leadTarget + 4));
        if (natural && SGAutoMixEngineGivenUp() != SGAutoMixKept) {
            // The blend was given up: what is held plays out into this song, gapless, and the player shows it from
            // where it is heard. No lookahead, no plan.
            gaveUp();
            double rate = SGAutoMixEngineRate();
            int64_t boundary = SGAutoMixEnginePulled() - (int64_t)llround(MAX(0, state.position) * rate);
            os_unfair_lock_lock(&sg_mapLock);
            sg_nextURI = track;
            sg_nextFirst = boundary;
            os_unfair_lock_unlock(&sg_mapLock);
            sg_gathering = NO;
            sg_skippedOut = NO;
            sg_transition++;
            NOTE(@"%@ follows with %.2f s of the last song left; no blend, the %.1f s held plays out into it", track, left,
                 SGAutoMixEngineLeadSeconds());
        } else if (natural) {
            SGPlaybackTransition(@"AutoMix received the next track");
            double rate = SGAutoMixEngineRate();
            double into = MAX(0, state.position);
            // Spotify's own clock here: the hook answers from the engine only for songs it knows, and this one it
            // learns now.
            int64_t boundary = SGAutoMixEnginePulled() - (int64_t)llround(into * rate);
            // Gentle: the new song is read at the gather's pace, which Spotify keeps up with, and not 4x.
            BOOL gentle = sg_gentle;
            SGAutoMixEngineBoundary(boundary, gentle ? kRatio : kAheadRatio, kAhead);
            sg_boundaryAt = CFAbsoluteTimeGetCurrent();
            sg_oldTrack = sg_last.track;
            sg_freshTrack = state.track;
            sg_pair = yourPair(sg_oldTrack, sg_freshTrack, &sg_preserveTransition);
            sg_preserveTransition |= sg_preview;
            sg_preview = NO;
            // Gentle: the new song is not seeked into (the seek is a fetch Spotify may not have ready); the plan comes
            // from the sound.
            BOOL mapped = !gentle && sg_aMapped && mapFor(state.track, state.duration, &sg_bMap);
            sg_skippedOut = NO;
            sg_bFrom = boundary;
            // With the maps the new song's place in the count is set once it is seeked (land).
            os_unfair_lock_lock(&sg_mapLock);
            sg_nextURI = mapped ? nil : track;
            sg_nextFirst = boundary;
            os_unfair_lock_unlock(&sg_mapLock);
            sg_gathering = NO;
            SGAutoMixEngineStats stats = SGAutoMixEngineReadStats();
            NOTE(@"%@ follows %@with %.2f s of the last song left; %.1f s of it held. So far: short pulls %llu, silent renders %llu, "
                 "%.1f s of Spotify's silence dropped", track, ours ? @"(skipped to) " : @"", left, SGAutoMixEngineLeadSeconds(),
                 stats.shortPulls, stats.silentRenders, stats.droppedFrames / rate);
            if (sg_exitNext.length && ![track isEqualToString:sg_exitNext])
                NOTE(@"NOT the song the transition was planned into (%@): Spotify played its own next", sg_exitNext);
            if (gentle) NOTE(@"gentle mode: the new song is read at %.2fx%@", 1 + kRatio, sg_aMapped ? @", not seeked into" : @"");
            NSUInteger generation = ++sg_transition;
            if (mapped) {
                beginFromMaps(generation, track, boundary);
                sg_track = track;
                sg_last = state;
                return;
            }
            CFAbsoluteTime since = CFAbsoluteTimeGetCurrent();
            int64_t pulled = SGAutoMixEnginePulled();
            // The deadline: what an intro of half the Transition length and the outro need, but never more than 60% of
            // what is held, so a short hold (a seek near the end) still reads some of the new song first.
            double held = SGAutoMixEngineLeadSeconds();
            sg_outroDeadline = 0;
            double deadline = MIN(kOutro + kDeadline + transition() / 2, MAX(kOutro + kDeadline, held * 0.6));
            afterBoundary(generation, ^{
                findOutro(generation);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 4), dispatch_get_main_queue(), ^{
                    waitForLookahead(generation, deadline, held, pulled, since);
                });
            });
        } else if (sg_gathering || SGAutoMixEnginePhase() != SGAutoMixIdle) {
            letGo([NSString stringWithFormat:@"%@ came with %.1f s of the last song left%@", track, left,
                   sg_gathering && sg_exitNext.length && ![track isEqualToString:sg_exitNext]
                       ? [NSString stringWithFormat:@", the transition was planned into %@", sg_exitNext] : @""]);
        }
        sg_track = track;
    }
    sg_last = state;
    if (sg_gathering && !sg_skippedOut && !sg_preview &&
        SGConfirmedAlbumTransition(state.track, nextSong(SGPlayerFuture(state)))) {
        release(@"consecutive album tracks");
        return;
    }
    // The song after this one changed during the gather (the DJ's pick went in): its exit and skip are made again.
    // Only for the DJ's pick: a song queued by hand, a shuffle or a mix's refresh leaves the gather as it was before the
    // DJ, so AutoMix with the DJ off behaves as it always has.
    if (sg_gathering && !sg_skippedOut && !sg_preview && SGAutoMixEngineGivenUp() == SGAutoMixKept) {
        NSString *wanted = SGMixDJWantedNext();
        NSString *next = wanted.length ? SGURIString(SGAutoMixNextIn(SGPlayerFuture(state), wanted).URI) : nil;
        if (next.length && wanted.length && [next isEqualToString:wanted] && ![next isEqualToString:sg_exitNext ?: @""])
            nextChanged(state, next, @"the DJ's pick");
    }
    schedule(state);
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
}

@end

// Each changes where Spotify plays, so the end held is not what comes next. They run where Spotify's commands do.
%hook SPTEsperantoPlayer
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator {
    if (!SGPlayerSeeksThroughIngested() && !isOwn(&sg_ownSeekUntil)) dispatch_async(dispatch_get_main_queue(), ^{ letGo(@"seek"); });
    return %orig;
}
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator ingestedTimestampPositionMs:(double)ingested {
    if (!isOwn(&sg_ownSeekUntil)) dispatch_async(dispatch_get_main_queue(), ^{ letGo(@"seek"); });
    return %orig;
}
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    if (!isOwn(&sg_ownSkipUntil)) dispatch_async(dispatch_get_main_queue(), ^{ letGo(@"skip"); });
    return %orig;
}
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    dispatch_async(dispatch_get_main_queue(), ^{ letGo(@"skip back"); });
    return %orig;
}
- (id)stop {
    dispatch_async(dispatch_get_main_queue(), ^{ letGo(@"stop"); });
    return %orig;
}
%end

// Under Shared/Player's lock, on Spotify's audio thread or its queue: only the format is set here.
static void outputNow(AudioUnit output, BOOL force) {
    AudioStreamBasicDescription format = {0};
    BOOL known = output && SGPlayerMusicClientFormat(&format);
    BOOL takes = known && format.mFormatID == kAudioFormatLinearPCM && format.mChannelsPerFrame == 2
                 && format.mBitsPerChannel == 32 && (format.mFormatFlags & kAudioFormatFlagIsFloat)
                 && (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) && format.mSampleRate > 0;
    // Spotify announces the same output again around a skip or a seek (device, 2026-12-04: one right after every seek of
    // the new song). Taken as new, it sent the engine to pass and dropped the old song's end with every mix in it: the
    // new song cut in at the seek. Only a new output or format starts over.
    static AudioUnit lastOutput;
    static double lastRate = -1;
    static BOOL lastTakes;
    if (!force && output == lastOutput && format.mSampleRate == lastRate && takes == lastTakes) return;
    lastOutput = output;
    lastRate = format.mSampleRate;
    lastTakes = takes;
    SGAutoMixEngineSetFormat(format.mSampleRate, takes);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (takes) SGAutoMixEngineMakeStretch(format.mSampleRate);
        if (sg_gathering) SGPlaybackTransition(@"Read-ahead reset by an audio output change");
        sg_gathering = NO;
        sg_skippedOut = NO;
        sg_exit = sg_exitEnd = 0;
        sg_preview = NO;
        clearMixTime();
        cancelGatherWake();
        sg_transition++;
        forget();
        NOTE(@"music output %p, %.0f Hz, %u channels: %@%@", output, format.mSampleRate, (unsigned)format.mChannelsPerFrame,
              takes ? @"taken" : @"passed as it is", takes && !SGAutoMixEngineCanStretch() ? @", no time-stretch unit" : @"");
        schedule(SGPlayerState());
    });
}

static void musicOutputChanged(AudioUnit output) {
    outputNow(output, NO);
}

// Main thread. Allocates the ring the first time the engine is wanted, and from then on observes the player. The
// stage and the output watcher are in from launch (below), passing the sound as it is until then.
void SGAutoMixEngineStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!SGAutoMixEngineSetUp()) {
            NOTE(@"could not allocate its ring");
            return;
        }
        sg_analysis = dispatch_queue_create("spotifyglass.automix", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
        static SGAutoMixDriver *driver;
        driver = [SGAutoMixDriver new];
        SGAddPlayerStateObserver(driver);
        // An output Spotify wired before now was never announced to the watcher: its format is read here.
        AudioUnit output = SGPlayerMusicOutput();
        if (output) outputNow(output, YES);
        NOTE(@"in");
        // Core's path monitor, started off the main thread (once for the app: lyrics and artwork read it too).
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            SGOptionalWorkPath();
            dispatch_async(dispatch_get_main_queue(), ^{
                sg_watchingNetwork = YES;
                // Posted from the path monitor's queue: never queue:mainQueue (AGENTS.md), so it hops to main itself.
                [NSNotificationCenter.defaultCenter addObserverForName:SGOptionalWorkPathChanged object:nil queue:nil
                                                            usingBlock:^(NSNotification *note) {
                    dispatch_async(dispatch_get_main_queue(), ^{ networkChanged(); });
                }];
                networkChanged();
            });
        });
    });
}

// A map came: the gather is timed again, from the song's exit now.
void SGAutoMixMapsArrived(void) {
    if (!SGAutoMixEngineOn() || SGAlbumModeActive()) return;
    if (!sg_gathering) schedule(SGPlayerState());
    // The song after this one changed during the gather and had no map then: its exit is chosen again with it.
    else if (sg_nextChanged && !sg_chosen && !sg_skippedOut && !sg_preview && sg_exitNext.length
             && SGAutoMixEngineGivenUp() == SGAutoMixKept)
        nextChanged(SGPlayerState(), sg_exitNext, @"a map came");
}

NSNotificationName const SGAutoMixGatherTargetChanged = @"SGAutoMixGatherTargetChanged";

double SGAutoMixGatherStart(NSString *uri, double duration) {
    if (!sg_gathering || sg_preview || ![uri isEqualToString:sg_exitNext] || !(duration > 0)) return -1;
    if (sg_exit > 0) return MAX(0, sg_exit - (sg_chosen ? sg_choice.before : transition() * 0.5));
    // Unmapped songs run to their end. Reserve the configured overlap until the
    // engine has both tracks and can give the voice the actual start.
    return MAX(0, duration - transition());
}

NSString *SGAutoMixGatheringInto(void) {
    return sg_gathering ? sg_exitNext : nil;
}

BOOL SGAutoMixUpcoming(NSDate **start, NSDate **end, NSString **title) {
    if (sg_mixEnd <= CFAbsoluteTimeGetCurrent() || !sg_freshTrack || SGAutoMixEnginePhase() == SGAutoMixIdle) return NO;
    *start = [NSDate dateWithTimeIntervalSinceReferenceDate:sg_mixStart];
    *end = [NSDate dateWithTimeIntervalSinceReferenceDate:sg_mixEnd];
    id name = [sg_freshTrack respondsToSelector:@selector(trackTitle)] ? sg_freshTrack.trackTitle : nil;
    *title = [name isKindOfClass:NSString.class] ? name : @"";
    return YES;
}

BOOL SGAutoMixPlannedBlend(NSString **from, double *exit, double *entry, double *before, double *after) {
    if (sg_mixEnd <= CFAbsoluteTimeGetCurrent() || !sg_freshTrack || SGAutoMixEnginePhase() == SGAutoMixIdle) return NO;
    *from = SGURIString(sg_oldTrack.URI);
    *exit = sg_plannedExit;
    *entry = sg_plannedEntry;
    *before = sg_plannedBefore;
    *after = sg_plannedAfter;
    return YES;
}

void SGAutoMixHeard(NSString *oldURI, NSString *freshURI, double *old, double *fresh) {
    *old = *fresh = -1;
    double rate = SGAutoMixEngineRate();
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (rate > 0 && (phase == SGAutoMixLookahead || phase == SGAutoMixMixing) && [SGURIString(sg_oldTrack.URI) isEqualToString:oldURI]
        && [SGURIString(sg_freshTrack.URI) isEqualToString:freshURI]) {
        int64_t a, b;
        uint64_t host;
        SGAutoMixEngineAudible(&a, &b, &host);
        os_unfair_lock_lock(&sg_mapLock);
        int64_t aFirst = sg_curFirst, bFirst = sg_nextFirst;
        BOOL bKnown = sg_nextURI && [sg_nextURI isEqualToString:freshURI];
        os_unfair_lock_unlock(&sg_mapLock);
        *old = fmax(0, (double)(a - aFirst) / rate);
        if (phase == SGAutoMixMixing && bKnown) *fresh = fmax(0, (double)(b - bFirst) / rate);
        return;
    }
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    // The hooked position: what is heard.
    double position = state.position;
    if ([uri isEqualToString:oldURI]) *old = position;
    else if ([uri isEqualToString:freshURI]) *fresh = position;
}

NSString *SGAutoMixPlayTransition(void) {
    SPTPlayerState *state = SGPlayerState();
    id player = SGPlayer();
    if (!SGAutoMixEngineOn()) return @"AutoMix is off. Turn it on to hear the transition.";
    if (SGAlbumModeActive()) return SGL(@"settings.albummode.paused", @"Turn off Album Mode to preview this transition.");
    if (![player respondsToSelector:@selector(seekTo:)]) return @"Spotify can't jump to that spot, so this can't play here.";
    if (!SGAutoMixEngineIsSetUp() || SGAutoMixEngineRate() <= 0) return @"AutoMix can't blend on this audio output.";
    if (fabs(SGPlayerSpeed() - 1) > 0.001) return @"Set the speed to 1x to hear it.";
    if (state.options.repeatingTrack) return @"Turn off repeat for this song to hear it.";
    SPTPlayerTrack *next = SGAutoMixNextIn(SGPlayerFuture(state), nil);
    if (!isSong(state.track) || !isSong(next)) return @"This needs a song playing and another one after it.";
    SGAutoMixSongMap a, b;
    if (!mapFor(state.track, state.duration, &a) || !mapFor(next, 0, &b)) return @"Still reading the songs. Try again in a moment.";
    letGo(@"the editor plays the transition");
    sg_preview = YES;
    // The exit the gather will take (songEnd: the listener's, else the chooser's); with what plays past it or too near,
    // the listener's or the map's as before.
    double exit, end = songEnd(state, next, &exit);
    if (exit <= 0) {
        exit = yourPair(state.track, next, NULL).exit;
        if (!(exit > 0) || exit >= state.duration - kOutro - 2) exit = SGAutoMixExitTime(&a, kOutro);
        end = exit + MAX(kOutro, 4 * 60 / a.tempo) + 1;
    }
    // Where the gather has to start for the quick one to hold the lead by the exit's skip (songEnd), with 6 s over: if
    // Spotify hands the song over slower than 4x, the lead still comes near it (harness/automix, PREVIEW with A_SUPPLY:
    // at 2x without the margin the intro came to 8 beats of 16).
    double window = wantedLead() * (1 + kPreviewRatio) / kPreviewRatio;
    sg_previewAt = MAX(0, end - window - 6);
    sg_previewAsked = CFAbsoluteTimeGetCurrent();
    sg_previewLanded = NO;
    NOTE(@"the editor plays the transition: from %.1f s, its exit %.1f s", sg_previewAt, exit);
    markOwn(&sg_ownSeekUntil);
    SGPlaybackCause(@"AutoMix (the editor plays a transition)");
    [(id<SPTPlayer>)player seekTo:sg_previewAt];
    if (state.isPaused && [player respondsToSelector:@selector(resume:)]) {
        SGPlaybackCause(@"AutoMix (the editor plays a transition)");
        [(id<SPTPlayer>)player resume:nil];
    }
    return nil;
}

void SGAutoMixStopTransition(void) {
    // A gather under way goes on into its transition: a let-go would jump what plays ahead by what is held.
    if (!sg_preview || sg_gathering) return;
    sg_preview = NO;
    schedule(SGPlayerState());
}

void SGAutoMixEngineSettingsChanged(void) {
    if (SGAutoMixEngineOn()) SGAutoMixEngineStart();
    networkChanged();
    if (!SGAutoMixEngineOn() || SGAlbumModeActive()) release(@"switched off");
    else if (sg_gathering && !sg_skippedOut && !sg_preview &&
             SGConfirmedAlbumTransition(SGPlayerState().track, nextSong(SGPlayerFuture(SGPlayerState()))))
        release(@"consecutive album tracks");
    else schedule(SGPlayerState());
}

%ctor {
    mach_timebase_info_data_t timebase;
    mach_timebase_info(&timebase);
    sg_secondsPerTick = (double)timebase.numer / timebase.denom / 1e9;
    %init;
    SGRequireClasses(@[@"SPTEsperantoPlayer", @"SPTPlayerState"]);
    // In at every launch, since Spotify wires its output early: both pass the sound as it is until the engine is set
    // up, which is at launch while AutoMix is on and otherwise as it is turned on.
    SGPlayerSetMixStage(SGAutoMixEngineStage);
    if (!SGPlayerWatchMusicOutput(musicOutputChanged)) NOTE(@"Spotify's output cannot be watched");
    if (SGAutoMixEngineOn()) dispatch_async(dispatch_get_main_queue(), ^{ SGAutoMixEngineStart(); });
}
