#import "LocalMusicIndex.h"

// Resolve a selection using Spotify's on-device Local Files index. Known assignments
// have already been checked against the import registry and physical file identities.
// Main queue only. The returned block cancels any pending queries and delivery.
typedef void (^SGLocalMusicResolved)(NSDictionary<NSString *, NSString *> *byName, NSSet<NSString *> *conflicts);
dispatch_block_t SGLocalMusicResolve(NSArray<SGLocalMusicSong *> *songs, NSURL *folder,
                                     NSDictionary<NSString *, NSString *> *known, SGLocalMusicResolved done);
