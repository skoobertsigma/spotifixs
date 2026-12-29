#import "LocalMusicIndex.h"

// The device player owns selections which Spotify cannot yet address by URI.
// All UI and transport entry points are main-thread only.
extern NSNotificationName const SGLocalDevicePlayerDidChange;

@interface SGLocalDevicePlayer : NSObject
+ (instancetype)sharedPlayer;
@property (nonatomic, readonly, strong) SGLocalMusicSong *currentSong;
@property (nonatomic, readonly, copy) NSArray<SGLocalMusicSong *> *songs;
@property (nonatomic, readonly) NSUInteger currentIndex;
@property (nonatomic, readonly) BOOL playing, loading;
@property (nonatomic, readonly) NSTimeInterval duration, position;
- (void)playSongs:(NSArray<SGLocalMusicSong *> *)songs shuffle:(BOOL)shuffle start:(NSUInteger)index done:(void (^)(NSError *))done;
- (void)enqueue:(SGLocalMusicSong *)song next:(BOOL)next;
- (void)playIndex:(NSUInteger)index;
- (void)toggle;
- (void)skipForward;
- (void)skipBack;
- (void)seekTo:(NSTimeInterval)position;
- (void)stop;
@end
