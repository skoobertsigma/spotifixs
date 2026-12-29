#import "PlaybackPage.h"
#import "PlaybackRules.h"

// Trim offsets from the beginning and end, in media seconds.
NSArray<NSNumber *> *SGTrimForURI(NSString *uri);

@interface SGQueueSchedule : SGPlaybackTool
- (double)remaining:(SPTPlayerTrack *)track current:(BOOL)current;
- (void)showSchedule;
@end
