#import "Shared/SmartPlaylists/SGSmartRules.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "../harness-fail.h"
#import <stdio.h>

@implementation SGPlay
@end

static NSString *const first = @"spotify:track:0000000000000000000001";
static NSString *const second = @"spotify:track:0000000000000000000002";

static SGPlay *play(NSString *uri, int64_t end) {
    SGPlay *p = [SGPlay new];
    p.uri = uri;
    p.end = end;
    p.title = @"Night";
    p.artist = @"LUMIÈRE";
    return p;
}

static NSDictionary *like(NSString *uri, NSString *when) {
    return @{@"added_at": when, @"track": @{@"uri": uri, @"name": @"Night",
        @"artists": @[@{@"name": @"Lumière"}, @{@"name": @"Conductor"}]}};
}

static void testStore(NSMutableDictionary *draft) {
    NSURL *directory = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    NSURL *one = [directory URLByAppendingPathComponent:@"one.plist"], *two = [directory URLByAppendingPathComponent:@"two.plist"];
    HARNESS_CHECK(!SGSmartRead(nil));
    HARNESS_CHECK([SGSmartRead(one) isEqual:@[]]);
    HARNESS_CHECK(SGSmartWrite(one, nil, draft));
    HARNESS_CHECK([SGSmartRead(two) isEqual:@[]]);
    NSDictionary *original = SGSmartRead(one).firstObject;
    HARNESS_CHECK([original isEqual:draft]);
    HARNESS_CHECK(!SGSmartWrite(one, nil, draft));
    draft[@"name"] = @"Revisited";
    HARNESS_CHECK(SGSmartWrite(one, original, draft));
    HARNESS_CHECK(!SGSmartWrite(one, original, nil));
    HARNESS_CHECK([SGSmartRead(one).firstObject isEqual:draft]);
    HARNESS_CHECK(SGSmartWrite(one, draft, nil));
    HARNESS_CHECK([SGSmartRead(one) isEqual:@[]]);
    HARNESS_CHECK([@[@"broken"] writeToURL:two error:nil]);
    HARNESS_CHECK(!SGSmartRead(two) && !SGSmartWrite(two, nil, draft));
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:directory error:nil]);
}

int main(void) {
    @autoreleasepool {
        NSMutableDictionary *rule = [@{@"name": @"From my library", @"source": @"likes", @"artist": @"lumiere",
            @"liked": @"2023", @"days": @"", @"minimum": @"", @"id": NSUUID.UUID.UUIDString} mutableCopy];
        testStore(rule);
        HARNESS_CHECK(!SGSmartValidField(@"liked", @"2023-02-29"));
        HARNESS_CHECK(!SGSmartValidField(@"name", @"   ") && !SGSmartValidField(@"days", @"-4"));
        HARNESS_CHECK(!SGSmartUsesHistory(rule));

        NSUInteger next = 0, total = 0;
        NSDictionary *a = like(first, @"2024-01-01T01:00:00Z"), *b = like(second, @"2024-02-02T02:00:00.123Z");
        NSArray *likes = SGSmartParseLikes(@{@"offset": @0, @"total": @5, @"items": @[a, b, a, @{@"track": NSNull.null}]},
                                             0, &next, &total);
        HARNESS_CHECK(likes.count == 3 && next == 4 && total == 5);
        HARNESS_CHECK(!SGSmartParseLikes(@{@"offset": @4, @"total": @5, @"items": @[]}, next, &next, &total));
        HARNESS_CHECK(!SGSmartParseLikes(@{@"offset": @4, @"total": @6, @"items": @[a]}, next, &next, &total));
        HARNESS_CHECK(!SGSmartParseLikes(@{@"offset": @4, @"total": @5, @"items": @[@{}]}, next, &next, &total));
        NSArray *end = SGSmartParseLikes(@{@"offset": @4, @"total": @5, @"items": @[like(@"spotify:episode:1", @"")]},
                                           next, &next, &total);
        HARNESS_CHECK(end && !end.count && next == total);

        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        calendar.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:-5 * 3600];
        int64_t now = 1750000000;
        NSArray *history = @[play(first, now - 4000000), play([first stringByAppendingString:@"?context=mock"], now - 1),
                             play(second, now - 5000000), play(second, now + 1), play(@"spotify:local:x", now - 1)];
        NSArray<SGSmartSong *> *rows = SGSmartMatches(rule, likes, nil, now, calendar);
        HARNESS_CHECK(rows.count == 1 && [rows.firstObject.uri isEqual:first]);
        rule[@"liked"] = @"2024-02-01";
        rule[@"artist"] = @"DUCT";
        rows = SGSmartMatches(rule, likes, nil, now, calendar);
        HARNESS_CHECK(rows.count == 1 && [rows.firstObject.uri isEqual:second]);
        rule[@"liked"] = @"";
        rule[@"days"] = @"30";
        HARNESS_CHECK(SGSmartUsesHistory(rule));
        rows = SGSmartMatches(rule, likes, history, now, calendar);
        HARNESS_CHECK(rows.count == 1 && [rows.firstObject.uri isEqual:second]);
        HARNESS_CHECK(!SGSmartMatches(rule, likes, @[play(@"", now - 2)], now, calendar).count);
        HARNESS_CHECK(SGSmartMatches(rule, likes, nil, now, calendar).count == 2);
        rule[@"minimum"] = @"1";
        HARNESS_CHECK(!SGSmartMatches(rule, likes, nil, now, calendar).count);
        rule[@"source"] = @"history";
        rule[@"artist"] = @"";
        rule[@"days"] = @"";
        rows = SGSmartMatches(rule, nil, history, now, calendar);
        HARNESS_CHECK(rows.count == 2 && [rows.firstObject.uri isEqual:first] && rows.firstObject.plays.count == 2);
        rule[@"minimum"] = @"2";
        HARNESS_CHECK(SGSmartMatches(rule, nil, history, now, calendar).count == 1);
        HARNESS_CHECK(!SGSmartMatches(rule, nil, @[play(@"", now - 1)], now, calendar).count);
        puts("PASS Smart Playlists storage, paging, time zones, matching and playback IDs");
    }
    return 0;
}
