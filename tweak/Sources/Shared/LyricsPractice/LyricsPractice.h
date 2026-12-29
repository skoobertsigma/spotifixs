#import <UIKit/UIKit.h>
@class SGKaraokeLine;

// Evaluated when opening Lyrics options. A running loop always offers Stop,
// even if the lyrics source has since switched to unsynced text.
UIMenuElement *SGLyricsPracticeMenu(NSString *track, NSArray<SGKaraokeLine *> *lines);
