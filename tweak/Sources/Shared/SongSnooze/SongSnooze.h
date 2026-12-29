#import <UIKit/UIKit.h>

// Thread-safe in-memory lookup. Permanent blocks remain independent.
BOOL SGSongSnoozed(NSString *uri);
UIViewController *SGSongSnoozePage(void);
UIMenuElement *SGSongSnoozeMenu(void);
