#import "LocalMusicIndex.h"

// The grid shares the page's vertical scroll view, so only visible rows ever decode art.
@interface SGLocalMusicAlbumRow : UITableViewCell
- (void)showAlbums:(NSArray<SGLocalMusicGroup *> *)albums from:(NSUInteger)start columns:(NSUInteger)columns
            select:(void (^)(SGLocalMusicGroup *))select;
- (void)loadArtwork;
- (void)cancelArtwork;
@end

@interface SGLocalMusicShelf : UITableViewCell
- (void)showAlbums:(NSArray<SGLocalMusicGroup *> *)albums select:(void (^)(SGLocalMusicGroup *))select;
@end
