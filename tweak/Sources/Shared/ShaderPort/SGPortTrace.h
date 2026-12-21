#import <UIKit/UIKit.h>
#import "SGPortCue.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"

@class SGKaraokeLine;

// A snapshot of one performance. No player or view access on the movie queue.
@interface SGPortTrace : NSObject
@property(nonatomic, readonly) NSInteger sliceEndMs;
@property(nonatomic, readonly) NSString *identity;
- (instancetype)initWithLine:(SGKaraokeLine *)line nextLead:(NSInteger)next
                       clock:(SGPortCueClock)clock estimates:(BOOL)estimates;
// Worker only. No glyph layout or mask allocation on preview-only requests.
- (BOOL)writeFile:(NSURL *)file artwork:(CGImageRef)artwork motion:(SGLyricsCardOverlay)motion
          current:(BOOL (^)(void))current;
@end
