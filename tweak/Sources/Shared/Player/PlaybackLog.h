// What playback did this session, for Mod Settings > AutoMix > Copy playback log: Spotify's pauses and resumes and who
// asked for each, its loading and buffering, skips and seeks and their cause, the network, and AutoMix's changes of
// mode. The full log is held in memory only, the last 200 lines, so a pause on a train can be told apart (Spotify's own, the
// listener's, or one of the mod's) from one paste, without a Mac.
//
// Read from the player's state reports and its commands (-[SPTEsperantoPlayer pause:] and the like, passed on as they
// are). Threading: the lines are kept on the main thread; the calls below take any thread but the render one.
#import <Foundation/Foundation.h>

// A line of the mod's own (AutoMix's mode, say), with the time.
void SGPlaybackNote(NSString *line);
// Fixed transition labels only. The most recent 12 survive a restart in the app cache. Never pass track or voice data.
void SGPlaybackTransition(NSString *step);
// Who is about to send the player a command ("AutoMix", "the sleep timer"): the next pause, resume, skip or seek within
// a second and a half is put down to it. A command with none is the listener's, or Spotify's app's.
void SGPlaybackCause(NSString *who);
NSString *SGPlaybackLog(void);
