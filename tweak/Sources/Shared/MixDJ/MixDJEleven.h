// The DJ's ElevenLabs voice (MixDJVoice.m speaks through it when a key is kept): the key in this iPhone's Keychain
// only, the account's voices, speech as MP3, and the month's credits. Only the DJ's lines are sent, which name songs
// and artists. Every `done` runs on main.
#import <Foundation/Foundation.h>

#define SGKeyMixDJElevenVoice @"spotifyglass.mixdj.elevenVoice"   // a voice_id; unset picks one per DJ
#define SGKeyMixDJElevenDailyLimit @"spotifyglass.mixdj.elevenDailyLimit"   // an index into SGMixDJElevenDailyLimitChoices; unset is Even share

BOOL SGMixDJElevenHasKey(void);
void SGMixDJElevenAskForKey(void (^changed)(void));

// The account's voices, [{id, name, gender, accent, about}], kept a day; the last list at once, then `done` with the
// new one (nil on a failure).
NSArray<NSDictionary *> *SGMixDJElevenVoices(void);
void SGMixDJElevenLoadVoices(void (^done)(NSArray<NSDictionary *> *voices, NSString *error));
// The voice for a DJ: the one chosen, else one of the account's of the DJ's kind ("female" or "male"), the same for
// the same name, so each vibe's DJ sounds its own.
NSString *SGMixDJElevenVoiceFor(NSString *djName, NSString *kind);
NSString *SGMixDJElevenVoiceName(void);   // the chosen one's name, "Automatic" when none is chosen

// `text` spoken by `voiceID` as MP3, or nil and why. `outOfCredits` says the month's credits are spent.
// Audio tags ([excited], [laughs]) are kept for a model that performs them and taken out for one that would read them.
// Two requests at most are out at once (the free tier allows few more); the rest wait their turn, in order. A request
// told "too many at once" tries once more after a short wait. A rejected key, spent credits or a refused voice stop
// further requests (see SGMixDJElevenProblem), and those lines fail at once without one.
void SGMixDJElevenSpeak(NSString *text, NSString *voiceID, void (^done)(NSData *mp3, NSString *error, BOOL outOfCredits));

// What last went wrong with ElevenLabs, said short for a settings row ("Key rejected", "Out of credits until 14:05",
// "Voice needs a paid plan"), or nil when nothing is. Nothing is sent while the key is rejected (until it changes),
// for an hour after the credits are spent, or to a refused voice (until the voice setting changes). Any thread.
NSString *SGMixDJElevenProblem(void);

// Every clip made is saved on the phone (Caches, the newest 500), so a line said again in the same voice plays from
// there and costs no credits. How many are saved, and clearing them.
NSUInteger SGMixDJElevenSavedCount(void);
void SGMixDJElevenClearSaved(void);

// "1,240 of 10,000 credits", from the account, as last read; nil before it is read. `done` after reading again.
NSString *SGMixDJElevenCredits(void);
void SGMixDJElevenLoadCredits(void (^done)(void));
// The credits left a day until the month's reset, as last read; -1 before they are read. Read again (in the background)
// when the last reading is half an hour old, so Claude can be told to keep new lines short as the credits run low.
NSInteger SGMixDJElevenDailyBudget(void);
// The credits left a day against an even share of the plan's month (1 on pace, 0.5 half of it); -1 before they are
// read. It is not a limit: only below about 0.8 does Claude keep new lines short.
double SGMixDJElevenPace(void);

// Today's use and the daily limit. The credits used since local midnight: the account's count at the day's start
// against its last reading, plus the characters of the lines made since that reading, so it is live between readings.
// Kept across launches, with the last 14 days' totals for the forecast. Main thread.
NSInteger SGMixDJElevenUsedToday(void);
// "120 of 333 today" (or "120 today" with no limit); nil without a key.
NSString *SGMixDJElevenToday(void);
// The average use of the last (up to) seven days, today's so far included, projected against what is left: "At this
// pace you'll run out on 24 Dec, 7 days early", or nil when the credits last until the reset (or too little is known).
// The first time it says so in a reset period, a note shows under the Dynamic Island.
NSString *SGMixDJElevenForecast(void);
// The limit's choices: Even share (what was left as the day began over the days until the reset), four fixed amounts,
// and No limit. Once today's use reaches it, new lines are held back (SGMixDJElevenSpeak fails them, not as out of
// credits, so the iPhone's voice says them) until local midnight; saved clips still play, costing nothing.
NSArray<NSString *> *SGMixDJElevenDailyLimitChoices(void);
NSInteger SGMixDJElevenDailyLimit(void);   // credits, -1 for none (No limit, or an even share before the first reading)
BOOL SGMixDJElevenDailyLimitReached(void);
