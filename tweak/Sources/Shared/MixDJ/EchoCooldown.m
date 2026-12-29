#import "EchoCooldown.h"
#import "EchoCooldownTime.h"
#import "MixDJSources.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"

// One read for the entire ranked pool. Use the same account-scoped key on
// relaunch, but discard its in-memory snapshot on logout or settings reset.
static SGAccountScope *owner;
static NSString *storageKey;
static NSInteger duration;
static NSDictionary<NSString *, NSNumber *> *started;

static void resetSnapshot(void) {
    owner = nil;
    started = nil;
    storageKey = nil;
    duration = 0;
}

static void loadCooldown(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSNotificationName name in @[NSUserDefaultsDidChangeNotification, SGAccountDidChange]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                usingBlock:^(NSNotification *note) {
                    if (NSThread.isMainThread) resetSnapshot();
                    else dispatch_async(dispatch_get_main_queue(), ^{ resetSnapshot(); });
                }];
        }
    });
    SGAccountScope *account = SGAccountScope.current;
    if (owner == account) return;
    owner = account;
    storageKey = account.key.length ? [SGKeyEchoCooldown stringByAppendingString:account.key] : nil;
    NSDictionary *saved = storageKey ? [NSUserDefaults.standardUserDefaults dictionaryForKey:storageKey] : nil;
    NSInteger days = [saved[@"days"] isKindOfClass:NSNumber.class] ? [saved[@"days"] integerValue] : 0;
    duration = SGEchoDurationValid(days) ? days : 0;
    started = duration && [saved[@"starts"] isKindOfClass:NSDictionary.class] ? saved[@"starts"] : nil;
}

BOOL SGEchoCooldownAllows(NSString *trackURI) {
    if (!trackURI.length) return NO;
    loadCooldown();
    if (!duration) return YES;
    NSNumber *time = started[trackURI];
    return ![time isKindOfClass:NSNumber.class] ||
        !SGEchoRepeatRecent(duration, time.doubleValue, NSDate.date.timeIntervalSince1970);
}

static void store(NSInteger days, NSString *trackURI) {
    NSString *key = storageKey;
    if (!key || !owner || owner != SGAccountScope.current) return;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSMutableDictionary *records = [NSMutableDictionary dictionary];
    if (days) {
        [started enumerateKeysAndObjectsUsingBlock:^(NSString *uri, NSNumber *time, BOOL *stop) {
            if ([time isKindOfClass:NSNumber.class] && SGEchoRepeatRecent(days, time.doubleValue, now))
                records[uri] = time;
        }];
        if (trackURI) records[trackURI] = @(now);
    }
    duration = days;
    started = records.copy;
    // Use an immutable snapshot: writing defaults can synchronously invalidate the cache.
    NSDictionary *snapshot = @{@"days": @(days), @"starts": started};
    SGPrefsWriteUnmemoized(^{
        if (days) [NSUserDefaults.standardUserDefaults setObject:snapshot forKey:key];
        else [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    });
}

void SGEchoCooldownStarted(NSString *trackURI) {
    if (!SGMixDJIsTrackURI(trackURI)) return;
    loadCooldown();
    if (duration) store(duration, trackURI);
}

SGModRow *SGEchoCooldownRow(void) {
    NSArray<NSNumber *> *intervals = @[@0, @1, @3, @7, @14, @30];
    NSMutableArray<NSString *> *labels = [NSMutableArray arrayWithObject:SGL(@"common.off", @"Off")];
    for (NSNumber *interval in intervals) {
        unsigned long days = interval.unsignedLongValue;
        if (days) [labels addObject:[NSString stringWithFormat:days == 1 ? SGL(@"settings.stats.days.singular", @"%lu day")
                                                                         : SGL(@"settings.stats.days.plural", @"%lu days"), days]];
    }
    SGModRow *row = SGMenuRow(SGL(@"settings.mixdj.cooldown", @"Do not repeat Echo picks"), labels, ^NSString *{
        loadCooldown();
        return labels[[intervals indexOfObject:@(duration)]];
    }, ^(NSInteger index) {
        loadCooldown();
        if (!owner) {
            SGPresentInformation(SGTopController(), SGL(@"settings.mixdj.cooldown", @"Do not repeat Echo picks"),
                SGL(@"settings.mixdj.cooldown_sign_in", @"Sign in to change this option for your account."));
            return;
        }
        if (index < 0 || (NSUInteger)index >= intervals.count || duration == intervals[index].integerValue) return;
        store(intervals[index].integerValue, nil);
        SGEchoCooldownChanged();
    });
    row.subtitle = SGL(@"settings.mixdj.cooldown_hint", @"Starts when an Echo pick plays. Songs you queue are unaffected. Turning this off clears the timer history for this account.");
    return SGWithTile(row, @"clock.arrow.circlepath", UIColor.systemIndigoColor);
}
