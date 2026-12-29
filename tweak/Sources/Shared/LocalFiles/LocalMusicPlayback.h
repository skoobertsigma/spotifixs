#import "LocalMusicIndex.h"

// Comparison only. Preserve the original filename for file I/O and registry keys.
NSString *SGLocalMusicPathKey(NSString *path);

extern NSNotificationName const SGLocalMusicPlaybackDidChangeNotification;
extern NSNotificationName const SGLocalMusicSkippedSongsNotification;
typedef NS_ENUM(NSInteger, SGLocalMusicError) {
    SGLocalMusicUnavailable = 1,
    SGLocalMusicIndexing,
    SGLocalMusicRemote,
    SGLocalMusicAmbiguous,
};
BOOL SGLocalMusicNeedsSettings(NSError *error);
BOOL SGLocalMusicSupportsVersion(NSString *version);
NSString *SGLocalMusicFailureMessage(NSError *error);
BOOL SGLocalMusicObservationContract(Class stateClass, Class trackClass);

// A new session may report the same load again, always with its original file identity.
@class SGAccountScope;
@interface SGLocalMusicObservations : NSObject
- (NSDictionary *)captureURI:(NSString *)uri path:(NSString *)path playbackID:(id)playbackID
                     session:(SGAccountScope *)session readIdentity:(NSArray *(^)(void))readIdentity;
- (NSDictionary *)verifiedObservation:(NSDictionary *)observation currentIdentity:(NSArray *)identity;
@end

BOOL SGLocalMusicPlaybackAvailable(void);
BOOL SGLocalMusicQueueAvailable(void);
// One snapshot per index reload or playback command. Never reuse it for a later request.
NSDictionary *SGLocalMusicPlaybackMappings(void);
NSString *SGLocalMusicVerifiedURI(NSDictionary *mappings, NSString *name, NSArray *identity);
BOOL SGLocalMusicCanPlaySongs(NSArray<SGLocalMusicSong *> *songs);
// Main-thread commands. Queue operations deliberately accept exactly one song.
// Ordered playback keeps the whole context and starts at startIndex. Shuffle picks its own start.
void SGLocalMusicPlay(NSArray<SGLocalMusicSong *> *songs, BOOL shuffle, NSUInteger startIndex, void (^done)(NSError *));
void SGLocalMusicQueue(SGLocalMusicSong *song, BOOL next, void (^done)(NSError *));
