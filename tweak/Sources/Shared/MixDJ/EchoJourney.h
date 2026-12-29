#pragma once
#import <Foundation/Foundation.h>
@class SGModRow, SPTPlayerState;

// Main queue. A session follows listening time, never the wall clock.
SGModRow *SGEchoJourneyRow(void);
void SGEchoJourneyObserve(SPTPlayerState *state);
void SGEchoJourneyStop(void);
double SGEchoJourneyTarget(NSTimeInterval secondsAhead);
double SGEchoJourneyScore(NSDictionary *sound, NSTimeInterval secondsAhead);
NSString *SGEchoJourneyPrompt(void);
void SGEchoJourneyDidChange(void);
