#import "SGPortNativeCard.h"

@interface SGPortCinemaCard : NSObject
@property(nonatomic,readonly) UIImage *cover;
// Only built-in designs with a picture have a safe area for animation.
@property(nonatomic,readonly) NSString *motionTheme;
- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover;
- (SGPortCardImageRequest)artworkRequest;
@end
