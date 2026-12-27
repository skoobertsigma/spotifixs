#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface SGRPageRowSizes : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, NSNumber *> *sgr_pageRowHeights;
@property (nonatomic) CGFloat width;
@property (nonatomic, copy) NSString *category;
@property (nonatomic) BOOL preparing;
@property (nonatomic) BOOL needsReplay;
@property (nonatomic) CGFloat contentHeight;
@end

static inline SGRPageRowSizes *SGRPageMeasurements(UICollectionViewLayout *layout) {
    return objc_getAssociatedObject(layout, @selector(sgr_pageRowHeights));
}

static inline NSIndexPath *SGRFirstChangedItem(NSArray<UICollectionViewUpdateItem *> *updates) {
    NSIndexPath *first = nil;
    for (UICollectionViewUpdateItem *item in updates) {
        NSIndexPath *a = item.indexPathBeforeUpdate, *b = item.indexPathAfterUpdate;
        if (a.item == NSNotFound) a = [NSIndexPath indexPathForItem:0 inSection:a.section];
        if (b.item == NSNotFound) b = [NSIndexPath indexPathForItem:0 inSection:b.section];
        if (a && (!first || [a compare:first] == NSOrderedAscending)) first = a;
        if (b && (!first || [b compare:first] == NSOrderedAscending)) first = b;
    }
    return first;
}

static inline void SGRFitHeight(UICollectionViewLayout *layout, NSIndexPath *path, CGFloat height) {
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    NSMutableDictionary *heights = rows.sgr_pageRowHeights;
    if ([heights[path] doubleValue] != height || !heights[path]) heights[path] = @(height);
    UICollectionViewLayoutAttributes *old = [layout layoutAttributesForItemAtIndexPath:path];
    if (!old || old.size.height == height) return;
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

// A full compositional invalidation forgets the measured heights above the viewport, moving its anchor.
static inline void SGRRefitItems(UICollectionView *list, NSArray<NSIndexPath *> *paths) {
    if (!paths.count) return;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (![layout isKindOfClass:UICollectionViewCompositionalLayout.class]) {
        [layout invalidateLayout];
        return;
    }
    [SGRPageMeasurements(layout).sgr_pageRowHeights removeObjectsForKeys:paths];
    UICollectionViewLayoutInvalidationContext *context = [[[layout.class invalidationContextClass] alloc] init];
    [context invalidateItemsAtIndexPaths:paths];
    [layout invalidateLayoutWithContext:context];
}
