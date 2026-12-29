// Use the real history keys and caller-facing API, with a controlled snapshot.
#import "Shared/TrueShuffle/TrueShuffle.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "../harness-fail.h"

@interface SGShuffleLogFixture : NSObject
@property (nonatomic, copy) NSArray<SGPlay *> *plays;
@property (nonatomic) NSUInteger playsGeneration, loads;
@end

@implementation SGShuffleLogFixture
- (void)loadWithCompletion:(dispatch_block_t)ready { self.loads++; ready(); }
- (NSArray *)playsFromIndex:(NSUInteger)start {
    return [self.plays subarrayWithRange:NSMakeRange(start, self.plays.count - start)];
}
@end

static SGShuffleLogFixture *fixture;
SGPlayLog *SGListeningLog(void) { return (SGPlayLog *)fixture; }

static SGPlay *played(NSString *uri, NSString *title, int days) {
    SGPlay *play = [SGPlay new];
    play.uri = uri;
    play.title = title;
    play.artist = @"ARTIST";
    play.end = (int64_t)NSDate.date.timeIntervalSince1970 - days * 86400;
    return play;
}

static NSArray *asyncResult(NSArray *tracks, BOOL erase) {
    __block NSArray *answer;
    SGTrueShuffleOrderAsync(tracks, ^(NSArray *order) {
        HARNESS_CHECK(NSThread.isMainThread);
        answer = order;
    });
    if (erase) fixture.playsGeneration++;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!answer && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    }
    HARNESS_CHECK(answer);
    return answer;
}

int main(void) {
    @autoreleasepool {
        fixture = [SGShuffleLogFixture new];
        fixture.plays = @[played(@"b", @"different name", 0), played(@"", @"SONG", 2),
                          played(@"b", @"different name", 90), played(@"other", @"fresh", 0)];
        NSArray *tracks = @[
            @{@"uri": @"b", @"artist": @"Artist", @"section": @1},
            @{@"uri": @"c", @"artist": @"artist", @"title": @"song", @"section": @1},
            @{@"uri": @"a", @"artist": @"artist", @"title": @"fresh", @"section": @1},
            @{@"uri": @"b", @"section": @2},
            @{@"uri": @"b", @"section": @3},
            @{@"uri": @"e", @"section": @3},
            @{@"uri": @"b", @"section": @3}
        ];
        NSArray *expected = @[@"a", @"c", @"b", @"b", @"b", @"e", @"b"];
        HARNESS_CHECK([SGTrueShuffleOrder(tracks) isEqual:expected]);
        HARNESS_CHECK([asyncResult(tracks, NO) isEqual:expected]);
        HARNESS_CHECK(!asyncResult(tracks, YES).count && fixture.loads == 2);
        HARNESS_CHECK(!SGTrueShuffleOrder(@[@{@"uri": @""}]).count);
        HARNESS_CHECK(!SGTrueShuffleOrder(@[]).count);
        HARNESS_CHECK([SGTrueShuffleOrder(@[@{@"uri": @"a"}]) isEqual:@[@"a"]]);
        puts("True Shuffle history, section boundaries and stale results passed");
    }
    return 0;
}
