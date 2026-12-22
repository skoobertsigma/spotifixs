#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, EchoSixState) {
    SixIdle, SixDownload, SixSplitting, SixWaitPower, SixWaitHeat, SixWaitPlayback, SixWaitActive, SixCancelling,
    SixReady, SixFailedDownload, SixBadFile, SixNoSpace, SixNoMemory, SixFailedInference
};

extern NSNotificationName const SGEchoSixChanged;
BOOL SGEchoSixAvailable(void);
UIViewController *SGEchoSixPage(void);
NSArray<NSURL *> *SGEchoSixFiles(NSURL *project);
NSArray<NSURL *> *SGEchoSixProjects(void);
NSDictionary *SGEchoSixInfo(NSURL *project);

// One foreground job for the app. Closing the page doesn't lose progress.
@interface SGEchoSixJob : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) EchoSixState state;
@property (nonatomic, readonly) BOOL busy, hasModel;
@property (nonatomic, readonly) double progress;
@property (nonatomic, readonly) NSURL *latest;
@property (nonatomic) BOOL allowBattery;
- (void)download;
- (void)removeModel;
- (void)separate:(NSURL *)url identity:(NSArray *)identity;
- (void)cancel;
@end
