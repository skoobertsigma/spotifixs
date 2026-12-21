#import <UIKit/UIKit.h>

// A separate, short-lived Spotify grant for one conversation. All callbacks are on main.
@interface SGEchoSpotify : NSObject
@property (nonatomic, readonly) BOOL connected;
+ (NSString *)redirectURI;
- (void)connect:(NSString *)clientID window:(UIWindow *)window done:(void (^)(BOOL ok))done;
// Results are aligned with the draft. Empty strings mean no confident match.
- (void)match:(NSArray<NSArray<NSString *> *> *)songs
     progress:(void (^)(NSUInteger count))progress
         done:(void (^)(NSArray<NSString *> *uris, NSInteger status))done;
// A link with added == NO means the playlist exists but insertion could not be confirmed.
- (void)save:(NSString *)name uris:(NSArray<NSString *> *)uris done:(void (^)(NSURL *link, BOOL added, NSInteger status))done;
@end
