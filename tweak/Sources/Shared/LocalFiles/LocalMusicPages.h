#import "Settings/SGPage.h"
#import "LocalMusicIndex.h"

UIViewController *SGLocalMusicLibraryPage(BOOL allSongs);
typedef NS_ENUM(NSUInteger, SGLocalAudioImportMode) {
    SGLocalAudioImportFiles,
    SGLocalAudioReviewFiles,
    SGLocalAudioReviewFolder,
};
void SGLocalAudioPresentPicker(UIViewController *presenter, SGLocalAudioImportMode mode);
void SGLocalAudioPaste(UIViewController *presenter);
void SGLocalAudioEnableDrop(UITableViewController *page);

// A supplied snapshot is useful for previews; live pages use the shared store instead.
@interface SGLocalMusicPage : SGPage
// The Your Library entry keeps a shortcut to Spotify's original list.
@property (nonatomic, copy) dispatch_block_t openSpotifyList;
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray<NSString *> *)key;
@end
