// A candidate belongs to one card. No sample is built while the settings index
// is being collected, and the real player never sees the proposed values.
#import "LyricsLook.h"
#import "LyricsText.h"

@interface SGRLyricsPreviewOptions : NSObject
@property (nonatomic) SGRLyricsLook look;
@property (nonatomic) SGRLyricsDrawingStyle drawingStyle;
@property (nonatomic) SGRLyricsColorMode colorMode;
@property (nonatomic, readonly) UIColor *cover;
@property (nonatomic) SGRLyricsText text;
@property (nonatomic) NSInteger weight; // -1 for the ordinary sample without extra texts
- (UIView *)viewWithSize:(CGSize)size;
@end
