#import "LocalMusicIndex.h"

// A single snapshot drives both the visible results and the player's context.
// With no key the kind selects a library tab, otherwise it identifies a detail page.
@interface SGLocalMusicListing : NSObject
@property (nonatomic, readonly, strong) SGLocalMusicGroup *group;
@property (nonatomic, readonly, copy) NSArray<SGLocalMusicGroup *> *groups, *artistAlbums;
@property (nonatomic, readonly, copy) NSArray<SGLocalMusicSong *> *songs, *playable;
@property (nonatomic, readonly, copy) NSArray<NSArray<SGLocalMusicSong *> *> *discs;
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray *)key
                        query:(NSString *)query sort:(SGLocalMusicSort)sort;
@end
