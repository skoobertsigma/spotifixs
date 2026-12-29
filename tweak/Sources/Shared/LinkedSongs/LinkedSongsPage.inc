// The order of taps, rather than the current shuffle, defines the saved sequence.
static NSString *groupTitle(SGLinkGroup *group) {
    return [[group valueForKey:@"title"] componentsJoinedByString:@" → "];
}

static NSString *transitionHint(SGLinkGroup *group) {
    NSString *prefix = @"spotify:track:";
    NSUInteger count = 0;
    for (NSUInteger i = 1; i < group.count; ++i) {
        NSString *a = group[i - 1][@"uri"], *b = group[i][@"uri"];
        SGAutoMixPair pair;
        if ([a hasPrefix:prefix] && [b hasPrefix:prefix] &&
            SGAutoMixPairStored([a substringFromIndex:prefix.length], [b substringFromIndex:prefix.length], &pair))
            ++count;
    }
    if (!count) return nil;
    return [NSString stringWithFormat:@"AutoMix · %@ · %lu", SGL(@"settings.automix.pairs", @"Saved transitions"), (unsigned long)count];
}

@interface SGLinkedSongsPageController : SGPage
@end

@implementation SGLinkedSongsPageController {
    SGAccountScope *_account;
    NSArray<SGLinkGroup *> *_groups;
    NSUInteger _index;
    NSMutableArray<SGLinkSong *> *_chosen;
    SGLinkGroup *_candidates;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.listening.linked", @"Linked Songs");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadAccount:)
                                              name:SGAccountDidChange object:nil];
    [self reloadAccount:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)reloadAccount:(NSNotification *)note {
    _account = SGAccountScope.current;
    _groups = groupsFor(_account);
    _chosen = nil;
    _candidates = nil;
    [self.tableView reloadData];
}

- (void)startAt:(NSUInteger)index {
    _index = index;
    _chosen = index < _groups.count ? _groups[index].mutableCopy : [NSMutableArray array];
    NSMutableArray *choices = _chosen.mutableCopy;
    NSMutableSet *used = [NSMutableSet setWithArray:membership(_groups).allKeys];
    SPTPlayerState *state = SGPlayerState();
    NSMutableArray *tracks = [NSMutableArray array];
    if (state.track) [tracks addObject:state.track];
    [tracks addObjectsFromArray:SGPlayerFuture(state) ?: @[]];
    for (SPTPlayerTrack *track in tracks) {
        if (![track respondsToSelector:@selector(URI)] || ![track respondsToSelector:@selector(trackTitle)]) continue;
        NSString *uri = SGURIString(track.URI);
        if (!songURI(uri) || [used containsObject:uri]) continue;
        NSString *title = track.trackTitle;
        NSString *artist = [track respondsToSelector:@selector(artistName)] ? track.artistName : nil;
        [choices addObject:@{@"uri":uri, @"title":title.length ? title : uri, @"artist":artist ?: @""}];
        [used addObject:uri];
    }
    _candidates = choices.copy;
    [self.tableView reloadData];
    [self.tableView setContentOffset:CGPointMake(0, -self.tableView.adjustedContentInset.top) animated:NO];
}

- (void)storeRemoving:(BOOL)remove {
    if (!_account || _account != SGAccountScope.current || ![_groups isEqual:groupsFor(_account)]) {
        [self reloadAccount:nil];
        return;
    }
    NSMutableArray *updated = _groups.mutableCopy;
    if (remove) [updated removeObjectAtIndex:_index];
    else if (_chosen.count >= 2) updated[_index] = _chosen.copy;
    else return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *accounts = [defaults dictionaryForKey:SGKeyLinkedSongs].mutableCopy ?: [NSMutableDictionary dictionary];
    if (updated.count) accounts[_account.key] = updated;
    else [accounts removeObjectForKey:_account.key];
    if (accounts.count) [defaults setObject:accounts forKey:SGKeyLinkedSongs];
    else [defaults removeObjectForKey:SGKeyLinkedSongs];
    [self reloadAccount:nil];
    [playback schedule];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return _chosen || _groups.count ? 2 : 1;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section) return _chosen ? _candidates.count : _groups.count;
    return _chosen ? (_index < _groups.count ? 3 : 2) : 1;
}

- (NSString *)note {
    if (!_account) return SGL(@"settings.linked.sign_in", @"Sign in to link songs for this account.");
    if (!_chosen) return SGL(@"settings.linked.intro", @"Shuffle keeps linked songs together in the order you choose. Only songs already in the playlist queue move. Songs added by hand stay in place.");
    if (_candidates.count < 2) return SGL(@"settings.linked.empty", @"Play a playlist with at least two unlinked songs, then open this list again.");
    return SGL(@"settings.linked.choose", @"Tap at least two songs in playback order. Tap again to remove one. Songs in another group are hidden.");
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    return section ? nil : SGSectionFooter(table, self.note);
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return section ? CGFLOAT_MIN : SGSectionFooterHeight(table, self.note);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"linked");
    BOOL enabled = _account != nil;
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    if (!path.section && !_chosen) {
        SGFillCell(cell, SGL(@"settings.linked.add", @"Link songs from the queue"), nil, enabled ? SGAccentText() : SGGrey(), @"link.badge.plus");
    } else if (!path.section) {
        if (!path.row) {
            enabled = _chosen.count >= 2;
            NSMutableArray *details = [NSMutableArray array];
            if (_chosen.count) [details addObject:groupTitle(_chosen)];
            NSString *hint = transitionHint(_chosen);
            if (hint) [details addObject:hint];
            SGFillCell(cell, SGL(@"common.save", @"Save"), [details componentsJoinedByString:@"\n"],
                       enabled ? SGAccentText() : SGGrey(), @"checkmark.circle");
        } else if (path.row == 1) {
            SGFillCell(cell, SGL(@"common.cancel", @"Cancel"), nil, nil, @"xmark.circle");
        } else {
            SGFillCell(cell, SGL(@"settings.linked.unlink", @"Unlink songs"), nil, SGRed(), @"minus.circle");
        }
    } else if (!_chosen) {
        SGLinkGroup *group = _groups[path.row];
        SGFillCell(cell, groupTitle(group), transitionHint(group), nil, @"link");
        cell.accessoryView = SGChevronView();
    } else {
        SGLinkSong *song = _candidates[path.row];
        NSUInteger rank = [_chosen indexOfObject:song];
        NSString *title = song[@"title"];
        if (rank != NSNotFound) {
            title = [NSString stringWithFormat:@"%lu. %@", (unsigned long)rank + 1, title];
            cell.accessibilityTraits |= UIAccessibilityTraitSelected;
        }
        SGFillCell(cell, title, song[@"artist"], rank == NSNotFound ? nil : SGAccentText(),
                   rank == NSNotFound ? @"circle" : @"checkmark.circle.fill");
    }
    if (!enabled) cell.accessibilityTraits |= UIAccessibilityTraitNotEnabled;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.userInteractionEnabled = enabled;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (!_account || _account != SGAccountScope.current) return;
    if (!_chosen) {
        [self startAt:path.section ? (NSUInteger)path.row : _groups.count];
    } else if (path.section) {
        SGLinkSong *song = _candidates[path.row];
        if ([_chosen containsObject:song]) [_chosen removeObject:song];
        else [_chosen addObject:song];
        [table reloadData];
    } else if (path.row == 1) {
        [self reloadAccount:nil];
    } else {
        [self storeRemoving:path.row == 2];
    }
}
@end

UIViewController *SGLinkedSongsPage(void) {
    return [SGLinkedSongsPageController new];
}
