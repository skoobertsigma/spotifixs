#import "../harness-fail.h"
#import "Shared/LocalOrganiser/AlbumSuggestions.h"
#import "Shared/LocalFiles/LocalFiles.h"

NSString *SGL(NSString *key, NSString *english) { return english; }

static SGLocalMusicSong *song(NSString *uri, NSString *filename, NSString *albumArtist) {
    NSMutableDictionary *tags = [SGLocalFileTags(uri) mutableCopy];
    if (albumArtist) tags[@"albumArtist"] = albumArtist;
    return [[SGLocalMusicSong alloc] initWithName:filename metadataURI:uri tags:tags
        edit:SGLocalFileEditFor(uri) artwork:nil];
}

static SGAlbumSuggestions *scan(NSArray *songs) {
    return [[SGAlbumSuggestions alloc] initWithIndex:[[SGLocalMusicIndex alloc] initWithSongs:songs]];
}

int main(void) {
    @autoreleasepool {
        NSString *guest = @"spotify:local:Guest:Home+(Deluxe+Edition):Two:90";
        NSDictionary *previous = @{@"title": @"Edited", @"artist": @"Guest artist", @"number": @1, @"cover": @"picked.jpg"};
        [NSUserDefaults.standardUserDefaults setObject:@{guest: previous} forKey:SGKeyLocalFileEdits];
        SGLocalMusicSong *main = song(@"spotify:local:Band:Home:One:90", @"One.mp3", nil);
        SGLocalMusicSong *extra = song(guest, @"Two.mp3", @"Band");
        SGLocalMusicSong *disc = song(@"spotify:local:Band:Home+-+CD+2:Three:80", @"Three.mp3", nil);
        SGLocalMusicSong *other = song(@"spotify:local:Other:Home:Four:90", @"Four.mp3", nil);
        SGLocalMusicSong *live = song(@"spotify:local:Band:Home+(Live):Five:90", @"Five.mp3", nil);
        SGLocalMusicSong *first = song(@"spotify:local:Band:Home+(Disc+1):Six:65", @"Six.mp3", nil);
        SGAlbumSuggestion *discs = scan(@[first, disc]).items.firstObject;
        HARNESS_CHECK([discs.album isEqual:@"Home"] && discs.songs.count == 2);
        SGLocalMusicSong *numbered = song(@"spotify:local:::Intro:60", @"Band - 01 - Intro.mp3", nil);
        SGAlbumSuggestion *unlabelled = scan(@[numbered]).items.firstObject;
        HARNESS_CHECK([unlabelled.artist isEqual:@"Band"] && !unlabelled.album.length);
        HARNESS_CHECK([scan(@[numbered, main]).items.firstObject.album isEqual:@"Home"]);
        HARNESS_CHECK(!scan(@[numbered, main, live]).items.firstObject.album.length);
        SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[main, extra, disc, other, live]];
        SGAlbumSuggestions *list = [[SGAlbumSuggestions alloc] initWithIndex:index];
        HARNESS_CHECK(list.items.count == 1 && !list.skipped);
        SGAlbumSuggestion *merge = list.items.firstObject;
        HARNESS_CHECK(merge.editions.count == 3 && merge.songs.count == 3 && [merge.album isEqual:@"Home"]);
        HARNESS_CHECK(![merge.songs containsObject:other] && ![merge.songs containsObject:live]);
        NSIndexSet *choice = [NSIndexSet indexSetWithIndex:[merge.songs indexOfObject:extra]];
        SGLocalMusicIndex *newer = [[SGLocalMusicIndex alloc] initWithSongs:index.songs];
        HARNESS_CHECK(![merge saveInIndex:newer selected:choice album:@"Home" artist:@"Bad"]);
        HARNESS_CHECK(![merge saveInIndex:index selected:NSIndexSet.indexSet album:@"Home" artist:nil]);
        HARNESS_CHECK([SGLocalFileEditFor(guest) isEqual:previous]);
        __block NSUInteger changes = 0;
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) { if (note.object) changes++; }];
        HARNESS_CHECK([merge saveInIndex:index selected:choice album:@" Home " artist:@"Bad"]);
        NSDictionary *edit = SGLocalFileEditFor(guest);
        HARNESS_CHECK([edit[@"title"] isEqual:@"Edited"] && [edit[@"artist"] isEqual:@"Guest artist"]);
        HARNESS_CHECK([edit[@"album"] isEqual:@"Home"] && [edit[@"cover"] isEqual:@"picked.jpg"]);
        HARNESS_CHECK([edit[@"number"] longLongValue] > 1 && !SGLocalFileEditFor(disc.metadataURI) && changes == 1);
        HARNESS_CHECK([SGLocalFileTags(guest)[@"album"] isEqual:@"Home (Deluxe Edition)"]);
        HARNESS_CHECK(!scan(@[main, song(guest, @"Two.mp3", @"Band")]).items.count);

        SGLocalMusicSong *blank = song(@"spotify:local::Unknown+Album:Untitled:9", @"01 - Band - Home - Demo.mp3", nil);
        SGLocalMusicSong *unknown = song(@"spotify:local:Unknown+Artist:Home:Intro:10", @"Intro.mp3", nil);
        SGAlbumSuggestion *credit = scan(@[main, unknown]).items.firstObject;
        HARNESS_CHECK(credit.needsArtist && !credit.needsAlbum && [credit.artist isEqual:@"Band"]);
        HARNESS_CHECK(!scan(@[main, other, unknown]).items.firstObject.artist.length);
        index = [[SGLocalMusicIndex alloc] initWithSongs:@[blank]];
        SGAlbumSuggestion *both = [[SGAlbumSuggestions alloc] initWithIndex:index].items.firstObject;
        HARNESS_CHECK(both.needsArtist && both.needsAlbum && [both.artist isEqual:@"Band"] && [both.album isEqual:@"Home"]);
        choice = [NSIndexSet indexSetWithIndex:0];
        HARNESS_CHECK(![both saveInIndex:index selected:choice album:@" " artist:@"unknown"]);
        HARNESS_CHECK([both saveInIndex:index selected:choice album:@"Renamed" artist:@"New credit"]);
        HARNESS_CHECK([SGLocalFileInfo(blank.metadataURI)[@"artist"] isEqual:@"New credit"]);
        HARNESS_CHECK([SGLocalFileInfo(blank.metadataURI)[@"album"] isEqual:@"Renamed"] && changes == 2);
        SGLocalMusicSong *copy = song(unknown.metadataURI, @"Other.mp3", nil);
        list = scan(@[unknown, copy]);
        HARNESS_CHECK(list.skipped && !list.items.count && !SGLocalFileEditFor(copy.metadataURI));
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        puts("Local album suggestions passed");
    }
    return 0;
}
