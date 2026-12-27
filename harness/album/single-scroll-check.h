// The PCFF overlay is a sibling of the container that holds the header and
// the collection. Supply their geometry and run the real album range code.
#import "Redesigned/Album/Album.h"

static CGRect SGRTabBarGlassRow(UIView *view) {
    return CGRectMake(0, CGRectGetMaxY(view.bounds) - 80, 390, 80);
}
static CGRect SGRLegacyNowPlayingTouchRect(UIView *view) {
    return CGRectMake(12, CGRectGetMaxY(view.bounds) - 130, 366, 48);
}
static UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) {
    if ([root.accessibilityIdentifier isEqual:identifier]) return root;
    for (UIView *child in root.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, key);
        if (found) return found;
    }
    return nil;
}
#import "Redesigned/Album/AlbumScroll.inc"

@interface MockAlbum_PageImpl20FooterStructuredData : UIView @end
@implementation MockAlbum_PageImpl20FooterStructuredData @end

@interface SingleList : PageListProbe
@property (nonatomic, weak) UICollectionViewCell *copyrightCell;
@end
@implementation SingleList
- (NSIndexPath *)indexPathForCell:(UICollectionViewCell *)cell { return cell == self.copyrightCell ? item(2) : nil; }
- (NSInteger)numberOfSections { return 1; }
- (NSInteger)numberOfItemsInSection:(NSInteger)section { return 5; }
@end

@interface SingleLayout : PageLayoutProbe
@property (nonatomic, strong) UICollectionViewLayoutAttributes *tail;
@end
@implementation SingleLayout
- (NSArray *)layoutAttributesForElementsInRect:(CGRect)rect { return self.tail ? @[self.tail] : @[]; }
@end

static void settleSingle(UIScrollView *overlay, CGFloat height) {
    __block BOOL settled = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ settled = YES; });
    HARNESS_AWAIT(settled);
    if (fabs(overlay.contentSize.height - height) > 0.5)
        HARNESS_FAIL(@"single overlay height %.1f, expected %.1f", overlay.contentSize.height, height);
}

static void checkSingleScroll(void) {
    __attribute__((objc_precise_lifetime)) UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    UIScrollView *overlay = [[UIScrollView alloc] initWithFrame:page.bounds];
    overlay.accessibilityIdentifier = @"PCFFTabLayoutViewController.overlayScrollView";
    overlay.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    overlay.contentInset = UIEdgeInsetsMake(0, 0, 120, 0);
    overlay.contentSize = CGSizeMake(391, 1274);
    overlay.alwaysBounceVertical = YES;
    [page addSubview:overlay];
    UIScrollView *container = [[UIScrollView alloc] initWithFrame:page.bounds];
    container.accessibilityIdentifier = @"PCFFTabLayoutViewController.containerScrollView";
    container.contentSize = overlay.contentSize;
    [page addSubview:container];
    UIView *wrapper = [[CreativeWorkTemplateListView alloc] initWithFrame:CGRectMake(0, 550, 390, 724)];
    [container addSubview:wrapper];
    SingleList *list = [[SingleList alloc] initWithFrame:wrapper.bounds collectionViewLayout:[UICollectionViewFlowLayout new]];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [wrapper addSubview:list];
    SingleLayout *layout = [[SingleLayout alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) { return nil; }];
    layout.owner = list;
    list.probe = layout;
    // One track, the release line, a multiline copyright, then two collapsed recommendations.
    layout->heights[0] = 64;
    layout->heights[1] = 36;
    layout->heights[2] = 80;
    list.contentSize = layout.collectionViewContentSize;
    UICollectionViewCell *footer = [[UICollectionViewCell alloc] initWithFrame:CGRectMake(0, 100, 390, 80)];
    UIView *copyright = [MockAlbum_PageImpl20FooterStructuredData new];
    copyright.accessibilityIdentifier = @"Album.Copyright";
    [footer.contentView addSubview:copyright];
    [list addSubview:footer];
    list.copyrightCell = footer;
    // The first pass still includes offscreen estimates before the footer.
    // Collapsing them can move its origin without laying out the cell again.
    footer.frame = CGRectMake(0, 1400, 390, 80);
    list.contentSize = CGSizeMake(390, 1480);
    followAlbumFooter(page, footer);
    settleSingle(overlay, 1274);
    // The old resting endpoint put the last line only 180pt down the screen.
    overlay.contentOffset = container.contentOffset = CGPointMake(0, 550);
    footer.frame = CGRectMake(0, 100, 390, 80);
    list.contentSize = layout.collectionViewContentSize;
    // 550 header + 180 rows + 130 bar + 16 gap - 120 already provided.
    settleSingle(overlay, 756);
    HARNESS_CHECK(overlay.contentOffset.y <= 32.5);
    HARNESS_CHECK(overlay.contentSize.width == 391 && overlay.bounces && overlay.alwaysBounceVertical);
    HARNESS_CHECK(overlay.contentInset.bottom == 120 && list.contentSize.height == 180 && container.contentSize.height == 1274);

    // A smaller header fits everything. Only the native bounce remains.
    wrapper.frame = CGRectMake(0, 460, 390, 724);
    albumScrollPageDidLayout(page);
    settleSingle(overlay, 724);
    HARNESS_CHECK(overlay.contentOffset.y <= 0.5 && overlay.bounces && overlay.alwaysBounceVertical);
    wrapper.frame = CGRectMake(0, 550, 390, 724);
    albumScrollPageDidLayout(page);
    settleSingle(overlay, 756);

    // A native reassertion of the minimum, with both offsets mirrored, must
    // neither accumulate a correction nor eat a second copy of the header.
    overlay.contentOffset = container.contentOffset = list.contentOffset = CGPointMake(0, 24);
    overlay.contentSize = CGSizeMake(391, 1300);
    settleSingle(overlay, 756);
    HARNESS_CHECK(overlay.contentOffset.y == 24);
    list.contentSize = CGSizeMake(390, 724);
    settleSingle(overlay, 756);
    list.contentInset = UIEdgeInsetsMake(0, 0, 180, 0);
    settleSingle(overlay, 790);
    list.contentInset = UIEdgeInsetsMake(0, 0, 600, 0);
    settleSingle(overlay, 756);
    overlay.contentInset = UIEdgeInsetsMake(0, 0, 600, 0);
    settleSingle(overlay, 276);
    HARNESS_CHECK(overlay.contentInset.bottom == 600);
    overlay.contentInset = UIEdgeInsetsMake(0, 0, 120, 0);

    // Delayed notes and wrapping grow the very same cell, without a new page.
    [list reloadData];
    layout->heights[2] = 205;
    footer.frame = CGRectMake(0, 100, 390, 205);
    list.contentSize = layout.collectionViewContentSize;
    settleSingle(overlay, 881);
    wrapper.frame = CGRectMake(0, 480, 390, 724);
    albumScrollPageDidLayout(page);
    settleSingle(overlay, 811);

    // Replacing the scrolling surface alone must not require a cell layout.
    UIScrollView *oldOverlay = overlay;
    [oldOverlay removeFromSuperview];
    overlay = [[UIScrollView alloc] initWithFrame:page.bounds];
    overlay.accessibilityIdentifier = oldOverlay.accessibilityIdentifier;
    overlay.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    overlay.contentInset = oldOverlay.contentInset;
    overlay.contentSize = CGSizeMake(390, 1320);
    [page addSubview:overlay];
    albumScrollPageDidLayout(page);
    settleSingle(overlay, 811);
    HARNESS_CHECK(oldOverlay.contentSize.height == 1300);
    overlay.contentSize = CGSizeMake(390, 1380);
    settleSingle(overlay, 811);

    // A real card after the copyright, a long replacement album and a
    // recycled footer all give the latest native extent back to Spotify.
    layout.tail = attributes(item(4), 170);
    layout.tail.frame = CGRectMake(0, 305, 390, 170);
    list.contentSize = CGSizeMake(390, 475);
    settleSingle(overlay, 1380);
    layout.tail = nil;
    list.contentSize = layout.collectionViewContentSize;
    settleSingle(overlay, 811);
    list.contentSize = CGSizeMake(390, 2400);
    overlay.contentSize = CGSizeMake(391, 2880);
    settleSingle(overlay, 2880);
    list.contentSize = layout.collectionViewContentSize;
    settleSingle(overlay, 811);
    copyright.accessibilityIdentifier = nil;
    followAlbumFooter(page, footer);
    settleSingle(overlay, 2880);
    copyright.accessibilityIdentifier = @"Album.Copyright";
    followAlbumFooter(page, footer);
    settleSingle(overlay, 811);
    [copyright removeFromSuperview];
    [footer.contentView addSubview:[RetrievalListStructuredData new]];
    followAlbumFooter(page, footer);
    settleSingle(overlay, 2880);
    puts("PASS single scroll, mirrored PCFF offsets, bottom bars, notes, late rows, recommendations and reuse");
}
