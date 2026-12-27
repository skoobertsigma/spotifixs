#import "Core/SGCore.h"
#import "SGRKit.h"
#import "SGRRefit.h"
#import "SGRStretchHero.h"

// Element_List can rebuild all estimates as a lazy section arrives. Re-submit the measurements
// before UIKit chooses its scroll anchor, not after PCFF has propagated the new offset to its overlay.
@implementation SGRPageRowSizes @end
static char preferredDeltaKey;

static BOOL pageList(UICollectionView *list, UICollectionViewCell *cell) {
    if ([list.accessibilityIdentifier isEqual:@"Releases.Page.CollectionView"]) return YES;
    if (SGClassNamed(cell.contentView.subviews.firstObject.class, @"ArtistsDNAPageStructuredData")) {
        for (UIResponder *r = list.nextResponder; r; r = r.nextResponder) {
            if ([r isKindOfClass:UIViewController.class])
                return SGClassNamed(r.class, @"SongDNAPages_ArtistsDNAPageImpl.BlendViewController");
        }
        return NO;
    }
    if (!SGClassNamed(list.superview.class, @"CreativeWorkTemplateListView")) return NO;
    for (UIView *v = list.superview; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqual:@"creator-page"]) return YES;
        if ([v.accessibilityIdentifier isEqual:@"CreativeWorkPlatform.CreativeWorkTemplateView"]) {
            Class content = cell.contentView.subviews.firstObject.class;
            return SGClassNamed(content, @"RetrievalListStructuredData") || SGClassNamed(content, @"Album_PageImpl20FooterStructuredData");
        }
    }
    return NO;
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attrs {
    UICollectionViewLayoutAttributes *next = %orig;
    UIView *parent = ((UIView *)self).superview;
    while (parent && ![parent isKindOfClass:UICollectionView.class]) parent = parent.superview;
    UICollectionView *list = (id)parent;
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (next.indexPath && [layout isKindOfClass:UICollectionViewCompositionalLayout.class]) {
        SGRPageRowSizes *rows = SGRPageMeasurements(layout);
        if (!pageList(list, (id)self)) {
            // A skeleton can occupy a former track's path during a reload.
            [rows.sgr_pageRowHeights removeObjectForKey:next.indexPath];
            return next;
        }
        if (!rows) {
            rows = [SGRPageRowSizes new];
            rows.sgr_pageRowHeights = [NSMutableDictionary dictionary];
            rows.width = list.bounds.size.width;
            rows.category = list.traitCollection.preferredContentSizeCategory;
            objc_setAssociatedObject(layout, @selector(sgr_pageRowHeights), rows, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *known = rows.sgr_pageRowHeights[next.indexPath];
        if (!known || known.doubleValue != next.size.height)
            rows.sgr_pageRowHeights[next.indexPath] = @(next.size.height);
    }
    return next;
}
%end

%hook UICollectionViewCompositionalLayout
// Only a preferred change UIKit actually applies explains a change in the
// content height. Merely measuring a cell (including a prefetched one) doesn't.
- (UICollectionViewLayoutInvalidationContext *)invalidationContextForPreferredLayoutAttributes:(UICollectionViewLayoutAttributes *)preferred
                                                                   withOriginalAttributes:(UICollectionViewLayoutAttributes *)original {
    SGRPageRowSizes *rows = SGRPageMeasurements((id)self);
    if (!rows || rows.preparing || preferred.representedElementCategory != UICollectionElementCategoryCell) return %orig;
    // Uncached placeholders can resize on the same page as already measured tracks.
    CGFloat delta = preferred.size.height - original.size.height;
    UICollectionViewLayoutInvalidationContext *context = %orig;
    if (delta) objc_setAssociatedObject(context, &preferredDeltaKey, @(delta), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return context;
}
- (void)invalidateLayoutWithContext:(UICollectionViewLayoutInvalidationContext *)context {
    SGRPageRowSizes *rows = SGRPageMeasurements((id)self);
    if (rows) {
        if (context.invalidateEverything || context.invalidateDataSourceCounts) rows.needsReplay = YES;
        else if (!rows.preparing) rows.contentHeight += [objc_getAssociatedObject(context, &preferredDeltaKey) doubleValue];
    }
    %orig;
}
- (void)invalidateLayout {
    SGRPageMeasurements((id)self).needsReplay = YES;
    %orig;
}
- (void)prepareLayout {
    %orig;
    UICollectionViewLayout *layout = (id)self;
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    if (!rows || rows.preparing) return;
    UICollectionView *list = layout.collectionView;
    if (rows.width != list.bounds.size.width || ![rows.category isEqual:list.traitCollection.preferredContentSizeCategory]) {
        objc_setAssociatedObject(layout, @selector(sgr_pageRowHeights), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    CGFloat height = layout.collectionViewContentSize.height;
    if (!rows.needsReplay && rows.contentHeight == height) return;
    if (!rows.needsReplay && fabs(rows.contentHeight - height) < 0.5 / (list.traitCollection.displayScale ?: 1)) {
        rows.contentHeight = height;
        return;
    }
    rows.needsReplay = NO;
    rows.preparing = YES;
    // Asking UIKit for attributes may synchronously size a new cell or
    // invalidate the section. Snapshot the keys, but use only live answers.
    for (NSIndexPath *path in rows.sgr_pageRowHeights.allKeys) {
        if (rows.needsReplay || SGRPageMeasurements(layout) != rows) break;
        if (path.section >= list.numberOfSections || path.item >= [list numberOfItemsInSection:path.section]) continue;
        NSNumber *measured = rows.sgr_pageRowHeights[path];
        if (measured) SGRFitHeight(layout, path, measured.doubleValue);
    }
    rows.contentHeight = layout.collectionViewContentSize.height;
    rows.preparing = NO;
}
- (void)prepareForCollectionViewUpdates:(NSArray<UICollectionViewUpdateItem *> *)updates {
    SGRPageRowSizes *rows = SGRPageMeasurements((id)self);
    if (rows && updates.count) {
        rows.needsReplay = YES;
        NSMutableDictionary *heights = rows.sgr_pageRowHeights;
        NSMutableIndexSet *sections = nil;
        NSIndexPath *first = nil;
        for (UICollectionViewUpdateItem *item in updates) {
            NSIndexPath *path = item.indexPathBeforeUpdate ?: item.indexPathAfterUpdate;
            if (item.updateAction != UICollectionUpdateActionReload || !path) {
                first = SGRFirstChangedItem(updates);
                if (!first) [heights removeAllObjects];
                break;
            }
            if (path.item == NSNotFound) {
                if (!sections) sections = [NSMutableIndexSet indexSet];
                [sections addIndex:path.section];
            } else [heights removeObjectForKey:path];
        }
        if (first || sections) for (NSIndexPath *path in heights.allKeys)
            if ([sections containsIndex:path.section] || (first && [path compare:first] != NSOrderedAscending))
                [heights removeObjectForKey:path];
    }
    %orig;
}
%end

%hook UICollectionView
- (void)reloadData {
    UICollectionViewLayout *layout = ((UICollectionView *)self).collectionViewLayout;
    if (SGRPageMeasurements(layout)) objc_setAssociatedObject(layout, @selector(sgr_pageRowHeights), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}
%end

%group SGRPageIndicatorHook
%hook _UIScrollViewScrollIndicator
- (void)setFrame:(CGRect)frame {
    frame = SGRPageIndicatorFrame((UIView *)self, frame);
    %orig(frame);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    Class indicator = NSClassFromString(@"_UIScrollViewScrollIndicator");
    if ([indicator isSubclassOfClass:UIView.class]) %init(SGRPageIndicatorHook);
}
