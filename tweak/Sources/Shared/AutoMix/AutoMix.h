// AutoMix (Mod Settings > AutoMix), under either look: the mod's own engine mixes each song into the next like a DJ
// (and Apple Music's AutoMix): beat-matched, the next song's cue on the old song's bar, the bass swapped on the drop.
// On this iPhone, with nothing from Spotify's Automix or its servers (SGAutoMixEngine.h).
//
// While the switch is on, Spotify's own Automix and Crossfade are kept off, so Spotify plays the songs one after the
// other and the blend is the engine's alone. Turning the switch off puts Spotify's three settings back as they were
// when it was turned on. Every write goes through Spotify's preferences object, so Settings > Playback reads the same
// values.
//
//     AutoMix.x           the switch's writes to Spotify's settings, through Shared/SpotifyPrefs; the probe, one log
//                         line per track change while the switch is on
//     AutoMixEngine.x     when to gather, where the next song starts, the plan, and the player's position
//     SGAutoMixEngine.m   the two decks, on the render thread
//     SGAutoMixAnalysis.m tempo, beats, bars and bass of a song's sound
//     SGAutoMixPlan.m     where the next song's cue is and how the two line up
//     SGAutoMixStructure.m Spotify's own analysis of each song (sections, bars, beats), for mixes mid-song to mid-song
//     AutoMixSettings.m   its page
//     SGTransitionFacts   cached, read-only facts about the playing -> next transition
#import <UIKit/UIKit.h>
#import "SGTransitionFacts.h"

#define SGKeyAutoMix @"spotifyglass.automix"
// Spotify's [automix, crossfade, crossfade time] from before the switch went on; set only while it is on.
#define SGKeyAutoMixSaved @"spotifyglass.automix.saved"
// The Transition length: how much of the next song comes in before its cue, at most, in whole seconds (SGInt).
#define SGKeyAutoMixBlendSeconds @"spotifyglass.automix.blendSeconds"
// Match tempo, on until switched off: the old song is time-stretched to the new one's tempo so their bars line up.
#define SGKeyAutoMixMatchTempo @"spotifyglass.automix.matchTempo"
static const NSInteger kSGAutoMixDefaultBlend = 12, kSGAutoMixShortestBlend = 4, kSGAutoMixLongestBlend = 20;

// Spotify's own playback settings, read and written through its preferences object.
typedef struct {
    BOOL automix;
    BOOL crossfade;
    NSInteger milliseconds;   // the crossfade's length; Spotify's slider moves in whole seconds
} SGTransitionSettings;

// NO until Spotify has read its user's settings, a few seconds into the launch (SGSpotifyPreferences).
BOOL SGTransitionSettingsRead(SGTransitionSettings *settings);
BOOL SGTransitionSettingsWrite(SGTransitionSettings settings);
// Main thread, object nil: one of the three settings was set, by either page or by Spotify itself.
FOUNDATION_EXPORT NSNotificationName const SGTransitionSettingsDidChangeNotification;

// The switch's work: saves Spotify's settings and turns its Automix and Crossfade off, or puts them back.
void SGAutoMixApply(BOOL on);
// Main thread, once Spotify's settings are read: SGAutoMixApply for a switch flipped before they were.
void SGAutoMixReconcile(void);

// AutoMixEngine.x: whether the engine runs now (the switch); set it up (main thread); read a changed setting.
BOOL SGAutoMixEngineOn(void);
void SGAutoMixEngineStart(void);
void SGAutoMixEngineSettingsChanged(void);

@class SPTPlayerTrack;
// AutoMixBadge.m: the pill shown while two songs mix, armed with their covers once a mix is planned; it shows itself as
// the mix starts and goes once it is over. Hidden at once by a let-go. Main queue.
void SGAutoMixBadgeArm(SPTPlayerTrack *old, SPTPlayerTrack *fresh);
void SGAutoMixBadgeHide(void);

// A line for the AutoMix log (and the device log). Any thread.
void SGAutoMixNote(NSString *line);

// Every decision of this session's AutoMix (tempos, cues, outros, what was pulled and put off), for the page to copy.
NSString *SGAutoMixLog(void);

// AutoMixEditor.m: the playing song's handover to the next one, set by hand (SGAutoMixPairs.h). Whether it can be set
// now (AutoMix on, a song of Spotify's playing with one after it), what the player's menu says under its item, and the
// editor itself, presented over whatever is on top.
BOOL SGAutoMixEditorAvailable(void);
NSString *SGAutoMixEditorSubtitle(void);
void SGAutoMixShowEditor(void);
// AutoMixEngine.x, for the editor: plays the playing song's transition into the next one now (its pair or the editor's
// draft, SGAutoMixPairs.h), seeking to some 30 s before its exit and gathering quickly. nil when it goes, else why not,
// for the listener. Stop goes back to the usual timing when the gather has not started (one that has goes on into
// its transition). Main queue.
NSString *SGAutoMixPlayTransition(void);
void SGAutoMixStopTransition(void);
// Whether this account may use AutoMix: always, since the engine is the mod's own and needs no Premium (Retrine's
// queue page asks).
BOOL SGAutoMixAccountAllows(void);
// Seconds heard now of `oldURI` and `freshURI`: the old one while it plays (into the mix too), the new one once it is
// heard; -1 for a song not heard.
void SGAutoMixHeard(NSString *oldURI, NSString *freshURI, double *old, double *fresh);
// The planned mix, for the Live Activity (which reads it every tick): when it starts and ends and the title of the
// song it goes into. NO, the three untouched, while none is planned or once it is over. Main queue.
BOOL SGAutoMixUpcoming(NSDate **start, NSDate **end, NSString **title);
// Main queue. A plan was submitted or cleared early. Its natural end is a deadline.
extern NSNotificationName const SGAutoMixPlanChanged;
// The same planned mix as the engine will play it, for the DJ to time its line by: the old song's URI, the second of it
// (`exit`) and of the new song (`entry`) that meet on the cues, and the overlap's seconds before and after them. The
// entry is where the new song is really joined (the chooser's pick, the listener's pair or Claude's, or the sound's
// cue), not SGAutoMixEntryTime's guess; `exit` is -1 for a plan made from the sound alone, and `entry` -1 when not known.
// NO, the five untouched, whenever SGAutoMixUpcoming says NO. Main queue.
BOOL SGAutoMixPlannedBlend(NSString **from, double *exit, double *entry, double *before, double *after);
// The URI of the song a gather under way goes into (the skip out of the song or its natural end), nil while none is.
// Main queue.
NSString *SGAutoMixGatheringInto(void);
// Main queue, before the decoder switches tracks. Estimated first second of
// overlap on the outgoing audible clock, or -1 without a matching gather.
extern NSNotificationName const SGAutoMixGatherTargetChanged;
double SGAutoMixGatherStart(NSString *uri, double duration);
// MixDJ.x: the DJ's pick while it is queued for the song playing and no song queued by hand comes before it, else nil.
// AutoMix's transition goes into it even when Spotify has it further on than next. Main queue.
NSString *SGMixDJWantedNext(void);
// AutoMixBadge.m: a track's cover into `into`, from the cache or i.scdn.co.
void SGAutoMixLoadCover(SPTPlayerTrack *track, UIImageView *into);

UIViewController *SGAutoMixSettingsPage(void);
NSString *SGAutoMixSummary(void);   // On or Off, beside the root page's row
