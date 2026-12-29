#import "Core/SGDataRoot.h"
#import "Redesigned/Playlist/PlaylistSnapshot.h"
#import "Shared/PlaylistHistory/SGPlaylistHistory.h"
#import "Shared/PlaylistHistory/SGPlaylistCoverage.h"

static NSURL *root;
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }

static void check(BOOL ok, const char *why) {
    if (ok) return;
    fprintf(stderr, "FAIL: %s\n", why);
    exit(1);
}

static NSString *playlist(NSUInteger number) {
    return [NSString stringWithFormat:@"spotify:playlist:%022lu", (unsigned long)number];
}

static NSString *song(NSUInteger number) {
    return [NSString stringWithFormat:@"spotify:track:%022lu", (unsigned long)number];
}

static void loads(void) {
    NSString *uri = playlist(1), *next = @"hm://context-resolve/v1/next?cursor=2";
    NSDictionary *row = @{@"uri":song(1), @"metadata":@{@"title":@"Song", @"artist_name":@"Artist"}};
    NSDictionary *first = @{@"uri":uri, @"revision":@"a", @"metadata":@{@"total_tracks":@"5"},
        @"pages":@[@{@"tracks":@[row, row], @"next_page_url":next}]};
    SGRPlaylistSnapshot *snapshot = [[SGRPlaylistSnapshot alloc] initWithURI:uri];
    check([snapshot consume:first] && snapshot.nextURL && !snapshot.songs, "no partial snapshot");
    check([snapshot consume:@{@"tracks":@[@{@"uri":song(2)}, @{@"uri":@"spotify:local:a:b:c:123"},
                                          @{@"uri":@"spotify:episode:0000000000000000000001"}]}] &&
        !snapshot.nextURL && [snapshot.songs isEqual:@[song(1), song(2)]] &&
        [snapshot.labels[song(1)] isEqual:@[@"Song", @"Artist"]], "complete, ordered and deduplicated");
    for (id tail in @[@{@"tracks":@[row]}, @{@"tracks":@[row,row,row], @"revision":@"b"},
                      @{@"tracks":@[row,row,row], @"next_page_url":next}, NSNull.null]) {
        snapshot = [[SGRPlaylistSnapshot alloc] initWithURI:uri];
        check([snapshot consume:first] && ![snapshot consume:tail] && !snapshot.songs, "reject a short, changed, cyclic or failed continuation");
    }
    for (id bad in @[@{@"uri":playlist(2), @"pages":@[@{@"tracks":@[row]}]},
                     @{@"uri":uri, @"pages":@[]}, @{@"uri":uri, @"pages":@[@{@"tracks":@[]}]},
                     @{@"uri":uri, @"pages":@[@{@"tracks":@[row], @"has_more":@YES}]},
                     @{@"uri":uri, @"pages":@[@{@"tracks":@[row], @"is_partial":@YES}]},
                     @{@"uri":uri, @"pages":@[@{@"tracks":@[row,@{@"uri":@"spotify:track:short"}]}]},
                     @{@"uri":uri, @"pages":@[@{@"tracks":@[row,NSNull.null]}]},
                     @{@"uri":uri, @"pages":@[@{@"tracks":@[row], @"next_page_url":@"https://example.invalid/page"}]}]) {
        snapshot = [[SGRPlaylistSnapshot alloc] initWithURI:uri];
        check(![snapshot consume:bad] && !snapshot.songs, "reject malformed or incomplete context");
    }
    snapshot = [[SGRPlaylistSnapshot alloc] initWithURI:uri];
    check([snapshot consume:@{@"uri":uri, @"total":@0, @"pages":@[@{@"tracks":@[]}]}] &&
          [snapshot.songs isEqual:@[]], "authoritative empty playlist");
}

static void store(void) {
    NSString *a = [@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
    NSString *b = [@"" stringByPaddingToLength:64 withString:@"b" startingAtIndex:0];
    NSString *uri = playlist(1);
    SGPlaylistHistory *(^record)(NSString *, NSString *, NSArray *, int) = ^(NSString *key, NSString *list, NSArray *songs, int time) {
        return [SGPlaylistHistory historyForAccount:key playlist:list songs:songs labels:@{song(1):@[@"Track", @"Artist"]}
            at:[NSDate dateWithTimeIntervalSince1970:time]];
    };
    check(!record(nil,uri,@[],0) && !record(a,@"spotify:collection:tracks",@[],0), "require account and real playlist");
    check(record(a,uri,@[song(1),song(1),song(2),song(3)],1).versions.count == 1, "baseline");
    check(record(a,uri,@[song(2),song(1),song(3)],2).versions.count == 1, "no churn from duplicates or sort");
    check(record(b,uri,nil,0).versions.count == 0 && record(a,playlist(2),nil,0).versions.count == 0, "separate accounts and playlists");
    check(record(a,uri,@[song(3),song(4)],4).versions.count == 2, "second visit");
    check(!record(a,uri,@[song(5)],3) && !record(a,uri,@[@"invalid"],5), "reject stale or malformed writes");
    SGPlaylistHistory *history = record(a,uri,nil,0);
    check(history.versions.count == 2 && [history.labels[song(1)].firstObject isEqual:@"Track"], "saved history survives failed load");
    SGPlaylistVersion *current = history.versions.firstObject, *prior = history.versions.lastObject;
    NSArray *removed = [prior songsMissingFrom:current];
    check([removed isEqual:@[song(2),song(1)]] && [[current songsMissingFrom:prior] isEqual:@[song(4)]], "ordered changes");
    NSOrderedSet *selection = [NSOrderedSet orderedSetWithArray:@[song(1),song(1),song(2)]];
    NSURL *url = SGPlaylistRecoveryURL(removed,selection,current);
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    check([url.absoluteString hasPrefix:@"spotify:add-to-playlist?"] &&
          [parts.queryItems.firstObject.value isEqual:[removed componentsJoinedByString:@","]], "picker in playlist order without duplicates");
    check(!SGPlaylistRecoveryURL(removed,selection,prior) && !SGPlaylistRecoveryURL(removed,selection,nil) &&
          !SGPlaylistRecoveryURL(@[song(1)],selection,current), "no stale or unrelated songs");
    for (int i = 5; i < 20; i++) history = record(a,uri,@[song(i)],i);
    check(history.versions.count == SGHistoryMaxVersions && !history.labels[song(1)], "version and label retention");
    for (int i = 2; i <= SGHistoryMaxPlaylists + 1; i++) check(record(a,playlist(i),@[song(i)],i) != nil, "record playlist");
    check(record(a,uri,nil,0).versions.count == 0 && record(a,playlist(2),nil,0).versions.count == 1, "evict least recent playlist");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        loads();
        store();
        puts("PASS playlist history snapshots, account storage and recovery");
        return 0;
    }
}
