// Run the actual Logos hooks against a deterministic two-section album. A
// probe counts offscreen attribute reads separately from UIKit's own fitting.
#import <UIKit/UIKit.h>
#import "SGRRefit.h"
#import "../harness-fail.h"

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

    // Replacing section zero leaves the offscreen rows in section one valid.
    PageUpdate *update = [PageUpdate new];
    update.updateAction = UICollectionUpdateActionReload;
    update.indexPathBeforeUpdate = [NSIndexPath indexPathForItem:NSNotFound inSection:0];
    [layout prepareForCollectionViewUpdates:@[(id)update]];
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

int main(void) {
    @autoreleasepool {
        check(2);
        check(3);
        puts("PASS album measurement, reset, late sections and reentrant replacement");
    }
    return 0;
}
