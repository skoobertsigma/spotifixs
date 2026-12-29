#import <Foundation/Foundation.h>

@class SGAccountScope;
// The latest tap supersedes any earlier jump. A seek is issued only after
// the initiating player reports the requested track ready on this iPhone.
void SGPlayBookmark(NSDictionary *record, SGAccountScope *account, dispatch_block_t failed);
