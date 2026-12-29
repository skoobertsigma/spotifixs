#import "LyricsSearch.h"
#import "LyricsSearchText.h"
#import "LyricsSeek.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsStore.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SongBookmarks/BookmarkPlayback.h"
#import "Shared/SongBookmarks/BookmarkStore.h"

// Only flattened lines survive a store visit. All lines from one song share
// its identity and credits. Nothing is persisted by the search page.
@interface SGSavedLyricSong : NSObject
@property (nonatomic, copy) NSString *track, *uri, *title, *artist, *credit;
@property (nonatomic, copy) NSArray<SGLyricsLink *> *links;
@end
@implementation SGSavedLyricSong
@end

@interface SGSavedLyricLine : NSObject
@property (nonatomic, strong) SGSavedLyricSong *song;
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger ms;
@end
@implementation SGSavedLyricLine
@end

@interface SGSavedLyricMatch : SGSavedLyricLine
@property (nonatomic) NSRange highlight;
@end
@implementation SGSavedLyricMatch
@end

static NSString *playableURI(NSString *track) {
    if (SGLyricsIsSpotifyTrackID(track)) return [@"spotify:track:" stringByAppendingString:track];
    NSString *local = [track componentsSeparatedByString:@"#"].firstObject;
    return SGBookmarkSongURI(local) ? local : nil;
}

// Older sheets have no embedded song identity. Look up known player and
// history tracks by the same key the store uses for ordinary reads. A title
// or lyric alone never proves which recording should play.
static NSString *knownTrack(NSString *uri) {
    if ([uri hasPrefix:@"spotify:track:"] && uri.length == @"spotify:track:".length + 22)
        return [uri substringFromIndex:@"spotify:track:".length];
    return [uri hasPrefix:@"spotify:local:"] ? SGLocalFileLyricsKey(uri) : nil;
}

static void nameSong(NSMutableDictionary *missing, NSString *uri, NSString *title, NSString *artist) {
    if (!SGBookmarkSongURI(uri)) return;
    NSString *track = knownTrack(uri);
    if (!track) return;
    NSString *key = SGLyricsStoreSheetKey(track);
    SGSavedLyricSong *song = missing[key];
    if (!song) return;
    song.track = track;
    song.uri = uri;
    if (!song.title.length) song.title = title;
    if (!song.artist.length) song.artist = artist;
    if (song.title.length && song.artist.length) [missing removeObjectForKey:key];
}

static NSArray *playerNames(void) {
    SPTPlayerState *state = SGPlayerState();
    NSMutableArray *names = [NSMutableArray array];
    NSMutableArray *tracks = [NSMutableArray array];
    if (state.track) [tracks addObject:state.track];
    [tracks addObjectsFromArray:SGPlayerUpcomingTracks(state, 100)];
    for (SPTPlayerTrack *song in tracks) {
        NSString *uri = SGURIString(song.URI);
        if (uri.length) [names addObject:@[uri, song.trackTitle ?: @"", song.artistName ?: @""]];
    }
    return names;
}

static NSArray *readLines(NSOperation *token, NSArray *player, NSMutableDictionary *missing) {
    NSMutableArray *index = [NSMutableArray array];
    BOOL ok = SGLyricsStoreVisitSaved(token, ^(NSString *key, NSString *track, SGLyricsResult *sheet) {
        SGSavedLyricSong *song = [SGSavedLyricSong new];
        song.track = track;
        song.uri = playableURI(track);
        song.title = sheet.title;
        song.artist = sheet.artist;
        song.credit = sheet.provider;
        song.links = sheet.creditLinks;
        if (!song.uri || !song.title || !song.artist) missing[key] = song;
        for (SGKaraokeLine *lead in sheet.karaokeLines) {
            for (SGKaraokeLine *line = lead; line; line = line.backing) {
                if (token.cancelled) return;
                NSString *text = [SGKaraokeLineText(line) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (!text.length) continue;
                SGSavedLyricLine *item = [SGSavedLyricLine new];
                item.song = song;
                item.text = text;
                item.ms = line.timing == SGKaraokeTimingNone || line.start < 0 || line.start > SGKaraokeMaxTimeMs ? -1 : line.start;
                [index addObject:item];
            }
        }
    });
    if (!ok) return nil;
    for (NSArray *known in player) {
        if (!missing.count || token.cancelled) break;
        nameSong(missing, known[0], known[1], known[2]);
    }
    return index.copy;
}

@interface SGSavedLyricsSearchController : SGPage <UISearchBarDelegate>
@end

@implementation SGSavedLyricsSearchController {
    UISearchBar *_search;
    dispatch_queue_t _worker;
    SGAccountScope *_owner;
    NSOperation *_scan, *_filter, *_historyLookup;
    NSArray<SGSavedLyricLine *> *_index;
    NSArray<SGSavedLyricMatch *> *_rows;
    NSString *_message;
    BOOL _visible;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.listening.search_lyrics", @"Search saved lyrics");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _worker = dispatch_queue_create("app.retrine.lyrics-search", DISPATCH_QUEUE_SERIAL);
    _search = [UISearchBar new];
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    _search.placeholder = SGL(@"settings.lyricsearch.placeholder", @"Words from a song");
    _search.delegate = self;
    [_search sizeToFit];
    self.tableView.tableHeaderView = _search;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    for (NSString *name in @[SGLyricsStoreChanged, SGPlayLogDidEraseNotification, SGAccountDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(invalidate:) name:name object:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self invalidate:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO;
    [self invalidate:nil];
}

- (void)invalidate:(NSNotification *)note {
    [_scan cancel];
    [_filter cancel];
    [_historyLookup cancel];
    _scan = _filter = _historyLookup = nil;
    _index = _rows = nil;
    if (_owner != SGAccountScope.current) _search.text = nil;
    _owner = SGAccountScope.current;
    if (_visible) [self search];
    else [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [bar resignFirstResponder]; }
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text { [self search]; }

- (void)showMessage:(NSString *)message {
    _message = message;
    [self.tableView reloadData];
}

// An imported history can contain a million plays. Resolve legacy labels on
// a second worker so neither the first result nor further typing waits for it.
- (void)identifyFromHistory:(NSMutableDictionary *)missing {
    if (!missing.count) return;
    NSArray<SGPlay *> *history = SGListeningLog().plays;
    NSMutableSet *keys = [NSMutableSet setWithArray:missing.allKeys];
    NSOperation *lookup = _historyLookup = [NSOperation new];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableSet *checked = [NSMutableSet set];
        NSMutableArray *found = [NSMutableArray array];
        for (NSUInteger i = history.count; i > 0 && keys.count; --i) @autoreleasepool {
            if (lookup.cancelled) return;
            SGPlay *play = history[i - 1];
            if (play.uri.length && ![checked containsObject:play.uri]) {
                if (checked.count >= 16000) [checked removeAllObjects];
                [checked addObject:play.uri];
                NSString *track = knownTrack(play.uri);
                NSString *key = track ? SGLyricsStoreSheetKey(track) : nil;
                if (key && [keys containsObject:key]) {
                    [found addObject:play];
                    [keys removeObject:key];
                }
            }
            if (!found.count || (keys.count && i > 1 && (history.count - i + 1) % 8192)) continue;
            NSArray *batch = found.copy;
            [found removeAllObjects];
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) page = weakSelf;
                if (!page || lookup.cancelled) return;
                for (SGPlay *match in batch) nameSong(missing, match.uri, match.title, match.artist);
                if (page->_rows.count) [page.tableView reloadData];
            });
        }
    });
}

- (void)search {
    [_filter cancel];
    _filter = nil;
    _rows = nil;
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!query.length) {
        [_scan cancel];
        _scan = nil;
        [self showMessage:SGL(@"settings.lyricsearch.intro", @"Search lyrics saved on this device. Tap a timed line to play from that point.")];
        return;
    }
    [self showMessage:SGL(@"settings.lyricsearch.busy", @"Searching saved lyrics…")];
    if (_scan) return;
    __weak typeof(self) weakSelf = self;
    if (!_index) {
        NSOperation *scan = _scan = [NSOperation new];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            typeof(self) page = weakSelf;
            if (!page || scan.cancelled) return;
            NSArray *player = playerNames();
            dispatch_async(page->_worker, ^{
                NSMutableDictionary *missing = [NSMutableDictionary dictionary];
                NSArray *index = readLines(scan, player, missing);
                dispatch_async(dispatch_get_main_queue(), ^{
                    typeof(self) current = weakSelf;
                    if (!current || scan.cancelled) return;
                    current->_scan = nil;
                    current->_index = index;
                    if (index) {
                        [current search];
                        [current identifyFromHistory:missing];
                    }
                    else [current showMessage:SGL(@"settings.lyricsearch.unreadable", @"Couldn’t read saved lyrics. Try searching again.")];
                });
            });
        });
        return;
    }
    if (!_index.count) {
        [self showMessage:SGL(@"settings.lyricsearch.empty", @"No lyrics have been saved on this device yet.")];
        return;
    }
    NSArray *index = _index;
    NSOperation *filter = _filter = [NSOperation new];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), _worker, ^{
        NSMutableArray *hits = [NSMutableArray array];
        BOOL more = NO;
        for (SGSavedLyricLine *line in index) {
            if (filter.cancelled) return;
            NSRange range = SGFindSavedLyric(line.text, query);
            if (range.location == NSNotFound) continue;
            if (hits.count == 500) { more = YES; break; }
            SGSavedLyricMatch *hit = [SGSavedLyricMatch new];
            hit.song = line.song;
            hit.ms = line.ms;
            hit.text = SGLyricExcerpt(line.text, &range);
            hit.highlight = range;
            [hits addObject:hit];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) page = weakSelf;
            if (!page || filter.cancelled) return;
            page->_filter = nil;
            page->_rows = hits;
            NSString *note = more ? SGL(@"settings.lyricsearch.limit", @"Showing the first 500 lines. Add more words to narrow your search.") : nil;
            [page showMessage:hits.count ? note : SGL(@"settings.lyricsearch.none", @"No matching lines found.")];
        });
    });
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _rows.count; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return _message ? SGSectionFooterHeight(table, _message) : CGFLOAT_MIN;
}
- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return _message ? SGSectionFooter(table, _message) : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"savedLyric");
    SGSavedLyricMatch *line = _rows[path.row];
    SGSavedLyricSong *song = line.song;
    BOOL playable = song.uri.length && _owner;
    NSMutableArray *details = [NSMutableArray array];
    if (line.ms >= 0) [details addObject:[NSString stringWithFormat:@"%ld:%02ld", (long)line.ms / 60000, (long)line.ms / 1000 % 60]];
    [details addObject:song.title ?: song.uri ?: SGL(@"settings.lyricsearch.unknown", @"Unidentified song from an older save")];
    if (song.artist.length) [details addObject:song.artist];
    if (song.credit.length) [details addObject:song.credit];
    UIListContentConfiguration *content = SGPrepareCell(cell, nil, [details componentsJoinedByString:@" · "], nil,
                                                       playable ? @"play.fill" : @"text.quote");
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:line.text];
    [text addAttribute:NSForegroundColorAttributeName value:SGAccentText() range:line.highlight];
    content.attributedText = text;
    cell.contentConfiguration = content;
    cell.selectionStyle = playable ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = playable ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    cell.accessoryType = song.links.count ? UITableViewCellAccessoryDetailButton : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)table accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)path {
    if ((NSUInteger)path.row < _rows.count)
        SGLyricsOpenCreditLinks(_rows[path.row].song.links, [table cellForRowAtIndexPath:path]);
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if ((NSUInteger)path.row >= _rows.count || !_owner || _owner != SGAccountScope.current) return;
    SGSavedLyricLine *line = _rows[path.row];
    if (!line.song.uri) return;
    [_search resignFirstResponder];
    double seconds = SGSearchSeekSeconds(line.ms, SGKaraokeDelayMs(), SGLyricsTrackOffsetMs(SGKaraokePlayingTrack()),
                                         SGLyricsTrackOffsetMs(line.song.track));
    __weak typeof(self) weakSelf = self;
    SGPlayBookmark(@{@"uri":line.song.uri, @"seconds":@(seconds)}, _owner, ^{
        typeof(self) page = weakSelf;
        if (page.viewIfLoaded.window) SGPresentInformation(page, page.title,
            SGL(@"settings.lyricsearch.failed", @"Couldn’t play this line. Check that the song is available and playback is on this device."));
    });
}
@end

UIViewController *SGSavedLyricsSearchPage(void) { return [SGSavedLyricsSearchController new]; }
