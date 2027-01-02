// The field over Mod Settings and the results under it: a field with words typed shows the rows the pages read so
// far hold (SGSettingsIndex). An empty field shows recents and suggested settings. A row picked opens the
// page it sits on, scrolled to it and lit for a moment, or the page it opens. The pages are built by their rows'
// blocks as they are opened, so nothing lists every row ahead of time: opening the field reads the searched page
// itself, and the pages under it follow one per pass of the main run loop.
#import "SGSettingsSearch.h"
#import "SGSettingsIndex.h"
#import "SGPageStyle.h"
#import "Core/SGCore.h"
#import <stdatomic.h>

static char kSearchKey;

// Counters, badges, imported files and search history don't change which settings are indexed.
static NSDictionary<NSString *, id> *retrinePrefsSnapshot(void) {
    NSString *domain = NSBundle.mainBundle.bundleIdentifier;
    NSDictionary *source = domain ? [NSUserDefaults.standardUserDefaults persistentDomainForName:domain] : nil;
    if (!source) source = NSUserDefaults.standardUserDefaults.dictionaryRepresentation;
    NSMutableDictionary<NSString *, id> *prefs = [NSMutableDictionary dictionary];
    [source enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, BOOL *stop) {
        if (![key hasPrefix:@"spotifyglass."] || [key isEqualToString:SGKeySearchRecents] ||
            [key isEqualToString:@"spotifyglass.adblock.counts"] || [key isEqualToString:@"spotifyglass.privacy.counts"] ||
            [key isEqualToString:SGKeySeenNew] || [key isEqualToString:@"spotifyglass.localfiles.imported"]) return;
        prefs[key] = value;
    }];
    return prefs;
}

@interface SGSettingsResults : SGPage <UISearchResultsUpdating, UISearchControllerDelegate>
@property (nonatomic, weak) SGModPage *owner;
@property (nonatomic, weak) UISearchBar *bar;
// The field this table is the results of: its `showsSearchResultsController` is held on, off the field's own rule,
// so the table (and the recents on it) shows for an empty field too, which that rule hides.
@property (nonatomic, weak) UISearchController *search;
@end

// UISearchController reuses the bar's local origin inside its presentation container.
// Keep the bar full width and inset its contents instead.
@interface SGSettingsSearchHeader : UIView
@property (nonatomic, weak) UITableView *table;
@property (nonatomic, weak) UISearchBar *bar;
@end

@implementation SGSettingsSearchHeader
- (void)layoutSubviews {
    [super layoutSubviews];
    UIEdgeInsets margins = self.table.layoutMargins;
    self.bar.layoutMargins = UIEdgeInsetsMake(0, margins.left, 0, margins.right);
    self.bar.frame = self.bounds;
}
@end

@implementation SGSettingsResults {
    SGSettingsIndex *_index;
    NSString *_query;                   // the field's text, folded; nil until the field is first asked
    NSString *_shownQuery;              // the query the table was last scrolled to the top for
    NSArray<SGSettingsHit *> *_hits;
    NSArray<SGSettingsHit *> *_recents;   // the recent places the rows read so far hold
    UIView *_none;
    __weak UIButton *_clear;
    id _defaultsObserver;
    SGSettingsHit *_selection;
    NSDictionary<NSString *, id> *_prefsSnapshot;
    BOOL _prefsDirty, _showingSuggestions;
    BOOL _reloadScheduled;
    NSUInteger _reloadToken;
    atomic_bool _defaultsCheckPending;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(styleSearch:) name:SGPageThemeDidChange object:nil];
    __weak typeof(self) weakSelf = self;
    _defaultsObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            __strong SGSettingsResults *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (atomic_exchange_explicit(&strongSelf->_defaultsCheckPending, true, memory_order_acq_rel)) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                [weakSelf handleDefaultsChanged];
            });
        }];
    return self;
}

- (void)dealloc {
    [_index stop];
    [NSNotificationCenter.defaultCenter removeObserver:_defaultsObserver];
}

- (void)styleSearch:(NSNotification *)note {
    UISearchBar *bar = self.bar;
    bar.overrideUserInterfaceStyle = SGPageColors.style ?: UIUserInterfaceStyleDark;
    UIColor *accent = SGGreen();
    bar.tintColor = accent;
    bar.searchTextField.tintColor = accent;
    _clear.tintColor = SGAccentText();
    ((UILabel *)_none.subviews.firstObject).textColor = SGGrey();
}

- (void)handleDefaultsChanged {
    atomic_store_explicit(&_defaultsCheckPending, false, memory_order_release);
    if (![self.bar.tintColor isEqual:SGGreen()]) [self styleSearch:nil];
    if (!_index) return;
    NSDictionary<NSString *, id> *current = retrinePrefsSnapshot();
    if ([current isEqualToDictionary:_prefsSnapshot]) return;
    _prefsSnapshot = current;
    if (self.keysUp) [self readPagesWithPreferences:current];
    else _prefsDirty = YES;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_prefsDirty && _index) {
        _prefsDirty = NO;
        [self readPagesWithPreferences:_prefsSnapshot];
    }
}

// The field is showing its results, over its page.
- (BOOL)keysUp {
    return _index != nil && self.view.window != nil;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    // The results show over the page from its top, the field still on it: they start under the field, not under
    // the safe area the page's own rows start under.
    self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    // Keep the empty message close to the field, clear of the keyboard on small phones.
    _none = SGNote(SGL(@"settings.search.none", @"No results. Try another word."));
    UILabel *message = _none.subviews.firstObject;
    message.textAlignment = NSTextAlignmentCenter;
}

// The field shows its table for as long as it is up, and UIKit takes the table down with the field, so nothing here
// has to put it back: this only keeps the table up when the field's own rule would take it away, which is when the
// text is empty or is cleared (SGSettingsSearchAttach sets it once, off that rule for good).
- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    search.showsSearchResultsController = YES;
    NSString *query = [SGSearchFold(search.searchBar.text) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _query = [query copy];
    // UIKit sends empty updates while attaching the field. A presented,
    // empty field needs the root suggestions and paths to saved destinations only.
    if (!query.length && !search.active && !self.owner.refreshPaused && !_index) return;
    if ((query.length && _index.recentsOnly) || !_index || _prefsDirty) {
        [self readPagesWithPreferences:_prefsSnapshot];
    } else {
        [self showResults];
    }
}

#pragma mark - the table

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    // Measured in the results' container, which does not scroll: in the table's own space the field would move
    // with every offset the table is given, and each pass would ask for another.
    UISearchBar *bar = self.bar;
    UIView *container = self.view.superview;
    CGFloat top = bar.window && container ? round(MAX(0, CGRectGetMaxY([container convertRect:bar.bounds fromView:bar]) - CGRectGetMinY(self.view.frame)))
                                          : self.view.safeAreaInsets.top;
    UITableView *table = self.tableView;
    if (fabs(table.contentInset.top - top) > 0.5) {
        UIEdgeInsets inset = table.contentInset;
        inset.top = top;
        table.contentInset = inset;
        table.verticalScrollIndicatorInsets = inset;
        table.contentOffset = CGPointMake(0, -top);
    }
    SGInsetForBars(table);
    if (table.tableFooterView == _none) SGFitNote(table, _none, 12, 16);
}

#pragma mark - reading the pages

// The pages are read again from the page itself, which is what a changed setting needs: a row whose switch was
// flipped elsewhere comes or goes. What is read stays shown while it is read again.
- (void)stopReading {
    [_index stop];
    _index = nil;
    _reloadScheduled = NO;
    _reloadToken++;
    _prefsDirty = NO;
    _prefsSnapshot = nil;
}

- (void)readPagesWithPreferences:(NSDictionary *)preferences {
    // A fresh field with no saved paths reads no child pages or settings snapshot.
    NSDictionary *snapshot = preferences;
    if (!snapshot && (_query.length || SGSearchRecents().count)) snapshot = retrinePrefsSnapshot();
    [self stopReading];
    _prefsSnapshot = snapshot;
    _index = [SGSettingsIndex new];
    __weak typeof(self) weakSelf = self;
    _index.grew = ^{ [weakSelf scheduleShowResults]; };
    [_index startWithRoot:self.owner recentsOnly:!_query.length];
    [self showResults];
    [_index scheduleStep];
}

// Coalesce intermediate index steps so opening search does not reload the table on every page pass,
// while flushing immediately when indexing completes.
- (void)scheduleShowResults {
    if (!_index.running) {
        _reloadScheduled = NO;
        _reloadToken++;
        [self showResults];
        return;
    }
    if (_reloadScheduled) return;
    _reloadScheduled = YES;
    NSUInteger token = ++_reloadToken;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(50 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        __strong SGSettingsResults *strongSelf = weakSelf;
        if (!strongSelf || !strongSelf->_reloadScheduled || strongSelf->_reloadToken != token) return;
        strongSelf->_reloadScheduled = NO;
        if (strongSelf->_index) [strongSelf showResults];
    });
}

// What the pages read so far hold, shown at once, and again as passes add to it. A field with nothing typed
// shows recent places together with suggested destinations once their order is stable.
- (void)showResults {
    _reloadScheduled = NO;
    _reloadToken++;
    BOOL newQuery = ![(_shownQuery ?: @"") isEqualToString:_query ?: @""];
    _shownQuery = [_query copy];
    NSArray<SGSettingsHit *> *nextHits;
    NSArray<SGSettingsHit *> *nextRecents;
    if (_query.length) {
        nextHits = [_index hitsForQuery:_query] ?: @[];
        nextRecents = @[];
    } else {
        nextRecents = [_index recentHits] ?: @[];
        nextHits = [_index suggestionsAfter:nextRecents] ?: @[];
    }
    BOOL suggestions = !_query.length && nextHits.count;
    // "No results" only once every page has been read: before that, the rows a later pass brings are still coming.
    UIView *emptyNote = _query.length && !nextHits.count && !_index.running ? _none : nil;
    // Cells show the hit and its trail, with no query-specific highlighting. Keep them alive when typing
    // narrows the query without changing which settings are shown or their order.
    BOOL footerChanged = self.tableView.tableFooterView != emptyNote;
    if (footerChanged || _showingSuggestions != suggestions || ![_hits isEqualToArray:nextHits] || ![_recents isEqualToArray:nextRecents]) {
        _showingSuggestions = suggestions;
        _hits = nextHits;
        _recents = nextRecents;
        if (footerChanged) self.tableView.tableFooterView = emptyNote;
        [self.tableView reloadData];
    } else if (!newQuery) {
        return;
    }
    // A new query reads from its best match down; a pass that adds to the same one leaves the page where it is.
    if ((newQuery && _hits.count) || emptyNote) self.tableView.contentOffset = CGPointMake(0, -self.tableView.contentInset.top);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return 2;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)(section == 0 ? _recents.count : _hits.count);
}

// The empty field labels its list. Typed results start at the next section gap.
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    if (section == 0) return _recents.count ? SGSectionHeaderHeight() : CGFLOAT_MIN;
    return _showingSuggestions ? SGSectionHeaderHeight() : SGSectionGap;
}

// No note under either card: the two sections are one list to the eye.
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    if (section == 1 && _showingSuggestions)
        return SGSectionHeader(table, SGL(@"settings.search.suggested.header", @"Suggested settings"));
    if (section != 0 || !_recents.count) return nil;
    UIView *header = SGSectionHeader(table, SGL(@"settings.search.recent.header", @"Recently opened"));
    UIButton *clear = [UIButton buttonWithType:UIButtonTypeSystem];
    _clear = clear;
    [clear setTitle:SGL(@"settings.search.recent.clear", @"Clear") forState:UIControlStateNormal];
    clear.titleLabel.font = SGCappedFont(SGStatusFont(), 20);
    clear.titleLabel.adjustsFontSizeToFitWidth = YES;
    clear.titleLabel.minimumScaleFactor = 0.75;
    clear.tintColor = SGAccentText();   // words, so an accent too dark to read on the dark page gives way
    [clear sizeToFit];
    // Reserve the trailing control's space so long translations can never draw beneath it.
    UILabel *title = header.subviews.firstObject;
    BOOL rtl = table.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat width = MAX(44, MIN(clear.bounds.size.width, floor(header.bounds.size.width / 3)));
    CGFloat height = header.bounds.size.height;
    clear.frame = CGRectMake(rtl ? 16 : header.bounds.size.width - 16 - width, 0, width, height);
    clear.autoresizingMask = rtl ? UIViewAutoresizingFlexibleRightMargin : UIViewAutoresizingFlexibleLeftMargin;
    title.frame = CGRectMake(rtl ? 24 + width : 16, 0, MAX(1, header.bounds.size.width - 40 - width), height);
    [clear addTarget:self action:@selector(clearRecents) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:clear];
    return header;
}

- (void)clearRecents {
    SGSearchForgetRecents();
    if (_index.recentsOnly) [self readPagesWithPreferences:_prefsSnapshot];
    else [self showResults];
}

// Keep the user's search target as the title. The first line under it says what they can change, followed by
// the page path. A choice names both the option and the control that offers it.
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    NSArray<SGSettingsHit *> *hits = path.section == 0 ? _recents : _hits;
    SGSettingsHit *hit = hits[(NSUInteger)path.row];
    UITableViewCell *cell = SGDequeueCell(table, @"hit");
    BOOL rtl = table.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    NSString *separator = rtl ? @" ‹ " : @" › ";
    NSString *where = hit.trail.count ? [hit.trail componentsJoinedByString:separator] : nil;
    if (_showingSuggestions && path.section == 1 && hit.goal.length) {
        where = hit.goal;
    } else if (hit.prerequisiteTitle) {
        NSString *instruction;
        if (hit.requiredChoice.length) {
            instruction = [NSString stringWithFormat:SGL(@"settings.search.choose_first", @"Choose %@ first."), hit.requiredChoice];
            if (![hit.requiredChoice isEqualToString:hit.prerequisiteTitle])
                where = [[hit.trail arrayByAddingObject:hit.prerequisiteTitle] componentsJoinedByString:separator];
        } else {
            instruction = [NSString stringWithFormat:SGL(@"settings.page.waiting.a11y", @"Turn on %@ first."), hit.prerequisiteTitle];
        }
        where = where.length ? [instruction stringByAppendingFormat:@"\n%@", where] : instruction;
    }
    UIListContentConfiguration *content = SGPrepareCell(cell, hit.title, where ?: hit.subtitle, nil, nil);
    SGApplyTile(content, hit.symbol, hit.tileGlyph, hit.tint);
    cell.contentConfiguration = content;
    cell.separatorInset = UIEdgeInsetsMake(0, content.image ? SGTileRowInset : 16, 0, 0);
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    cell.accessoryView = SGChevronView();
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

// Where the results led is remembered before the page it opens is built, so a row opened again moves to the front.
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGSettingsHit *hit = (path.section == 0 ? _recents : _hits)[(NSUInteger)path.row];
    // A row whose place says nothing (its page or the row has no name) opens all the same, it is just not remembered.
    [_index rememberPlace:hit.place];
    _selection = hit;
    UISearchController *search = self.search;
    [UIView performWithoutAnimation:^{ search.active = NO; }];
}

// The page's banner (SGModPage.banner) is not part of what is searched: it goes while the field is up, whether or
// not the results cover it, and VoiceOver does not find it behind them.
- (void)willPresentSearchController:(UISearchController *)search {
    [self styleSearch:nil];
    _selection = nil;
    self.owner.banner.hidden = YES;
    self.owner.refreshPaused = YES;
    // UIKit can send the initial empty update before it marks the field active.
    if (!_index) [self updateSearchResultsForSearchController:search];
}

- (void)willDismissSearchController:(UISearchController *)search {
    self.owner.banner.hidden = NO;
}

- (void)didDismissSearchController:(UISearchController *)search {
    SGSettingsHit *hit = _selection;
    _selection = nil;
    if (!search.active) {
        [self stopReading];
        _query = nil;
        _shownQuery = nil;
        // Release the last results' destination blocks even when the owner stays on the navigation stack.
        if (self.isViewLoaded) [self showResults];
    }
    SGModPage *owner = self.owner;
    if (!search.active) {
        owner.banner.hidden = NO;
        owner.refreshPaused = NO;
    }
    UINavigationController *nav = owner.navigationController;
    if (!hit || search.active || (nav ? nav.topViewController != owner : !owner.viewIfLoaded.window)) return;
    UIViewController *page = hit.open ? hit.open() : nil;
    NSString *target = hit.prerequisiteTitle ?: hit.title;
    if (!page) {
        [owner revealRowTitled:target];
        return;
    }
    if (!hit.opens && [page isKindOfClass:SGModPage.class]) [(SGModPage *)page revealRowTitled:target];
    SGMarkVisitedPageSeen(page);
    SGShowPage(owner, page);
}

@end

UISearchController *SGSettingsSearchField(SGModPage *page) {
    return objc_getAssociatedObject(page, &kSearchKey);
}

void SGSettingsSearchAttach(SGModPage *page) {
    SGSettingsResults *results = [SGSettingsResults new];
    results.owner = page;
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:results];
    results.bar = search.searchBar;
    results.search = search;
    search.delegate = results;
    search.searchResultsUpdater = results;
    // The field is not left to its own rule, which shows the table only while something is typed and takes it away
    // again the moment the text is cleared: the table is where the recently opened settings are, on an empty field
    // too. So the table is what the field shows from the start, and UIKit still takes it down with the field when the
    // field closes.
    search.showsSearchResultsController = YES;
    search.hidesNavigationBarDuringPresentation = NO;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = SGL(@"settings.search.placeholder", @"Search");
    search.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    [results styleSearch:nil];
    [search.searchBar sizeToFit];
    // In the table's header rather than the navigation item: the page sits on Spotify's own stack, whose bar
    // is not the system's. The results show over this page only.
    SGSettingsSearchHeader *header = [[SGSettingsSearchHeader alloc] initWithFrame:CGRectMake(0, 0, page.tableView.bounds.size.width, search.searchBar.bounds.size.height)];
    header.table = page.tableView;
    header.bar = search.searchBar;
    [header addSubview:search.searchBar];
    page.tableView.tableHeaderView = header;
    page.definesPresentationContext = YES;
    objc_setAssociatedObject(page, &kSearchKey, search, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
