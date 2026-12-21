// Echo model routing. Single picks and playlist drafts can also run on the device.
// Cloud sets return candidate indexes and introductions for MixDJ.x to order.
#import <Foundation/Foundation.h>

#import "Shared/AutoMix/SGAutoMixPairs.h"

BOOL SGMixDJPlansSets(void);

// Per-provider holds cover rejected keys, billing, rate limits and model access.
// The DJ uses local choices while the selected service is unavailable.
NSString *SGMixDJCloudProblem(void);
// The same hold as a note under Make New Ones, saying what to do: "Claude is out of credits — try again after 15:40.",
// "Check your Claude key in DJ Settings.", "Claude is busy — try again in a moment."; nil when the chosen model is asked.
NSString *SGMixDJCloudTryAgain(void);
// Whether requests to the chosen model (picks, sets, vibes, the DJ of a mood) are held now: a caller skips straight to
// its own path rather than wait on the failure.
BOOL SGMixDJCloudPaused(void);
// Whether transitions (helper model) are held now.
BOOL SGMixDJCloudTransitionsPaused(void);
// The hold is a short one (busy, rate limited), not worth a note on the DJ's card.
BOOL SGMixDJCloudBriefHold(void);
// The hold is the key not being allowed the chosen model: said on the model's row in settings, not the key's.
BOOL SGMixDJCloudModelHold(void);
// Whether `error` is a request the hold stopped, or the one whose answer started it: the hold is said once on its own,
// so such an error is never shown.
BOOL SGMixDJCloudHeldError(NSString *error);

// Persisted indices. Automatic uses Apple Intelligence with optional Claude fallback.
// OpenAI is only used when explicitly selected. On iPhone keeps picks, mood
// introductions and drafts local. Explicit vibe and transition requests can use Claude.
typedef NS_ENUM(NSInteger, SGMixDJBrain) {
    SGMixDJBrainAutomatic,
    SGMixDJBrainDevice,
    SGMixDJBrainClaude,
    SGMixDJBrainOpenAI,
};
NSArray<NSString *> *SGMixDJBrainChoices(void);   // names, in SGMixDJBrain's order
SGMixDJBrain SGMixDJBrainSetting(void);
BOOL SGMixDJUsesOpenAI(void);
BOOL SGMixDJCloudOnly(void);
void SGMixDJBrainChanged(void);
NSString *SGMixDJKeyTitle(void);
// Why Apple Intelligence can't answer on this iPhone ("Apple Intelligence is off in Settings"), nil when it can.
NSString *SGMixDJOnDeviceUnavailable(void);
// Loads the iPhone's model ahead of the first request, unless a cloud provider is selected.
void SGMixDJPrewarmBrain(void);
// Who the next pick will be asked of, for the sheet's status: "Apple Intelligence" or the cloud model.
NSString *SGMixDJPickBrainName(void);

// One song of `titles.count` numbered candidates (their titles, so a line can be checked against the pick's), from the
// brain: the 0-based index and the line, and who answered ("Apple Intelligence" or the cloud model), or -1 and why not.
void SGMixDJAskPick(NSString *prompt, NSArray<NSString *> *titles,
                    void (^done)(NSInteger pick, NSString *line, NSString *brain, NSString *error));
// `intro` is what the DJ says as the set begins, nil when the model gave none.
void SGMixDJAskCloudSet(NSString *prompt, NSUInteger count,
                         void (^done)(NSArray<NSNumber *> *picks, NSArray<NSString *> *lines, NSString *intro, NSString *error));
// The DJ of a mood (MixDJVoice.m): {name, voice: female|male, line, segues: [what it says between songs, no song
// names]}, from the brain (Haiku whichever model picks, when it is Claude), and who answered; nil and why not.
void SGMixDJAskPersona(NSString *prompt, void (^done)(NSDictionary *persona, NSString *brain, NSString *error));
// Vibes from the listener's own listening (MixDJVibes.m), on the model chosen for the DJ: [{name, detail, seeds}], the
// seeds 0-based indexes into the `count` numbered songs, each song in one vibe at most; nil and why not.
void SGMixDJAskCloudVibes(NSString *prompt, NSUInteger count, void (^done)(NSArray<NSDictionary *> *vibes, NSString *error));
// AutoMix's handover from the song playing into the DJ's pick (MixDJTransitions.h), from the helper model:
// the second the old song is left at and the one the new song is joined at (-1 for AutoMix's own; not yet on a bar or
// checked against the songs), the sound (SGAutoMixPlan.h's values, 0 for AutoMix's own, as is any name not known) and
// a short line on why, nil when it gave none. `error` is set, and the pair AutoMix's own, when there is no answer.
void SGMixDJAskCloudTransition(NSString *prompt, void (^done)(SGAutoMixPair pair, NSString *why, NSString *error));

// Complete draft with a name and ordered [artist, title] pairs, or nil. Main queue.
void SGMixDJAskPlaylist(NSArray<NSString *> *messages, NSDictionary *previous, void (^done)(NSDictionary *draft));
