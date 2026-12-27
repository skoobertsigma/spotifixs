#import <Foundation/Foundation.h>

// The Swift implementation is present in the iOS tweak. Standalone tools
// without MusicKit keep their existing optional catalogue credential.
@protocol SGArtistMusicKitBridge
+ (BOOL)authorized;
+ (void)connect:(void (^)(NSInteger status))done;
+ (void)send:(NSURLRequest *)request reply:(void (^)(NSData *, NSHTTPURLResponse *, NSInteger))reply;
@end

static inline Class<SGArtistMusicKitBridge> SGArtistKit(void) {
    return (Class<SGArtistMusicKitBridge>)NSClassFromString(@"SGArtistMusicKit");
}
