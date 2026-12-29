#import "SGPlaylistHistory.h"
#import "SGPlaylistCoverage.h"
#import "Core/SGDataRoot.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#include <errno.h>
#include <sys/stat.h>

@implementation SGPlaylistVersion
- (instancetype)initWithRecord:(NSDictionary *)record {
    if (!(self = [super init])) return nil;
    if (![record isKindOfClass:NSDictionary.class] || ![record[@"at"] isKindOfClass:NSDate.class] ||
        ![record[@"songs"] isKindOfClass:NSArray.class] || [record[@"songs"] count] > SGHistoryMaxEntries) return nil;
    for (id uri in record[@"songs"]) if (!SGSpotifyValidURI(uri, @"track")) return nil;
    _date = record[@"at"];
    _songs = [NSOrderedSet orderedSetWithArray:record[@"songs"]];
    return self;
}
- (NSArray<NSString *> *)songsMissingFrom:(SGPlaylistVersion *)other {
    NSMutableOrderedSet *diff = [_songs mutableCopy];
    [diff minusOrderedSet:other.songs];
    return diff.array;
}
@end

NSURL *SGPlaylistRecoveryURL(NSArray<NSString *> *removed, NSOrderedSet<NSString *> *selected, SGPlaylistVersion *fresh) {
    if (!fresh || !selected.count || selected.count > SGPlaylistRecoveryLimit || [selected intersectsOrderedSet:fresh.songs]) return nil;
    NSMutableOrderedSet *requested = [NSMutableOrderedSet orderedSetWithArray:removed];
    [requested intersectOrderedSet:selected];
    if (requested.count != selected.count) return nil;
    for (NSString *song in requested) if (!SGSpotifyValidURI(song, @"track")) return nil;
    NSURLComponents *parts = [NSURLComponents componentsWithString:@"spotify:add-to-playlist"];
    parts.queryItems = @[[NSURLQueryItem queryItemWithName:@"entities" value:[requested.array componentsJoinedByString:@","]]];
    return parts.URL;
}

// One atomic file per account. Prune only after a complete replacement has
// been built, so interruption or a failed write leaves the last visit intact.
static const NSUInteger maxBytes = 16 * 1024 * 1024;

static NSArray *readHistory(NSURL *file) {
    struct stat st;
    if (lstat(file.fileSystemRepresentation, &st)) return errno == ENOENT ? @[] : nil;
    if (!S_ISREG(st.st_mode) || st.st_size < 0 || (uint64_t)st.st_size > maxBytes) return nil;
    NSArray *history = [NSArray arrayWithContentsOfURL:file error:nil];
    if (![history isKindOfClass:NSArray.class] || history.count > SGHistoryMaxPlaylists) return nil;
    for (NSDictionary *item in history) {
        if (![item isKindOfClass:NSDictionary.class] || ![item[@"playlist"] isKindOfClass:NSString.class] ||
            ![item[@"versions"] isKindOfClass:NSArray.class] || ![item[@"labels"] isKindOfClass:NSDictionary.class] ||
            ![item[@"versions"] count] || [item[@"versions"] count] > SGHistoryMaxVersions) return nil;
        for (id version in item[@"versions"]) {
            if (![version isKindOfClass:NSDictionary.class] || ![version[@"songs"] isKindOfClass:NSArray.class]) return nil;
        }
    }
    return history;
}

static void copyLabels(NSMutableDictionary *result, NSDictionary *labels, NSArray *songs) {
    for (NSString *uri in songs) {
        NSArray *pair = labels[uri];
        if (![pair isKindOfClass:NSArray.class] || pair.count != 2 || ![pair[0] isKindOfClass:NSString.class] ||
            ![pair[1] isKindOfClass:NSString.class] || ![pair[0] length] || [pair[0] length] > 160 || [pair[1] length] > 160) continue;
        result[uri] = pair;
    }
}

@implementation SGPlaylistHistory
+ (instancetype)historyForAccount:(NSString *)key playlist:(NSString *)playlist
                            songs:(NSArray<NSString *> *)songs labels:(NSDictionary *)labels at:(NSDate *)date {
    if (key.length != 64 || [key rangeOfString:@"^[a-f0-9]{64}$" options:NSRegularExpressionSearch].location == NSNotFound ||
        !SGSpotifyValidURI(playlist, @"playlist")) return nil;
    NSURL *root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"PlaylistHistory" isDirectory:YES];
    if (!root || ![NSFileManager.defaultManager createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:nil] ||
        ![root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) return nil;
    NSURL *file = [[root URLByAppendingPathComponent:key] URLByAppendingPathExtension:@"plist"];
    NSArray *saved = readHistory(file);
    if (!saved) return nil;
    NSDictionary *entry = nil;
    for (NSDictionary *item in saved) if ([item[@"playlist"] isEqual:playlist]) { entry = item; break; }
    NSMutableArray<SGPlaylistVersion *> *versions = [NSMutableArray array];
    for (NSDictionary *record in entry[@"versions"]) {
        SGPlaylistVersion *version = [[SGPlaylistVersion alloc] initWithRecord:record];
        if (!version) return nil;
        [versions addObject:version];
    }
    // Two open pages can finish out of order. The older response must not
    // replace the newer membership or authorize a recovery.
    if (songs) {
        if (!date || (versions.count && [versions.firstObject.date compare:date] == NSOrderedDescending)) return nil;
        SGPlaylistVersion *current = [[SGPlaylistVersion alloc] initWithRecord:@{@"at": date, @"songs": songs}];
        if (!current) return nil;
        if (versions.count && [current.songs.set isEqualToSet:versions.firstObject.songs.set]) [versions removeObjectAtIndex:0];
        [versions insertObject:current atIndex:0];
        if (versions.count > SGHistoryMaxVersions) [versions removeLastObject];
    }
    NSMutableDictionary *names = [NSMutableDictionary dictionary];
    NSMutableArray *records = [NSMutableArray array];
    NSUInteger count = 0;
    for (SGPlaylistVersion *version in versions) {
        NSArray *uris = version.songs.array;
        count += uris.count;
        [records addObject:@{@"at": version.date, @"songs": uris}];
        copyLabels(names, entry[@"labels"], uris);
    }
    if (songs) {
        copyLabels(names, labels, songs);
        NSMutableArray *updated = [NSMutableArray arrayWithObject:
            @{@"playlist": playlist, @"versions": records, @"labels": names}];
        for (NSDictionary *item in saved) {
            if (item == entry) continue;
            NSUInteger size = 0;
            for (NSDictionary *record in item[@"versions"]) size += [record[@"songs"] count];
            if (updated.count >= SGHistoryMaxPlaylists || count + size > SGHistoryMaxSongs) break;
            [updated addObject:item];
            count += size;
        }
        NSData *bytes;
        do {
            bytes = [NSPropertyListSerialization dataWithPropertyList:updated format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
            if (!bytes) return nil;
            if (bytes.length <= maxBytes) break;
            if (updated.count > 1) [updated removeLastObject];
            else if (names.count) [names removeAllObjects];
            else return nil;
        } while (YES);
        if (![bytes writeToURL:file options:NSDataWritingAtomic error:nil]) return nil;
    }
    SGPlaylistHistory *history = [self new];
    history->_versions = versions.copy;
    history->_labels = names.copy;
    return history;
}
@end
