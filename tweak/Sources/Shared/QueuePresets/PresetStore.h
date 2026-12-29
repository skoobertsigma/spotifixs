#import <Foundation/Foundation.h>
#import "PresetDecision.h"

@class SPTPlayerState, SPTPlayerTrack;

NSString *SGPresetTrackURI(SPTPlayerTrack *track);
// Main thread. First song is the current occurrence. Repeats are intentional.
NSDictionary *SGPresetCapture(SPTPlayerState *state);
BOOL SGPresetValid(NSDictionary *record);
NSArray<NSDictionary *> *SGPresetRead(NSURL *file);
// Serial IO queue. Nil original adds, nil replacement removes. Stale edits fail.
BOOL SGPresetWrite(NSURL *file, NSDictionary *original, NSDictionary *replacement);
