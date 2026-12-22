#pragma once
#import <UIKit/UIKit.h>
#import "EchoStageScene.h"

UIViewController *SGEchoStageMixer(void);
NSArray<NSString *> *SGEchoVenues(void);
SGEchoScene SGEchoStoredScene(int venue);
void SGEchoEditScene(SGEchoScene scene, BOOL finished);
int SGEchoCurrentVenue(void);
void SGEchoMetering(BOOL on);
uint32_t SGEchoPeaks(void);
BOOL SGEchoMusicEnabled(void);
BOOL SGEchoMusicActive(void);

typedef NS_ENUM(NSInteger, SGEchoStemState) {
    SGEchoStemOff, SGEchoStemIdle, SGEchoStemPreparing, SGEchoStemPlaying,
    SGEchoStemLowPower, SGEchoStemHot, SGEchoStemUnavailable, SGEchoStemBehind,
    SGEchoStemLoading, SGEchoStemStopped, SGEchoStemCPUOnly, SGEchoStemDeferred
};
BOOL SGEchoStemsRequested(void);
void SGEchoSetStemsRequested(BOOL enabled);
SGEchoStemState SGEchoStemStatus(void);
