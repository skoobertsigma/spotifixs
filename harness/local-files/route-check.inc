#import "Shared/LocalFiles/LocalMusicRoute.m"

// The Library Add harness checks the real Swift binder. Supply that boundary here
// and run the selection hook, navigation, tab controls and original-list action.
static NSString *selectedLibraryURI;
static NSURL *nativeList;
@implementation SGRLibraryItem
+ (NSString *)libraryURIIn:(UIView *)cell { return selectedLibraryURI; }
+ (NSString *)folderURIIn:(UIView *)cell { return nil; }
+ (NSURL *)stockPlaylistIn:(UIView *)cell artwork:(UIView *)art grid:(BOOL)grid { return nil; }
@end
BOOL SGOpenSpotifyURI(NSURL *uri) { nativeList = uri; return YES; }

@interface RouteList : UICollectionView
@property (nonatomic, strong) UICollectionViewCell *visible;
@property (nonatomic, strong) NSIndexPath *index;
@property (nonatomic) BOOL deselected;
@end
@implementation RouteList
- (UICollectionViewCell *)cellForItemAtIndexPath:(NSIndexPath *)path { return self.visible; }
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell { return self.index; }
- (void)deselectItemAtIndexPath:(NSIndexPath *)path animated:(BOOL)animated { self.deselected = YES; }
@end

@interface RouteBinder : NSObject <UICollectionViewDelegate>
@property (nonatomic) NSUInteger forwarded;
@end
@implementation RouteBinder
- (void)collectionView:(UICollectionView *)list didSelectItemAtIndexPath:(NSIndexPath *)index { self.forwarded++; }
@end

static void checkLibraryRoute(void) {
    installLocalSelection(RouteBinder.class);
    RouteBinder *binder = [RouteBinder new];
    UIViewController *owner = [UIViewController new];
    RouteList *list = [[RouteList alloc] initWithFrame:CGRectMake(0, 0, 390, 844)
        collectionViewLayout:[UICollectionViewFlowLayout new]];
    owner.view = list;
    list.index = [NSIndexPath indexPathForItem:0 inSection:0];
    list.visible = [UICollectionViewCell new];
    list.visible.accessibilityLabel = @"Local Files";
    for (NSString *other in @[@"spotify:playlist:example", @"spotify:local-files:sorting",
                              @"spotify:local-files:cover:v1", @"spotify:local:artist:album:title:120", @""]) {
        selectedLibraryURI = other;
        [binder collectionView:list didSelectItemAtIndexPath:list.index];
    }
    selectedLibraryURI = @"spotify:local-files";
    [binder collectionView:list didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]];
    HARNESS_CHECK(binder.forwarded == 6 && !opened && !list.deselected);
    for (NSString *uri in @[@"spotify:local-files", @"spotify:local-files?source=library#top"]) {
        selectedLibraryURI = uri;
        [binder collectionView:list didSelectItemAtIndexPath:list.index];
        HARNESS_CHECK(list.deselected && binder.forwarded == 6 && opened);
        // Our headless navigation stub gives the table its width after viewDidLoad.
        // A live page with no index yet has no asynchronous listing to trigger layout.
        [opened viewDidLayoutSubviews];
        UIView *header = opened.tableView.tableHeaderView;
        HARNESS_CHECK(header && findControl(header, @"local.tab.album").selected);
        HARNESS_CHECK(!findControl(header, @"local.tab.song").selected);
        HARNESS_CHECK(findControl(header, @"local.tab.song") && findControl(header, @"local.tab.artist") && findControl(header, @"local.tab.folder"));
        NSArray<UIBarButtonItem *> *items = opened.navigationItem.rightBarButtonItems;
        HARNESS_CHECK(items.count == 2 && items.firstObject.action == @selector(addFiles));
        HARNESS_CHECK(items.firstObject.menu.children.count == 4);
        UIBarButtonItem *listButton = items.lastObject;
        HARNESS_CHECK(listButton.target == opened && listButton.action == @selector(showSpotifyList));
        nativeList = nil;
        void (*tap)(id, SEL) = (void *)[listButton.target methodForSelector:listButton.action];
        tap(listButton.target, listButton.action);
        HARNESS_CHECK(nativeList);
        if (![nativeList.absoluteString isEqual:@"spotify:local-files"])
            HARNESS_FAIL(@"Unexpected original-list target %@ for fixture %@", nativeList, uri);
        opened = nil;
        list.deselected = NO;
    }
    NSLog(@"[harness] PASS Your Library Local Files route, tabs, import and original list, ordinary playlist and reuse");
}
