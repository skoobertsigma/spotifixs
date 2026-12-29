#import <Foundation/Foundation.h>

// Main thread. Spotify owns the transport and may replace it between sessions.
BOOL SGLocalMusicTransportAvailable(void);

// Read-only LocalFiles methods only. Completion is asynchronous on main, with
// nil for a missing endpoint, error, timeout or superseded session. Call the
// returned block on main to cancel the query and suppress its completion.
dispatch_block_t SGLocalMusicQuery(NSString *method, NSData *payload, void (^reply)(NSData *));
