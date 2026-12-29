#import <UIKit/UIKit.h>

@class SGKaraokeLine;
UIViewController *SGFavouriteLyricsPage(void);
void SGPrepareFavouriteLyrics(void);
UIAccessibilityCustomAction *SGFavouriteLyricAction(NSString *track, NSString *key, NSString *text, SGKaraokeLine *line);
