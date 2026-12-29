#import "../harness-fail.h"
#import "ArtistSkip.inc"

@interface FixtureSong : NSObject
@property (nonatomic, copy) NSString *URI, *UID;
@end
@implementation FixtureSong
@end
@interface FixturePlayer : NSObject
@property (nonatomic, strong) FixtureSong *track;
@property (nonatomic) NSUInteger skips;
@end
@implementation FixturePlayer
- (id)state { return self; }
- (void)skipToNextTrack { self.skips++; }
@end

static FixturePlayer *player;
static NSString *hidden, *permanent;
NSString *const SGArtistURI = @"uri";
BOOL SGFlag(NSString *key, BOOL fallback) { return NO; }
BOOL SGArtistBlocked(NSString *uri) { return NO; }
BOOL SGSongBlocked(NSString *uri) { return [permanent isEqual:uri]; }
NSDictionary *SGBlockedSongs(void) { return permanent ? @{permanent:@[]} : @{}; }
NSArray *SGBlockedArtists(void) { return @[]; }
NSArray *SGArtistsOfTrack(id track) { return @[]; }
NSString *SGURIString(id value) { return value; }
SPTPlayerState *SGPlayerState(void) { return (id)player; }
id<SPTPlayer> SGPublishedPlayer(void) { return (id)player; }
BOOL SGCurrentPlayerPublication(SPTPlayerState *state, id<SPTPlayer> *source) {
    *source = (id)player;
    return state == (id)player;
}
static BOOL lookup(NSString *uri) { return [hidden isEqual:uri]; }

static void drain(NSUInteger count) {
    __block BOOL done = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!done && limit.timeIntervalSinceNow > 0) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    HARNESS_CHECK(done && player.skips == count);
}

int main(void) {
    @autoreleasepool {
        observer = [SGSkipObserver new];
        player = [FixturePlayer new];
        player.track = [FixtureSong new];
        player.track.UID = @"1";
        player.track.URI = @"spotify:track:0123456789abcdefghijkl";
        hidden = player.track.URI;
        SGUpdateSongSnoozes(lookup, hidden);
        hidden = nil;
        SGUpdateSongSnoozes(NULL, nil);
        drain(0); // Undo before the queued skip.
        hidden = player.track.URI;
        SGUpdateSongSnoozes(lookup, hidden);
        drain(1);
        permanent = hidden;
        hidden = nil;
        SGUpdateSongSnoozes(NULL, nil);
        [observer listsChangedForSong:permanent artist:nil];
        drain(1); // No repeat for this occurrence.
        for (NSUInteger i = 2; i <= 6; ++i) {
            player.track.UID = @(i).stringValue;
            player.track.URI = i % 2 ? @"spotify:track:1123456789abcdefghijkl" : permanent;
            hidden = i % 2 ? player.track.URI : nil;
            SGUpdateSongSnoozes(lookup, nil);
            [observer playerStateDidReport:SGPlayerState()];
            drain(MIN(i, 5)); // The permanent and temporary blocks share a budget.
        }
        puts("PASS queued undo, permanent blocks, occurrence identity and shared skip budget");
    }
    return 0;
}
