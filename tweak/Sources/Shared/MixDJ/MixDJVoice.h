// The DJ's voice: each vibe has a DJ of its own, a name and a voice that suit it, who speaks over the music like a
// radio DJ. A new mood is said out loud at once ("Alright, time to mix it up…"), and, as often as Talk says, the DJ
// talks over the transition into its pick: with AutoMix, timed to AutoMix's blend (in as it starts, done by the new
// song's cue when that comes in loud); without it, over the new song's start. Spotify's sound dips under the voice
// over half a second and comes back over a second or so after it, landing on the song's downbeat when Spotify's map
// of it is known (SGPlayerRampGain), unless a sleep timer holds the gain. With a Claude key, Claude Haiku names the DJ and writes the
// mood line; without one (or when Claude fails), the DJ is named from the vibe's mood family (its name, its description,
// else its sound) and says a line of its own, and on the iPhone's voice each such DJ has a voice, pitch and pace of its own. Speech is the system's
// (AVSpeechSynthesizer), or with an ElevenLabs key a person-like voice (MixDJEleven.h), both in the app's own audio
// session, so neither interrupts Spotify. Main thread only.
#import <Foundation/Foundation.h>

#define SGKeyMixDJVoiceLevel @"spotifyglass.mixdj.voiceLevel"
#define SGKeyEchoPersonality @"spotifyglass.mixdj.personality"
#define SGKeyMixDJAnnounceBefore @"spotifyglass.mixdj.announceBefore"
#define SGKeyMixDJTalk @"spotifyglass.mixdj.talk"         // an index into SGMixDJTalkChoices; unset is "Every few songs"
#define SGKeyMixDJVoice @"spotifyglass.mixdj.voice"       // an AVSpeechSynthesisVoice identifier; unset picks by the DJ
#define SGKeyMixDJPersonas @"spotifyglass.mixdj.personas" // {vibe URI, or "" for none: {name, voice: female|male}}

typedef NS_ENUM(NSInteger, SGMixDJTalk) {
    SGMixDJTalkOff,
    SGMixDJTalkMoods,      // the mood change, and the first transition after it or into a new set
    SGMixDJTalkSometimes,  // those, and every other transition
    SGMixDJTalkEverySong,  // every transition; with ElevenLabs a recorded segue, so it costs no credits
};
NSArray<NSString *> *SGMixDJTalkChoices(void);
SGMixDJTalk SGMixDJTalkMode(void);
float SGMixDJVoiceGain(void);
void SGMixDJVoiceSettingsChanged(void);

// The DJ of the vibe chosen now: "Velvet". Named from the mix's name until Claude names it.
NSString *SGMixDJPersonaName(void);
// The mood family of the vibe chosen now ("chill", "dance", … "generic"), which sets its DJ's segues and character.
NSString *SGMixDJFamily(void);

// The mood changed to `uri` (nil for none): the DJ of that vibe says so at once.
void SGMixDJMoodChanged(NSString *uri, NSString *name);
// The DJ was switched on: the vibe's DJ says hello, unless Talk is Off, the music is paused, the DJ is talking already or
// a mood line has just started (choosing a vibe switches the DJ on too).
void SGMixDJGreet(void);
// A fixed line of the vibe's DJ's, said now as a mood line is (the listener skipped three picks in a row), unless Talk is
// Off or the music is paused. Fixed, so ElevenLabs records it once per voice. YES when it was handed to the voice, NO
// when it was let go (Talk Off, paused, or a pick's line about to start).
BOOL SGMixDJSayAside(NSString *line);
// A pick of the DJ's starts playing: {title, artist, line, intro?}. Said or not by Talk's choice, over AutoMix's blend
// into it when one is coming (SGAutoMixUpcoming), else at once. Either way it is fitted to the pick's intro when Spotify's
// map of it or its synced lyrics say how long that is: done before its first strong section, drop or sung line, a
// shorter line (its first sentence, then the DJ's shortest segue) when the line would run into one, and quiet when even
// that would. Without a map or lyrics it talks as before. nil for a song that is not the DJ's: talk about the last pick
// stops, and so does a line still waiting for its blend.
void SGMixDJTalkOverPick(NSDictionary *pick);
// With early announcements enabled, name a scheduled pick locally before the audible
// blend or track end, rechecking the queue, timing and Talk setting at playback.
// Otherwise, without AutoMix, a line that would
// not fit before the pick starts singing (within 2.5 s) begins over the old song's last seconds instead. Waits for the
// song's last seconds itself; each call re-arms that one wait.
void SGMixDJTalkBeforePick(NSDictionary *pick);
// Whether a pick's line waits for its moment (AutoMix's blend, the old song's end): an aside said now is let go.
BOOL SGMixDJPickTalkWaiting(void);
// The pick went in Spotify's queue: what the DJ will say at its transition is decided now, its map asked of Spotify
// (SGAutoMixAskStructure), and with ElevenLabs its clip asked for, so it plays the moment it is wanted.
void SGMixDJPrepareTalk(NSDictionary *pick);
// Whether the DJ's voice performs audio tags ([excited], [laughs]): ElevenLabs' does.
BOOL SGMixDJVoicePerformsTags(void);
// Whether the DJ speaks in ElevenLabs' voice now, where every new sentence costs credits: a line that would name an
// artist or a song is said in a fixed form instead, recorded once.
BOOL SGMixDJSpeaksRecorded(void);
// For Claude's prompts: the sentences already recorded in the vibe's DJ's ElevenLabs voice, which cost nothing to say
// again, and how to use them; "" without ElevenLabs or before any is recorded.
NSString *SGMixDJPhrasebook(void);
// The listener paused, skipped or turned the DJ off: it stops mid-sentence and the music comes back up.
void SGMixDJHush(void);
// Whether the DJ is talking now (a sentence sounding or the next one lined up after it), and the sentence it is saying,
// tags taken out (nil while quiet). SGMixDJSpeakingNotification is posted on main whenever either changes and as each
// sentence starts, so the sheet's meter and the player's headphones move only while the DJ is on air.
extern NSNotificationName const SGMixDJSpeakingNotification;
BOOL SGMixDJSpeaking(void);
NSString *SGMixDJSpokenLine(void);
// What the DJ will say at the transition into the pick in Spotify's queue, decided as it went in (SGMixDJPrepareTalk),
// tags taken out; nil when it will stay quiet or nothing is queued.
NSString *SGMixDJPreparedLine(void);

// The voice: the one chosen, or picked for the DJ (an enhanced or premium English voice when one is installed).
NSString *SGMixDJVoiceName(void);
void SGMixDJChooseVoice(void (^changed)(void));
