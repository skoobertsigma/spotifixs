#import "DuplicateScan.h"
#import "DuplicateBytes.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalMusicIndex.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *pathKey(NSString *name) {
    return name.precomposedStringWithCanonicalMapping.lowercaseString;
}

static NSString *normalized(NSString *value) {
    NSMutableArray *words = [NSMutableArray array];
    for (NSString *word in [value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet])
        if (word.length) [words addObject:word];
    return pathKey([words componentsJoinedByString:@" "]);
}

static NSArray *editionKey(SGDuplicateFile *file) {
    NSString *artist = normalized(file.artist), *song = normalized(file.title);
    if (!artist.length || !song.length || [song isEqual:@"unknown"] || [song isEqual:@"unknown title"] ||
        !SGDuplicateSimilarLengths(file.seconds, file.seconds)) return nil;
    // A release year and a remaster suffix may vary. Keep live, remix,
    // acoustic and other recording labels significant.
    NSRange suffix = [song rangeOfString:@" (?:[-–—] |[(\\[])(?:[0-9]{4} )?remaster(?:ed)?(?: [0-9]{4})?[)\\]]?$"
                                  options:NSRegularExpressionSearch];
    if (suffix.location != NSNotFound) song = [song substringToIndex:suffix.location];
    return song.length ? @[artist, song] : nil;
}

@implementation SGDuplicateFile
- (instancetype)initWithSong:(SGLocalMusicSong *)song {
    if ((self = [super init])) {
        _name = song.name.copy;
        _title = song.title.copy ?: @"";
        _artist = song.artist.copy ?: @"";
        _album = song.album.copy ?: @"";
        _identity = song.fileIdentity.copy;
        _size = [_identity[2] longLongValue];
        _seconds = [SGLocalFileTags(song.metadataURI)[@"seconds"] longLongValue];
    }
    return self;
}
@end

@implementation SGDuplicateGroup
- (instancetype)initWithFiles:(NSArray *)files identical:(BOOL)identical {
    if ((self = [super init])) {
        _files = [files copy];
        _identical = identical;
    }
    return self;
}
@end

@interface SGDuplicateScan ()
@property (nonatomic, readwrite) BOOL incomplete;
@property (nonatomic, copy, readwrite) NSArray<SGDuplicateGroup *> *matches;
@end
@implementation SGDuplicateScan
@end

static BOOL safeName(NSString *name) {
    return [name isKindOfClass:NSString.class] && name.length && [name isEqual:name.lastPathComponent] &&
        ![name isEqual:@"."] && ![name isEqual:@".."] &&
        [name rangeOfString:@"\0" options:NSLiteralSearch].location == NSNotFound;
}

static BOOL sameFile(SGDuplicateFile *file, NSURL *folder) {
    return [file.identity isEqual:SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:file.name])];
}

// Also check the descriptor itself. A rename, symlink, hard link or same-size
// rewrite between the index read and the comparison must invalidate the row.
static FILE *openCopy(SGDuplicateFile *file, NSURL *folder) {
    if (!file || file.size <= 0 || !safeName(file.name)) return NULL;
    NSURL *url = [folder URLByAppendingPathComponent:file.name];
    int fd = open(url.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return NULL;
    struct stat st;
    if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_nlink == 1 &&
        [file.identity isEqual:@[@(st.st_dev), @(st.st_ino), @(st.st_size),
            @(st.st_mtimespec.tv_sec), @(st.st_mtimespec.tv_nsec), @(st.st_ctimespec.tv_sec), @(st.st_ctimespec.tv_nsec)]]) {
        FILE *stream = fdopen(fd, "rb");
        if (stream) return stream;
    }
    close(fd);
    return NULL;
}

static bool cancelled(void *operation) {
    return [(__bridge NSOperation *)operation isCancelled];
}

static SGDuplicateComparison compareFiles(SGDuplicateFile *a, SGDuplicateFile *b, NSURL *folder, NSOperation *operation) {
    FILE *left = openCopy(a, folder);
    FILE *right = openCopy(b, folder);
    SGDuplicateComparison answer = SGDuplicateUnreadable;
    if (left && right && ![a.identity isEqual:b.identity]) {
        answer = a.size == b.size ? SGDuplicateBytes(left, right, a.size, cancelled, (__bridge void *)operation)
                                  : SGDuplicateDifferent;
    }
    if (left) fclose(left);
    if (right) fclose(right);
    return sameFile(a, folder) && sameFile(b, folder) ? answer : SGDuplicateUnreadable;
}

static void append(NSMutableDictionary *buckets, id key, id value) {
    if (!buckets[key]) buckets[key] = [NSMutableArray array];
    [buckets[key] addObject:value];
}

// The registry may list duplicate filenames. SGLocalAudioDelete takes a name,
// so an alias must never reach it, even on a case-sensitive filesystem.
static NSCountedSet *nameCounts(NSArray *names) {
    NSCountedSet *counts = [NSCountedSet new];
    for (NSString *name in names) if (safeName(name)) [counts addObject:pathKey(name)];
    return counts;
}

static NSArray *byName(NSArray *groups) {
    return [groups sortedArrayUsingComparator:^NSComparisonResult(SGDuplicateGroup *a, SGDuplicateGroup *b) {
        SGDuplicateFile *x = a.files.firstObject, *y = b.files.firstObject;
        NSComparisonResult order = [x.title localizedStandardCompare:y.title];
        return order ?: [x.name localizedStandardCompare:y.name];
    }];
}

SGDuplicateScan *SGFindLocalDuplicates(NSArray<SGLocalMusicSong *> *songs, NSURL *folder,
                                       NSUserDefaults *store, NSOperation *operation) {
    if (!folder.isFileURL || !store || !songs) return nil;
    NSArray *names = SGLocalAudioScanImportedNames(folder, store);
    if (!names) return nil;
    SGDuplicateScan *scan = [SGDuplicateScan new];
    NSSet *registered = [NSSet setWithArray:names];
    NSCountedSet *registryCounts = nameCounts(names), *indexCounts = nameCounts([songs valueForKey:@"name"]);
    NSMutableDictionary *sizes = [NSMutableDictionary dictionary], *editions = [NSMutableDictionary dictionary];
    NSUInteger verified = 0;
    for (SGLocalMusicSong *song in songs) @autoreleasepool {
        if (operation.isCancelled) return nil;
        NSString *name = song.name;
        if (!safeName(name) || ![registered containsObject:name] || song.fileIdentity.count != 7 ||
            [registryCounts countForObject:pathKey(name)] != 1 || [indexCounts countForObject:pathKey(name)] != 1) continue;
        SGDuplicateFile *file = [[SGDuplicateFile alloc] initWithSong:song];
        FILE *stream = openCopy(file, folder);
        if (!stream) continue;
        fclose(stream);
        append(sizes, @(file.size), file);
        verified++;
    }
    scan.incomplete = verified != names.count || verified != [store arrayForKey:SGKeyLocalAudioImported].count;
    NSMutableArray *exact = [NSMutableArray array], *possible = [NSMutableArray array];
    for (NSArray *bucket in sizes.objectEnumerator) @autoreleasepool {
        NSMutableArray<NSMutableArray *> *sets = [NSMutableArray array];
        BOOL valid = YES;
        for (SGDuplicateFile *file in bucket) {
            if (operation.isCancelled) return nil;
            NSMutableArray *match = nil;
            for (NSMutableArray *set in sets) {
                SGDuplicateComparison result = compareFiles(set.firstObject, file, folder, operation);
                if (result == SGDuplicateUnreadable) { valid = NO; break; }
                if (result == SGDuplicateIdentical) { match = set; break; }
            }
            if (!valid) break;
            if (match) [match addObject:file];
            else [sets addObject:[NSMutableArray arrayWithObject:file]];
        }
        if (!valid) { scan.incomplete = YES; continue; }
        for (NSArray *set in sets) {
            if (set.count > 1) [exact addObject:[[SGDuplicateGroup alloc] initWithFiles:set identical:YES]];
            // Show one representative per distinct byte sequence in the edition list.
            NSArray *key = editionKey(set.firstObject);
            if (key) append(editions, key, set.firstObject);
        }
    }
    for (NSArray *candidates in editions.objectEnumerator) @autoreleasepool {
        if (operation.isCancelled) return nil;
        if (candidates.count < 2) continue;
        NSArray *ordered = [candidates sortedArrayUsingComparator:^NSComparisonResult(SGDuplicateFile *a, SGDuplicateFile *b) {
            if (a.seconds == b.seconds) return [a.name localizedStandardCompare:b.name];
            return a.seconds < b.seconds ? NSOrderedAscending : NSOrderedDescending;
        }];
        NSMutableArray<SGDuplicateFile *> *batch = [NSMutableArray array];
        for (SGDuplicateFile *file in ordered) {
            if (batch.count && !SGDuplicateSimilarLengths(batch.firstObject.seconds, file.seconds)) {
                if (batch.count > 1) [possible addObject:[[SGDuplicateGroup alloc] initWithFiles:batch identical:NO]];
                [batch removeAllObjects];
            }
            [batch addObject:file];
        }
        if (batch.count > 1) [possible addObject:[[SGDuplicateGroup alloc] initWithFiles:batch identical:NO]];
    }
    scan.matches = [byName(exact) arrayByAddingObjectsFromArray:byName(possible)];
    return scan;
}

static BOOL stillIndexed(SGDuplicateFile *file, NSArray<SGLocalMusicSong *> *songs) {
    SGLocalMusicSong *found = nil;
    for (SGLocalMusicSong *song in songs) {
        if (![pathKey(song.name) isEqual:pathKey(file.name)]) continue;
        if (found) return NO;
        found = song;
    }
    return [found.name isEqual:file.name] && [found.fileIdentity isEqual:file.identity] &&
        [found.artist isEqual:file.artist] && [found.title isEqual:file.title] && [found.album isEqual:file.album] &&
        [SGLocalFileTags(found.metadataURI)[@"seconds"] longLongValue] == file.seconds;
}

static BOOL uniquelyRegistered(SGDuplicateFile *file, NSURL *folder, NSUserDefaults *store) {
    NSUInteger count = 0;
    for (id entry in [store arrayForKey:SGKeyLocalAudioImported]) {
        NSString *name = [entry isKindOfClass:NSDictionary.class] ? entry[@"name"] : nil;
        if ([name isKindOfClass:NSString.class] && [pathKey(name) isEqual:pathKey(file.name)]) count++;
    }
    return count == 1 && SGLocalAudioIsImported(file.name, folder, store) && sameFile(file, folder);
}

BOOL SGRemoveLocalDuplicate(SGDuplicateGroup *group, SGDuplicateFile *keep, SGDuplicateFile *remove,
                            NSArray<SGLocalMusicSong *> *songs, NSURL *folder, NSUserDefaults *store) {
    if (!folder.isFileURL || !store || !keep || !remove || keep == remove ||
        ![group.files containsObject:keep] || ![group.files containsObject:remove] ||
        [pathKey(keep.name) isEqual:pathKey(remove.name)] || [keep.identity isEqual:remove.identity] ||
        !stillIndexed(keep, songs) || !stillIndexed(remove, songs)) return NO;
    if (!group.identical && (![editionKey(keep) isEqual:editionKey(remove)] ||
        !SGDuplicateSimilarLengths(MIN(keep.seconds, remove.seconds), MAX(keep.seconds, remove.seconds)))) return NO;
    if (!uniquelyRegistered(keep, folder, store) || !uniquelyRegistered(remove, folder, store)) return NO;
    NSURL *keptURL = [folder URLByAppendingPathComponent:keep.name];
    NSURL *removedURL = [folder URLByAppendingPathComponent:remove.name];
    __block BOOL deleted = NO;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:keptURL options:0 writingItemAtURL:removedURL
        options:NSFileCoordinatorWritingForDeleting error:nil byAccessor:^(NSURL *reading, NSURL *writing) {
            // The coordinator can canonicalize the path to Documents. Check
            // the actual files it coordinated and re-open the registered names.
            if (![keep.identity isEqual:SGLocalMusicFileIdentity(reading)] ||
                ![remove.identity isEqual:SGLocalMusicFileIdentity(writing)]) return;
            SGDuplicateComparison expected = group.identical ? SGDuplicateIdentical : SGDuplicateDifferent;
            if (compareFiles(keep, remove, folder, nil) != expected) return;
            if (!uniquelyRegistered(keep, folder, store) || !uniquelyRegistered(remove, folder, store)) return;
            deleted = SGLocalAudioDelete(remove.name, folder, store);
        }];
    return deleted;
}
