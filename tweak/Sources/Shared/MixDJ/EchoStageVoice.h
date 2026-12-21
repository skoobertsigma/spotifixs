#pragma once
#import <AVFoundation/AVFoundation.h>

// One main-thread announcement. Preparation does not change Spotify's volume.
// ready returns the time to allow for the existing music dip. done(NO) requests
// normal playback. A cancelled announcement never calls its completion.
@interface SGEchoStageVoice : NSObject
@property (nonatomic, readonly) NSTimeInterval remaining;
- (void)prepare:(AVSpeechUtterance *)speech recording:(NSData *)recording
          ready:(NSTimeInterval (^)(void))ready done:(void (^)(BOOL played))done;
- (void)fade:(NSTimeInterval)seconds;
- (void)stop;
@end
