#import "BookmarkStore.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#include <math.h>

BOOL SGBookmarkSongURI(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return NO;
    if (SGSpotifyValidURI(uri, @"track")) return YES;
    return [uri hasPrefix:@"spotify:local:"] &&
        [uri rangeOfString:@"^spotify:local:[^:]*:[^:]*:[^:]*:[0-9]+$" options:NSRegularExpressionSearch].location == 0;
}

static BOOL validRecord(NSDictionary *record) {
    if (![record isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *field in @[@"id", @"uri", @"name", @"title", @"artist"]) {
        if (![record[field] isKindOfClass:NSString.class]) return NO;
    }
    NSNumber *time = record[@"seconds"];
    return [[NSUUID alloc] initWithUUIDString:record[@"id"]] && SGBookmarkSongURI(record[@"uri"]) &&
        [record[@"title"] length] && [record[@"name"] length] <= 120 &&
        [time isKindOfClass:NSNumber.class] && isfinite(time.doubleValue) &&
        time.doubleValue >= 0 && time.doubleValue < INT32_MAX;
}

NSArray<NSDictionary *> *SGReadBookmarks(NSURL *file) {
    if (!file) return nil;
    NSError *error = nil;
    NSArray *records = [NSArray arrayWithContentsOfURL:file error:&error];
    if (!records) return [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError ? @[] : nil;
    NSMutableSet *ids = [NSMutableSet set];
    for (NSDictionary *record in records) {
        if (!validRecord(record) || [ids containsObject:record[@"id"]]) return nil;
        [ids addObject:record[@"id"]];
    }
    return records;
}

BOOL SGChangeBookmark(NSURL *file, NSDictionary *record, BOOL remove) {
    if (!validRecord(record)) return NO;
    NSMutableArray *records = [SGReadBookmarks(file) mutableCopy];
    if (!records) return NO;
    if (remove) {
        if (![records containsObject:record]) return NO;
        [records removeObject:record];
    } else {
        for (NSDictionary *other in records) if ([record[@"id"] isEqual:other[@"id"]]) return NO;
        [records insertObject:record atIndex:0];
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:records
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return [data writeToURL:file options:NSDataWritingAtomic error:nil];
}
