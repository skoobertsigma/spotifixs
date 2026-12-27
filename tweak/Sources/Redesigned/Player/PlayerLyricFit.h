// Player redesign: the line under the cover (PlayerLyricLine.x) cut to the room it has, and the moment it can next
// change. Each portion holds up to two rows at full size, except a single overwide word shown on its own.
// A line timed by the word shows the portion holding the
// word being sung and moves on with the words; a line timed only by the line splits its own duration evenly across
// its portions. No portion is ever cut in the middle of a word.
//
// The portions are kept per line, width and font: the same line laid out again is measured once. A font is compared
// whole, so a change of the text size or of Bold Text measures again rather than reading the last font's portions.
//
// Threading: main thread only (the cache is unsynchronized).
#import <UIKit/UIKit.h>

@class SGKaraokeLine;

// The smallest share for a single overwide word or a one-row translation.
extern const CGFloat SGRLyricMinScale;   // 0.85
// The label's font for a portion shown at `scale` of the line's own font.
UIFont *SGRLyricFontAtScale(UIFont *font, CGFloat scale);

// One piece of a line as the label shows it: its text, the font it is drawn at, and when it is shown, in ms of the
// track (the Lyrics delay is not taken off).
@interface SGRLyricPortion : NSObject
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, readonly) CGFloat scale;
@property (nonatomic, readonly) NSInteger start, end;
@end

// The two-row portions of `line` for a label `width` wide with `font`. Empty for a line without words. `width` of 0 measures nothing
// yet and gives one portion at full size.
NSArray<SGRLyricPortion *> *SGRLyricPortions(SGKaraokeLine *line, CGFloat width, UIFont *font);
NSArray<SGRLyricPortion *> *SGRLyricPortionsInRows(SGKaraokeLine *line, CGFloat width, UIFont *font, NSInteger rows);
// The portion shown at `ms` of the track: the one holding the word being sung, or the share of the line's time that
// `ms` falls in. 0 for an empty or not yet begun line.
NSInteger SGRLyricPortionAt(NSArray<SGRLyricPortion *> *portions, NSInteger ms);

// A compact line clears when the singing stops. The larger sizes keep the
// line until a new lead takes over. In both cases the next portion can win.
extern const NSTimeInterval SGRLyricMinWait;
NSInteger SGRLyricLineAt(NSArray<SGKaraokeLine *> *ordered, NSInteger position, BOOL compact, NSInteger *boundary);
// Zero means there is no reason to schedule a timer. A boundary crossed
// during text layout asks for a short catch-up instead of skipping a line.
NSTimeInterval SGRLyricLineWait(NSInteger boundary, NSInteger positionMs, NSInteger delayMs, double rate);

// How far a playing report may land from where the armed timer was heading before it is taken for a seek.
extern const NSInteger SGRLyricReportSlack;   // 100 ms

// Whether the player's report of `reportedMs` at `reportedRate` asks the timer to be aimed again, the timer having
// been armed at `armedMs` at `armedRate` `elapsed` seconds ago. A rate below 1 that is not the armed one is a pause or
// a resume, which re-aims whatever the position says: a resume is often reported at the very place the song stopped,
// where the paused timer is the wrong one. Paused, any move of the place is a seek, however small; playing, only one
// that is not where the armed timer was heading, by more than the slack, is.
BOOL SGRLyricRearmNeeded(NSInteger armedMs, double armedRate, NSInteger reportedMs, double reportedRate,
                         NSTimeInterval elapsed);
