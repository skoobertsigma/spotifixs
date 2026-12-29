#import "HistoryPage.h"
#import "HistoryRules.h"

@interface SGAnniversary : NSObject
@property (nonatomic, strong) NSDate *date;
@property (nonatomic) SGHistoryRange range;
@property (nonatomic, strong) NSMutableArray<SGPlay *> *songs;
@property (nonatomic) NSUInteger count;
@property (nonatomic) int64_t ms;
@end
@implementation SGAnniversary
@end

static NSArray *anniversaries(NSArray<SGPlay *> *plays, NSCalendar *calendar, NSDate *now) {
    NSMutableArray<SGAnniversary *> *days = [NSMutableArray array];
    NSCalendarUnit units = NSCalendarUnitMonth | NSCalendarUnitDay;
    NSDateComponents *today = [calendar components:units fromDate:now];
    for (NSNumber *years in @[@1, @2, @5]) {
        SGAnniversary *day = [SGAnniversary new];
        [days addObject:day];
        NSDate *date = [calendar dateByAddingUnit:NSCalendarUnitYear value:-years.integerValue toDate:now options:0];
        if (!date) continue;
        NSDateComponents *then = [calendar components:units fromDate:date];
        // Year arithmetic can round 29 February down to the 28th.
        if (!SGHistorySameDay((int)today.month, (int)today.day, (int)then.month, (int)then.day)) continue;
        NSDate *start;
        NSTimeInterval length;
        if (![calendar rangeOfUnit:NSCalendarUnitDay startDate:&start interval:&length forDate:date]) continue;
        day.date = start;
        day.range = (SGHistoryRange){start.timeIntervalSince1970, start.timeIntervalSince1970 + length};
        day.songs = [NSMutableArray array];
    }
    for (NSUInteger i = 0; i < plays.count; i++) @autoreleasepool {
        SGPlay *play = plays[i];
        for (SGAnniversary *day in days) {
            if (!SGHistoryContains(day.range, play.end) || !SGPlayIsMusic(play)) continue;
            day.count++;
            day.ms += play.ms;
            [day.songs addObject:play];
            break;
        }
    }
    for (SGAnniversary *day in days) {
        [day.songs sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(SGPlay *a, SGPlay *b) {
            return a.end < b.end ? NSOrderedAscending : a.end > b.end ? NSOrderedDescending : NSOrderedSame;
        }];
    }
    return days;
}

@interface SGAnniversaryPage : SGHistoryPage
@end
@implementation SGAnniversaryPage
- (SGHistoryCalculation)calculation {
    return ^id(NSArray *plays, NSCalendar *calendar, NSDate *now) { return anniversaries(plays, calendar, now); };
}

- (void)showResult:(NSArray<SGAnniversary *> *)days {
    NSArray *names = @[SGL(@"history.day.one", @"1 year ago"), SGL(@"history.day.two", @"2 years ago"), SGL(@"history.day.five", @"5 years ago")];
    NSDateFormatter *date = SGStatsDateFormatter(self.calendar, @"yMMMd");
    NSDateFormatter *time = SGStatsDateFormatter(self.calendar, @"jm");
    NSMutableArray *sections = [NSMutableArray array];
    for (SGAnniversary *day in days) {
        NSString *name = names[sections.count];
        if (day.date) name = [name stringByAppendingFormat:@" · %@", [date stringFromDate:day.date]];
        NSMutableArray *rows = [NSMutableArray array];
        for (SGPlay *play in day.songs) {
            [rows addObject:[self song:play detail:[time stringFromDate:[NSDate dateWithTimeIntervalSince1970:play.end]]]];
        }
        if (!rows.count) [rows addObject:SGStatRow(day.date ? SGL(@"history.day.empty", @"No plays recorded on this day")
                                                           : SGL(@"history.day.absent", @"This date didn’t occur that year."), nil)];
        [sections addObject:SGNotedSection(name, rows, day.count ? SGHistorySummary(day.count, day.ms) : nil)];
    }
    [sections addObject:self.historyLink];
    [self display:sections];
}
@end

UIViewController *SGOnThisDayPage(void) {
    return [[SGAnniversaryPage alloc] initWithTitle:SGL(@"history.day.title", @"On This Day")
        explanation:SGL(@"history.day.intro", @"Revisit songs you played on this date 1, 2 and 5 years ago. Tap a play icon to listen again. Dates use this device’s local history and time zone.")];
}
