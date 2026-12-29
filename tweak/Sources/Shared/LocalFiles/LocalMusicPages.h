#import "Settings/SGPage.h"
#import "LocalMusicIndex.h"

UIViewController *SGLocalMusicLibraryPage(BOOL allSongs);
// Audio copies and in-place folders use separate Files picker modes.
void SGLocalAudioPresentPicker(UIViewController *presenter, BOOL folder);

// A supplied snapshot is useful for previews; live pages use the shared store instead.
@interface SGLocalMusicPage : SGPage
// The Your Library entry keeps a shortcut to Spotify's original list.
@property (nonatomic, copy) dispatch_block_t openSpotifyList;
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray<NSString *> *)key;
@end
