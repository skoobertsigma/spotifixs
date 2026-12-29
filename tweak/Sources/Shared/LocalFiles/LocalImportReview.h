#import "Settings/SGPage.h"
#import "LocalMusicIndex.h"

// The picker creates this page before returning its security-scoped URLs.
// File coordination and the supplied copy operation both run off main.
@interface SGLocalImportReviewPage : SGPage
- (instancetype)initWithURLs:(NSArray<NSURL *> *)urls copyFile:(BOOL (^)(NSURL *))copyFile
                    finished:(void (^)(NSUInteger imported, NSArray<NSString *> *failed))finished;
@property (nonatomic, readonly, copy) NSArray<SGLocalMusicSong *> *songs;
@property (nonatomic, readonly, copy) NSIndexSet *selection;
- (void)confirmImport;
- (void)cancelImport;
@end
