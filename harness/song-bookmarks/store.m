#import "../harness-fail.h"
#import "Shared/SongBookmarks/BookmarkStore.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 2);
        NSURL *folder = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *first = [folder URLByAppendingPathComponent:@"one.plist"];
        NSURL *second = [folder URLByAppendingPathComponent:@"two.plist"];
        NSDictionary *a = @{@"id":NSUUID.UUID.UUIDString, @"uri":@"spotify:track:0123456789abcdefghijkl",
                            @"title":@"One", @"artist":@"Artist", @"name":@"Bridge", @"seconds":@63.45};
        NSMutableDictionary *b = [a mutableCopy];
        b[@"id"] = NSUUID.UUID.UUIDString;
        b[@"seconds"] = @91;
        HARNESS_CHECK([SGReadBookmarks(first) isEqual:@[]]);
        HARNESS_CHECK(SGChangeBookmark(first, a, NO));
        HARNESS_CHECK(!SGChangeBookmark(first, a, NO));
        HARNESS_CHECK(SGChangeBookmark(first, b, NO));
        HARNESS_CHECK(([SGReadBookmarks(first) isEqual:@[b, a]]));
        HARNESS_CHECK([SGReadBookmarks(second) isEqual:@[]]);
        HARNESS_CHECK(!SGChangeBookmark(second, b, YES));
        HARNESS_CHECK(SGChangeBookmark(first, b, YES));
        HARNESS_CHECK([SGReadBookmarks(first) isEqual:@[a]]);
        b[@"uri"] = @"spotify:local:Artist:Album:Title:300";
        HARNESS_CHECK(SGChangeBookmark(second, b, NO));
        b[@"uri"] = @"spotify:episode:0123456789abcdefghijkl";
        HARNESS_CHECK(!SGChangeBookmark(first, b, NO));
        NSData *bad = [@"invalid" dataUsingEncoding:NSUTF8StringEncoding];
        HARNESS_CHECK([bad writeToURL:first atomically:YES]);
        HARNESS_CHECK(!SGReadBookmarks(first));
        HARNESS_CHECK(!SGChangeBookmark(first, a, NO));
        HARNESS_CHECK([bad isEqual:[NSData dataWithContentsOfURL:first]]);
        puts("Song bookmark storage checks passed");
    }
    return 0;
}
