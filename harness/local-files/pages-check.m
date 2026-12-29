#import "Shared/LocalFiles/LocalMusicIndex.h"
#import "Shared/LocalFiles/LocalMusicPlayback.h"
#import "../harness-fail.h"

static SGLocalMusicSong *song(NSString *name, NSDictionary *tags, NSDictionary *edit) {
    return [[SGLocalMusicSong alloc] initWithName:name metadataURI:nil tags:tags edit:edit artwork:nil];
}

@interface ObservationStateWithoutLoading : NSObject
@property (nonatomic, strong) id track, playbackId;
@property (nonatomic) BOOL isPlaying;
@property (nonatomic) double position;
@end
@implementation ObservationStateWithoutLoading
@end
@interface ObservationState : ObservationStateWithoutLoading
@property (nonatomic) BOOL isLoading, isPaused;
@end
@implementation ObservationState
@end
@interface ObservationTrack : NSObject
@property (nonatomic, strong) id URI, metadata;
@end
@implementation ObservationTrack
@end

#import "playback-check.inc"
#import "transport-check.inc"
#import "library-check.inc"
#import "native-check.inc"
#import "route-check.inc"
#import "../loading/check.inc"

static void appendWord(NSMutableData *data, uint32_t value) {
    uint32_t word = CFSwapInt32HostToBig(value);
    [data appendBytes:&word length:4];
}

static void checkFLAC(UIImage *cover) {
    // A metadata-only FLAC fixture. No audio frames or user files are needed.
    NSMutableData *file = [NSMutableData data];
    [file appendBytes:"fLaC" length:4];
    appendWord(file, 34);
    [file increaseLengthBy:34];
    NSArray *fields = @[@"ALBUM=Lines (Live)", @"ALBUMARTIST=Band", @"ARTIST=Guest", @"TITLE=Finale",
                        @"DISCNUMBER=2/3", @"TRACKNUMBER=04/15"];
    NSMutableData *comments = [NSMutableData dataWithLength:4];
    uint32_t count = CFSwapInt32HostToLittle((uint32_t)fields.count);
    [comments appendBytes:&count length:4];
    for (NSString *field in fields) {
        NSData *bytes = [field dataUsingEncoding:NSUTF8StringEncoding];
        uint32_t size = CFSwapInt32HostToLittle((uint32_t)bytes.length);
        [comments appendBytes:&size length:4];
        [comments appendData:bytes];
    }
    appendWord(file, 0x04000000 | (uint32_t)comments.length);
    [file appendData:comments];
    NSData *png = UIImagePNGRepresentation(cover);
    appendWord(file, 0x86000000 | (uint32_t)(41 + png.length));
    appendWord(file, 3); appendWord(file, 9);
    [file appendBytes:"image/png" length:9];
    [file increaseLengthBy:20];
    appendWord(file, (uint32_t)png.length);
    [file appendData:png];
    musicFolder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSFileManager *files = NSFileManager.defaultManager;
    HARNESS_CHECK([files createDirectoryAtURL:musicFolder withIntermediateDirectories:YES attributes:nil error:nil]);
    imported = @[@"valid.flac", @"truncated.flac"];
    NSURL *valid = [musicFolder URLByAppendingPathComponent:imported.firstObject];
    HARNESS_CHECK([file writeToURL:valid atomically:YES]);
    NSData *shortFile = [file subdataWithRange:NSMakeRange(0, 49)];
    HARNESS_CHECK([shortFile writeToURL:[musicFolder URLByAppendingPathComponent:imported.lastObject] atomically:YES]);
    SGLocalMusicStore *store = [SGLocalMusicStore new];
    [store reload];
    HARNESS_AWAIT(store.index != nil);
    HARNESS_CHECK(store.index.songs.count == 2 && store.index.albums.count == 1);
    SGLocalMusicSong *track = store.index.songs.firstObject;
    HARNESS_CHECK([track.artist isEqual:@"Guest"] && [track.albumArtist isEqual:@"Band"] && [track.album isEqual:@"Lines (Live)"]);
    HARNESS_CHECK(track.track == 4 && track.disc == 2 && [track.title isEqual:@"Finale"]);
    HARNESS_CHECK(track.artwork.pictureRange.length == png.length && !store.index.songs.lastObject.artwork);
    __block BOOL decoded = NO;
    [SGLocalMusicArtworkCache.sharedCache load:track.artwork pixelSize:2 completion:^(UIImage *image) {
        HARNESS_CHECK(image.CGImage && NSThread.isMainThread);
        decoded = YES;
    }];
    HARNESS_AWAIT(decoded);
    HARNESS_CHECK([[NSData dataWithContentsOfURL:valid] isEqual:file]);
    HARNESS_CHECK([files removeItemAtURL:musicFolder error:nil]);
    NSLog(@"[harness] PASS FLAC comments, deferred picture decode, truncated metadata and original bytes");
}

static void checkAlbumIndex(void) {
    const uint8_t atom[] = {0, 0, 0, 2, 0, 12, 0, 0};
    SGLocalMusicSong *two = song(@"02.m4a", @{@"title": @"Lumière", @"artist": @"Zoë", @"album": @"ADL",
        @"track": [NSData dataWithBytes:atom length:sizeof(atom)]}, nil);
    SGLocalMusicSong *deluxe = song(@"deluxe.mp3", @{@"artist": @"Zoë", @"album": @"ADL (Deluxe)"}, nil);
    SGLocalMusicSong *unreleased = song(@"demo.mp3", @{@"artist": @"Zoë", @"album": @"ADL (Unreleased)"}, nil);
    SGLocalMusicSong *different = song(@"different.mp3", @{@"artist": @"Arc", @"album": @"ADL"}, nil);
    SGLocalMusicSong *unknown = song(@"loose.wav", @{@"artist": @"Zoë", @"album": @"Unknown Album"}, nil);
    SGLocalMusicSong *uncredited = song(@"another.wav", @{@"album": @"ADL", @"artist": @"Unknown Artist"}, nil);
    SGLocalMusicSong *unnumbered = song(@"00.mp3", @{@"artist": @"Zoë", @"album": @"ADL", @"disc": @"-2", @"track": @"3x"}, nil);
    SGLocalMusicSong *secondDisc = song(@"disc2.mp3", @{@"artist": @"Zoë", @"album": @"ADL", @"disc": @"02/2", @"track": @1}, nil);
    SGLocalMusicSong *first = song(@"01.mp3", @{@"artist": @"Guest", @"albumArtist": @" ZOË ", @"album": @" adl ", @"track": @"01/12", @"disc": @1}, nil);
    NSArray *songs = @[two, deluxe, unreleased, different, unknown, uncredited, unnumbered, secondDisc, first];
    SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:songs];
    HARNESS_CHECK([index.songs isEqual:songs] && index.albums.count == 4);
    HARNESS_CHECK(!unnumbered.track && !unnumbered.disc && first.track == 1 && two.track == 2 && secondDisc.disc == 2);
    HARNESS_CHECK([first.artist isEqual:@"Guest"] && [first.albumArtist isEqual:@"ZOË"]);
    NSArray<SGLocalMusicGroup *> *recent = [index albumsMatching:nil sort:SGLocalMusicSortRecent];
    SGLocalMusicGroup *album = recent.firstObject;
    HARNESS_CHECK([index albumForSong:first] == album && ![index albumForSong:unknown] && ![index albumForSong:uncredited]);
    HARNESS_CHECK(album.importOrder == songs.count - 1 && recent[1].songs.firstObject == different);
    HARNESS_CHECK(([album.songs isEqual:@[first, two, unnumbered, secondDisc]]));
    HARNESS_CHECK([[index albumsMatching:@"  Lumiere " sort:SGLocalMusicSortTitle] isEqual:@[album]]);
    HARNESS_CHECK([[index albumsMatching:@"guest" sort:SGLocalMusicSortTitle] isEqual:@[album]]);
    HARNESS_CHECK([index albumsMatching:@"ZOE" sort:SGLocalMusicSortArtist].count == 3);
    HARNESS_CHECK([index albumsMatching:@"deluxe" sort:SGLocalMusicSortTitle].firstObject.songs.firstObject == deluxe);
    HARNESS_CHECK(![index albumsMatching:@"loose" sort:SGLocalMusicSortTitle].count);
    HARNESS_CHECK([index albumsMatching:nil sort:SGLocalMusicSortArtist].firstObject.songs.firstObject == different);
    HARNESS_CHECK([index albumsForArtist:[index artistNamed:@"guest"]].firstObject == album);
    HARNESS_CHECK([index albumsForArtist:[index artistNamed:@"zoë"]].count == 3);

    SGLocalMusicSong *left = song(@"left.flac", @{@"artist": @"A", @"album": @"Night  Drive", @"compilation": @YES}, nil);
    SGLocalMusicSong *right = song(@"right.m4a", @{@"artist": @"B", @"album": @"Night Drive", @"compilation": @"1"}, nil);
    SGLocalMusicSong *solo = song(@"solo.mp3", @{@"artist": @"C", @"album": @"Night Drive"}, nil);
    SGLocalMusicSong *late = song(@"late.mp3", @{@"artist": @"D", @"album": @"Night Drive", @"albumArtist": @"Various Artists"}, nil);
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[solo, left, right]];
    album = [index albumsMatching:nil sort:SGLocalMusicSortRecent].firstObject;
    HARNESS_CHECK(index.albums.count == 2 && album.compilation && !album.artist.length && album.songs.count == 2);
    HARNESS_CHECK([index albumsMatching:@"various" sort:SGLocalMusicSortTitle].firstObject == album);
    index = [[SGLocalMusicIndex alloc] initWithSongs:@[solo, left, right, late]];
    HARNESS_CHECK(index.albums.count == 2 && [index albumsMatching:nil sort:SGLocalMusicSortRecent].firstObject.songs.count == 3);
    NSLog(@"[harness] PASS edition and compilation identity, track credits, missing tags, disc order, album search and sorting");
}

int main(void) {
    @autoreleasepool {
        checkAlbumIndex();
        SGLocalMusicSong *a = song(@"Live/A.flac", @{@"title": @"A", @"artist": @"Guest", @"albumArtist": @"Ensemble", @"album": @"Night", @"disc": @2, @"track": @1}, @{});
        SGLocalMusicSong *b = song(@"Live/B.m4a", @{@"title": @"B", @"artist": @"Ensemble", @"album": @"Night", @"disc": @1, @"track": @2}, @{});
        SGLocalMusicSong *c = song(@"C.mp3", @{@"title": @"C", @"artist": @"Ensemble", @"album": @"Night", @"disc": @1, @"track": @1}, @{});
        SGLocalMusicSong *d = song(@"Live/D.flac", @{@"title": @"D", @"artist": @"Ensemble", @"album": @"Night", @"disc": @1, @"track": @2}, @{});
        SGLocalMusicSong *missing = song(@"unlabelled.flac", @{}, @{});
        SGLocalMusicSong *other = song(@"Other.mp3", @{@"artist": @"Other", @"album": @"Night"}, @{});
        SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:@[a, b, c, d, missing, other]];
        HARNESS_CHECK([index artistNamed:@"Ensemble"].songs.count == 4);
        HARNESS_CHECK(index.albums.count == 2);
        SGLocalMusicGroup *album = [index albumsForArtist:[index artistNamed:@"Ensemble"]].firstObject;
        HARNESS_CHECK(([[album.songs valueForKey:@"title"] isEqual:@[@"C", @"B", @"D", @"A"]]));
        HARNESS_CHECK(index.artists.firstObject.name.length == 0 && index.artists.firstObject.songs.count == 1);
        HARNESS_CHECK([index.songs containsObject:missing] && [missing.title isEqual:@"unlabelled"]);
        HARNESS_CHECK(([[index.folders valueForKey:@"name"] isEqual:@[@"", @"Live"]]));
        HARNESS_CHECK(index.folders.lastObject.songs.count == 3);
        HARNESS_CHECK([[index artistNamed:@"eNsEmBlE"].name isEqual:@"Ensemble"]);
        HARNESS_CHECK([index artistNamed:@"Absent"] == nil && [index artistNamed:@""] == nil);
        SGLocalMusicSong *edited = song(@"edited.mp3", @{@"title": @"Original", @"album": @"Old", @"artist": @"Old Artist"},
            @{@"title": @"My Title", @"artist": @"My Artist", @"album": @"My Album"});
        HARNESS_CHECK([edited.title isEqual:@"My Title"] && [edited.artist isEqual:@"My Artist"] && [edited.album isEqual:@"My Album"]);
        HARNESS_CHECK(SGLocalMusicSupportsVersion(@"9.1.90") && SGLocalMusicSupportsVersion(@"9.2.0") && SGLocalMusicSupportsVersion(@"9.2.10"));
        HARNESS_CHECK(!SGLocalMusicSupportsVersion(@"9.2.1"));
        HARNESS_CHECK(!SGLocalMusicSupportsVersion(@"9.1.78") && !SGLocalMusicSupportsVersion(@"9.1.88"));
        NSError *free = [NSError errorWithDomain:@"com.spotify.SPTPlayer" code:101
            userInfo:@{@"kSPTPlayerErrorDisallowReasonsKey": [NSSet setWithObject:@"mft_disallow"]}];
        HARNESS_CHECK([SGLocalMusicFailureMessage(free) isEqual:@"Spotify Free limits playing chosen songs. Spoof Premium in Spotifix Settings lifts this limit."]);
        NSError *conflict = [NSError errorWithDomain:@"com.spotify.SPTPlayer" code:100 userInfo:nil];
        HARNESS_CHECK([SGLocalMusicFailureMessage(conflict) isEqual:@"Spotify could not play this."]);
        SGLocalMusicObservations *observations = [SGLocalMusicObservations new];
        NSArray *originalIdentity = @[@1, @10, @100, @42, @0, @42, @0];
        NSArray *replacementIdentity = @[@1, @11, @100, @42, @0, @42, @0];
        NSDictionary *pending = [observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"first" session:nil
            readIdentity:^{ return originalIdentity; }];
        HARNESS_CHECK([observations verifiedObservation:pending currentIdentity:replacementIdentity] == nil);
        HARNESS_CHECK([observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"first" session:nil
            readIdentity:^{ HARNESS_FAIL(@"Position report reread a replaced file"); return replacementIdentity; }] == nil);
        SGAccountScope *session = [SGAccountScope new];
        NSDictionary *retry = [observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"first" session:session
            readIdentity:^{ HARNESS_FAIL(@"Account resolution recaptured a replaced file"); return replacementIdentity; }];
        HARNESS_CHECK([retry isEqual:pending] && ![observations verifiedObservation:retry currentIdentity:replacementIdentity]);
        NSDictionary *replayed = [observations captureURI:@"spotify:local:::same:180" path:@"/same.m4a" playbackID:@"second" session:session
            readIdentity:^{ return replacementIdentity; }];
        HARNESS_CHECK(([[observations verifiedObservation:replayed currentIdentity:replacementIdentity]
            isEqual:@{@"uri": @"spotify:local:::same:180", @"identity": @[@1, @11, @100, @42, @0, @42, @0]}]));
        HARNESS_CHECK(!SGLocalMusicObservationContract(ObservationStateWithoutLoading.class, ObservationTrack.class));
        HARNESS_CHECK(!SGLocalMusicObservationContract(ObservationState.class, NSObject.class));
        HARNESS_CHECK(SGLocalMusicObservationContract(ObservationState.class, ObservationTrack.class));
        SGLocalMusicFileCache *files = [SGLocalMusicFileCache new];
        __block NSArray *identity = @[@1, @10, @100, @42, @0, @42, @0];
        [files entryForName:@"same.m4a" identity:^{ return identity; } read:^{ return @{@"title": @"Old"}; }];
        identity = @[@1, @11, @100, @42, @0, @42, @0];
        NSDictionary *fresh = [files entryForName:@"same.m4a" identity:^{ return identity; } read:^{ return @{@"title": @"Fresh"}; }];
        HARNESS_CHECK([fresh[@"metadata"][@"title"] isEqual:@"Fresh"]);
        identity = @[@1, @12, @100, @42, @0, @42, @0];
        HARNESS_CHECK(([files entryForName:@"same.m4a" identity:^{ return identity; } read:^{
            identity = @[@1, @13, @100, @42, @0, @42, @0];
            return @{@"title": @"Superseded"};
        }] == nil));
        SGLocalMusicArtworkReference *first = [[SGLocalMusicArtworkReference alloc] initWithURL:[NSURL fileURLWithPath:@"/one"]
            identity:@[@1] format:@"fixture" item:0 edited:NO];
        SGLocalMusicArtworkReference *second = [[SGLocalMusicArtworkReference alloc] initWithURL:[NSURL fileURLWithPath:@"/two"]
            identity:@[@2] format:@"fixture" item:0 edited:NO];
        SGLocalMusicSong *one = [[SGLocalMusicSong alloc] initWithName:@"one" metadataURI:nil tags:@{@"artist": @"Artist", @"album": @"Album"} edit:@{} artwork:first];
        SGLocalMusicSong *two = [[SGLocalMusicSong alloc] initWithName:@"two" metadataURI:nil tags:@{@"artist": @"Artist", @"album": @"Album"} edit:@{} artwork:second];
        SGLocalMusicSong *gap = song(@"gap", @{@"artist": @"Artist", @"album": @"Album"}, nil);
        SGLocalMusicIndex *sharedAlbum = [[SGLocalMusicIndex alloc] initWithSongs:@[one, two, gap]];
        HARNESS_CHECK(sharedAlbum.albums.firstObject.artwork == first && gap.artwork == first && two.artwork == second);
        UIImage *red = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(2, 2)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 2, 2));
        }];
        SGLocalMusicArtworkCache *artwork = [SGLocalMusicArtworkCache new];
        [artwork imageForReference:one.artwork pixelSize:2 decode:^{ return red; }];
        HARNESS_CHECK([artwork imageForReference:gap.artwork pixelSize:2 decode:^{ return (UIImage *)nil; }] == red);
        HARNESS_CHECK(![artwork imageForReference:two.artwork pixelSize:2 decode:^{ return (UIImage *)nil; }]);
        checkPlaybackMappings();
        checkFLAC(red);
        checkLibrary();
        checkLocalTransport();
        checkNativePlayback();
        SGCheckLoadingView();
        checkLibraryRoute();
        NSLog(@"[harness] PASS local pages: grouping, ordering, edit overlay, artist lookup, build gating and Spotify refusal messages");
        NSLog(@"[harness] PASS reimport identity/pending replacement and shared album artwork cache entry");
        NSLog(@"[harness] PASS stale playback observation rejection, fresh-load verification and missing-selector gating");
    }
    return 0;
}
