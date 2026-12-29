#import "../harness-fail.h"
#import "Core/SGLocalize.h"
#import "Shared/LocalDuplicates/DuplicateScan.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalMusicIndex.h"

NSString *SGL(NSString *key, NSString *english) { return english; }
NSDictionary *SGLocalFileTags(NSString *uri) {
    return @{@"seconds": @([uri componentsSeparatedByString:@":"].lastObject.integerValue)};
}

static SGLocalMusicSong *song(NSURL *folder, NSString *name, NSString *title, NSString *artist, NSInteger seconds) {
    NSString *uri = [NSString stringWithFormat:@"spotify:local::::%ld", (long)seconds];
    SGLocalMusicSong *item = [[SGLocalMusicSong alloc] initWithName:name metadataURI:uri
        tags:@{@"title":title, @"artist":artist} edit:nil artwork:nil];
    item.fileIdentity = SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:name]);
    HARNESS_CHECK(item.fileIdentity.count == 7);
    return item;
}

static void writeFile(NSURL *url, NSString *data) {
    HARNESS_CHECK([data writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
}

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *suite = NSUUID.UUID.UUIDString;
        NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:suite];
        NSURL *root = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:suite] isDirectory:YES];
        NSURL *folder = [root URLByAppendingPathComponent:@"imports" isDirectory:YES];
        HARNESS_CHECK([fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
        NSArray *names = @[@"a.mp3", @"b.mp3", @"c.m4a", @"live.m4a", @"short.m4a", @"unknown.m4a"];
        NSArray *contents = @[@"first", @"first", @"other", @"show", @"clip", @"untagged"];
        NSMutableArray *urls = [NSMutableArray array];
        for (NSUInteger i = 0; i < names.count; i++) {
            NSURL *url = [root URLByAppendingPathComponent:names[i]];
            writeFile(url, contents[i]);
            [urls addObject:url];
        }
        NSArray *failed;
        HARNESS_CHECK([SGLocalAudioImport(urls, folder, store, &failed) isEqual:names] && !failed.count);
        NSURL *outside = [folder URLByAppendingPathComponent:@"foreign.mp3"];
        writeFile(outside, @"first");
        NSArray *songs = @[
            song(folder, names[0], @"Our Song", @"Artist", 182),
            song(folder, names[1], @"Retitled", @"Edited", 182),
            song(folder, names[2], @"OUR  SONG (2021 Remaster)", @"ARTIST", 183),
            song(folder, names[3], @"Our Song - Live", @"Artist", 182),
            song(folder, names[4], @"Our Song", @"Artist", 171),
            song(folder, names[5], @"Our Song", @"Unknown artist", 182),
            song(folder, outside.lastPathComponent, @"Our Song", @"Artist", 182)
        ];
        NSOperation *cancelled = [NSBlockOperation new];
        [cancelled cancel];
        HARNESS_CHECK(!SGFindLocalDuplicates(songs, folder, store, cancelled));
        HARNESS_CHECK(!SGFindLocalDuplicates(songs, [root URLByAppendingPathComponent:@"missing"], store, nil));
        SGDuplicateScan *scan = SGFindLocalDuplicates(songs, folder, store, nil);
        HARNESS_CHECK(!scan.incomplete && scan.matches.count == 2);
        SGDuplicateGroup *exact = scan.matches.firstObject, *editions = scan.matches.lastObject;
        HARNESS_CHECK(exact.identical && !editions.identical);
        HARNESS_CHECK(([[exact.files valueForKey:@"name"] isEqual:@[names[0], names[1]]]));
        HARNESS_CHECK(([[editions.files valueForKey:@"name"] isEqual:@[names[0], names[2]]]));
        SGDuplicateFile *a = exact.files[0], *b = exact.files[1], *c = editions.files[1];
        HARNESS_CHECK(!SGRemoveLocalDuplicate(exact, a, a, songs, folder, store));
        HARNESS_CHECK(!SGRemoveLocalDuplicate(exact, a, c, songs, folder, store));
        NSArray *ambiguous = [songs arrayByAddingObject:songs[1]];
        HARNESS_CHECK(SGFindLocalDuplicates(ambiguous, folder, store, nil).incomplete);
        HARNESS_CHECK(!SGRemoveLocalDuplicate(exact, a, b, ambiguous, folder, store));
        NSArray *registry = [store arrayForKey:SGKeyLocalAudioImported];
        [store setObject:[registry arrayByAddingObject:registry.firstObject] forKey:SGKeyLocalAudioImported];
        HARNESS_CHECK(SGFindLocalDuplicates(songs, folder, store, nil).incomplete);
        HARNESS_CHECK(!SGRemoveLocalDuplicate(exact, a, b, songs, folder, store));
        [store setObject:registry forKey:SGKeyLocalAudioImported];
        HARNESS_CHECK(SGRemoveLocalDuplicate(exact, a, b, songs, folder, store));
        HARNESS_CHECK(SGLocalAudioIsImported(a.name, folder, store));
        HARNESS_CHECK(![fm fileExistsAtPath:[folder URLByAppendingPathComponent:b.name].path]);
        HARNESS_CHECK(!SGRemoveLocalDuplicate(exact, b, a, songs, folder, store));
        HARNESS_CHECK(SGFindLocalDuplicates(songs, folder, store, nil).matches.count == 1);

        // A replacement with exactly the same bytes and name is no longer the reviewed import.
        NSURL *replacement = [folder URLByAppendingPathComponent:c.name];
        writeFile(replacement, @"other");
        HARNESS_CHECK(!SGRemoveLocalDuplicate(editions, a, c, songs, folder, store));
        HARNESS_CHECK(!SGRemoveLocalDuplicate(editions, c, a, songs, folder, store));
        HARNESS_CHECK([fm fileExistsAtPath:replacement.path] && [fm fileExistsAtPath:outside.path]);
        HARNESS_CHECK(SGLocalAudioIsImported(a.name, folder, store));
        HARNESS_CHECK(SGFindLocalDuplicates(songs, folder, store, nil).matches.count == 0);
        // Reimport the alternate edition. A new review is required even though the name matches.
        HARNESS_CHECK([fm removeItemAtURL:replacement error:nil]);
        HARNESS_CHECK([SGLocalAudioImport(@[urls[2]], folder, store, &failed) isEqual:@[c.name]]);
        NSMutableArray *updated = [songs mutableCopy];
        updated[2] = song(folder, names[2], @"Our Song - 2021 Remaster", @"Artist", 183);
        HARNESS_CHECK(!SGRemoveLocalDuplicate(editions, a, c, updated, folder, store));
        SGDuplicateGroup *fresh = SGFindLocalDuplicates(updated, folder, store, nil).matches.firstObject;
        HARNESS_CHECK(fresh && !fresh.identical && fresh.files.count == 2);
        HARNESS_CHECK(SGRemoveLocalDuplicate(fresh, fresh.files[1], fresh.files[0], updated, folder, store));
        HARNESS_CHECK(!SGLocalAudioIsImported(a.name, folder, store) && SGLocalAudioIsImported(c.name, folder, store));
        HARNESS_CHECK([fm fileExistsAtPath:outside.path]);
        HARNESS_CHECK([fm removeItemAtURL:root error:nil]);
        [store removePersistentDomainForName:suite];
        puts("PASS Duplicate Finder grouping, imported-file deletion and replacement safety");
    }
    return 0;
}
