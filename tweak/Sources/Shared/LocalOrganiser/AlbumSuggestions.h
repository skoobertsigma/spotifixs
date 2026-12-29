#import "Shared/LocalFiles/LocalMusicIndex.h"

// A proposal is tied to the immutable index that was scanned. A nonempty editions
// list means only the album title may change, never the performers on its tracks.
@interface SGAlbumSuggestion : NSObject
@property (nonatomic, readonly, copy) NSArray<SGLocalMusicSong *> *songs;
@property (nonatomic, readonly, copy) NSArray<NSString *> *editions;
@property (nonatomic, readonly, copy) NSString *album, *artist;
@property (nonatomic, readonly) BOOL needsAlbum, needsArtist;
- (BOOL)wouldChange:(SGLocalMusicSong *)song album:(NSString *)album artist:(NSString *)artist;
// Main thread. Return NO on a stale review, a failed write or an empty change.
- (BOOL)saveInIndex:(SGLocalMusicIndex *)current selected:(NSIndexSet *)selection
              album:(NSString *)album artist:(NSString *)artist;
@end

@interface SGAlbumSuggestions : NSObject
@property (nonatomic, readonly, copy) NSArray<SGAlbumSuggestion *> *items;
@property (nonatomic, readonly) BOOL skipped;
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index;
@end
