#import <Foundation/Foundation.h>

@class SGAccountScope, SGSmartSong;

// One refresh owned by the displayed playlist. Release it to cancel.
// Progress and completion are on main. A failed page invalidates the batch.
@interface SGSmartLikes : NSObject
- (void)load:(SGAccountScope *)account progress:(void (^)(NSUInteger scanned, NSUInteger total))progress
        done:(void (^)(NSArray<SGSmartSong *> *likes, NSInteger status))done;
@end
