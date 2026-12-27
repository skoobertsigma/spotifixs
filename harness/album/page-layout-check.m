// Run the actual Logos hooks against a deterministic two-section album. A
// probe counts offscreen attribute reads separately from UIKit's own fitting.
#import <UIKit/UIKit.h>
#import "SGRRefit.h"
#import "../harness-wait.h"

BOOL SGRedesignedUI(void) { return YES; }
BOOL SGClassNamed(Class cls, NSString *name) { return [NSStringFromClass(cls) containsString:name]; }
CGRect SGRPageIndicatorFrame(UIView *indicator, CGRect frame) { return frame; }

enum { sectionSize = 100, rowCount = sectionSize * 2 };
static NSIndexPath *item(NSInteger n) {
    return [NSIndexPath indexPathForItem:n % sectionSize inSection:n / sectionSize];
}
static NSInteger position(NSIndexPath *path) { return path.section * sectionSize + path.item; }
static UICollectionViewLayoutAttributes *attributes(NSIndexPath *path, CGFloat height) {
    UICollectionViewLayoutAttributes *a = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:path];
    a.size = CGSizeMake(390, height);
    return a;
}

@interface PageContext : UICollectionViewLayoutInvalidationContext
@property(nonatomic, strong) UICollectionViewLayoutAttributes *answer;
@property(nonatomic) BOOL reset;
@end
@implementation PageContext
- (BOOL)invalidateEverything { return self.reset; }
- (BOOL)invalidateDataSourceCounts { return NO; }
@end

@interface PageUpdate : NSObject
@property(nonatomic, strong) NSIndexPath *indexPathBeforeUpdate, *indexPathAfterUpdate;
@property(nonatomic) UICollectionUpdateAction updateAction;
@end
@implementation PageUpdate @end

static UICollectionViewUpdateItem *batchItem(UICollectionUpdateAction action, NSIndexPath *before, NSIndexPath *after) {
    PageUpdate *update = [PageUpdate new];
    update.updateAction = action;
    update.indexPathBeforeUpdate = before;
    update.indexPathAfterUpdate = after;
    return (id)update;
}

@interface PageLayoutProbe : UICollectionViewCompositionalLayout {
@public
    CGFloat heights[rowCount];
}
@property(nonatomic, weak) UICollectionView *owner;
@property(nonatomic) NSInteger reads, writes;
@property(nonatomic) CGFloat extra;
@property(nonatomic, copy) void (^duringRead)(NSIndexPath *);
@end
@implementation PageLayoutProbe
- (UICollectionView *)collectionView { return self.owner; }
- (void)prepareLayout {}
- (void)prepareForCollectionViewUpdates:(NSArray<UICollectionViewUpdateItem *> *)updates {}
- (void)invalidateLayout {}
- (CGSize)collectionViewContentSize {
    CGFloat total = self.extra;
    for (NSInteger i = 0; i < rowCount; ++i) total += heights[i];
    return CGSizeMake(390, total);
}
- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    self.reads++;
    void (^callback)(NSIndexPath *) = self.duringRead;
    self.duringRead = nil;
    if (callback) callback(path);
    return attributes(path, heights[position(path)]);
}
- (BOOL)shouldInvalidateLayoutForPreferredLayoutAttributes:(UICollectionViewLayoutAttributes *)new
                                   withOriginalAttributes:(UICollectionViewLayoutAttributes *)old {
    return new.size.height != old.size.height;
}
- (UICollectionViewLayoutInvalidationContext *)invalidationContextForPreferredLayoutAttributes:(UICollectionViewLayoutAttributes *)new
                                                                      withOriginalAttributes:(UICollectionViewLayoutAttributes *)old {
    PageContext *context = [PageContext new];
    context.answer = new;
    return context;
}
- (void)invalidateLayoutWithContext:(UICollectionViewLayoutInvalidationContext *)context {
    if (![context isKindOfClass:PageContext.class]) return;
    UICollectionViewLayoutAttributes *a = [(PageContext *)context answer];
    if (!a) return;
    heights[position(a.indexPath)] = a.size.height;
    self.writes++;
}
@end

@interface PageListProbe : UICollectionView
@property(nonatomic, strong) PageLayoutProbe *probe;
@property(nonatomic, strong) UITraitCollection *probeTraits;
@end
@implementation PageListProbe
// Detached collections do not reliably apply traitOverrides on Catalyst.
- (UITraitCollection *)traitCollection { return _probeTraits ?: super.traitCollection; }
- (UICollectionViewLayout *)collectionViewLayout { return _probe ?: super.collectionViewLayout; }
- (NSInteger)numberOfSections { return 2; }
- (NSInteger)numberOfItemsInSection:(NSInteger)section { return sectionSize; }
- (void)reloadData {}
@end

@interface CreativeWorkTemplateListView : UIView @end
@implementation CreativeWorkTemplateListView @end
@interface RetrievalListStructuredData : UIView @end
@implementation RetrievalListStructuredData @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell
@property(nonatomic) CGFloat answer;
@end
@implementation _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)original {
    return attributes(original.indexPath, self.answer);
}
@end

static UICollectionViewLayoutInvalidationContext *preferredChange(PageLayoutProbe *layout,
    _TtC12Element_List18CollectionViewCell *cell, NSInteger n, CGFloat height) {
    UICollectionViewLayoutAttributes *old = attributes(item(n), layout->heights[n]);
    cell.answer = height;
    UICollectionViewLayoutAttributes *next = [cell preferredLayoutAttributesFittingAttributes:old];
    return [layout invalidationContextForPreferredLayoutAttributes:next withOriginalAttributes:old];
}

static void checkCollapsedReplacement(PageLayoutProbe *layout, _TtC12Element_List18CollectionViewCell *cell) {
    const NSInteger a = 37, b = 138;
    CGFloat original = layout->heights[a], other = layout->heights[b];
    [layout invalidateLayoutWithContext:preferredChange(layout, cell, a, 0)];
    [layout prepareLayout];
    HARNESS_CHECK(layout->heights[a] == 0 && [SGRPageMeasurements(layout).sgr_pageRowHeights[item(a)] isEqual:@0]);

    // A is now a song, but UIKit only applies B's preferred change.
    layout.reads = layout.writes = 0;
    cell.answer = 79;
    [cell preferredLayoutAttributesFittingAttributes:attributes(item(a), 0)];
    [layout prepareLayout];
    HARNESS_CHECK(!layout.reads && !layout.writes && layout->heights[a] == 0);
    [layout invalidateLayoutWithContext:preferredChange(layout, cell, b, other + 4)];
    [layout prepareLayout];
    HARNESS_CHECK(layout->heights[a] == 79 && layout->heights[b] == other + 4);
    HARNESS_CHECK(layout.reads == 1 && layout.writes == 2);
    for (int i = 0; i < 6; ++i) [layout prepareLayout];
    HARNESS_CHECK(layout.reads == 1 && layout.writes == 2);

    // B can also resize before A is measured in the same pass. A speculative
    // context does not settle A. A collapse during the lookup supersedes it.
    [layout invalidateLayoutWithContext:preferredChange(layout, cell, a, 0)];
    [layout prepareLayout];
    layout.reads = layout.writes = 0;
    [layout invalidateLayoutWithContext:preferredChange(layout, cell, b, other)];
    preferredChange(layout, cell, a, 79);
    layout.duringRead = ^(NSIndexPath *path) {
        HARNESS_CHECK([path isEqual:item(a)]);
        cell.answer = 0;
        [cell preferredLayoutAttributesFittingAttributes:attributes(path, 0)];
    };
    [layout prepareLayout];
    HARNESS_CHECK(layout.reads == 1 && layout.writes == 1 && layout->heights[a] == 0);
    // UIKit applying A's own new height needs no further attribute lookup.
    [layout invalidateLayoutWithContext:preferredChange(layout, cell, a, original)];
    [layout prepareLayout];
    HARNESS_CHECK(layout.reads == 1 && layout.writes == 2 && layout->heights[a] == original);
}

static void checkBatches(PageLayoutProbe *layout, UICollectionViewUpdateItem *section) {
    SGRPageRowSizes *rows = SGRPageMeasurements(layout);
    NSDictionary *saved = [rows.sgr_pageRowHeights copy];
    UICollectionViewUpdateItem *move = batchItem(UICollectionUpdateActionMove, item(190), item(191));
    CGFloat first = layout->heights[0], anchor = layout->heights[101];
    CGFloat source = layout->heights[190], destination = layout->heights[191];
    // Keep the total unchanged. Only the offscreen anchor should be repaired.
    for (NSArray *batch in @[@[section, move], @[move, section]]) {
        HARNESS_CHECK([SGRFirstChangedItem(batch) isEqual:item(0)]); // ArtistSections includes reloads.
        [layout prepareForCollectionViewUpdates:batch];
        HARNESS_CHECK(rows.sgr_pageRowHeights.count == 90 && rows.sgr_pageRowHeights[item(189)]);
        layout->heights[0] = first + 3;
        layout->heights[101] = anchor - 3;
        layout->heights[190] = destination;
        layout->heights[191] = source;
        layout.reads = layout.writes = 0;
        [layout prepareLayout];
        HARNESS_CHECK(layout.reads == 90 && layout.writes == 1 && layout->heights[101] == anchor);
        HARNESS_CHECK(layout->heights[0] == first + 3);
        HARNESS_CHECK(layout->heights[190] == destination && layout->heights[191] == source);
        [rows.sgr_pageRowHeights setDictionary:saved];
        layout->heights[0] = first;
        layout->heights[190] = source;
        layout->heights[191] = destination;
    }

    // Reloading single tracks on either side of a backwards move preserves their neighbours.
    UICollectionViewUpdateItem *song = batchItem(UICollectionUpdateActionReload, item(7), nil);
    UICollectionViewUpdateItem *late = batchItem(UICollectionUpdateActionReload, nil, item(111));
    UICollectionViewUpdateItem *back = batchItem(UICollectionUpdateActionMove, item(191), item(190));
    [layout prepareForCollectionViewUpdates:@[song, back, late]];
    HARNESS_CHECK(rows.sgr_pageRowHeights.count == 188 && !rows.sgr_pageRowHeights[item(190)]);
    HARNESS_CHECK(!rows.sgr_pageRowHeights[item(7)] && !rows.sgr_pageRowHeights[item(111)]);
    HARNESS_CHECK(rows.sgr_pageRowHeights[item(8)] && rows.sgr_pageRowHeights[item(112)]);

    // A known change cannot supply a safe cutoff for another update with a missing path.
    UICollectionViewUpdateItem *unknown = batchItem(UICollectionUpdateActionReload, nil, nil);
    UICollectionViewUpdateItem *partial = batchItem(UICollectionUpdateActionMove, item(190), nil);
    for (NSArray *batch in @[@[move, unknown], @[unknown, song], @[partial, section]]) {
        [rows.sgr_pageRowHeights setDictionary:saved];
        [layout prepareForCollectionViewUpdates:batch];
        HARNESS_CHECK(!rows.sgr_pageRowHeights.count);
    }
    [rows.sgr_pageRowHeights setDictionary:saved];
}

static void check(CGFloat scale) {
    CreativeWorkTemplateListView *page = [CreativeWorkTemplateListView new];
    PageListProbe *list = [[PageListProbe alloc] initWithFrame:CGRectMake(0, 0, 390, 300)
                                       collectionViewLayout:[UICollectionViewFlowLayout new]];
    [page addSubview:list];
    list.probeTraits = [list.traitCollection traitCollectionByModifyingTraits:^(id<UIMutableTraits> traits) {
        traits.displayScale = scale;
        traits.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    }];
    HARNESS_CHECK(list.traitCollection.displayScale == scale);
    HARNESS_CHECK([list.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryLarge]);
    PageLayoutProbe *layout = [[PageLayoutProbe alloc] initWithSectionProvider:
        ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) { return nil; }];
    layout.owner = list;
    list.probe = layout;
    for (NSInteger i = 0; i < rowCount; ++i) layout->heights[i] = 64;
    _TtC12Element_List18CollectionViewCell *cell = [_TtC12Element_List18CollectionViewCell new];
    [list addSubview:cell];
    cell.answer = 64;
    UIView *track = [RetrievalListStructuredData new], *placeholder = [UIView new];
    [cell.contentView addSubview:track];
    [cell preferredLayoutAttributesFittingAttributes:attributes(item(0), 64)];
    HARNESS_CHECK(!SGRPageMeasurements(layout));
    page.accessibilityIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";
    [track removeFromSuperview];
    [cell.contentView addSubview:placeholder];
    [cell preferredLayoutAttributesFittingAttributes:attributes(item(0), 64)];
    HARNESS_CHECK(!SGRPageMeasurements(layout));
    [placeholder removeFromSuperview];
    [cell.contentView addSubview:track];

    CGFloat expected = 0;
    for (NSInteger i = 0; i < rowCount; ++i) {
        cell.answer = 52 + i % 15 + 1 / scale;
        expected += cell.answer;
        UICollectionViewLayoutAttributes *old = attributes(item(i), 64);
        UICollectionViewLayoutAttributes *next = [cell preferredLayoutAttributesFittingAttributes:old];
        [layout invalidateLayoutWithContext:[layout invalidationContextForPreferredLayoutAttributes:next withOriginalAttributes:old]];
        [layout prepareLayout];
    }
    HARNESS_CHECK(SGRPageMeasurements(layout).sgr_pageRowHeights.count == rowCount);
    HARNESS_CHECK(layout.reads <= 1 && layout.writes == rowCount);
    HARNESS_CHECK(fabs(layout.collectionViewContentSize.height - expected) < .001);
    printf("album %.0fx: %ld attribute read(s) for %d preferred changes\n", scale, (long)layout.reads, rowCount);
    checkCollapsedReplacement(layout, cell);

    // A full rebuild can forget two different heights without changing the sum.
    layout.reads = layout.writes = 0;
    CGFloat first = layout->heights[0];
    layout->heights[0] = layout->heights[1];
    layout->heights[1] = first;
    [layout invalidateLayout];
    [layout prepareLayout];
    HARNESS_CHECK(layout.reads == rowCount && layout.writes == 2 && layout->heights[0] == first);
    for (int i = 0; i < 6; i++) [layout prepareLayout];
    HARNESS_CHECK(layout.reads == rowCount && layout.writes == 2);
    // One physical pixel matters at both display scales.
    layout->heights[0] += 1 / scale;
    PageContext *reset = [PageContext new];
    reset.reset = YES;
    [layout invalidateLayoutWithContext:reset];
    [layout prepareLayout];
    HARNESS_CHECK(layout->heights[0] == first && fabs(layout.collectionViewContentSize.height - expected) < .001);

    UICollectionViewUpdateItem *section = batchItem(UICollectionUpdateActionReload,
        [NSIndexPath indexPathForItem:NSNotFound inSection:0], nil);
    checkBatches(layout, section);
    // Replacing section zero alone leaves all offscreen rows in section one valid.
    [layout prepareForCollectionViewUpdates:@[section]];
    layout.reads = 0;
    layout->heights[0] += 3;
    layout->heights[101] -= 3;
    CGFloat retained = layout->heights[101] + 3;
    [layout prepareLayout];
    HARNESS_CHECK(layout.reads == sectionSize && layout->heights[0] == first + 3 && layout->heights[101] == retained);
    // The new section is still sizing placeholders. Multiple preferred
    // invalidations can arrive before the next prepare.
    layout.reads = 0;
    [track removeFromSuperview];
    [cell.contentView addSubview:placeholder];
    for (NSInteger i = 0; i < sectionSize; ++i) {
        cell.answer = 60;
        UICollectionViewLayoutAttributes *old = attributes(item(i), layout->heights[i]);
        UICollectionViewLayoutAttributes *next = [cell preferredLayoutAttributesFittingAttributes:old];
        [layout invalidateLayoutWithContext:[layout invalidationContextForPreferredLayoutAttributes:next withOriginalAttributes:old]];
    }
    [layout prepareLayout];
    HARNESS_CHECK(!layout.reads && SGRPageMeasurements(layout).sgr_pageRowHeights.count == sectionSize);
    [placeholder removeFromSuperview];
    [cell.contentView addSubview:track];

    // A late section changes the extent without a preferred context. During
    // the repair a previously measured row becomes a placeholder, then a track.
    layout.extra += 41;
    layout.writes = 0;
    __block NSIndexPath *changed;
    __weak PageLayoutProbe *weakLayout = layout;
    layout.duringRead = ^(NSIndexPath *path) {
        PageLayoutProbe *active = weakLayout;
        HARNESS_CHECK(active);
        changed = path;
        [track removeFromSuperview];
        [cell.contentView addSubview:placeholder];
        [cell preferredLayoutAttributesFittingAttributes:attributes(path, 64)];
        HARNESS_CHECK(!SGRPageMeasurements(active).sgr_pageRowHeights[path]);
        [placeholder removeFromSuperview];
        [cell.contentView addSubview:track];
        cell.answer = 79;
        [cell preferredLayoutAttributesFittingAttributes:attributes(path, 64)];
        active->heights[position(path)] = 79;
        [active prepareLayout];
    };
    [layout prepareLayout];
    HARNESS_CHECK(changed && layout.writes == 0 && layout->heights[position(changed)] == 79);
    HARNESS_CHECK([SGRPageMeasurements(layout).sgr_pageRowHeights[changed] doubleValue] == 79);
    layout->heights[position(changed)] = 64;
    [layout prepareLayout];
    HARNESS_CHECK(layout->heights[position(changed)] == 79 && layout.writes == 1);
    // A fresh measurement that UIKit hasn't applied yet must not hide a reset.
    UICollectionViewLayoutAttributes *old = attributes(changed, 79);
    [layout invalidationContextForPreferredLayoutAttributes:attributes(changed, 64) withOriginalAttributes:old];
    layout->heights[position(changed)] = 64;
    [layout prepareLayout];
    HARNESS_CHECK(layout->heights[position(changed)] == 79 && layout.writes == 2);
    HARNESS_CHECK([SGRPageMeasurements(layout).category isEqual:UIContentSizeCategoryLarge]);
    list.probeTraits = [list.traitCollection traitCollectionByModifyingTraits:^(id<UIMutableTraits> traits) {
        traits.preferredContentSizeCategory = UIContentSizeCategoryExtraLarge;
    }];
    HARNESS_CHECK([list.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryExtraLarge]);
    [layout prepareLayout];
    HARNESS_CHECK(!SGRPageMeasurements(layout));
    [cell preferredLayoutAttributesFittingAttributes:old];
    HARNESS_CHECK([SGRPageMeasurements(layout).category isEqual:UIContentSizeCategoryExtraLarge]);
    CGRect bounds = list.bounds;
    bounds.size.width += 60;
    list.bounds = bounds;
    [layout prepareLayout];
    HARNESS_CHECK(!SGRPageMeasurements(layout));
    [cell preferredLayoutAttributesFittingAttributes:old];
    HARNESS_CHECK(SGRPageMeasurements(layout).width == bounds.size.width);
    [list reloadData];
    HARNESS_CHECK(!SGRPageMeasurements(layout));
}

#import "single-scroll-check.h"

int main(void) {
    @autoreleasepool {
        check(2);
        check(3);
        checkSingleScroll();
        puts("PASS album measurement, collapsed rows, reset, mixed batches, late sections and reentrant replacement");
    }
    return 0;
}
