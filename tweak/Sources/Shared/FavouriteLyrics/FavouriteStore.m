#import "FavouriteStore.h"
#import "Shared/SongBookmarks/BookmarkStore.h"
#include <math.h>

NSDictionary *SGFindFavouriteLyric(NSArray *rows, NSString *uri, NSString *key) {
    for (NSDictionary *row in rows)
        if ([row[@"uri"] isEqual:uri] && [row[@"key"] isEqual:key]) return row;
    return nil;
}

NSArray *SGFilterFavouriteLyrics(NSArray *rows, NSString *query) {
    NSString *term = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!term.length) return rows;
    NSMutableArray *matches = [NSMutableArray array];
    for (NSDictionary *row in rows) {
        for (NSString *field in @[@"text", @"title", @"artist"]) {
            if ([row[field] localizedStandardContainsString:term]) {
                [matches addObject:row];
                break;
            }
        }
    }
    return matches;
}

static BOOL validLyric(NSDictionary *row) {
    if (![row isKindOfClass:NSDictionary.class] || !SGBookmarkSongURI(row[@"uri"])) return NO;
    for (NSString *field in @[@"key", @"text", @"title", @"artist"]) {
        if (![row[field] isKindOfClass:NSString.class]) return NO;
    }
    if (![row[@"key"] length] || ![row[@"text"] length] || ![row[@"title"] length]) return NO;
    NSNumber *time = row[@"seconds"];
    return !time || ([time isKindOfClass:NSNumber.class] && isfinite(time.doubleValue) &&
                     time.doubleValue >= 0 && time.doubleValue < INT32_MAX);
}

NSArray *SGReadFavouriteLyrics(NSURL *file) {
    if (!file) return nil;
    NSError *error = nil;
    NSArray *rows = [NSArray arrayWithContentsOfURL:file error:&error];
    if (!rows) return [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError ? @[] : nil;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *row in rows) {
        if (!validLyric(row)) return nil;
        NSArray *identity = @[row[@"uri"], row[@"key"]];
        if ([seen containsObject:identity]) return nil;
        [seen addObject:identity];
    }
    return rows;
}

NSArray *SGChangeFavouriteLyric(NSURL *file, NSDictionary *record, BOOL remove) {
    if (!validLyric(record)) return nil;
    NSMutableArray *rows = [SGReadFavouriteLyrics(file) mutableCopy];
    if (!rows) return nil;
    NSDictionary *existing = SGFindFavouriteLyric(rows, record[@"uri"], record[@"key"]);
    if (remove) {
        if (existing && ![existing isEqual:record]) return nil;
        if (!existing) return rows;
        [rows removeObject:existing];
    } else {
        if (existing) return rows;
        [rows insertObject:[record copy] atIndex:0];
    }
    if (![NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:rows
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return [data writeToURL:file options:NSDataWritingAtomic error:nil] ? [rows copy] : nil;
}
