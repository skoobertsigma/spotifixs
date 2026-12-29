#import <Foundation/Foundation.h>

@class SGLocalMusicSong;

@interface SGDuplicateFile : NSObject
@property (nonatomic, copy, readonly) NSString *name, *title, *artist, *album;
@property (nonatomic, copy, readonly) NSArray<NSNumber *> *identity;
@property (nonatomic, readonly) int64_t seconds, size;
@end

@interface SGDuplicateGroup : NSObject
@property (nonatomic, readonly) BOOL identical;
@property (nonatomic, copy, readonly) NSArray<SGDuplicateFile *> *files;
@end

@interface SGDuplicateScan : NSObject
@property (nonatomic, readonly) BOOL incomplete;
@property (nonatomic, copy, readonly) NSArray<SGDuplicateGroup *> *matches;
@end

// Off main, using the immutable index snapshot published by SGLocalMusicStore.
SGDuplicateScan *SGFindLocalDuplicates(NSArray<SGLocalMusicSong *> *songs, NSURL *folder,
    NSUserDefaults *store, NSOperation *operation);

// The caller has confirmed one particular pair. No bulk removal. Revalidate
// their tags, import registrations, identities and relationship before deletion.
BOOL SGRemoveLocalDuplicate(SGDuplicateGroup *group, SGDuplicateFile *keep, SGDuplicateFile *remove,
    NSArray<SGLocalMusicSong *> *songs, NSURL *folder, NSUserDefaults *store);
