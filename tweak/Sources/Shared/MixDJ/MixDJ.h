// Spotifix DJ: the mod's own DJ, apart from Spotify's AI DJ and from the AI DJ's queue (Shared/Player/DJQueue.x).
// In Suggestions only, picks stay on the sheet until Play next is tapped. By default the DJ queues them automatically.
// Each suggestion comes from the current song's own mix (the playlist Spotify's "Go to song
// radio" opens, asked of spclient's inspiredby-mix), leaning toward the playlist playing by default. The listener
// can pin a mix or made vibe (MixDJVibes.h), or follow the song even while a playlist plays.
// The pick goes first in Spotify's queue (the queue's Play next, else Add to queue), ahead of the mix's own songs but
// never ahead of a song queued by hand, and the DJ checks Spotify plays it next.
// Either look; the sheet is opened from the redesigned player's ⋯ menu and from Mod Settings > DJ.
#import <UIKit/UIKit.h>

#define SGKeyMixDJ @"spotifyglass.mixdj"                  // off until switched on
#define SGKeyMixDJSuggestions @"spotifyglass.mixdj.suggestionsOnly" // require a tap for each new pick
#define SGKeyMixDJVibe @"spotifyglass.mixdj.vibe"         // pinned playlist or made vibe
#define SGKeyMixDJFollowSong @"spotifyglass.mixdj.followSong" // explicit opt-out from following playlists
#define SGKeyMixDJTechnical @"spotifyglass.mixdj.technical" // show local ranking and audio facts on the card
#define SGKeyMixDJVibeName @"spotifyglass.mixdj.vibeName" // its name, as the mix calls itself
#define SGKeyMixDJSayWhy @"spotifyglass.mixdj.sayWhy"     // on until switched off: a note as the DJ's pick starts
#define SGKeyMixDJModel @"spotifyglass.mixdj.model"       // the Claude model, an index into SGMixDJModels
#define SGKeyMixDJBrain @"spotifyglass.mixdj.brain"       // who picks and names the DJ: SGMixDJBrain (MixDJClaude.h); unset is Automatic
#define SGKeyMixDJMixes @"spotifyglass.mixdj.mixes"       // the mixes last seen, [{uri, name, image, detail}]
#define SGKeyMixDJHistory @"spotifyglass.mixdj.history"   // the songs played lately, newest first, track URIs
#define SGKeyMixDJOurs @"spotifyglass.mixdj.ours"         // the DJ's picks sent to Spotify's queue and not played yet, oldest first
#define SGKeyMixDJSuperseded @"spotifyglass.mixdj.superseded"  // of those, the copies a nudge replaced, for the DJ to skip: [{uri, uid, ids, ban}]
#define SGKeyMixDJOnPlayer @"spotifyglass.mixdj.onPlayer"  // on until switched off: the DJ's glyph on the redesigned player
#define SGKeyMixDJCovers @"spotifyglass.mixdj.covers"     // what playlists' own pages said: {uri: {name, image}}
#define SGKeyMixDJTransitions @"spotifyglass.mixdj.transitions"  // off until switched on: the cloud model plans AutoMix's handover in place of its chooser (MixDJTransitions.h)

typedef NS_ENUM(NSInteger, SGMixDJStage) {
    SGMixDJStageIdle,      // off, or nothing it can pick for (a podcast, Spotify's own DJ, a song on repeat)
    SGMixDJStagePicking,   // asking for the song's mix, the songs' details, the model
    SGMixDJStageReady,     // waiting for the listener in Suggestions only, otherwise queued a few seconds in
    SGMixDJStageQueued,    // in Spotify's queue, next
    SGMixDJStageWaiting,   // a song queued by hand comes next; the DJ picks again after it
    SGMixDJStageFailed,    // nothing to pick from; the song's own next plays
};

// Posted on main when the stage, pick, mixes, switch or playing pick changes.
extern NSNotificationName const SGMixDJChangedNotification;

BOOL SGMixDJOn(void);
void SGMixDJSetOn(BOOL on);
BOOL SGMixDJSuggestionsOnly(void);
void SGMixDJSuggestionsChanged(void);
// The sheet holds this identity while the suggestion is visible. A stale tap cannot accept a replacement.
NSObject *SGMixDJSuggestion(void);
void SGMixDJPlayNext(NSObject *suggestion);
// Main thread. Echo's automatic or accepted Play Next pick is the current song, including while paused.
// Merely showing a suggestion or putting it in the queue does not count.
BOOL SGMixDJPlayingPick(void);
// The vibe: the mix's URI (or a made vibe's, spotifix:vibe:) and name, nil for none (follow the song). Setting it picks again for the song playing
// unless its pick is already queued.
NSString *SGMixDJVibeURI(void);
NSString *SGMixDJVibeName(void);
BOOL SGMixDJFollowsPlaylist(void);
NSString *SGMixDJPlayingPlaylist(void);
void SGMixDJFollowPlaylist(void);
// Passing nil explicitly follows the song, including after the app restarts.
void SGMixDJSetVibe(NSString *uri, NSString *name);
// Mix it up: another of the user's mixes or made vibes, at random, becomes the vibe (the DJ says the mood changed), and
// the DJ is switched on if it was off. The URI chosen, nil when there is no other to choose.
NSString *SGMixDJMixItUp(void);
// Whether Mix it up has another mix or made vibe to switch to; the sheet and the player's menu dim it when not.
BOOL SGMixDJCanMixItUp(void);

// Steering, from the sheet and the player's DJ menu: a nudge to the next picks. More energy and Calmer rank songs that
// blend and move the way asked (louder or faster, quieter or slower, by a real step) ahead of the rest for the next 10
// picks (a second tap the same way, a few seconds on, leans harder; a double tap counts once; the other way starts again
// from one step). More like this leans toward the song playing (its song mix, its tempo, key and loudness, its artist)
// for the next 6, and counts for it in the taste memory once a session. Not this artist keeps the song playing's artist
// out of the DJ's picks for 30 days (MixDJTaste.h). The next song follows the nudge where it can: a pick not yet in the
// queue is picked again at once (a set has its rest chosen again on the iPhone), one queued already that goes against it
// is replaced by one put ahead of it unless something of the listener's is in the way, and a brain's answer awaited is
// chosen again as it lands, all with no new request; a new set is planned only when the songs at hand are used up.
// The model is told the nudge as a sentence in each prompt. A vibe chosen ends the leanings; a ban stays. Every nudge
// gives a tap, a note (the sheet's card, or one under the Dynamic Island) and a VoiceOver announcement, and the DJ
// says a short fixed line ("coming up" only when the very next song answers it). NO when the nudge was not taken (a
// double tap, or nothing to steer).
typedef NS_ENUM(NSInteger, SGMixDJSteer) {
    SGMixDJSteerMoreEnergy,
    SGMixDJSteerCalmer,
    SGMixDJSteerMoreLikeThis,
    SGMixDJSteerNotThisArtist,
};
BOOL SGMixDJSteerTo(SGMixDJSteer steer);
// Moved each time a nudge has taken effect, so the sheet keeps a button's tick until then.
NSUInteger SGMixDJSteersApplied(void);
// Whether the DJ's sheet is on screen (MixDJSheet.m): its card says what a nudge did, so no note shows over it.
BOOL SGMixDJSheetShowing(void);
// Whether `uri` is the DJ's pick, queued and next in Spotify's queue after the song playing (not on repeat, nor by an
// artist said not to play since it was queued, which the DJ never talks up): for the voice, which talks it up over that
// song's end (SGMixDJTalkBeforePick).
BOOL SGMixDJPickIsNext(NSString *uri);
// A new vibe ended the nudges in force within the last minute, and none is given since: the sheet says steering starts
// over.
BOOL SGMixDJSteerJustReset(void);
// Whether a nudge can do anything now: the DJ on and a song playing.
BOOL SGMixDJCanSteer(void);
// The nudges in force, in words for the sheet ("More Energy, next 10 songs · No Drake for about a month"); nil for none.
NSString *SGMixDJSteering(void);
// The same nudges one by one, {name ("More Energy", "No Drake"), lasts ("next 10 songs", "for 9 more days"), kind (an
// SGMixDJSteer number)}, for the player's menu; empty for none.
NSArray<NSDictionary *> *SGMixDJSteeringList(void);
// The artist of the song playing, for "Not <artist>"; nil when there is none.
NSString *SGMixDJPlayingArtist(void);
// Not this artist taken back: the artist said not to play last, while Undo is offered (90 s after, while the ban is in
// force), else nil; and the undo, which tells the listener as any nudge does.
NSString *SGMixDJUndoableBan(void);
void SGMixDJUndoBan(void);
// A ban lifted from DJ Settings' Not for now list: the artist may be picked again (MixDJTaste.h).
void SGMixDJLiftBan(NSString *artistID);

// What the DJ is doing for the song playing, for the sheet. `title`, `artist` and `line` are the pick's, nil before
// one; `status` says the stage in words. `byBrain` says who picked it.
SGMixDJStage SGMixDJCurrent(NSString **title, NSString **artist, NSString **line, NSString **status, BOOL *byBrain);
// Who picked the pick when `byBrain` says a brain did: "Apple Intelligence" or the cloud model; nil otherwise.
NSString *SGMixDJPickedBy(void);
// Why the pick was picked, as short tags for the card ("your Discover Weekly · same tempo"); nil when nothing is known.
NSString *SGMixDJPickWhy(void);
NSString *SGMixDJPickDetails(void);
NSString *SGMixDJMenuSubtitle(void);   // under the player menu's item
// The songs of the set after the pick (cloud or local), "Title · Artist" each; empty when no set is playing.
NSArray<NSString *> *SGMixDJSetAhead(void);
NSString *SGMixDJSummary(void);        // beside Mod Settings' row

// The median tempo and loudness of the vibe's songs whose sound is known already ({tempo, loudness}), for a vibe whose
// name says no mood (MixDJVoice.m); nil unless `uri` is the vibe loaded and six of its songs are known. Main queue.
NSDictionary *SGMixDJVibeSound(NSString *uri);

// The mixes to pick a vibe from: Spotify's Made For You hub, and mixes played since. Kept between launches, so
// the sheet shows the last list at once and `done` (main) brings the new one, or an error with the old list kept.
NSArray<NSDictionary *> *SGMixDJKnownMixes(void);
void SGMixDJLoadMixes(void (^done)(NSArray<NSDictionary *> *mixes, NSString *error));

// The selected provider has a separate device-only Keychain entry.
BOOL SGMixDJHasKey(void);
// Whether the chosen brain can make picks and drafts.
BOOL SGMixDJHasBrain(void);
void SGMixDJAskForKey(void (^changed)(void));
NSArray<NSString *> *SGMixDJModels(void);   // names, in SGKeyMixDJModel's order
NSString *SGMixDJModelName(void);

// Buttons in the DJ sheet and Ask Echo must give a drag back to their scroll view.
@interface SGMixDJScrollView : UIScrollView
@end

void SGMixDJShowSheet(void);
UIViewController *SGMixDJSettingsPage(void);

// Every decision of this session, for the page to copy into a report. Any thread.
void SGMixDJNote(NSString *line);
NSString *SGMixDJLog(void);
