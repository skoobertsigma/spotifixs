#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface SGRPageRowSizes : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, NSNumber *> *sgr_pageRowHeights;
@property (nonatomic, strong) NSMutableSet<NSIndexPath *> *pendingReveals;
@property (nonatomic) BOOL preferredSizeChanged;
@property (nonatomic) CGFloat width;
@property (nonatomic, copy) NSString *category;
@property (nonatomic) BOOL preparing;
@property (nonatomic) BOOL needsReplay;
@property (nonatomic) CGFloat contentHeight;
@end

static inline SGRPageRowSizes *SGRPageMeasurements(UICollectionViewLayout *layout) {
    return objc_getAssociatedObject(layout, @selector(sgr_pageRowHeights));
}

static inline NSIndexPath *SGREarlierChangedPath(NSIndexPath *first, NSIndexPath *path) {
    if (!path) return first;
    if (path.item == NSNotFound) path = [NSIndexPath indexPathForItem:0 inSection:path.section];
    return !first || [path compare:first] == NSOrderedAscending ? path : first;
}

static inline NSIndexPath *SGRFirstChangedItem(NSArray<UICollectionViewUpdateItem *> *updates) {
    NSIndexPath *first = nil;
    for (UICollectionViewUpdateItem *item in updates) {
        first = SGREarlierChangedPath(first, item.indexPathBeforeUpdate);
        first = SGREarlierChangedPath(first, item.indexPathAfterUpdate);
    }
    return first;
}

static inline void SGRApplyPageHeight(UICollectionViewLayout *layout, NSIndexPath *path, CGFloat height, BOOL onlyIfCollapsed) {
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    NSMutableDictionary *heights = rows.sgr_pageRowHeights;
    if ([heights[path] doubleValue] != height || !heights[path]) heights[path] = @(height);
    UICollectionViewLayoutAttributes *old = [layout layoutAttributesForItemAtIndexPath:path];
    if (!old || old.size.height == height || (onlyIfCollapsed && (old.size.height != 0 || rows.needsReplay))) return;
    // Looking up an estimate can synchronously replace a placeholder or reload
    // the section. Never apply the old answer to the replacement cell.
    if (rows && (SGRPageMeasurements(layout) != rows || !heights[path] || [heights[path] doubleValue] != height)) return;
    CGFloat scale = rows ? (layout.collectionView.traitCollection.displayScale ?: 1) : 1;
    if (fabs(old.size.height - height) < 0.5 / scale) return;
    UICollectionViewLayoutAttributes *next = [old copy];
    next.size = CGSizeMake(old.size.width, height);
    if ([layout shouldInvalidateLayoutForPreferredLayoutAttributes:next withOriginalAttributes:old])
        [layout invalidateLayoutWithContext:[layout invalidationContextForPreferredLayoutAttributes:next withOriginalAttributes:old]];
}

static inline void SGRFitHeight(UICollectionViewLayout *layout, NSIndexPath *path, CGFloat height) {
    SGRApplyPageHeight(layout, path, height, NO);
}

// A full compositional invalidation forgets the measured heights above the viewport, moving its anchor.
static inline void SGRRefitItems(UICollectionView *list, NSArray<NSIndexPath *> *paths) {
    if (!paths.count) return;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (![layout isKindOfClass:UICollectionViewCompositionalLayout.class]) {
        [layout invalidateLayout];
        return;
    }
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    [rows.sgr_pageRowHeights removeObjectsForKeys:paths];
    if (rows.pendingReveals.count) for (NSIndexPath *path in paths) [rows.pendingReveals removeObject:path];
    UICollectionViewLayoutInvalidationContext *context = [[[layout.class invalidationContextClass] alloc] init];
    [context invalidateItemsAtIndexPaths:paths];
    [layout invalidateLayoutWithContext:context];
}
