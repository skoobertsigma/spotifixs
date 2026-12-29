#import "../harness-fail.h"
#import "Shared/SongSnooze/SnoozeStore.h"

static NSDate *date(NSCalendar *calendar, NSInteger month, NSInteger day) {
    return [calendar dateWithEra:1 year:2024 month:month day:day hour:12 minute:0 second:0 nanosecond:0];
}

int main(void) {
    @autoreleasepool {
        NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
        calendar.timeZone = [NSTimeZone timeZoneWithName:@"America/New_York"];
        NSDate *start = date(calendar, 1, 31);
        NSDate *tomorrow = SGSnoozeEndDate(SGSnoozeDay, start, calendar);
        NSDate *nextWeek = SGSnoozeEndDate(SGSnoozeWeek, start, calendar);
        NSDate *nextMonth = SGSnoozeEndDate(SGSnoozeMonth, start, calendar);
        HARNESS_CHECK([tomorrow isEqual:date(calendar, 2, 1)]);
        HARNESS_CHECK([nextWeek isEqual:date(calendar, 2, 7)]);
        HARNESS_CHECK([nextMonth isEqual:date(calendar, 2, 29)]);
        HARNESS_CHECK([SGSnoozeEndDate(SGSnoozeDay, date(calendar, 3, 9), calendar) isEqual:date(calendar, 3, 10)]);
        HARNESS_CHECK(!SGSnoozeEndDate(SGSnoozeEnd, start, calendar));

        NSString *suite = [@"com.spotifix.test.snooze." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:suite];
        NSString *uri = @"spotify:track:0123456789abcdefghijkl";
        NSString *qualified = [uri stringByAppendingString:@"?context=album"];
        HARNESS_CHECK(!SGChangeSnooze(prefs,nil,uri,nil,nil,start,tomorrow,nil));
        HARNESS_CHECK(!SGChangeSnooze(prefs,@"A",@"spotify:episode:0123456789abcdefghijkl",nil,nil,start,tomorrow,nil));
        HARNESS_CHECK(!SGChangeSnooze(prefs,@"A",uri,nil,nil,start,start,nil));
        HARNESS_CHECK(SGChangeSnooze(prefs,@"A",qualified,@"Song",@"Artist",start,tomorrow,nil));
        NSDictionary *entry = SGSnoozeEntry(prefs,@"A",uri,start);
        HARNESS_CHECK([entry[@"title"] isEqual:@"Song"] && [entry[@"artist"] isEqual:@"Artist"]);
        HARNESS_CHECK(!SGSnoozeEntry(prefs,@"B",uri,start) && !SGSnoozeEntry(prefs,@"A",uri,tomorrow));
        HARNESS_CHECK(SGChangeSnooze(prefs,@"B",uri,nil,nil,start,nextMonth,nil));
        HARNESS_CHECK(SGChangeSnooze(prefs,@"A",uri,nil,nil,start,nextWeek,entry));
        HARNESS_CHECK(!SGChangeSnooze(prefs,@"A",uri,nil,nil,start,nil,entry));
        HARNESS_CHECK(SGSnoozeList(prefs,@"A",tomorrow).count == 1);
        SGPruneSnoozes(prefs,@"A",nextWeek);
        HARNESS_CHECK(![prefs dictionaryForKey:SGKeySongSnooze][@"A"]);
        entry = SGSnoozeEntry(prefs,@"B",qualified,nextWeek);
        HARNESS_CHECK(entry && SGChangeSnooze(prefs,@"B",uri,nil,nil,nextWeek,nil,entry));
        HARNESS_CHECK(![prefs objectForKey:SGKeySongSnooze]);
        [prefs setObject:@{@"A":@{uri:@{@"until":@"forever"}}, @"B":@12} forKey:SGKeySongSnooze];
        HARNESS_CHECK(!SGSnoozeEntry(prefs,@"A",uri,start) && !SGSnoozeList(prefs,@"B",start).count);
        [prefs removePersistentDomainForName:suite];
        puts("PASS snooze calendar, account isolation, extension, stale undo and expiry");
    }
    return 0;
}
