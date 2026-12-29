#import <UIKit/UIKit.h>
#import "Shared/LocalFiles/LocalMusicIndex.h"

#define SGKeyLocalArtistLinks @"spotifyglass.localfiles.artistLinks"

// One Spotify artist's live, on-device releases. All entry points are on main.
@interface SGLocalArtistCatalog : NSObject
@property (nonatomic, readonly) NSArray<SGLocalMusicGroup *> *albums;
@property (nonatomic, readonly) NSString *heading;
- (void)chooseArtist;
- (void)openAlbum:(SGLocalMusicGroup *)album;
- (NSOperation *)cover:(SGLocalMusicGroup *)album pixels:(NSUInteger)pixels completion:(void (^)(UIImage *))completion;
@end

SGLocalArtistCatalog *SGLocalArtistReleases(NSString *artistURI, NSString *name,
                                           NSArray<NSString *> *releaseTitles, dispatch_block_t changed);
