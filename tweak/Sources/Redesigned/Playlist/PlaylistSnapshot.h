#import "Redesigned/BulkTranslation/BulkTracks.h"

// A whole context, independent of the visible cells, sort and search filter.
@interface SGRPlaylistSnapshot : NSObject
@property (nonatomic, readonly) NSURL *nextURL;
@property (nonatomic, readonly) NSArray<NSString *> *songs;
@property (nonatomic, readonly) NSDictionary<NSString *, NSArray<NSString *> *> *labels;
- (instancetype)initWithURI:(NSString *)uri;
- (BOOL)consume:(id)response;
@end
