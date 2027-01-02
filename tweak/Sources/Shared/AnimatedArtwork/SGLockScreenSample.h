#import <UIKit/UIKit.h>

// The same fictional track in both previews.
extern NSString *const SGLockSampleTitle, *const SGLockSampleArtist;
typedef struct { __unsafe_unretained NSString *line, *next, *translation; } SGLockSampleLine;
extern const SGLockSampleLine SGLockSampleLines[3];

// A single, passive lock screen for both the media artwork and Live Activity
// galleries. The caller supplies a self-sizing card and optional artwork.
@interface SGLockScreenSample : UIView
- (instancetype)initWithSize:(CGSize)size card:(UIView *)card;
@property (nonatomic, readonly) UIImageView *wallpaper;
@property (nonatomic, readonly) UIImageView *picture;
@property (nonatomic) BOOL squareCover;
@end

// The media artwork gallery renders a local clip frame and a mock player.
UIView *SGLockArtworkSample(NSString *key, NSInteger index, CGSize size);
