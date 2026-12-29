#import "JournalStore.h"
#import "Shared/SongBookmarks/BookmarkStore.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static BOOL valid(NSDictionary *entry) {
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"id", @"uri", @"title", @"artist", @"text"])
        if (![entry[key] isKindOfClass:NSString.class]) return NO;
    if (![[NSUUID alloc] initWithUUIDString:entry[@"id"]] || ![entry[@"date"] isKindOfClass:NSDate.class] ||
        ![entry[@"title"] length] || ![entry[@"text"] length] || [entry[@"text"] length] > 4000) return NO;
    NSNumber *time = entry[@"seconds"];
    if (SGSpotifyValidURI(entry[@"uri"], @"album")) return !time;
    return SGBookmarkSongURI(entry[@"uri"]) && (!time || ([time isKindOfClass:NSNumber.class] &&
        isfinite(time.doubleValue) && time.doubleValue >= 0 && time.doubleValue < INT32_MAX));
}

NSArray *SGJournalRead(NSURL *file) {
    if (!file) return nil;
    NSError *error = nil;
    NSArray *rows = [NSArray arrayWithContentsOfURL:file error:&error];
    if (!rows) return [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError ? @[] : nil;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *item in rows) {
        if (!valid(item) || [seen containsObject:item[@"id"]]) return nil;
        [seen addObject:item[@"id"]];
    }
    return rows;
}

NSArray *SGJournalChange(NSURL *file, NSDictionary *before, NSDictionary *after) {
    if ((!before && !after) || (after && !valid(after)) || (before && !valid(before)) ||
        (before && after && ![before[@"id"] isEqual:after[@"id"]])) return nil;
    NSMutableArray *rows = [SGJournalRead(file) mutableCopy];
    if (!rows) return nil;
    if (before) {
        NSUInteger index = [rows indexOfObject:before];
        if (index == NSNotFound) return nil;
        if (after) rows[index] = after;
        else [rows removeObjectAtIndex:index];
    } else {
        for (NSDictionary *entry in rows) if ([entry[@"id"] isEqual:after[@"id"]]) return nil;
        [rows insertObject:after atIndex:0];
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:rows format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    NSDataWritingOptions options = NSDataWritingAtomic;
#if TARGET_OS_IOS && !TARGET_OS_MACCATALYST
    options |= NSDataWritingFileProtectionComplete;
#endif
    return [data writeToURL:file options:options error:nil] ? [rows copy] : nil;
}
