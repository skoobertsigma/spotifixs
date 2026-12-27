#import "Lyrics.h"

NSString *SGLyricsShownTranslationFor(NSString *translation, NSString *shownText);

// Published sheets keep their word clocks until source replacement. Main-thread readers.
SGKaraokeTiming SGKaraokePublishedTiming(NSArray<SGKaraokeLine *> *lines);
// The lead is stable in [from, until), even across overlapping voices.
// Before the first line index is -1. No later change is denoted by NSIntegerMax.
typedef struct {
    NSInteger index, from, until;
} SGKaraokeLeadInterval;
SGKaraokeLeadInterval SGKaraokePublishedInterval(NSArray<SGKaraokeLine *> *lines, NSInteger position);
NSInteger SGKaraokePublishedLead(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger *msToChange);
