// Exercise the same queue copy, occurrence matching and acknowledgement as the app.
#import "Shared/ListeningTools/QueueOrder.m"
#import "../harness-fail.h"

static SGAccountScope *activeAccount;
@implementation SGAccountScope
+ (instancetype)current { return activeAccount; }
@end
@interface SPTCommandOptions : NSObject
@end
@implementation SPTCommandOptions
@end
@interface TestTrack : NSObject
@property(nonatomic, copy) NSString *URI, *provider, *UID;
@end
@implementation TestTrack
@end
@interface TestState : NSObject
@property(nonatomic, copy) NSString *contextURI;
@property(nonatomic, copy) NSArray *future;
@property(nonatomic, strong) SPTPlayerTrack *track;
@end
@implementation TestState
@end

static TestState *state;
static BOOL remote;
static unsigned writes;
@interface TestQueue : NSObject <SGListeningSnapshot>
@property(nonatomic, strong) SPTPlayerTrack *track;
@property(nonatomic, copy) NSArray *nextTracks;
@property(nonatomic) NSInteger revision;
@end
@implementation TestQueue
- (id)copyWithZone:(NSZone *)zone {
    TestQueue *copy = [TestQueue new];
    copy.track = self.track;
    copy.nextTracks = self.nextTracks;
    copy.revision = self.revision;
    return copy;
}
- (void)fetchQueue:(void (^)(id<SGListeningSnapshot>))callback on:(dispatch_queue_t)queue {
    callback(self);
}
- (id)setQueue:(TestQueue *)copy options:(id)options {
    HARNESS_CHECK(options && copy != self && copy.revision == 78);
    writes++;
    state.future = [copy.nextTracks subarrayWithRange:NSMakeRange(0, state.future.count)];
    HARNESS_CHECK(copy.nextTracks.lastObject == self.nextTracks.lastObject);
    return nil;
}
@end
static TestQueue *player;
NSString *SGURIString(id uri) { return uri; }
SPTPlayerState *SGPlayerState(void) { return (id)state; }
id<SPTPlayer> SGPublishedPlayer(void) { return (id)player; }
BOOL SGPlayerPlaybackIsRemote(void) { return remote; }

static TestTrack *song(NSString *title, NSString *uid, NSString *source) {
    TestTrack *song = [TestTrack new];
    song.URI = [@"spotify:track:" stringByAppendingString:title];
    song.UID = uid;
    song.provider = source;
    return song;
}

int main(void) {
    @autoreleasepool {
        activeAccount = [SGAccountScope new];
        state = [TestState new];
        state.contextURI = @"spotify:album:sample";
        state.track = (id)song(@"current", @"0", @"context");
        TestTrack *a = song(@"A", @"1", @"queue"), *b = song(@"B", @"2", @"queue");
        TestTrack *second = song(@"A", @"3", @"queue"), *c = song(@"C", @"4", @"context");
        state.future = @[a, second, b, NSNull.null, c];
        player = [TestQueue new];
        player.revision = 78;
        player.track = state.track;
        player.nextTracks = [state.future arrayByAddingObject:song(@"tail", @"5", @"autoplay")];
        NSArray *before = @[a.URI, a.URI, b.URI, @"", c.URI];
        NSArray *after = @[b.URI, a.URI, a.URI, @"", c.URI];
        HARNESS_CHECK(!ordered(player.nextTracks, before, @[c.URI, a.URI, b.URI, @"", a.URI]));
        HARNESS_CHECK(!ordered(player.nextTracks, before, @[b.URI, b.URI, a.URI, @"", c.URI]));
        HARNESS_CHECK(!ordered(player.nextTracks, before, @[a.URI, a.URI, @"", b.URI, c.URI]));
        HARNESS_CHECK(!sameOccurrence(a, second));
        TestState *old = [TestState new];
        old.track = state.track;
        old.contextURI = state.contextURI;
        old.future = @[second, a, b, NSNull.null, c];
        HARNESS_CHECK(!SGListeningQueueStillCurrent((id)old));
        old.future = state.future;
        HARNESS_CHECK(SGListeningQueueStillCurrent((id)old));
        remote = YES;
        __block int callbacks = 0;
        SGListeningApplyOrder(before, after, ^(BOOL ok) { callbacks++; HARNESS_CHECK(!ok); });
        remote = NO;
        NSArray *original = player.nextTracks;
        player.nextTracks = @[second, a, b, NSNull.null, c];
        SGListeningApplyOrder(before, after, ^(BOOL ok) { callbacks++; HARNESS_CHECK(!ok); });
        HARNESS_CHECK(callbacks == 2 && !writes);
        player.nextTracks = original;
        SGListeningApplyOrder(before, after, ^(BOOL ok) { callbacks++; HARNESS_CHECK(ok); });
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.7]];
        HARNESS_CHECK(callbacks == 3 && writes == 1 && player.nextTracks == original);
        HARNESS_CHECK(([state.future isEqual:@[b, second, a, NSNull.null, c]]));
        puts("Listening tools queue checks passed");
    }
}
