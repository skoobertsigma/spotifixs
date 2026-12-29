#import "LocalArtists.h"
#import "ArtistMatch.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/LocalFiles/LocalMusicPages.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

static NSNotificationName const linksChanged = @"SGLocalArtistLinksChanged";

static NSDictionary *linksFor(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return @{};
    id links = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLocalArtistLinks][account.key];
    return [links isKindOfClass:NSDictionary.class] ? links : @{};
}

static NSString *releaseKey(NSString *title) {
    return [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString.precomposedStringWithCanonicalMapping;
}

@interface SGLocalArtistCatalog ()
@property (nonatomic, copy) NSString *uri, *name;
@property (nonatomic, copy) NSSet<NSString *> *titles;
@property (nonatomic, copy) dispatch_block_t changed;
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, strong) SGLocalMusicIndex *index;
@property (nonatomic, strong) SGLocalMusicGroup *selected, *suggestion;
@property (nonatomic, copy) NSSet<NSString *> *claimed;
@property (nonatomic, copy) NSString *choice;
- (void)refresh:(NSNotification *)note;
- (void)choose:(NSString *)key;
@end

@interface SGLocalArtistPicker : SGPage <UISearchBarDelegate>
@property (nonatomic, strong) SGLocalArtistCatalog *catalog;
@end

SGLocalArtistCatalog *SGLocalArtistReleases(NSString *artistURI, NSString *name, NSArray<NSString *> *releaseTitles, dispatch_block_t changed) {
    if (!SGSpotifyValidURI(artistURI, @"artist")) return nil;
    SGLocalArtistCatalog *catalog = [SGLocalArtistCatalog new];
    catalog.uri = artistURI;
    catalog.name = name;
    catalog.changed = changed;
    NSMutableSet *titles = [NSMutableSet set];
    for (NSString *title in releaseTitles) if (title.length) [titles addObject:releaseKey(title)];
    catalog.titles = titles;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *signal in @[SGLocalMusicIndexDidChangeNotification, SGAccountDidChange, linksChanged])
        [center addObserver:catalog selector:@selector(refresh:) name:signal object:nil];
    [catalog refresh:nil];
    // Don't start a file scan for listeners who haven't imported anything.
    if (!catalog.index && [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyLocalAudioImported].count)
        [SGLocalMusicStore.sharedStore reload];
    return catalog;
}

@implementation SGLocalArtistCatalog
- (void)refresh:(NSNotification *)note {
    _account = SGAccountScope.current;
    _index = SGLocalMusicStore.sharedStore.index;
    NSDictionary *links = linksFor(_account);
    id selectedKey = links[_uri];
    _choice = [selectedKey isKindOfClass:NSString.class] ? selectedKey : nil;
    NSMutableSet *claimed = [NSMutableSet set];
    for (NSString *artist in links) {
        id key = links[artist];
        if (![artist isEqual:_uri] && [key isKindOfClass:NSString.class] && [key length]) [claimed addObject:key];
    }
    _claimed = claimed.copy;
    _selected = nil;
    _suggestion = nil;
    _albums = @[];
    if (_account && _index.artists.count) {
        SGLocalMusicGroup *candidate = [_index artistNamed:_choice ?: _name];
        if (candidate.name.length) {
            NSArray *albums = [_index albumsForArtist:candidate];
            BOOL overlap = NO;
            for (SGLocalMusicGroup *album in albums) {
                // A guest appearance on a compilation isn't enough to identify the artist.
                if (album.compilation || ![album.key.lastObject isEqual:candidate.key.firstObject]) continue;
                if ([_titles containsObject:releaseKey(album.name)]) { overlap = YES; break; }
            }
            SGLocalArtistMatch result = SGLocalArtistResolve(_choice != nil, _choice.length > 0,
                [_claimed containsObject:candidate.key.firstObject], !_choice, overlap);
            if (result == SGLocalArtistMatched || result == SGLocalArtistLinked) {
                _selected = candidate;
                _albums = albums;
            } else if (result == SGLocalArtistSuggest) _suggestion = candidate;
        }
    }
    if (note && _changed) _changed();
}

- (NSString *)heading {
    if (!_account || _account != SGAccountScope.current ||
        (_index.artists.count <= 1 && !_index.artists.firstObject.name.length)) return nil;
    if (_selected) return SGL(@"settings.localfiles.title", @"Local files");
    return SGL(@"settings.localartists.link", @"Link a local artist");
}

- (void)choose:(NSString *)key {
    if (!_account || _account != SGAccountScope.current || _index != SGLocalMusicStore.sharedStore.index) return;
    NSMutableDictionary *links = linksFor(_account).mutableCopy;
    if (key.length) {
        if (![_index artistNamed:key]) return;
        for (NSString *uri in links) if (![uri isEqual:_uri] && [links[uri] isEqual:key]) return;
    }
    if (key) links[_uri] = key; // Empty string explicitly turns off future automatic matches.
    else [links removeObjectForKey:_uri];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *accounts = [defaults dictionaryForKey:SGKeyLocalArtistLinks].mutableCopy ?: [NSMutableDictionary dictionary];
    accounts[_account.key] = links;
    [defaults setObject:accounts forKey:SGKeyLocalArtistLinks];
    [NSNotificationCenter.defaultCenter postNotificationName:linksChanged object:nil];
}

- (void)chooseArtist {
    if (!self.heading.length) return;
    SGLocalArtistPicker *picker = [[SGLocalArtistPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    picker.catalog = self;
    picker.title = _name.length ? _name : self.heading;
    SGShowPage(SGTopController(), picker);
}

- (void)openAlbum:(SGLocalMusicGroup *)album {
    if (_account != SGAccountScope.current || ![_albums containsObject:album]) return;
    SGShowPage(SGTopController(), [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"album" key:album.key]);
}

- (NSOperation *)cover:(SGLocalMusicGroup *)album pixels:(NSUInteger)pixels completion:(void (^)(UIImage *))completion {
    return [SGLocalMusicArtworkCache.sharedCache load:album.artwork pixelSize:pixels completion:completion];
}
@end

@implementation SGLocalArtistPicker {
    SGAccountScope *_account;
    UISearchBar *_search;
    NSArray<SGLocalMusicGroup *> *_artists;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _account = _catalog.account;
    _search = [UISearchBar new];
    _search.delegate = self;
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.placeholder = SGL(@"settings.localartists.search", @"Search local artists");
    [_search sizeToFit];
    self.tableView.tableHeaderView = _search;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    for (NSString *signal in @[SGLocalMusicIndexDidChangeNotification, SGAccountDidChange, linksChanged])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update:) name:signal object:nil];
    [self filter];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)update:(NSNotification *)note {
    // Observer order is unspecified. Wait for the catalogue to accept the new index first.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_account != SGAccountScope.current) {
            self->_artists = @[];
            [self.tableView reloadData];
            if (self.navigationController.topViewController == self) [self.navigationController popViewControllerAnimated:NO];
        } else [self filter];
    });
}

- (void)filter {
    NSMutableArray *artists = [NSMutableArray array];
    for (SGLocalMusicGroup *group in _catalog.index.artists) {
        if (!group.name.length || group == _catalog.selected) continue;
        if (_search.text.length && ![group.name localizedStandardContainsString:_search.text]) continue;
        if (group == _catalog.suggestion) [artists insertObject:group atIndex:0];
        else [artists addObject:group];
    }
    _artists = artists;
    [self.tableView reloadData];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { [self filter]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (_account != SGAccountScope.current) return 0;
    if (section) return _artists.count;
    return _catalog.selected ? 2 : (_catalog.choice ? 1 : 0);
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section ? SGL(@"settings.localartists.link", @"Link a local artist") : nil;
}
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return section ? nil : SGL(@"settings.localartists.hint", @"An artist name and an album title must both match for automatic linking. Choose a different local artist below to override the match.");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"localArtist");
    cell.userInteractionEnabled = YES;
    if (path.section) {
        SGLocalMusicGroup *group = _artists[path.row];
        BOOL claimed = [_catalog.claimed containsObject:group.key.firstObject];
        NSString *subtitle = claimed ? SGL(@"settings.localartists.claimed", @"Linked to another artist") : group.songs.firstObject.album;
        SGFillCell(cell, group.name, subtitle, claimed ? SGGrey() : nil, group == _catalog.suggestion ? @"person.crop.circle.badge.checkmark" : @"link");
        cell.userInteractionEnabled = !claimed;
    } else if (!_catalog.selected) {
        SGFillCell(cell, SGL(@"settings.localartists.automatic", @"Match automatically"), nil, SGAccentText(), @"arrow.clockwise");
    } else if (!path.row) {
        SGFillCell(cell, _catalog.selected.name, SGL(@"settings.localmusic.all_songs", @"All Songs"), nil, @"music.note.list");
        cell.accessoryView = SGChevronView();
    } else {
        SGFillCell(cell, SGL(@"settings.localartists.unlink", @"Unlink artist"), nil, SGRed(), @"minus.circle");
    }
    cell.selectionStyle = cell.userInteractionEnabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (_account != SGAccountScope.current) return;
    if (!path.section && !path.row && _catalog.selected) {
        SGShowPage(self, [[SGLocalMusicPage alloc] initWithIndex:nil kind:@"artist" key:_catalog.selected.key]);
        return;
    }
    NSString *key = path.section ? _artists[path.row].key.firstObject : _catalog.selected ? @"" : nil;
    [_catalog choose:key];
    [self.navigationController popViewControllerAnimated:YES];
}
@end
