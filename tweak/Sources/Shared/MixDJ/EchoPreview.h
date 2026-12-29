#import <Foundation/Foundation.h>
@class SGModRow;

// A draft never changes the queue. On confirmation, the live DJ validates
// both the playback identity and every choice against the current ranking.
@interface SGEchoPreview : NSObject
@property (nonatomic, copy) NSArray *identity;
@property (nonatomic, copy) NSString *queuedTitle;
@property (nonatomic, copy) NSDictionary<NSString *, NSDictionary *> *info;
@property (nonatomic, copy) NSArray<NSString *> *pool, *choices;
@end

SGModRow *SGEchoPreviewRow(void);
SGEchoPreview *SGEchoPreviewSnapshot(void);
BOOL SGEchoPreviewCommit(SGEchoPreview *draft);
BOOL SGEchoPreviewAllowed(NSString *uri, NSDictionary *info);
BOOL SGEchoPreviewFitsRotation(NSArray<NSString *> *choices, NSDictionary *info);
