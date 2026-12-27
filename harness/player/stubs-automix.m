// What the automix scenario stands in for: AutoMix's facts (Shared/AutoMix/SGTransitionFacts.m, whose own harness is
// harness/automix), Spotify's three playback settings behind AutoMix.x, and PlayerState.x's upcoming tracks. The
// facts are made by the scenario and posted the way the real cache posts them, on main, only when they change.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGTransitionFactsInternal.h"
#import "Shared/MixDJ/MixDJ.h"
#import "Shared/MixDJ/MixDJTransitions.h"
#import "Shared/MixDJ/MixDJVibes.h"
#import "Shared/MixDJ/MixDJVoice.h"
#import "Shared/Player/PlayerState.h"
#import "Core/SGPrefs.h"

static void (^sg_enqueueReport)(dispatch_block_t);
void SGRHarnessDeferReports(void (^enqueue)(dispatch_block_t)) { sg_enqueueReport = enqueue; }
static void enqueueReport(dispatch_queue_t queue, dispatch_block_t apply) {
    if (sg_enqueueReport) sg_enqueueReport(apply);
    else dispatch_async(queue, apply);
}
#define dispatch_async enqueueReport
#define SG_PLAYER_REPORT_FIXTURE
#import "Shared/Player/PlayerState.x"
#undef dispatch_async
extern void SGRHarnessReport(SPTPlayerState *state);
static void publish(SPTPlayerState *state) { SGRHarnessReport(state); }
void SGRHarnessSourceReport(id player, id state, BOOL platform) { report(player, state, platform); }

@implementation SGTransitionFacts
+ (instancetype)sgr_harnessFrom:(NSString *)fromURI to:(NSString *)toURI kind:(SGTransitionKind)kind known:(BOOL)known
                       outStart:(double)outStart outEnd:(double)outEnd inStart:(double)inStart inEnd:(double)inEnd {
    SGTransitionFacts *facts = [super new];
    facts->_fromURI = [fromURI copy];
    facts->_toURI = [toURI copy];
    facts->_kind = kind;
    facts->_timesKnown = known;
    facts->_outStart = outStart;
    facts->_outEnd = outEnd;
    facts->_inStart = inStart;
    facts->_inEnd = inEnd;
    return facts;
}
@end

NSNotificationName const SGAutoMixTransitionDidChangeNotification = @"SGAutoMixTransitionDidChangeNotification";
static SGTransitionFacts *sg_harnessFacts;
SGTransitionFacts *SGAutoMixCurrentTransition(void) { return sg_harnessFacts; }
// The scenario publishes each new pair synchronously. A seek rereads that same snapshot until the next publication.
void SGAutoMixRefreshTransition(void) { HARNESS_CHECK(NSThread.isMainThread); }
void SGRHarnessSetTransition(SGTransitionFacts *facts) {
    if (facts == sg_harnessFacts) return;
    sg_harnessFacts = facts;
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixTransitionDidChangeNotification object:nil];
}

// Spotify's settings as its Playback page would leave them, posted the way AutoMix.x's setter hooks post them, on main
// after the write; the page's writes are counted.
NSNotificationName const SGTransitionSettingsDidChangeNotification = @"SGTransitionSettingsDidChangeNotification";
static SGTransitionSettings sg_settings = {NO, YES, 5000};
static NSUInteger sg_settingWrites;
NSUInteger SGRHarnessSettingWrites(void) { return sg_settingWrites; }
void SGRHarnessSetSpotifySettings(SGTransitionSettings settings) {
    sg_settings = settings;
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGTransitionSettingsDidChangeNotification object:nil];
    });
}
BOOL SGTransitionSettingsRead(SGTransitionSettings *settings) {
    *settings = sg_settings;
    return YES;
}
void SGAutoMixApply(BOOL on) { sg_settingWrites++; }
void SGAutoMixEngineSettingsChanged(void) { sg_settingWrites++; }
NSString *SGAutoMixLog(void) { return @""; }
BOOL SGAutoMixAccountAllows(void) { return YES; }

// The ordinary footer uses the real DJ badge and visibility preference. Its separate Mix DJ service is idle.
// Spotify's AI DJ player and AutoMix's transition scenarios still exercise their own production controls.
NSNotificationName const SGMixDJChangedNotification = @"fixture.mixDJ";
NSNotificationName const SGMixDJSpeakingNotification = @"fixture.mixDJ.speaking";
BOOL SGMixDJPlansTransitions(void) { return NO; }
BOOL SGMixDJOn(void) { return NO; }
BOOL SGMixDJSpeaking(void) { return NO; }
BOOL SGMixDJCanMixItUp(void) { return NO; }
BOOL SGMixDJCanSteer(void) { return NO; }
BOOL SGMixDJFollowsPlaylist(void) { return NO; }
NSString *SGMixDJPersonaName(void) { return @"DJ"; }
NSString *SGMixDJVibeName(void) { return nil; }
NSString *SGMixDJVibeURI(void) { return nil; }
NSString *SGMixDJPlayingArtist(void) { return nil; }
NSString *SGMixDJUndoableBan(void) { return nil; }
NSArray<NSDictionary *> *SGMixDJKnownMixes(void) { return @[]; }
NSArray<NSDictionary *> *SGMixDJMadeVibes(void) { return @[]; }
NSArray<NSDictionary *> *SGMixDJSteeringList(void) { return @[]; }

void SGMixDJSetOn(BOOL on) { HARNESS_FAIL(@"unexpected Mix DJ switch"); }
void SGMixDJShowSheet(void) { HARNESS_FAIL(@"unexpected Mix DJ sheet"); }
void SGMixDJSetVibe(NSString *uri, NSString *name) { HARNESS_FAIL(@"unexpected Mix DJ vibe change"); }
void SGMixDJFollowPlaylist(void) { HARNESS_FAIL(@"unexpected Mix DJ playlist change"); }
NSString *SGMixDJMixItUp(void) { HARNESS_FAIL(@"unexpected Mix DJ shuffle"); }
BOOL SGMixDJSteerTo(SGMixDJSteer steer) { HARNESS_FAIL(@"unexpected Mix DJ steering"); }
void SGMixDJUndoBan(void) { HARNESS_FAIL(@"unexpected Mix DJ undo"); }

NSArray<SPTPlayerTrack *> *SGPlayerUpcomingTracks(SPTPlayerState *state, NSUInteger limit) {
    NSMutableArray<SPTPlayerTrack *> *tracks = [NSMutableArray array];
    for (id item in state.future) {
        if (tracks.count == limit) break;
        if ([item isKindOfClass:SPTPlayerTrack.class]) [tracks addObject:item];
    }
    return tracks;
}
