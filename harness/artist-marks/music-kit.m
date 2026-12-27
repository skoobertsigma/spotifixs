// Exercise the production scheduler against a controlled MusicKit response.
// No system prompt, live artist data or Apple account is involved.
#import "Shared/AnimatedArtwork/SGArtistMusicKit.h"
#import "Shared/AnimatedArtwork/SGMarkProvider.h"
#import "Core/SGPrefs.h"

static BOOL authorized;
static NSUInteger calls, generation;
static void check(BOOL value, const char *reason) {
    if (!value) { fprintf(stderr, "MusicKit transport failed: %s\n",reason); exit(1); }
}
NSUInteger SGMarkGeneration(void) { return generation; }
BOOL SGFlag(NSString *key, BOOL fallback) { return NO; }

@interface SGArtistMusicKit : NSObject <SGArtistMusicKitBridge>
@end
@implementation SGArtistMusicKit
+ (BOOL)authorized { return authorized; }
+ (void)connect:(void (^)(NSInteger))done { check(NO,"unexpected prompt"); }
+ (void)send:(NSURLRequest *)request reply:(void (^)(NSData *, NSHTTPURLResponse *, NSInteger))reply {
    check(![request valueForHTTPHeaderField:@"Authorization"] && ![request valueForHTTPHeaderField:@"Cookie"],
          "unexpected authentication or cookie header");
    check([request.URL.host isEqual:@"api.music.apple.com"] && !request.allowsConstrainedNetworkAccess,
          "unexpected host or low data policy");
    calls++;
    reply([@"{}" dataUsingEncoding:NSUTF8StringEncoding],nil,200);
    reply(nil,nil,503); // A late reply must not notify the listeners twice.
}
@end

int main(void) {
    @autoreleasepool {
        NSURL *url = [NSURL URLWithString:@"https://api.music.apple.com/v1/catalog/us/artists/1234?extend=editorialArtwork"];
        dispatch_semaphore_t finished = dispatch_semaphore_create(0);
        dispatch_async(SGMarkQueue(), ^{
            authorized = YES;
            __block NSInteger count = 0;
            SGMarkHTTPReply complete = ^(NSData *data, NSInteger status) {
                check(++count <= 2 && data.length==2 && status==200 && calls==1,"deduplication");
                if (count == 2) {
                    authorized = NO;
                    SGMarkGET(url,nil,^(NSData *empty,NSInteger denied) {
                        check(!empty && !denied && calls==1,"continued after permission revocation");
                        dispatch_semaphore_signal(finished);
                    });
                }
            };
            SGMarkGET(url,nil,complete);
            SGMarkGET(url,nil,complete);
        });
        check(!dispatch_semaphore_wait(finished,dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC)),"missing completion");
        puts("Native MusicKit request scheduling passed");
    }
    return 0;
}
