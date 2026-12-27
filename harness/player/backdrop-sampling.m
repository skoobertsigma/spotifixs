// Compile the same sampler as the app and inspect its timer directly.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "../harness-fail.h"

// Keep the two power policies independent of the Mac running the fixture.
static BOOL savingPower;
@interface NSProcessInfo (InkHarnessPower)
@property (nonatomic, readonly) BOOL harnessInkLowPower;
@end
@implementation NSProcessInfo (InkHarnessPower)
- (BOOL)harnessInkLowPower { return savingPower; }
@end

// A busy main loop can miss the entire middle of a fade. Keep just the sampler's clock at
// the midpoint until it has taken a real in-flight reading. Core Animation runs normally.
static CFTimeInterval clockLimit;
static CFTimeInterval inkHarnessTime(void) {
    CFTimeInterval now = CACurrentMediaTime();
    return clockLimit ? MIN(now, clockLimit) : now;
}
#define lowPowerModeEnabled harnessInkLowPower
#define CACurrentMediaTime inkHarnessTime
#import "Redesigned/Kit/SGRRestyle.m"
#undef CACurrentMediaTime
#undef lowPowerModeEnabled

CFTimeInterval startPausedInkBlend(NSTimeInterval duration, dispatch_block_t change) {
    HARNESS_CHECK(!sg_inkTimer && !sg_inkFollowTimer);
    CFTimeInterval start = clockLimit = CACurrentMediaTime();
    change();
    HARNESS_CHECK(fabs(sg_inkFollowUntil - start - duration) < 0.0001);
    HARNESS_CHECK(sg_inkFollowTimer.valid && sg_inkFollowTimer.fireDate.timeIntervalSinceNow <= kInkFollow + 0.001);
    clockLimit = start + duration / 2;
    return start;
}

void resumePausedInkBlend(void) {
    clockLimit = 0;
}

// A busy run loop can deliver the initial read and the first 250 ms tick
// together before CFRunLoopStop returns. Keep the real repeating timer
// installed so the first read still sees a moving source, then fire it separately.
NSTimer *holdMovingInkTimer(void) {
    HARNESS_CHECK(sg_inkFollowTimer.valid && sg_inkFollowTimer.fireDate.timeIntervalSinceNow <= .001);
    HARNESS_CHECK(sg_inkTimer.valid && sg_inkTimer.timeInterval == kInkEvery);
    HARNESS_CHECK(CFRunLoopContainsTimer(CFRunLoopGetMain(), (__bridge CFRunLoopTimerRef)sg_inkTimer, kCFRunLoopDefaultMode));
    sg_inkTimer.fireDate = NSDate.distantFuture;
    return sg_inkTimer;
}

void checkBackdropSampling(UIView *source) {
    SGRBackdropInkSetSource(source, YES);
    NSTimer *normal = sg_inkTimer;
    HARNESS_CHECK(normal.valid && normal.timeInterval == .25);
    savingPower = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    NSTimer *saving = sg_inkTimer;
    HARNESS_CHECK(!normal.valid && saving.valid && saving.timeInterval == 1);
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    HARNESS_CHECK(sg_inkTimer == saving);
    savingPower = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    HARNESS_CHECK(!saving.valid && sg_inkTimer.valid && sg_inkTimer.timeInterval == .25);
    SGRBackdropInkSetSource(source, NO);
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    HARNESS_CHECK(!sg_inkTimer);
    SGRBackdropInkSetSource(nil, NO);
    HARNESS_CHECK(!sg_inkTimer && !sg_inkFollowTimer);
    puts("PASS moving backdrop timer 4 Hz to 1 Hz in Low Power Mode, no wakeup while still");
}
