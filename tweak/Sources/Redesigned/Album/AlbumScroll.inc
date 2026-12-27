#import "AlbumScrollBounds.h"

// The collection owns fitting (AlbumSections and SGRPageLayout). PCFF scrolls
// a separate overlay and mirrors its movement onto the container and list.
// Measure the resting stack in container coordinates so a mirrored offset
// never contributes to the page height, even halfway through a drag.
static char kAlbumScrollKey;

static CGFloat albumCoveredBottom(UIScrollView *overlay) {
    CGRect viewport = overlay.bounds;
    CGFloat covered = overlay.safeAreaInsets.bottom;
    CGRect bars[] = {SGRTabBarGlassRow(overlay), SGRLegacyNowPlayingTouchRect(overlay)};
    for (NSUInteger i = 0; i < sizeof bars / sizeof *bars; i++) {
        if (CGRectIntersectsRect(viewport, bars[i]))
            covered = MAX(covered, CGRectGetMaxY(viewport) - CGRectGetMinY(bars[i]));
    }
    return covered;
}

@interface SGRAlbumScrollRange : NSObject
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, weak) UICollectionViewCell *footer;
@property (nonatomic, weak) UIScrollView *container, *overlay;
@property (nonatomic) CGFloat nativeHeight, appliedHeight;
@property (nonatomic) BOOL pending, writing;
- (void)schedule;
- (void)detach;
@end

@implementation SGRAlbumScrollRange
- (void)writeHeight:(CGFloat)height {
    UIScrollView *overlay = _overlay;
    CGSize size = overlay.contentSize;
    if (!overlay || fabs(size.height - height) <= 0.5) return;
    _writing = YES;
    _appliedHeight = height;
    overlay.contentSize = CGSizeMake(size.width, height);
    // A late reload can leave an idle overlay at its old bottom. Never fight
    // a pan or deceleration, including the spring back from either edge.
    if (height < size.height && !overlay.tracking && !overlay.dragging && !overlay.decelerating) {
        UIEdgeInsets inset = overlay.adjustedContentInset;
        CGFloat bottom = MAX(-inset.top, height + inset.bottom - overlay.bounds.size.height);
        CGPoint offset = overlay.contentOffset;
        if (offset.y > bottom + 0.5) overlay.contentOffset = CGPointMake(offset.x, bottom);
    }
    _writing = NO;
}

- (void)detach {
    UIScrollView *overlay = _overlay;
    for (NSString *key in @[@"contentSize", @"contentInset"]) {
        [_list removeObserver:self forKeyPath:key context:&kAlbumScrollKey];
        [overlay removeObserver:self forKeyPath:key context:&kAlbumScrollKey];
    }
    if (overlay && overlay.contentSize.height == _appliedHeight) [self writeHeight:_nativeHeight];
    _list = nil;
    _overlay = nil;
    _appliedHeight = NAN;
}

- (void)dealloc {
    [self detach];
}

- (CGFloat)fittedHeight {
    UICollectionView *list = _list;
    UICollectionViewCell *footer = _footer;
    UIScrollView *container = _container, *overlay = _overlay;
    if (!list || !container || !overlay.superview || !footer || footer.superview != list || list.hasUncommittedUpdates ||
        ![list isDescendantOfView:container] || container.superview != overlay.superview ||
        ![list indexPathForCell:footer] || !SGRAlbumFooterContent(footer.contentView.subviews.firstObject) ||
        !SGRFindByIdentifier(footer.contentView, @"Album.Copyright", NULL)) return _nativeHeight;

    CGFloat viewport = overlay.bounds.size.height;
    CGFloat end = CGRectGetMaxY(footer.frame);
    CGFloat extent = MAX(list.contentSize.height, list.collectionViewLayout.collectionViewContentSize.height);
    if (CGRectIsEmpty(footer.frame) || end > viewport || extent > viewport + 0.5 || extent < end - 0.5)
        return _nativeHeight;
    // A short collection can itself have a minimum height. Ignore empty
    // space only after checking for real rows and supplementary content
    // below the copyright, including sections the user switched back on.
    if (extent > end + 0.5) {
        CGRect tail = CGRectMake(0, end, list.bounds.size.width, extent - end);
        NSArray *items = [list.collectionViewLayout layoutAttributesForElementsInRect:tail];
        if (!items) return _nativeHeight;
        for (UICollectionViewLayoutAttributes *item in items)
            if (item.representedElementCategory != UICollectionElementCategoryDecorationView &&
                !item.hidden && item.size.height > 0 && CGRectGetMaxY(item.frame) > end + 0.5) return _nativeHeight;
    }
    UIEdgeInsets outer = overlay.adjustedContentInset, inner = list.adjustedContentInset;
    CGFloat top = CGRectGetMinY([list convertRect:list.bounds toView:container]) +
                  CGRectGetMinY(container.frame) - CGRectGetMinY(overlay.frame);
    top += MAX(0, inner.top - outer.top);
    return SGRAlbumScrollHeight(_nativeHeight, viewport, top, end, outer.top, outer.bottom,
                                inner.bottom, albumCoveredBottom(overlay));
}

- (void)schedule {
    if (_pending || _writing) return;
    _pending = YES;
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGRAlbumScrollRange *range = weak;
        range.pending = NO;
        if (!range.overlay) return;
        [range writeHeight:[range fittedHeight]];
    });
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != &kAlbumScrollKey) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    if (_writing) return;
    if (object == _overlay && [path isEqual:@"contentSize"] && _overlay.contentSize.height != _appliedHeight)
        _nativeHeight = _overlay.contentSize.height;
    [self schedule];
}
@end

// A podcast can have the same template and a carousel the same cell class.
// Start only from the album's own copyright in the top-level collection.
static void followAlbumFooter(UIView *page, UICollectionViewCell *cell) {
    SGRAlbumScrollRange *range = objc_getAssociatedObject(page, &kAlbumScrollKey);
    // A track can replace the footer in place without changing either size.
    // Revalidate that binding even when it just lost its album markers.
    if (range && (range.footer == cell || range.footer.superview != range.list)) [range schedule];
    if (!SGRAlbumFooterContent(cell.contentView.subviews.firstObject)) return;
    UICollectionView *list = (id)cell.superview;
    if (![list isKindOfClass:UICollectionView.class] || ![list isDescendantOfView:page] ||
        !SGClassNamed(list.superview.class, @"CreativeWorkTemplateListView") ||
        !SGRFindByIdentifier(cell.contentView, @"Album.Copyright", NULL)) return;
    UIView *parent = list.superview;
    while (parent && parent != page && ![parent.accessibilityIdentifier isEqual:@"PCFFTabLayoutViewController.containerScrollView"])
        parent = parent.superview;
    if (![parent isKindOfClass:UIScrollView.class]) return;
    UIScrollView *overlay = nil;
    for (UIView *sibling in parent.superview.subviews)
        if ([sibling isKindOfClass:UIScrollView.class] &&
            [sibling.accessibilityIdentifier isEqual:@"PCFFTabLayoutViewController.overlayScrollView"]) overlay = (id)sibling;
    if (!range) {
        range = [SGRAlbumScrollRange new];
        objc_setAssociatedObject(page, &kAlbumScrollKey, range, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    range.container = (id)parent;
    range.footer = cell;
    if (range.list != list || range.overlay != overlay) {
        [range detach];
        if (!overlay) return;
        range.list = list;
        range.overlay = overlay;
        range.nativeHeight = overlay.contentSize.height;
        for (NSString *key in @[@"contentSize", @"contentInset"]) {
            [list addObserver:range forKeyPath:key options:0 context:&kAlbumScrollKey];
            [overlay addObserver:range forKeyPath:key options:0 context:&kAlbumScrollKey];
        }
    }
    [range schedule];
}

// PCFF can replace just the overlay while preserving the list and its cells.
static void albumScrollPageDidLayout(UIView *page) {
    SGRAlbumScrollRange *range = objc_getAssociatedObject(page, &kAlbumScrollKey);
    if (!range) return;
    if (range.footer && (!range.overlay.superview || range.overlay.superview != range.container.superview ||
                         ![range.list isDescendantOfView:range.container]))
        followAlbumFooter(page, range.footer);
    else [range schedule];
}
