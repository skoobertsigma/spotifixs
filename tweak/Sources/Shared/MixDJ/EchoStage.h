#pragma once
#import <Foundation/Foundation.h>
#import "Shared/AutoMix/SGAutoMixPlan.h"

@class SGModRow, SPTPlayerState;
SGModRow *SGEchoStageRow(void);
void SGEchoStageStart(void);
void SGEchoStagePlayback(SPTPlayerState *state);
void SGEchoStagePreview(void);
int SGEchoStageMove(const SGAutoMixPlan *plan);
int SGEchoVoiceVenue(void);
float SGEchoVoiceAngle(void);
BOOL SGEchoVoiceTracking(void);
extern NSNotificationName const SGEchoStageActivityChanged;
void SGEchoStageVoiceActive(BOOL active);
