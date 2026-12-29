#import "../harness-fail.h"
#import "Shared/FavouriteLyrics/FavouriteStore.h"

int main(int argc, char **argv) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 2);
        NSURL *root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *file = [root URLByAppendingPathComponent:@"one.plist"];
        NSURL *other = [root URLByAppendingPathComponent:@"two.plist"];
        NSDictionary *a = @{@"uri":@"spotify:track:0123456789abcdefghijkl", @"artist":@"Artist", @"title":@"Café",
                            @"key":@"0|words|0", @"text":@"These words"};
        NSMutableDictionary *b = [a mutableCopy];
        b[@"key"] = @"0|words|1";
        HARNESS_CHECK([SGChangeFavouriteLyric(file, a, NO) isEqual:@[a]]);
        HARNESS_CHECK([SGChangeFavouriteLyric(file, a, NO) isEqual:@[a]]);
        HARNESS_CHECK(([SGChangeFavouriteLyric(file, b, NO) isEqual:@[b, a]]));
        HARNESS_CHECK([SGReadFavouriteLyrics(other) isEqual:@[]]);
        b[@"uri"] = @"spotify:local:Artist:Album:Title:300";
        b[@"seconds"] = @42.25;
        b[@"text"] = @"Different words";
        HARNESS_CHECK(SGChangeFavouriteLyric(file, b, NO).count == 3);
        NSArray *rows = SGReadFavouriteLyrics(file);
        HARNESS_CHECK([SGFindFavouriteLyric(rows, b[@"uri"], b[@"key"]) isEqual:b]);
        HARNESS_CHECK([SGFilterFavouriteLyrics(rows, @"  DIFFERENT  ") isEqual:@[b]]);
        HARNESS_CHECK(SGFilterFavouriteLyrics(rows, @"artist").count == 3);
        HARNESS_CHECK(SGFilterFavouriteLyrics(rows, @"cafe").count == 3);
        HARNESS_CHECK(SGFilterFavouriteLyrics(rows, @"absent").count == 0);
        HARNESS_CHECK(SGChangeFavouriteLyric(file, b, YES).count == 2);
        HARNESS_CHECK(!SGFindFavouriteLyric(SGReadFavouriteLyrics(file), b[@"uri"], b[@"key"]));
        b[@"seconds"] = @(-1);
        HARNESS_CHECK(!SGChangeFavouriteLyric(file, b, NO));
        HARNESS_CHECK([@[b] writeToURL:file error:nil]);
        HARNESS_CHECK(!SGReadFavouriteLyrics(file) && !SGChangeFavouriteLyric(file, a, NO));
        HARNESS_CHECK([[NSArray arrayWithContentsOfURL:file error:nil] isEqual:@[b]]);
        puts("Favourite lyrics checks passed");
    }
    return 0;
}
