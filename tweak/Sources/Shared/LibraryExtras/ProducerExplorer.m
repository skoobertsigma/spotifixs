#import "LibrarySupport.h"
#import "LibraryRequest.h"
#import "CreditRules.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumTracks.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

static NSString *producerTitle(void) { return SGL(@"library.producers", @"Producer Explorer"); }
static NSString *performerTitle(void) { return SGL(@"library.producers.artist", @"Artist"); }
static NSString *loadText(void) { return SGL(@"settings.stats.status.loading", @"Loading…"); }

static NSURL *creditsURL(NSString *uri) {
    if (!SGSpotifyValidURI(uri, @"track")) return nil;
    return SGLibEndpoint([NSString stringWithFormat:@"/track-credits-view/v0/experimental/%@/credits",
        [uri componentsSeparatedByString:@":"].lastObject]);
}

static NSArray *list(id input) { return [input isKindOfClass:NSArray.class] ? input : @[]; }

static NSDictionary *credit(id artist, NSString *role) {
    if (![artist isKindOfClass:NSDictionary.class]) return nil;
    NSString *name = SGLibText(artist[@"name"]);
    if (!name.length || name.length > 512) return nil;
    NSString *uri = artist[@"uri"];
    if (!SGSpotifyValidURI(uri, @"artist")) uri = SGSpotifyURIFromGID(artist[@"gid"], @"artist");
    return @{@"name":name, @"uri":uri ?: @"", @"role":role.length ? role : performerTitle()};
}

// Keep the role text supplied by Spotify, including localized roles and
// contributors with no artist profile. Never infer a producer from a title.
static NSArray *credits(NSDictionary *json, NSString *uri) {
    if (!json || (json[@"trackUri"] && ![json[@"trackUri"] isEqual:uri])) return nil;
    NSMutableOrderedSet *result = [NSMutableOrderedSet orderedSet];
    for (id group in list(json[@"roleCredits"] ?: json[@"role_credits"])) {
        if (![group isKindOfClass:NSDictionary.class]) continue;
        NSString *role = SGLibText(group[@"roleTitle"] ?: group[@"role_title"]);
        for (id artist in list(group[@"artists"])) {
            NSDictionary *row = credit(artist, role);
            if (row) [result addObject:row];
        }
    }
    return result.array;
}

static SGCreditMatch matchPerson(NSDictionary *selected, NSDictionary *other) {
    NSString *a = selected[@"uri"], *b = other[@"uri"];
    NSString *first = [selected[@"name"] precomposedStringWithCanonicalMapping];
    NSString *second = [other[@"name"] precomposedStringWithCanonicalMapping];
    return SGCreditCompare(a.length && b.length, [a isEqual:b], [first caseInsensitiveCompare:second] == NSOrderedSame);
}

static void openContributor(NSDictionary *person, BOOL search) {
    NSString *uri = person[@"uri"];
    if (search) {
        NSString *query = [person[@"name"] stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
        uri = [@"spotify:search:" stringByAppendingString:query ?: @""];
    }
    if (!SGOpenSpotifyURI([NSURL URLWithString:uri])) SGLibNotice(producerTitle(), SGLibUnavailable(), NO);
}

enum { kCreditScanLimit = 20 };

@interface SGProducerController : SGLibraryPage
- (void)loadSong:(NSString *)uri;
@end

@implementation SGProducerController {
    NSString *_uri, *_title;
    NSArray *_credits;
    NSDictionary *_person;
    NSMutableDictionary *_cache;
    NSMutableOrderedSet<NSString *> *_candidates;
    NSMutableArray<NSDictionary *> *_matches;
    NSUInteger _revision, _cursor;
    BOOL _loading, _partial, _scanning, _artistOnly;
    NSURLSessionDataTask *_task;
    dispatch_block_t _cancelAlbum;
}

- (void)dealloc {
    [_task cancel];
    if (_cancelAlbum) _cancelAlbum();
}

- (void)stop {
    ++_revision;
    [_task cancel];
    _task = nil;
    if (_cancelAlbum) _cancelAlbum();
    _cancelAlbum = nil;
    _scanning = _loading = NO;
}

- (void)accountChanged {
    [self stop];
    _uri = _title = nil;
    _person = nil;
    _credits = nil;
    _cache = nil;
    _candidates = nil;
    _matches = nil;
    _artistOnly = _partial = NO;
}

- (void)loadSong:(NSString *)uri {
    if (!uri) { SGLibNotice(producerTitle(), SGLibUnavailable(), NO); return; }
    [self accountChanged];
    _uri = uri;
    _title = [uri componentsSeparatedByString:@":"].lastObject;
    _cache = [NSMutableDictionary dictionary];
    _loading = YES;
    [self refresh];
    __weak typeof(self) weakSelf = self;
    NSUInteger revision = _revision;
    _task = SGLibRequest(self.account, creditsURL(uri), ^(NSDictionary *json, NSInteger status) {
        SGProducerController *page = weakSelf;
        if (!page || revision != page->_revision) return;
        page->_credits = credits(json, uri);
        if (page->_credits.count && SGLibText(json[@"trackTitle"]).length) page->_title = SGLibText(json[@"trackTitle"]);
        if (page->_credits.count || SGCreditStop((int)status)) {
            page->_loading = NO;
            [page refresh];
        } else [page loadArtists];
    });
}

// Some releases expose just their performing artists. Keep these visibly
// separate from detailed credits when Spotify has none for this recording.
- (void)loadArtists {
    NSString *uri = _uri;
    __weak typeof(self) weakSelf = self;
    NSUInteger revision = _revision;
    _task = SGLibRequest(self.account, SGLibEndpoint(SGSpotifyMetadataPath(uri, @"track")), ^(NSDictionary *json, NSInteger status) {
        SGProducerController *page = weakSelf;
        if (!page || revision != page->_revision) return;
        if (json[@"gid"] && ![SGSpotifyTrackURIFromGID(json[@"gid"]) isEqual:uri]) json = nil;
        NSMutableArray *artists = [NSMutableArray array];
        for (id raw in list(json[@"artist"])) {
            NSDictionary *artist = credit(raw, performerTitle());
            if (artist) [artists addObject:artist];
        }
        if (SGLibText(json[@"name"]).length) page->_title = SGLibText(json[@"name"]);
        page->_credits = artists;
        page->_artistOnly = YES;
        page->_loading = NO;
        [page refresh];
    });
}

- (void)selectPerson:(NSDictionary *)person {
    [self stop];
    _person = person;
    _matches = [NSMutableArray array];
    _candidates = [NSMutableOrderedSet orderedSet];
    _cursor = 0;
    _partial = NO;
    _scanning = YES;
    [self refresh];
    NSString *uri = _uri;
    NSString *album = [uri isEqual:SGLibCurrent(NO)] ? SGLibCurrent(YES) : nil;
    if (album) { [self scanAlbum:album]; return; }
    __weak typeof(self) weakSelf = self;
    NSUInteger revision = _revision;
    _task = SGLibRequest(self.account, SGLibEndpoint(SGSpotifyMetadataPath(uri, @"track")), ^(NSDictionary *json, NSInteger status) {
        SGProducerController *page = weakSelf;
        if (!page || revision != page->_revision) return;
        if (json[@"gid"] && ![SGSpotifyTrackURIFromGID(json[@"gid"]) isEqual:uri]) json = nil;
        id albumInfo = json[@"album"];
        if (SGCreditStop((int)status)) { page->_partial = YES; page->_scanning = NO; [page refresh]; return; }
        [page scanAlbum:[albumInfo isKindOfClass:NSDictionary.class] ? SGSpotifyURIFromGID(albumInfo[@"gid"], @"album") : nil];
    });
}

- (void)scanAlbum:(NSString *)album {
    NSString *path = SGSpotifyAlbumMetadataPath(album);
    if (!path || self.account != SGSpclientHeaderAccount()) { _partial = YES; [self scanQueue]; return; }
    __weak typeof(self) weakSelf = self;
    NSUInteger revision = _revision;
    _cancelAlbum = SGSpotifyMetadataRequest(path, nil, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableOrderedSet *tracks = [NSMutableOrderedSet orderedSet];
        NSDictionary *record = !error && status == 200 ? SGSpotifyVisitAlbum(data, ^BOOL(NSString *uri, NSString *name, NSUInteger position) {
            if (tracks.count < kCreditScanLimit + 1) [tracks addObject:uri];
            return YES;
        }) : nil;
        BOOL valid = record && (!record[@"uri"] || [record[@"uri"] isEqual:album]) &&
            (!record[@"gid"] || [SGSpotifyURIFromGID(record[@"gid"], @"album") isEqual:album]);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGProducerController *page = weakSelf;
            if (!page || revision != page->_revision || page.account != SGAccountScope.current) return;
            page->_cancelAlbum = nil;
            if (valid) [page->_candidates unionOrderedSet:tracks];
            else page->_partial = YES;
            if (SGCreditStop((int)status)) { page->_scanning = NO; [page refresh]; return; }
            [page scanQueue];
        });
    });
}

- (void)scanQueue {
    [_candidates removeObject:_uri];
    for (SPTPlayerTrack *track in SGPlayerUpcomingTracks(SGPlayerState(), kCreditScanLimit + 1)) {
        NSString *uri = SGLibURI(SGURIString(track.URI), @"track");
        if (uri && ![uri isEqual:_uri]) [_candidates addObject:uri];
    }
    [self advance];
}

- (void)check:(NSString *)uri result:(NSDictionary *)result {
    SGCreditMatch best = SGCreditNone;
    NSString *role = nil;
    for (NSDictionary *other in result[@"people"]) {
        SGCreditMatch match = matchPerson(_person, other);
        if (match > best) { best = match; role = other[@"role"]; }
    }
    if (best == SGCreditNone) return;
    if (best == SGCreditByName)
        role = [NSString stringWithFormat:@"%@ · %@", role, SGL(@"library.producers.name", @"Name match")];
    [_matches addObject:@{@"uri":uri, @"title":result[@"title"], @"detail":role}];
}

- (void)advance {
    while (_cursor < MIN(_candidates.count, kCreditScanLimit)) {
        NSString *uri = _candidates[_cursor++];
        if (_cache[uri]) { [self check:uri result:_cache[uri]]; continue; }
        __weak typeof(self) weakSelf = self;
        NSUInteger revision = _revision;
        _task = SGLibRequest(self.account, creditsURL(uri), ^(NSDictionary *json, NSInteger status) {
            SGProducerController *page = weakSelf;
            if (!page || revision != page->_revision) return;
            NSArray *people = credits(json, uri);
            if (people.count) {
                NSString *title = SGLibText(json[@"trackTitle"]);
                NSDictionary *result = @{@"people":people, @"title":title.length ? title : [uri componentsSeparatedByString:@":"].lastObject};
                page->_cache[uri] = result;
                [page check:uri result:result];
            } else page->_partial = YES;
            if (SGCreditStop((int)status)) { page->_scanning = NO; [page refresh]; return; }
            [page advance];
        });
        [self refresh];
        return;
    }
    _scanning = NO;
    [self refresh];
}

- (void)backToCredits {
    [self stop];
    _person = nil;
    [self refresh];
}

- (void)populate {
    __weak typeof(self) weakSelf = self;
    SGAccountScope *account = self.account;
    NSString *uri = _uri;
    if (!_person) {
        [self row:SGLibSong() detail:nil icon:@"waveform" action:^{ [weakSelf loadSong:SGLibCurrent(NO)]; }];
        [self row:SGLibLink() detail:nil icon:@"link" action:^{
            [weakSelf askURI:@"track" title:producerTitle() apply:^(NSString *song) { [weakSelf loadSong:song]; }];
        }];
        if (!uri) return;
        [self section:_title];
        if (_loading) { [self row:loadText() detail:nil icon:nil action:nil]; return; }
        if (!_credits.count || _artistOnly)
            [self row:SGL(@"library.retry", @"Try again") detail:SGL(@"library.producers.unavailable", @"Spotify didn’t return full credits for this song.")
                icon:@"arrow.clockwise" action:^{ [weakSelf loadSong:uri]; }];
        for (NSDictionary *person in _credits) {
            [self item:person[@"name"] detail:person[@"role"] icon:@"person.circle"
                action:^{ [weakSelf selectPerson:person]; } remove:nil];
        }
        return;
    }
    NSDictionary *person = _person;
    [self row:_title detail:person[@"name"] icon:@"chevron.backward" action:^{ [weakSelf backToCredits]; }];
    if ([person[@"uri"] length]) [self row:SGL(@"library.producers.profile", @"Open artist profile") detail:nil icon:@"person"
        action:^{ openContributor(person, NO); }];
    [self row:SGL(@"library.producers.search", @"Search Spotify") detail:person[@"name"] icon:@"magnifyingglass"
        action:^{ openContributor(person, YES); }];
    [self section:SGL(@"library.producers.more", @"More credits")];
    if (_scanning) {
        NSString *progress = _cursor ? [NSString stringWithFormat:@"%lu / %lu", (unsigned long)_cursor,
            (unsigned long)MIN(_candidates.count, kCreditScanLimit)] : nil;
        [self row:loadText() detail:progress icon:nil action:nil];
    } else if (_partial) {
        [self row:SGL(@"library.retry", @"Try again") detail:SGL(@"library.producers.partial", @"Some credits were unavailable.")
            icon:@"arrow.clockwise" action:^{ [weakSelf selectPerson:person]; }];
    } else if (!_matches.count) {
        [self row:SGL(@"library.producers.none", @"No other matching credits found.") detail:nil icon:nil action:nil];
    }
    for (NSDictionary *match in _matches) {
        [self item:match[@"title"] detail:match[@"detail"] icon:@"play.fill"
            action:^{ SGLibPlay(@[match[@"uri"]], account); } remove:nil];
    }
}
@end

UIViewController *SGProducerPage(void) {
    return [[SGProducerController alloc] initWithTitle:producerTitle()
        intro:SGL(@"library.producers.intro", @"Choose a song, then tap a producer, songwriter or collaborator. Check Spotify credits for up to 20 other songs from the album and queue, or search by name.")];
}

void SGExploreProducers(NSString *input) {
    SGProducerController *page = (id)SGProducerPage();
    if (page.account) [page loadSong:SGLibURI(input, @"track")];
    SGShowPage(SGTopController(), page);
}
