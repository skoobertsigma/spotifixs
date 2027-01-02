#import <Foundation/Foundation.h>
@class SGModRow, UIImage;
// UIKit settings rows. Mode has no subtitle because PiP has no moving-artwork source.
NSArray<SGModRow *> *SGLyricsBackgroundRows(NSString *prefix);
// Artwork shared by the Lock Screen and PiP galleries. Never asks the player for media.
UIImage *SGLyricsSampleCover(void);
