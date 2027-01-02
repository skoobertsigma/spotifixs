// Search the lightweight directory rows. No destination controller, shader
// or audio effect is created just to show the list.
@interface SGShortcutPicker : UITableViewController <UISearchResultsUpdating>
- (instancetype)initWithRows:(NSArray<SGModRow *> *)rows choose:(void (^)(SGModRow *))choose;
@end

@implementation SGShortcutPicker {
    NSArray<SGModRow *> *_rows, *_shown;
    void (^_choose)(SGModRow *);
}

- (instancetype)initWithRows:(NSArray<SGModRow *> *)rows choose:(void (^)(SGModRow *))choose {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.shortcuts.choose", @"Choose a shortcut");
    _rows = _shown = [rows sortedArrayUsingComparator:^NSComparisonResult(SGModRow *a, SGModRow *b) {
        return [a.title localizedStandardCompare:b.title];
    }];
    _choose = [choose copy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = SGPageBackground();
    self.tableView.separatorColor = SGPageTrack();
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.obscuresBackgroundDuringPresentation = NO;
    search.hidesNavigationBarDuringPresentation = NO;
    search.searchBar.placeholder = SGL(@"settings.shortcuts.find", @"Find shortcuts");
    search.searchResultsUpdater = self;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
}

- (void)updateSearchResultsForSearchController:(UISearchController *)search {
    NSString *query = [search.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    _shown = query.length ? [_rows filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGModRow *row, NSDictionary *bindings) {
        return [row.title localizedStandardContainsString:query] || [row.searchKeywords localizedStandardContainsString:query];
    }]] : _rows;
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _shown.count; }

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"shortcut");
    SGModRow *row = _shown[path.row];
    UIListContentConfiguration *content = UIListContentConfiguration.cellConfiguration;
    content.image = shortcutIcon(row);
    content.text = row.title;
    content.textProperties.font = SGStatusFont();
    content.textProperties.color = SGPagePrimary();
    cell.contentConfiguration = content;
    cell.backgroundColor = SGCardBackground();
    UIImageView *plus = (UIImageView *)cell.accessoryView ?: [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus.circle.fill"]];
    plus.tintColor = SGAccentMark();
    cell.accessoryView = plus;
    cell.accessibilityIdentifier = shortcutID(row);
    cell.accessibilityTraits |= UIAccessibilityTraitButton;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    SGModRow *row = _shown[path.row];
    self.navigationItem.searchController.active = NO;
    if (_choose) _choose(row);
    [self.navigationController popViewControllerAnimated:YES];
}
@end
