#import "ModeSchedule.h"
#import "ModeScheduleRules.h"
#import "Core/SGPrefs.h"
#import "Core/SGUIMode.h"
#import "Core/SGVisualMode.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumThemes/AlbumThemes.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayingArtwork.h"

extern NSInteger SGAdaptiveModeForState(SPTPlayerState *state);

NSArray<NSString *> *SGAllVisualModeTitles(void) {
    NSMutableArray *titles = [SGClassicModeTitles() mutableCopy];
    for (SGVisualMode mode = SGModeAfterHours; mode < SGModeCount; ++mode)
        [titles addObject:SGModeCinema(mode)->film];
    return titles;
}

static NSDate *boundary(NSCalendar *calendar, NSDate *now, NSInteger minute) {
    NSDateComponents *time = [NSDateComponents new];
    time.hour = minute / 60;
    time.minute = minute % 60;
    time.second = 0;
    return [calendar nextDateAfterDate:now matchingComponents:time options:NSCalendarMatchNextTime];
}

static NSTimer *timer;

// One wakeup at the next local boundary. A clock jump can skip a boundary
// or return to the preceding interval before the second occurrence of it.
static void update(BOOL reschedule) {
    if (reschedule) {
        [timer invalidate];
        timer = nil;
    }
    NSInteger album = SGAlbumThemeForState(SGPlayerState());
    if (album < 0) album = SGAdaptiveModeForState(SGPlayerState());
    if (!SGHidden(SGKeyModeSchedule)) {
        SGSetAutomaticVisualMode(album);
        return;
    }
    NSDate *now = NSDate.date;
    NSCalendar *calendar = NSCalendar.autoupdatingCurrentCalendar;
    NSDateComponents *clock = [calendar components:NSCalendarUnitHour | NSCalendarUnitMinute fromDate:now];
    NSInteger day = SGInt(SGKeyScheduleDayStart, 420), night = SGInt(SGKeyScheduleNightStart, 1140);
    NSInteger choice = SGAutomaticModeChoice(album, true, clock.hour * 60 + clock.minute, day, night,
        SGInt(SGKeyScheduleDayMode, SGModeAeroDay), SGInt(SGKeyScheduleNightMode, SGModeAeroNight), SGModeCount);
    SGSetAutomaticVisualMode(choice);
    if (!reschedule || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground ||
        day == night || day < 0 || day >= 1440 || night < 0 || night >= 1440) return;
    NSDate *next = [boundary(calendar, now, day) earlierDate:boundary(calendar, now, night)];
    NSDate *jump = [calendar.timeZone nextDaylightSavingTimeTransitionAfterDate:now];
    if (jump) next = [next earlierDate:jump];
    if (!next) return;
    timer = [[NSTimer alloc] initWithFireDate:next interval:0 repeats:NO block:^(NSTimer *fired) {
        SGRefreshAutomaticMode();
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

void SGRefreshAutomaticMode(void) {
    if (!SGRedesignedUI()) return;
    if (NSThread.isMainThread) update(YES);
    else dispatch_async(dispatch_get_main_queue(), ^{ update(YES); });
}

@interface SGModeScheduleObserver : NSObject <SGPlayerStateObserver>
@end

@implementation SGModeScheduleObserver
- (void)playerStateDidChange:(SPTPlayerState *)state { update(NO); }
@end

static SGModeScheduleObserver *observer;

%ctor {
    if (!SGRedesignedUI()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        observer = [SGModeScheduleObserver new];
        SGAddPlayerStateObserver(observer);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:SGCurrentArtworkDidChange object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            update(NO);
        }];
        for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationSignificantTimeChangeNotification,
                                 NSSystemTimeZoneDidChangeNotification, SGAccountDidChange])
            [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                SGRefreshAutomaticMode();
            }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            [timer invalidate];
            timer = nil;
        }];
        SGRefreshAutomaticMode();
    });
}
