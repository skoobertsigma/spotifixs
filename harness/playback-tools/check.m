#import <Foundation/Foundation.h>
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import "eligible.inc"
#import "link.inc"
#include "../harness-fail.h"

int main(void) {
    @autoreleasepool {
        NSArray *a = @[@"a", @"queue", @"one"], *b = @[@"a", @"queue", @"two"];
        NSArray *c = @[@"c", @"context", @"three"];
        NSArray *before = @[a, b, c];
        HARNESS_CHECK(eligible(before, (@[b, a, c])));
        HARNESS_CHECK(eligible(before, (@[a, c])));
        HARNESS_CHECK(!eligible(before, (@[a, b])));
        HARNESS_CHECK(!eligible(before, (@[a, a, c])));
        HARNESS_CHECK(!eligible(before, before));
        HARNESS_CHECK(!eligible(before, nil));
        HARNESS_CHECK(!eligible(before, (@[a, b, c, a])));
        HARNESS_CHECK([linkURI(@"https://open.spotify.com/track/0000000000000000000001?si=abc") isEqual:@"spotify:track:0000000000000000000001"]);
        HARNESS_CHECK([linkURI(@" spotify:album:0000000000000000000001 ") isEqual:@"spotify:album:0000000000000000000001"]);
        HARNESS_CHECK(!linkURI(@"https://example.com/track/0000000000000000000001"));
        HARNESS_CHECK(!linkURI(@"spotify:playlist:0000000000000000000001"));
        HARNESS_CHECK(!linkURI(@"spotify:album:short"));
        puts("Queue Undo and detour link validation passed");
    }
    return 0;
}
