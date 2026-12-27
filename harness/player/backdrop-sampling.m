// Compile the same sampler as the app and inspect its timer directly.
// No sleeps or changes to the runner's power settings.
#import "Redesigned/Kit/SGRRestyle.m"
#import "../harness-fail.h"

void checkBackdropSampling(UIView *source) {
    SGRBackdropInkSetSource(source, YES);
    setInkInterval(NO);
    NSTimer *normal = sg_inkTimer;
    HARNESS_CHECK(normal.valid && normal.timeInterval == .25);
    setInkInterval(YES);
    NSTimer *saving = sg_inkTimer;
    HARNESS_CHECK(!normal.valid && saving.valid && saving.timeInterval == 1);
    setInkInterval(YES);
    HARNESS_CHECK(sg_inkTimer == saving);
    setInkInterval(NO);
    HARNESS_CHECK(!saving.valid && sg_inkTimer.valid && sg_inkTimer.timeInterval == .25);
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    HARNESS_CHECK(sg_inkTimer.timeInterval == (NSProcessInfo.processInfo.lowPowerModeEnabled ? 1 : .25));
    SGRBackdropInkSetSource(source, NO);
    [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
    HARNESS_CHECK(!sg_inkTimer);
    SGRBackdropInkSetSource(nil, NO);
    HARNESS_CHECK(!sg_inkTimer && !sg_inkFollowTimer);
    puts("PASS moving backdrop timer 4 Hz to 1 Hz in Low Power Mode, no wakeup while still");
}
