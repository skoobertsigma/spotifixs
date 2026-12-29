#import <Foundation/Foundation.h>

// The caller serializes file access. A missing file is an empty collection.
// A malformed or inaccessible one returns nil and must not be overwritten.
BOOL SGBookmarkSongURI(NSString *uri);
NSArray<NSDictionary *> *SGReadBookmarks(NSURL *file);
BOOL SGChangeBookmark(NSURL *file, NSDictionary *record, BOOL remove);
