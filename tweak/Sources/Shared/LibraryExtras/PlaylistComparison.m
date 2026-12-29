#import "LibrarySupport.h"
#import "LibraryRequest.h"
#import "PlaylistRules.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

static NSString *compareTitle(void) { return SGL(@"library.compare", @"Playlist Comparison"); }
static NSString *listName(BOOL second) {
    return second ? SGL(@"library.compare.b", @"Playlist B") : SGL(@"library.compare.a", @"Playlist A");
}

// A context may include inline pages and deferred page URLs interleaved.
// Only publish a comparison after every continuation has resolved.
@interface SGCompareSource : NSObject
@property (nonatomic, copy) NSString *uri, *name;
@property (nonatomic, strong) NSMutableOrderedSet<NSString *> *songs;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *labels;
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) dispatch_block_t changed;
@property (nonatomic) BOOL failed, ready;
- (void)start;
@end

@implementation SGCompareSource {
    NSMutableArray *_pending;
    NSMutableSet *_visited;
    NSURLSessionDataTask *_task;
    NSUInteger _entries, _pages;
}

- (void)dealloc { [_task cancel]; }
- (void)start {
    _songs = [NSMutableOrderedSet orderedSet];
    _labels = [NSMutableDictionary dictionary];
    _visited = [NSMutableSet set];
    _pending = [NSMutableArray arrayWithObject:[@"/context-resolve/v1/" stringByAppendingString:_uri]];
    [self advance];
}

- (BOOL)enqueue:(id)cursor {
    if (!cursor || cursor == NSNull.null || [cursor isEqual:@""]) return YES;
    if (![cursor isKindOfClass:NSString.class]) return NO;
    id following = _pending.lastObject;
    if ([following isEqual:cursor] || ([following isKindOfClass:NSDictionary.class] && [following[@"page_url"] isEqual:cursor])) return YES;
    [_pending addObject:cursor];
    return YES;
}

- (BOOL)consume:(NSDictionary *)json {
    if (!json || ((_visited.count == 1 || json[@"uri"]) && ![json[@"uri"] isEqual:_uri])) return NO;
    id metadata = json[@"metadata"];
    if ([metadata isKindOfClass:NSDictionary.class] && SGLibText(metadata[@"context_description"]).length)
        _name = SGLibText(metadata[@"context_description"]);
    NSArray *pages = json[@"pages"];
    if (!pages && [json[@"tracks"] isKindOfClass:NSArray.class]) pages = @[json];
    if (![pages isKindOfClass:NSArray.class] || pages.count + _pending.count > SGLibMaxPages ||
        (json[@"pages"] && ![self enqueue:json[@"next_page_url"]])) return NO;
    for (id page in pages.reverseObjectEnumerator) {
        if (![page isKindOfClass:NSDictionary.class]) return NO;
        [_pending addObject:page];
    }
    return YES;
}

- (BOOL)append:(NSDictionary *)page {
    if (++_pages > SGLibMaxPages) return NO;
    NSArray *tracks = page[@"tracks"];
    if (tracks && ![tracks isKindOfClass:NSArray.class]) return NO;
    if (![self enqueue:page[@"next_page_url"]]) return NO;
    if (!tracks.count && SGLibText(page[@"page_url"]).length) {
        NSURL *deferred = SGLibEndpoint(page[@"page_url"]);
        if (!deferred) return NO;
        if (![_visited containsObject:deferred]) return [self enqueue:page[@"page_url"]];
    }
    if (!tracks || _entries + tracks.count > SGLibMaxEntries) return NO;
    _entries += tracks.count;
    for (id row in tracks) {
        if (![row isKindOfClass:NSDictionary.class]) return NO;
        NSString *uri = row[@"uri"] ?: SGSpotifyTrackURIFromGID(row[@"gid"]);
        if (![uri isKindOfClass:NSString.class]) return NO;
        if (!SGSpotifyValidURI(uri, @"track")) continue;
        [_songs addObject:uri];
        NSDictionary *info = [row[@"metadata"] isKindOfClass:NSDictionary.class] ? row[@"metadata"] : row;
        NSString *title = SGLibText(info[@"title"] ?: info[@"name"]);
        if (title.length) _labels[uri] = SGLibRecord(uri, title, info[@"artist_name"]);
    }
    return YES;
}

- (void)advance {
    while (_pending.count && !_failed) {
        id next = _pending.lastObject;
        [_pending removeLastObject];
        if ([next isKindOfClass:NSDictionary.class]) { _failed = ![self append:next]; continue; }
        NSURL *url = SGLibEndpoint(next);
        if (!url || _visited.count >= SGLibMaxPages || [_visited containsObject:url]) { _failed = YES; break; }
        [_visited addObject:url];
        __weak typeof(self) weakSelf = self;
        _task = SGLibRequest(_account, url, ^(NSDictionary *json, NSInteger status) {
            SGCompareSource *source = weakSelf;
            if (!source) return;
            source.failed = ![source consume:json];
            [source advance];
        });
        return;
    }
    _ready = !_failed;
    _changed();
}
@end

@interface SGCompareController : SGLibraryPage
- (void)select:(NSString *)uri second:(BOOL)second;
@end

@implementation SGCompareController {
    SGCompareSource *_lists[2];
    NSArray<NSArray<NSString *> *> *_groups;
    NSMutableDictionary *_labels;
    NSMutableSet *_queried;
    NSUInteger _filter, _offset;
}

- (void)accountChanged {
    _lists[0] = _lists[1] = nil;
    _labels = nil;
    _queried = nil;
    _groups = nil;
}

- (void)select:(NSString *)uri second:(BOOL)second {
    if (!self.account || !uri) { SGLibNotice(compareTitle(), SGLibUnavailable(), NO); return; }
    if ([uri isEqual:_lists[!second].uri]) {
        SGLibNotice(compareTitle(), SGL(@"library.compare.different", @"Choose two different playlists."), NO);
        return;
    }
    _groups = nil;
    _filter = _offset = 0;
    SGCompareSource *source = [SGCompareSource new];
    source.account = self.account;
    source.uri = uri;
    __weak typeof(self) weakSelf = self;
    source.changed = ^{ [weakSelf compare]; };
    _lists[second] = source;
    [source start];
    [self refresh];
}

- (void)compare {
    if (_lists[0].ready && _lists[1].ready) {
        NSMutableArray *merged = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSNumber *> *membership = [NSMutableDictionary dictionary];
        _labels = [NSMutableDictionary dictionary];
        _queried = [NSMutableSet set];
        for (int i = 0; i < 2; ++i) {
            [_labels addEntriesFromDictionary:_lists[i].labels];
            for (NSString *uri in _lists[i].songs) {
                unsigned mask = membership[uri].unsignedIntValue;
                if (!mask) [merged addObject:uri];
                membership[uri] = @(SGLibMembership(mask, i));
            }
        }
        NSArray *groups = @[merged, [NSMutableArray array], [NSMutableArray array], [NSMutableArray array]];
        for (NSString *uri in merged) [groups[membership[uri].unsignedIntValue] addObject:uri];
        _groups = groups;
        _filter = [groups[3] count] ? 3 : [groups[1] count] ? 1 : 2;
    }
    [self refresh];
}

// Context-resolve often gives just URIs. Fetch titles for the visible page in one call.
- (void)resolveTitles:(NSArray *)uris {
    if (self.account != SGSpclientHeaderAccount()) return;
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *uri in uris) if (!_labels[uri] && ![_queried containsObject:uri]) [missing addObject:uri];
    if (!missing.count) return;
    [_queried addObjectsFromArray:missing];
    NSData *query = SGSpotifyExtensionRequest(missing, @[@(SGSpotifyTrackV4)]);
    __weak typeof(self) weakSelf = self;
    __weak NSMutableDictionary *labels = _labels;
    SGSpotifyMetadataRequest(SGSpotifyExtendedMetadataPath, query, ^(NSData *data, NSInteger status, NSError *error) {
        if (error || status != 200 || !data.length) return;
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        SGSpotifyVisitTracks(data, [NSSet setWithArray:missing], ^BOOL(NSString *uri, NSArray *track) {
            found[uri] = SGLibRecord(uri, SGPBText(SGTrackFields(track, 2, 2).firstObject),
                SGPBText(SGTrackFields(SGTrackMessage(track, 4), 2, 2).firstObject));
            return NO;
        });
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!labels || !found.count) return;
            [labels addEntriesFromDictionary:found];
            [weakSelf refresh];
        });
    });
}

- (void)show:(NSUInteger)filter offset:(NSUInteger)offset {
    _filter = filter;
    _offset = offset;
    [self refresh];
    NSInteger last = self.tableView.numberOfSections - 1;
    if (last < 2 || ![self.tableView numberOfRowsInSection:last]) return;
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:last]
                          atScrollPosition:UITableViewScrollPositionTop animated:YES];
}

- (void)populate {
    __weak typeof(self) weakSelf = self;
    for (int i = 0; i < 2; i++) {
        SGCompareSource *source = _lists[i];
        NSString *name = source.name ?: source.uri;
        NSString *detail = !source ? SGLibLink() : source.failed ? SGLibUnavailable() : source.ready ?
            [NSString stringWithFormat:@"%@ · %lu", name, (unsigned long)source.songs.count] :
            SGL(@"settings.stats.status.loading", @"Loading…");
        [self row:listName(i) detail:detail icon:@"music.note.list" action:^{
            [weakSelf askURI:@"playlist" title:listName(i) apply:^(NSString *uri) { [weakSelf select:uri second:i]; }];
        }];
        if (source.failed) {
            NSString *uri = source.uri;
            [self row:SGL(@"library.retry", @"Try again") detail:uri icon:@"arrow.clockwise" action:^{ [weakSelf select:uri second:i]; }];
        }
    }
    NSString *context = SGLibURI(SGURIString(SGPlayerState().contextURI), @"playlist");
    if (!_groups) {
        if (context && ![context isEqual:_lists[0].uri] && ![context isEqual:_lists[1].uri]) {
            BOOL second = _lists[0] != nil;
            [self row:SGL(@"library.compare.current", @"Use current playlist") detail:listName(second) icon:@"waveform"
                action:^{ [weakSelf select:context second:second]; }];
        }
        return;
    }
    [self section:compareTitle()];
    NSArray *names = @[@"", SGL(@"library.compare.only_a", @"Only in A"), SGL(@"library.compare.only_b", @"Only in B"),
                       SGL(@"library.compare.shared", @"In both playlists")];
    for (NSNumber *number in @[@3, @1, @2]) {
        NSUInteger i = number.unsignedIntegerValue;
        NSString *label = [NSString stringWithFormat:@"%@ · %lu", names[i], (unsigned long)_groups[i].count];
        [self item:label detail:nil icon:_filter == i ? @"checkmark.circle.fill" : @"circle"
            action:^{ [weakSelf show:i offset:0]; } remove:nil];
    }
    NSArray *merged = _groups[0];
    if (merged.count) {
        NSString *merge = SGL(@"library.compare.merge", @"Merge without duplicates");
        [self section:merge];
        if (merged.count > SGLibPickerLimit)
            [self row:SGL(@"library.compare.batch", @"Choose the same destination in Spotify for each batch.") detail:nil icon:nil action:nil];
        for (NSUInteger start = 0; start < merged.count; start += SGLibPickerLimit) {
            NSUInteger count = SGLibBatchLength(merged.count, start);
            NSString *range = [NSString stringWithFormat:@"%lu–%lu / %lu", (unsigned long)start + 1,
                (unsigned long)(start + count), (unsigned long)merged.count];
            [self row:merge detail:range icon:@"text.badge.plus" action:^{
                NSArray *batch = [merged subarrayWithRange:NSMakeRange(start, count)];
                NSURLComponents *url = [NSURLComponents componentsWithString:@"spotify:add-to-playlist"];
                url.queryItems = @[[NSURLQueryItem queryItemWithName:@"entities" value:[batch componentsJoinedByString:@","]]];
                if (!SGOpenSpotifyURI(url.URL)) SGLibNotice(merge, SGLibUnavailable(), NO);
            }];
        }
    }
    NSUInteger filter = _filter, offset = _offset;
    NSArray *songs = _groups[filter];
    [self section:names[filter]];
    if (!songs.count) { [self row:SGL(@"library.compare.empty", @"No songs in this group.") detail:nil icon:nil action:nil]; return; }
    SGAccountScope *scope = self.account;
    if (offset) [self row:SGL(@"library.previous", @"Previous songs") detail:nil icon:@"chevron.backward"
        action:^{ [weakSelf show:filter offset:offset - SGLibPickerLimit]; }];
    NSArray *page = [songs subarrayWithRange:NSMakeRange(offset, SGLibBatchLength(songs.count, offset))];
    [self resolveTitles:page];
    for (NSString *uri in page) {
        NSDictionary *item = _labels[uri] ?: SGLibRecord(uri, nil, nil);
        [self item:item[@"title"] detail:item[@"artist"] icon:@"play.fill"
            action:^{ SGLibPlay(@[uri], scope); } remove:nil];
    }
    if (offset + page.count < songs.count) [self row:SGL(@"library.next", @"Next songs") detail:nil icon:@"chevron.forward"
        action:^{ [weakSelf show:filter offset:offset + SGLibPickerLimit]; }];
}
@end

UIViewController *SGComparePlaylistsPage(void) {
    return [[SGCompareController alloc] initWithTitle:compareTitle()
        intro:SGL(@"library.compare.intro", @"Enter two playlist links or IDs. See which songs overlap, then send one copy of each song to Spotify’s playlist picker.")];
}

void SGComparePlaylist(NSString *uri) {
    SGCompareController *page = (id)SGComparePlaylistsPage();
    if (page.account) [page select:SGLibURI(uri, @"playlist") second:NO];
    SGShowPage(SGTopController(), page);
}
