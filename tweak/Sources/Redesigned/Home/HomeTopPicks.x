// Top picks presents square covers in Classic, wide sleeves in Showcase, compact stacks in Focus and full covers in Gallery.
// Leave enough of the next cover in view to suggest horizontal scrolling.
//
// A shelf is a Home_CarouselKit.TouchCancellingCollectionView in a cell of the page's list (HomeSections.x), a
// compositional layout of its own with cards under a 40pt heading (9.1.78: cards 149 by 195, a square picture
// over 46pt of text; 9.1.90's Recents: 98 by 144, the picture 94 at 2pt in, over 38pt of text). Its sizes are
// Spotify's, made by the layout's section provider each time the layout is asked for one. So every
// compositional layout's provider is wrapped, and while the large shelf's provider runs, a size kSmallest or
// more wide is made as many times wider as the card needs to reach kCardShare of the page, and taller by what
// the card grows: the card to its new width plus the net caption height, the row that holds the cards by the same amount.
// The page's cell is made taller by the same amount.
//
// The shelf drawn large is the one nearest the top of the page: the lowest index any shelf has been measured at. One
// Cards from names is taken from the feed's model (HomeFeed.swift) as soon as any section is measured, since its own
// cell is built only once it nears the screen; the heading on screen still decides when the model can't be read.
// Cells are reused across shelves, so each measuring sets or clears the mark on the layout it holds.
//
// SGRHomeStyleLargeCard keeps Spotify's button, its touches and accessibility. A copy of the art sits
// inside a narrow mat. The caption follows Spotify's text order, with room for two lines of artists
// when a mix only has one label.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRPageTitle.h"
#import "Redesigned/Navigation/PageZoom.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"
#import "HomeArtwork.h"
#import "HomeCinema.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "HomeSizing.h"
#import "HomeCaptions.inc"
#import "Redesigned/Kit/SGRFocus.h"

static const CGFloat kCardShare = 0.54, kSmallest = 80, kHeading = 40, kHeadroom = 12;
// Spotify's widest ordinary shelf card is 153pt. Keep even a compact Top Picks card distinguishable.
static const CGFloat kLargeCard = 200, kMaxCard = 284;
static const CGFloat kMat = 6, kCaption = 58, kFooterInset = 14, kFooterGap = 2;
static char kLargeKey, kSettledKey, kMinimumKey, kNaturalKey, kWrappedKey, kGrowKey, kAskedKey, kListKey, kOffsetKey, kHeldKey, kShowAllKey, kHeadingKey, kServedKey;
static __weak UICollectionView *sg_largeShelf;
static _Thread_local BOOL sg_enlarging;
// Spotify retains separate lists for Home filters. Their shortcut grids and pinned
// shelves can have entirely different positions even with the same section count.
static NSUInteger sg_pinRevision;
@interface SGRHomeShelfPositions : NSObject
@property (nonatomic) NSUInteger revision;
@property (nonatomic) BOOL restoreFirst;
@property (nonatomic) NSInteger gridSection, topIndex, sections;
@property (nonatomic, strong) id receipt;
@property (nonatomic, weak) UICollectionViewLayout *topLayout;
@property (nonatomic) CGFloat topHeight;
@property (nonatomic, strong) NSArray *topFeed, *overruled;
@property (nonatomic, copy) NSString *overruledFrom;
@end
@implementation SGRHomeShelfPositions
@end

static SGRHomeShelfPositions *positionsFor(UICollectionView *list) {
    static char key;
    SGRHomeShelfPositions *positions = objc_getAssociatedObject(list, &key);
    if (!positions) {
        positions = [SGRHomeShelfPositions new];
        positions.gridSection = NSNotFound;
        positions.topIndex = NSIntegerMax;
        if (list) objc_setAssociatedObject(list, &key, positions, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // A pin chosen on one filter also changes the source for every retained filter.
    if (positions.revision != sg_pinRevision) {
        positions.revision = sg_pinRevision;
        positions.restoreFirst = YES;
        positions.topHeight = 0;
        positions.topIndex = NSIntegerMax;
        positions.topFeed = positions.overruled = nil;
        positions.overruledFrom = nil;
    }
    return positions;
}

static _Thread_local CGFloat sg_containerWidth;
// Spotify's card in the running provider: the narrowest size kSmallest or more wide, and how much taller the
// large one is than it. 0 until a card is made.
static _Thread_local CGFloat sg_cardWidth, sg_cardGrow;
// SGRKeyHomeTopPicksHeading, read at launch.
static BOOL sg_showHeading;

// The layout a wrapped provider belongs to, set once the layout is made.
@interface SGRLayoutBox : NSObject
@property (nonatomic, weak) UICollectionViewCompositionalLayout *layout;
@end
@implementation SGRLayoutBox
@end

static CGFloat targetWidth(void) {
    if (SGRFocus()) return SGRHomeCoverWidth(sg_containerWidth, SGRGallery());
    if (SGRHomeShowcase()) return MIN(440, MAX(252, round(sg_containerWidth * 0.86)));
    return MIN(kMaxCard, MAX(kLargeCard, round(sg_containerWidth * kCardShare)));
}

// The large shelf's heading goes, and the band it took with it, unless Show Top picks heading keeps both. Its
// section's header is a boundary item (kind UICollectionElementKindSectionHeader, 39pt tall over the cards on
// 9.1.90, extending the section); it is made again not extending the section, so it takes no room and lies over the
// cards' top instead, where it stays in the shelf's visible rect, and so alive with the Show all the header's menu
// offers, transparent and without touches (the shelf's layout pass). Keep a short top inset below Home. What
// the shelf gives back is read from kOffsetKey when the page measures its cell.
static void headingAside(NSCollectionLayoutSection *made, UICollectionViewLayout *layout) {
    NSMutableArray<NSCollectionLayoutBoundarySupplementaryItem *> *items = [NSMutableArray array];
    CGFloat band = made.contentInsets.top;
    for (NSCollectionLayoutBoundarySupplementaryItem *item in made.boundarySupplementaryItems) {
        if (![item.elementKind isEqualToString:UICollectionElementKindSectionHeader] || !item.extendsBoundary) {
            [items addObject:item];
            continue;
        }
        NSCollectionLayoutBoundarySupplementaryItem *aside = [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:item.layoutSize
                                                                                                                                      elementKind:item.elementKind
                                                                                                                                        alignment:item.alignment];
        aside.extendsBoundary = NO;
        aside.pinToVisibleBounds = item.pinToVisibleBounds;
        aside.zIndex = item.zIndex;
        [items addObject:aside];
        if (item.layoutSize.heightDimension.isAbsolute || item.layoutSize.heightDimension.isEstimated) band += item.layoutSize.heightDimension.dimension;
    }
    made.boundarySupplementaryItems = items;
    NSDirectionalEdgeInsets insets = made.contentInsets;
    // Keep the space below Home inside the measured shelf, so the grid and the next section
    // stay within their original layout band.
    insets.top = MIN(kHeadroom, MAX(0, band));
    band -= insets.top;
    made.contentInsets = insets;
    if (layout) objc_setAssociatedObject(layout, &kOffsetKey, band > 0 ? @(band) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Leave a little more space above the first row than between ordinary shelves.
// Grow the header itself so the card frames, taps and outer feed all agree.
static CGFloat roomForTitle(NSCollectionLayoutSection *section, CGFloat *minimum) {
    NSMutableArray *items = [section.boundarySupplementaryItems mutableCopy];
    for (NSUInteger i = 0; i < items.count; i++) {
        NSCollectionLayoutBoundarySupplementaryItem *item = items[i];
        if (![item.elementKind isEqual:UICollectionElementKindSectionHeader] || !item.extendsBoundary) continue;
        NSCollectionLayoutDimension *height = item.layoutSize.heightDimension;
        if (!(height.isAbsolute || height.isEstimated) || height.dimension < 20) continue;
        // Keep the band's height fixed so the cover row and shortcuts stay put.
        CGFloat room = 56;
        NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:item.layoutSize.widthDimension
            heightDimension:[NSCollectionLayoutDimension absoluteDimension:height.dimension + room]];
        // Centre the whole control, including its menu and hit area, in the
        // space between the filter bar and the stacked sleeve edges.
        CGPoint offset = item.offset;
        offset.y += 9;
        NSCollectionLayoutBoundarySupplementaryItem *title = [NSCollectionLayoutBoundarySupplementaryItem
            boundarySupplementaryItemWithLayoutSize:size elementKind:item.elementKind alignment:item.alignment absoluteOffset:offset];
        NSDirectionalEdgeInsets padding = item.contentInsets;
        // Move 7pt from below the heading to above it. The title, menu and
        // touch targets move together and keep 18pt for the larger type.
        padding.top += 29;
        padding.bottom += 9;
        title.contentInsets = padding;
        title.edgeSpacing = item.edgeSpacing;
        title.pinToVisibleBounds = item.pinToVisibleBounds;
        title.zIndex = item.zIndex;
        items[i] = title;
        section.boundarySupplementaryItems = items;
        // The old 235–244pt row can survive until the new header is laid out.
        *minimum += height.dimension + room - kHeading;
        return room;
    }
    return 0;
}

// The original button can finish its layout before the shelf is marked as
// Top picks. Ask it to restyle once on promotion or reuse, even at the same size.
static void updateTitle(UIView *shelf) {
    if (!SGRFocus() || !sg_showHeading) return;
    UIView *heading = SGRFindByIdentifier(shelf, @"Components.UI.SectionHeadingHome", &kHeadingKey);
    if (heading) SGForEachView(heading, ^(UIView *view) {
        if ([view isKindOfClass:UIButton.class]) [view setNeedsLayout];
    });
}

static UICollectionViewCompositionalLayoutSectionProvider wrapped(UICollectionViewCompositionalLayoutSectionProvider provider, SGRLayoutBox *box) {
    return ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
        UICollectionViewCompositionalLayout *layout = box.layout;
        BOOL was = sg_enlarging;
        CGFloat wasWidth = sg_cardWidth, wasGrow = sg_cardGrow, wasContainer = sg_containerWidth;
        sg_enlarging = layout && objc_getAssociatedObject(layout, &kLargeKey) != nil;
        sg_containerWidth = sg_enlarging ? environment.container.effectiveContentSize.width : 0;
        sg_cardWidth = sg_cardGrow = 0;
        NSCollectionLayoutSection *made = provider(section, environment);
        BOOL resize = sg_enlarging && made && sg_cardWidth > 0;
        CGFloat minimum = 0;
        if (resize && SGRFocus()) {
            minimum = SGRHomeCoverHeight(sg_containerWidth, SGRGallery()) + (sg_showHeading ? kHeading : 0);
        } else if (resize && SGRHomeShowcase()) {
            minimum = round(targetWidth() * 0.62) + (sg_showHeading ? kHeading : 0);
        }
        if (sg_enlarging && made && !sg_showHeading) headingAside(made, layout);
        else if (resize && SGRFocus()) {
            // Leave the provider's section intact if it reuses one across invalidations.
            // Ignore the new header dimensions in the card measurement hook.
            sg_containerWidth = 0;
            made = [made copy];
            sg_cardGrow += roomForTitle(made, &minimum);
        }
        if (resize) {
            objc_setAssociatedObject(layout, &kSettledKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(layout, &kMinimumKey, minimum ? @(minimum) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(layout, &kGrowKey, @(sg_cardGrow), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        sg_enlarging = was;
        sg_cardWidth = wasWidth;
        sg_cardGrow = wasGrow;
        sg_containerWidth = wasContainer;
        return made;
    };
}

static UICollectionViewCompositionalLayout *boxed(UICollectionViewCompositionalLayout *made, SGRLayoutBox *box) {
    box.layout = made;
    if (made) objc_setAssociatedObject(made, &kWrappedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return made;
}

#pragma mark - the shelf above the grid

// Spotify's feed puts the shortcuts grid first and the shelves after it; the reference puts the large shelf first,
// right under the title, and the grid under it. The list's layout is Spotify's, one cell per section, so its
// attributes are moved as the list asks for them: the shelf's block takes the grid's place and the grid's moves
// down by the shelf's height, the gap between them kept. The sections between (dropped, 0 tall) stay where they
// are. Nothing else about the layout changes: its content size and every other section's place are its own.
static _Thread_local BOOL sg_unmoved;   // reading the layout's own frames, not the moved ones

// The grid's and the shelf's frames as the layout has them, and where the sections before the shelf end (the
// grid's bottom, or a kept shelf's when Cards from names a later one), worked out once per layout pass (the
// cache goes as the layout prepares again); NO while there is no swap to make. The sections and items asked for
// are checked against what the list has now: the feed can have changed under the indexes the measuring left.
static void topLost(UICollectionView *list);
static NSArray *feed(UICollectionView *list);
static __weak UICollectionViewLayout *sg_blocksLayout;
static BOOL sg_blocksKnown, sg_blocksSwap;
static CGRect sg_blocksGrid, sg_blocksShelf;
static CGFloat sg_blocksBefore;
// The sections the cached frames belong to: move() reads these, not the globals, which the measuring can change
// between two queries of one pass.
static NSInteger sg_blocksGridSection, sg_blocksShelfSection;

static BOOL blocks(UICollectionViewLayout *layout, CGRect *grid, CGRect *shelf, CGFloat *before) {
    if (!objc_getAssociatedObject(layout, &kListKey)) return NO;
    if (sg_blocksKnown && sg_blocksLayout == layout) {
        *grid = sg_blocksGrid;
        *shelf = sg_blocksShelf;
        *before = sg_blocksBefore;
        return sg_blocksSwap;
    }
    sg_blocksLayout = layout;
    sg_blocksKnown = YES;
    sg_blocksSwap = NO;
    UICollectionView *list = layout.collectionView;
    if (!list) return NO;
    SGRHomeShelfPositions *positions = positionsFor(list);
    NSInteger shelfSection = positions.topIndex == NSIntegerMax ? NSNotFound : positions.topIndex / 10000, shelfItem = positions.topIndex % 10000;
    if (shelfSection == NSNotFound) return NO;
    NSInteger sections = list.numberOfSections;
    NSInteger anchor = positions.gridSection;
    if (anchor == NSNotFound || anchor >= sections || [list numberOfItemsInSection:anchor] < 1) {
        positions.gridSection = anchor = NSNotFound;
    }
    // Some filters have no shortcuts. A pinned shelf still moves ahead of the other
    // visible shelves, without moving unrelated controls above the first shelf.
    if (SGRFocus() && (anchor == NSNotFound || SGHidden(SGRKeyHomeHideShortcuts)) && SGRHomeTopPicksFrom()) {
        anchor = NSNotFound;
        NSArray *names = feed(list);
        for (NSInteger i = 0; i < shelfSection && i < (NSInteger)names.count; i++) {
            id name = names[i];
            if (![name isKindOfClass:NSString.class] || SGRHomeShelfHidden(name)) continue;
            if ([list numberOfItemsInSection:i] > 0) { anchor = i; break; }
        }
    }
    if (anchor == NSNotFound || anchor >= shelfSection) return NO;
    sg_blocksGridSection = anchor;
    sg_blocksShelfSection = shelfSection;
    if (shelfSection >= sections || shelfItem >= [list numberOfItemsInSection:shelfSection]) {
        // The feed changed under the index (a filter, a reload): the shelves on screen are measured again for a new top.
        topLost(list);
        return NO;
    }
    sg_unmoved = YES;
    UICollectionViewLayoutAttributes *a = [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:anchor]];
    UICollectionViewLayoutAttributes *b = [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:shelfItem inSection:shelfSection]];
    CGFloat last = CGRectGetMaxY(a.frame);
    if (a && b) {
        for (UICollectionViewLayoutAttributes *between in [layout layoutAttributesForElementsInRect:CGRectUnion(a.frame, b.frame)]) {
            NSInteger section = between.indexPath.section;
            if (section >= anchor && section < shelfSection) last = MAX(last, CGRectGetMaxY(between.frame));
        }
    }
    sg_unmoved = NO;
    if (!a || !b || last > CGRectGetMinY(b.frame)) return NO;
    *grid = sg_blocksGrid = a.frame;
    *shelf = sg_blocksShelf = b.frame;
    *before = sg_blocksBefore = last;
    sg_blocksSwap = YES;
    return YES;
}

// Swap the two blocks while preserving their original gap and combined outer bounds.
static UICollectionViewLayoutAttributes *placed(UICollectionViewLayoutAttributes *attributes, CGRect grid, CGRect shelf, CGFloat before) {
    NSInteger section = attributes.indexPath.section, gridSection = sg_blocksGridSection, shelfSection = sg_blocksShelfSection;
    CGRect frame = attributes.frame;
    if (section >= gridSection && section < shelfSection) frame.origin.y += CGRectGetMaxY(shelf) - before;
    else if (section == shelfSection) frame.origin.y += CGRectGetMinY(grid) - CGRectGetMinY(shelf);
    else return attributes;
    attributes = [attributes copy];
    attributes.frame = frame;
    return attributes;
}

%hook UICollectionViewCompositionalLayout
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider
                          configuration:(UICollectionViewCompositionalLayoutConfiguration *)configuration {
    if (!provider) return %orig;
    SGRLayoutBox *box = [SGRLayoutBox new];
    return boxed(%orig(wrapped(provider, box), configuration), box);
}
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider {
    if (!provider) return %orig;
    SGRLayoutBox *box = [SGRLayoutBox new];
    return boxed(%orig(wrapped(provider, box)), box);
}
- (void)prepareLayout {
    %orig;
    if (sg_blocksLayout == (UICollectionViewLayout *)self) sg_blocksKnown = NO;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect {
    if (sg_unmoved) return %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    CGRect grid, shelf;
    CGFloat before;
    BOOL swap = blocks((UICollectionViewLayout *)self, &grid, &shelf, &before);
    if (!swap) {
        SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
        return %orig;
    }
    // Query both complete blocks when either is visible, including the original gap.
    CGRect band = CGRectUnion(grid, shelf);
    if (!CGRectIntersectsRect(rect, band)) {
        SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
        return %orig;
    }
    NSMutableArray<UICollectionViewLayoutAttributes *> *moved = [NSMutableArray array];
    CGRect whole = CGRectUnion(rect, band);
    NSArray<UICollectionViewLayoutAttributes *> *all = %orig(whole);
    for (UICollectionViewLayoutAttributes *attributes in all) {
        UICollectionViewLayoutAttributes *item = placed(attributes, grid, shelf, before);
        if (CGRectIntersectsRect(item.frame, rect)) [moved addObject:item];
    }
    SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
    return moved;
}

- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
    UICollectionViewLayoutAttributes *attributes = %orig;
    if (sg_unmoved || !attributes) return attributes;
    CFTimeInterval began = SGRHomeProbeBegin();
    CGRect grid, shelf;
    CGFloat before;
    if (blocks((UICollectionViewLayout *)self, &grid, &shelf, &before)) {
        attributes = placed(attributes, grid, shelf, before);
    }
    SGRHomeProbeEnd(SGRHomeProbeListAttrs, began);
    return attributes;
}
%end

%hook NSCollectionLayoutSize
+ (instancetype)sizeWithWidthDimension:(NSCollectionLayoutDimension *)width heightDimension:(NSCollectionLayoutDimension *)height {
    if (sg_containerWidth <= 0 || !width.isAbsolute || width.dimension < kSmallest ||
        !(height.isAbsolute || height.isEstimated)) return %orig;
    // The cards come first, then the row that holds them all (1634 by 195 on the phone): the row is as many cards
    // wide, so it widens as much, but grows in height only as much as a card does.
    if (sg_cardWidth == 0 || width.dimension < sg_cardWidth) {
        sg_cardWidth = width.dimension;
        // A native card can already be taller than our two-line caption needs.
        // The row and the cell must both shrink by the same amount in that case.
        if (SGRFocus()) sg_cardGrow = SGRHomeCoverHeight(sg_containerWidth, SGRGallery()) - height.dimension;
        else if (SGRHomeShowcase()) sg_cardGrow = round(targetWidth() * 0.62) - height.dimension;
        else sg_cardGrow = MAX(0, targetWidth() - kMat + kCaption - height.dimension);
    }
    if (height.dimension + sg_cardGrow <= 0 || (!SGRFocus() && !SGRHomeShowcase() && sg_cardGrow <= 0)) return %orig;
    CGFloat scale = targetWidth() / sg_cardWidth;
    NSCollectionLayoutDimension *wider = [NSCollectionLayoutDimension absoluteDimension:round(width.dimension * scale)];
    NSCollectionLayoutDimension *taller = (height.isAbsolute || SGRHomeShowcase() || SGRFocus()) ? [NSCollectionLayoutDimension absoluteDimension:height.dimension + sg_cardGrow]
                                                            : [NSCollectionLayoutDimension estimatedDimension:height.dimension + sg_cardGrow];
    return %orig(wider, taller);
}
%end

#pragma mark - the shelf Cards from names, from the feed

// The model's identities as last read (NSNull for a section with no heading) and the list's section count then.
// Spotify's feed comes again with a new count nearly always (30 to 31 at launch, 18, 20, 21 through a refresh on
// 9.1.90); one that keeps the count is caught by the first heading read off a cell that disagrees with it.
static NSArray *sg_feed;
static __weak UICollectionView *sg_feedOwner;
static NSInteger sg_feedSections = -1;
// One identity per section of the list from the model, nil when the model can't be read or does not match the
// list's sections (a snapshot the list has not taken yet).
static NSArray *feed(UICollectionView *list) {
    NSInteger sections = list.numberOfSections;
    if (sg_feed && sg_feedOwner == list && sg_feedSections == sections) return sg_feed;
    sg_feedOwner = list;
    CFTimeInterval began = SGRHomeProbeBegin();
    NSArray *model = SGRHomeFeedModel(list);
    NSMutableArray *identities = [NSMutableArray arrayWithCapacity:model.count];
    for (id entry in model) {
        NSArray *heading = [entry isKindOfClass:NSArray.class] && [entry count] > 1 &&
            ([entry[0] isEqual:@"shelf"] || [entry[0] isEqual:@"recents"]) ? entry[1] : nil;
        [identities addObject:heading.count == 2 ? SGRHomeShelfIdentityFrom(heading[0], heading[1]) : NSNull.null];
    }
    SGRHomeProbeEnd(SGRHomeProbeFeed, began);
    sg_feed = model && (NSInteger)model.count == sections ? identities : nil;
    sg_feedSections = sections;
    return sg_feed;
}

// The section's identity in the model, nil for none or when the model can't be read.
static NSString *feedIdentity(UICollectionView *list, NSInteger section) {
    NSArray *identities = feed(list);
    id identity = section < (NSInteger)identities.count ? identities[section] : nil;
    return [identity isKindOfClass:NSString.class] ? identity : nil;
}

// A heading read off a shelf's cell that is not what the model last said of its section: the model moved on under
// the same section count, and is read again.
static void feedRead(UICollectionView *list, NSInteger section, NSString *onScreen) {
    if (sg_feedOwner != list || !sg_feed || sg_feedSections != list.numberOfSections || section >= (NSInteger)sg_feed.count) return;
    id entry = sg_feed[section];
    if ([entry isKindOfClass:NSString.class] && [entry isEqualToString:onScreen]) return;
    SGLog(@"redesign home: the feed's model moved on under section %ld (\"%@\" on screen, %@ in the model)", (long)section, onScreen, entry);
    sg_feed = nil;
}

// A reset or visibility change can happen far below the first shelf. Only trust
// a complete prefix of the committed model. Otherwise let the cells decide.
static NSUInteger firstShelf(UICollectionView *list, SGRHomeShelfPositions *positions) {
    if (!positions.receipt || positions.receipt != SGRHomeFeedReceipt(list)) return NSNotFound;
    NSArray *model = SGRHomeFeedModel(list);
    if ((NSInteger)model.count != list.numberOfSections) return NSNotFound;
    for (NSUInteger i = 0; i < model.count; i++) {
        if (![list numberOfItemsInSection:i]) continue;
        NSArray *entry = model[i];
        if (![entry isKindOfClass:NSArray.class] || ![entry.firstObject isKindOfClass:NSString.class]) return NSNotFound;
        if ([entry[0] isEqual:@"shortcuts"] && positions.gridSection == NSNotFound && !SGHidden(SGRKeyHomeHideShortcuts))
            positions.gridSection = i;
        if (![entry[0] isEqual:@"shelf"] && ![entry[0] isEqual:@"recents"]) continue;
        NSArray *heading = entry.count > 1 ? entry[1] : nil;
        if (![heading isKindOfClass:NSArray.class] || heading.count != 2 ||
            ![heading[0] isKindOfClass:NSString.class] || ![heading[1] isKindOfClass:NSString.class]) return NSNotFound;
        NSString *name = SGRHomeShelfIdentityFrom(heading[0], heading[1]);
        if (!name.length) return NSNotFound;
        if (!SGRHomeShelfHidden(name)) return i;
    }
    return NSNotFound;
}

// Resolve a changed selection once, even when the chosen cell is offscreen.
static void topFromFeed(UICollectionView *list, BOOL fitting) {
    SGRHomeShelfPositions *positions = positionsFor(list);
    if (positions.topIndex != NSIntegerMax) return;
    NSString *from = SGRHomeTopPicksFrom();
    if (!from && !positions.restoreFirst) return;
    positions.restoreFirst = NO;
    NSArray *identities = from ? feed(list) : nil;
    if (from && !identities) return;
    NSUInteger section = from ? [identities indexOfObject:from] : firstShelf(list, positions);
    if (section == NSNotFound || ([identities isEqualToArray:positions.overruled] && [from isEqualToString:positions.overruledFrom])) return;
    positions.topIndex = (NSInteger)section * 10000;
    positions.topFeed = identities;
    sg_blocksKnown = NO;
    // Explicit shelf edits already invalidate the whole list in SGRHomeRefreshShelves.
    // Only a change discovered mid-measure needs a separate pass.
    if (!fitting) return;
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakList.collectionViewLayout invalidateLayout]; });
}

// The top shelf is no longer one (hidden, not the one Cards from names, or gone with the feed): the page's color goes,
// and every shelf on screen is measured again, so the next one takes the place now rather than on the next scroll.
static void topLost(UICollectionView *list) {
    SGRHomeShelfPositions *positions = positionsFor(list);
    positions.topIndex = NSIntegerMax;
    positions.topFeed = nil;
    positions.topHeight = 0;
    sg_blocksKnown = NO;
    sg_largeShelf = nil;
    SGRHomeTintForList(list).color = nil;
    static Class shelf;
    if (!shelf) shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UICollectionViewCell *cell in list.visibleCells) {
        UIView *root = cell.contentView.subviews.firstObject.subviews.firstObject;
        if (shelf && [root isKindOfClass:shelf]) SGRHomeMeasureAgain(root);
    }
}

// A shelf stops being large: its mark goes, and what read the mark as "the top" (the Show all control, the page's
// color) with it. Its cells are made again from Spotify's layout: a cell the new layout puts off screen kept its old
// frame on screen.
static void dropLarge(UICollectionView *shelf) {
    objc_setAssociatedObject(shelf.collectionViewLayout, &kLargeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(shelf.collectionViewLayout, &kSettledKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(shelf.collectionViewLayout, &kAskedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(shelf.collectionViewLayout, &kMinimumKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(shelf.collectionViewLayout, &kGrowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    updateTitle(shelf);
    if (sg_largeShelf == shelf) {
        sg_largeShelf = nil;
        SGRHomeTintForList(SGRHomeShelfList(shelf)).color = nil;
    }
    [shelf.collectionViewLayout invalidateLayout];
    __weak UICollectionView *weakShelf = shelf;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakShelf reloadData]; });
}

// A horizontal collection's content height can include the empty space left
// by its parent. Only use card bounds for a single, fully resolved row.
static CGFloat resolvedRowEnd(UICollectionViewLayout *layout, CGFloat minimum) {
    UICollectionView *shelf = layout.collectionView;
    if (!minimum || shelf.numberOfSections != 1) return 0;
    NSInteger count = [shelf numberOfItemsInSection:0];
    if (count < 1) return 0;
    BOOL unmoved = sg_unmoved;
    sg_unmoved = YES;
    UICollectionViewLayoutAttributes *first = [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    UICollectionViewLayoutAttributes *last = count == 1 ? first :
        [layout layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:count - 1 inSection:0]];
    sg_unmoved = unmoved;
    if (!first || !last || fabs(CGRectGetMinY(first.frame) - CGRectGetMinY(last.frame)) > 0.5 ||
        fabs(first.size.height - last.size.height) > 0.5) return 0;
    return MAX(CGRectGetMaxY(first.frame), CGRectGetMaxY(last.frame));
}

// Each Home filter owns its feed snapshot. Invalidate sizes even if the new
// feed has exactly as many sections as the one it replaces.
static void resetSelection(UICollectionView *list, SGRHomeShelfPositions *positions) {
    UICollectionView *shelf = sg_largeShelf;
    if (shelf && SGRHomeShelfList(shelf) == list) {
        dropLarge(shelf);
        objc_setAssociatedObject(shelf.collectionViewLayout, &kServedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    positions.topIndex = NSIntegerMax;
    positions.topHeight = 0;
    positions.topFeed = positions.overruled = nil;
    positions.overruledFrom = nil;
    sg_feedSections = -1;
    sg_feed = nil;
    sg_blocksKnown = NO;
    SGRHomeTintForList(list).color = nil;
}

CGFloat SGRHomeTopPicksHeight(UICollectionViewLayout *layout, id receipt, NSInteger section) {
    if (!layout.collectionView) return 0;
    SGRHomeShelfPositions *positions = positionsFor(layout.collectionView);
    return positions.topLayout == layout && positions.receipt == receipt && positions.topIndex / 10000 == section ? positions.topHeight : 0;
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    static Class shelf;
    if (!shelf) shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    UIView *content = ((UICollectionViewCell *)self).contentView.subviews.firstObject;
    // Home's sections only, as HomeSections.x tells them: a shelf on another page is not Home's top.
    if (!SGClassNamed(object_getClass(content), @"Home_EvoPageImpl13HomeStructure")) return %orig;
    UIView *root = content.subviews.firstObject;
    NSInteger index = attributes.indexPath.section * 10000 + attributes.indexPath.item;
    UIView *list = ((UIView *)self).superview;
    while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
    if (!list) return %orig;
    SGRHomeShelfPositions *positions = positionsFor((UICollectionView *)list);
    id receipt = SGRHomeFeedReceipt((UICollectionView *)list);
    NSInteger sections = ((UICollectionView *)list).numberOfSections;
    if (positions.receipt != receipt || positions.sections != sections) {
        positions.receipt = receipt;
        positions.sections = sections;
        // Preference changes keep the grid's measured position on this snapshot.
        positions.gridSection = NSNotFound;
        positions.restoreFirst = NO;
        resetSelection((UICollectionView *)list, positions);
    }
    UICollectionViewLayout *listLayout = ((UICollectionView *)list).collectionViewLayout;
    if (listLayout && !objc_getAssociatedObject(listLayout, &kListKey)) objc_setAssociatedObject(listLayout, &kListKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The heading on screen, read before the measuring sizes the cell; nil while the shelf has none to read, when
    // the model's heading for the section stands in.
    NSString *onScreen = nil;
    // Spotify reuses a shelf's view for another section as the feed scrolls (and for another shelf at the same index
    // when the feed comes again), and its layout, which carries the mark and the sizes read from it, comes along. A
    // view serving a new shelf drops both before Spotify lays it out for this measuring: the other shelf's cards are
    // never drawn large for a pass, and a view back on the top is measured at Spotify's size first, then made large.
    if (shelf && [root isKindOfClass:shelf]) {
        UICollectionViewLayout *layout = ((UICollectionView *)root).collectionViewLayout;
        BOOL marked = objc_getAssociatedObject(layout, &kLargeKey) != nil;
        if (marked && index != positions.topIndex) dropLarge((UICollectionView *)root);
        onScreen = SGRHomeShelfIdentity(root);
        if (list && onScreen) feedRead((UICollectionView *)list, attributes.indexPath.section, onScreen);
        // The same name before and after the heading comes in, so the sizes and the mark stay with the shelf.
        NSString *served = onScreen ?: (list ? feedIdentity((UICollectionView *)list, attributes.indexPath.section) : nil) ?: [@(index) stringValue];
        if (![served isEqualToString:objc_getAssociatedObject(layout, &kServedKey)]) {
            objc_setAssociatedObject(layout, &kServedKey, served, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            char *keys[] = {&kNaturalKey, &kGrowKey, &kMinimumKey, &kOffsetKey, &kAskedKey, &kSettledKey};
            for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++) objc_setAssociatedObject(layout, keys[i], nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (objc_getAssociatedObject(layout, &kLargeKey)) dropLarge((UICollectionView *)root);
        }
    }
    UICollectionViewLayoutAttributes *result = %orig;
    if (list) topFromFeed((UICollectionView *)list, YES);
    if (!shelf || ![root isKindOfClass:shelf] || result.size.height <= kHeading) {
        // The top's place holds something else now (the feed came again): the next shelf measured takes it.
        if (index == positions.topIndex) topLost((UICollectionView *)list);
        // The shortcuts grid is the one bare list Home has (HomeSections.x); a section of anything else in its place
        // (no shortcuts) leaves the order alone.
        BOOL grid = [root isKindOfClass:UICollectionView.class] && !(shelf && [root isKindOfClass:shelf]) && !root.accessibilityIdentifier.length
                    && result.size.height > 0;
        if (grid) positions.gridSection = attributes.indexPath.section;
        else if (attributes.indexPath.section == positions.gridSection) positions.gridSection = NSNotFound;
        sg_blocksKnown = NO;
        return result;
    }
    UICollectionViewLayout *layout = ((UICollectionView *)root).collectionViewLayout;
    // The shelf drawn large: the one Cards from names, else the one nearest the top; never one switched off.
    NSString *identity = onScreen ?: feedIdentity((UICollectionView *)list, attributes.indexPath.section), *from = SGRHomeTopPicksFrom();
    // A pin on another filter should not take this filter's first shelf away.
    if (SGRFocus() && from && list) {
        NSArray *identities = feed((UICollectionView *)list);
        if (identities && ![identities containsObject:from]) from = nil;
    }
    BOOL candidate = !SGRHomeShelfHidden(identity) && (!from || [identity isEqualToString:from]);
    // The heading bears the model's top out, or reads otherwise: then that model's answer is not taken again.
    if (onScreen && index == positions.topIndex && positions.topFeed) {
        if (!candidate) {
            positions.overruled = positions.topFeed;
            positions.overruledFrom = from;
            SGLog(@"redesign home: top picks from the model read \"%@\" on screen, not \"%@\": going by headings until the feed changes", onScreen, from);
        }
        positions.topFeed = nil;
    }
    if (candidate && index < positions.topIndex) {
        UICollectionView *previous = sg_largeShelf;
        if (previous && previous != root && SGRHomeShelfList(previous) == list) {
            dropLarge(previous);
            SGRHomeMeasureAgain(previous);
        }
        positions.topIndex = index;
        positions.topHeight = 0;
        sg_blocksKnown = NO;
    }
    else if (!candidate && index == positions.topIndex) topLost((UICollectionView *)list);
    BOOL large = index == positions.topIndex, was = objc_getAssociatedObject(layout, &kLargeKey) != nil;
    if (large) sg_largeShelf = (UICollectionView *)root;
    // The shelf's height as Spotify sizes it, from a measuring before it was large.
    if (!was) objc_setAssociatedObject(layout, &kNaturalKey, @(result.size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (was && !large) dropLarge((UICollectionView *)root);
    if (large && !was) {
        objc_setAssociatedObject(layout, &kLargeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        updateTitle(root);
        [layout invalidateLayout];
        // Laid out large now, so the band its heading took (kOffsetKey) and the cards' height are known to the size
        // below on this pass, not on a later one, which would set the cell to a wrong height in between.
        [root layoutIfNeeded];
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            SGLog(@"redesign home: top picks at %ld, its layout %@ (%@)", (long)index, NSStringFromClass(layout.class),
                  objc_getAssociatedObject(layout, &kWrappedKey) ? @"sized by a provider" : @"not made by a provider: left as it is");
        });
    }
    NSNumber *natural = objc_getAssociatedObject(layout, &kNaturalKey);
    // Spotify's height for the shelf: its first measuring can be an estimate (244 for 235), so a lower one replaces
    // it. Measured with its cards drawn large it comes out taller, and is not taken: grown again, it would grow on
    // every pass.
    if (large && natural && result.size.height < natural.doubleValue) {
        natural = @(result.size.height);
        objc_setAssociatedObject(layout, &kNaturalKey, natural, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *grow = objc_getAssociatedObject(layout, &kGrowKey);
    // The net space recovered by hiding the heading, after retaining the top inset (headingAside): its
    // cell is that much shorter.
    CGFloat offset = large ? [objc_getAssociatedObject(layout, &kOffsetKey) doubleValue] : 0;
    if (natural && large && grow) {
        CGFloat estimate = natural.doubleValue + grow.doubleValue - offset;
        CGFloat measured = layout.collectionViewContentSize.height;
        CGFloat minimum = [objc_getAssociatedObject(layout, &kMinimumKey) doubleValue];
        CGFloat height = SGRHomeShelfHeight(estimate, measured, minimum, resolvedRowEnd(layout, minimum));
        if (result.size.height != height) sg_blocksKnown = NO;
        result.size = CGSizeMake(result.size.width, height);
    } else if (natural && was) result.size = CGSizeMake(result.size.width, natural.doubleValue);
    // The feed's fitting hook can run inside %orig, before the cards have grown.
    if (large) {
        positions.topLayout = listLayout;
        positions.topHeight = result.size.height;
    }
    return result;
}
%end

%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
// Content size alone misses a shorter row when UIKit keeps the old viewport.
// After layout the card attributes are safe to read, even on a late load.
- (void)layoutSubviews {
    %orig;
    UICollectionView *shelf = (UICollectionView *)self;
    if (sg_showHeading && shelf != sg_largeShelf) return;
    UICollectionViewLayout *layout = shelf.collectionViewLayout;
    BOOL large = objc_getAssociatedObject(layout, &kLargeKey) != nil;
    if (large) {
        // Horizontal scrolling changes the offset every frame. Once the cards have
        // settled, check again only for a new section, width or content size.
        CGRect sizes = CGRectMake(shelf.contentSize.width, shelf.contentSize.height,
                                  shelf.bounds.size.width, shelf.bounds.size.height);
        NSValue *settled = objc_getAssociatedObject(layout, &kSettledKey);
        if (!settled || !CGRectEqualToRect(sizes, settled.CGRectValue)) {
            CGFloat minimum = [objc_getAssociatedObject(layout, &kMinimumKey) doubleValue];
            CGFloat current = shelf.bounds.size.height;
            CGFloat edge = resolvedRowEnd(layout, minimum);
            CGFloat fitted = SGRHomeShelfHeight(current, shelf.contentSize.height, minimum, edge);
            NSNumber *asked = objc_getAssociatedObject(layout, &kAskedKey);
            if (fabs(fitted - current) <= 0.5) {
                if (asked) objc_setAssociatedObject(layout, &kAskedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (!minimum || edge >= minimum)
                    objc_setAssociatedObject(layout, &kSettledKey, [NSValue valueWithCGRect:sizes], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } else if (!asked || asked.doubleValue != fitted) {
                objc_setAssociatedObject(layout, &kAskedKey, @(fitted), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                SGRHomeMeasureAgain(shelf);
            }
        }
    }
    if (sg_showHeading) return;
    CFTimeInterval began = SGRHomeProbeBegin();
    BOOL held = objc_getAssociatedObject(shelf, &kHeldKey) != nil;
    // Every shelf and the page's list are this class: only the large one, or one that was, has work here.
    if (large || held) {
        UIView *heading = SGRFindByIdentifier(shelf, @"Components.UI.SectionHeadingHome", &kHeadingKey);
        if (heading && heading.alpha != (large ? 0 : 1)) {
            heading.alpha = large ? 0 : 1;
            heading.userInteractionEnabled = !large;
            heading.accessibilityElementsHidden = large;
        }
        if (held != large) objc_setAssociatedObject(shelf, &kHeldKey, large ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRHomeProbeEnd(SGRHomeProbeShelfLayout, began);
}

// VoiceOver reads a list's cells in their index order, which the swap no longer draws: while the swap is in
// effect, the page's list reads the cells on screen in the order they are on screen (the list's own answer is its
// cells on screen too; reaching the rest is UIScrollView's accessibilityScroll:, which this leaves alone).
- (NSArray *)accessibilityElements {
    UICollectionView *list = (UICollectionView *)self;
    CGRect grid, shelf;
    CGFloat before;
    if (!blocks(list.collectionViewLayout, &grid, &shelf, &before)) return %orig;
    NSArray<UICollectionViewCell *> *cells = [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.frame.origin.y < b.frame.origin.y ? NSOrderedAscending : a.frame.origin.y > b.frame.origin.y ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray *elements = [NSMutableArray array];
    for (UICollectionViewCell *cell in cells) {
        if (!cell.accessibilityElementsHidden && cell.bounds.size.height > 0) [elements addObject:cell];
    }
    return elements;
}
%end

UIControl *SGRHomeTopPicksShowAll(NSString **title) {
    UICollectionView *shelf = sg_largeShelf;
    // A heading kept on screen offers its own.
    if (sg_showHeading || !shelf.window) return nil;
    UIView *showAll = SGRFindByIdentifier(shelf, @"Components.UI.NavigationButtonHome", &kShowAllKey);
    __block UIControl *control = [showAll isKindOfClass:UIControl.class] ? (UIControl *)showAll : nil;
    if (!control) control = (UIControl *)SGFirstView(showAll, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIControl.class];
    });
    if (!control || showAll.bounds.size.width < 1 || !SGShownUnder(showAll, shelf)) return nil;
    if (title) *title = SGRHomeShelfTitle(shelf);
    return control;
}

// Use the same shelf identities as Home > Cards from. Keep the page's list, scroll position,
// and section model intact. Remeasure only the visible shelves after changing the pin.
static BOOL sg_active;

BOOL SGRHomeTopPicksActive(void) {
    return sg_active && SGEnabled(SGRKeyHomeTopPicks) && SGEnabled(SGRKeyHomeLook);
}

void SGRHomePinShelf(UICollectionView *list, NSString *identity) {
    if (!list.window || !SGRHomeCanEditShelves(list) || SGRHomeShelfHidden(identity)) return;
    if (identity.length) [NSUserDefaults.standardUserDefaults setObject:identity forKey:SGRKeyHomeTopPicksFrom];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyHomeTopPicksFrom];
    SGPrefsChanged();
    // Record the viewport before topLost asks UIKit for the visible cells.
    // That query can finish a pending layout with the new selection.
    SGRHomeRefreshShelves(list);
    sg_pinRevision++;
    sg_feed = nil;
    topLost(list);
    topFromFeed(list, NO);
}

void SGRHomeSetShelfHidden(UICollectionView *list, NSString *identity, BOOL hidden) {
    if (!list.window || !SGRHomeCanEditShelves(list) || !identity.length || SGRHomeShelfHidden(identity) == hidden) return;
    SGRHomeNoteShelf(identity);
    SGSetEnabled(SGRHomeShelfHideKey(identity), hidden);
    SGRHomeRefreshShelves(list);
    if (SGEnabled(SGRKeyHomeTopPicks)) {
        sg_pinRevision++;
        sg_feed = nil;
        topLost(list);
        topFromFeed(list, NO);
    }
}

static UIMenu *pinMenu(UICollectionView *list) {
    __weak UICollectionView *weakList = list;
    sg_feed = nil; // Read the live menu, including filters that reuse the same section count.
    NSArray *identities = feed(list);
    // Without a matching model, only offer shelves this filter actually displays.
    if (!identities) {
        NSMutableArray *visible = [NSMutableArray array];
        Class shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
        for (UICollectionViewCell *cell in list.visibleCells) {
            UIView *root = cell.contentView.subviews.firstObject.subviews.firstObject;
            NSString *name = shelf && [root isKindOfClass:shelf] ? SGRHomeShelfIdentity(root) : nil;
            if (name.length) [visible addObject:name];
        }
        identities = visible;
    }
    NSString *current = SGRHomeTopPicksFrom();
    NSMutableArray<UIAction *> *items = [NSMutableArray array];
    UIAction *automatic = [UIAction actionWithTitle:SGL(@"settings.home.layout.unpin", @"Use Spotify’s order")
        image:[UIImage systemImageNamed:@"arrow.up.to.line"] identifier:nil handler:^(UIAction *action) {
            SGRHomePinShelf(weakList, nil);
        }];
    automatic.state = current.length ? UIMenuElementStateOff : UIMenuElementStateOn;
    [items addObject:automatic];
    for (NSString *identity in SGRHomeShelvesSeen()) {
        if (SGRHomeShelfHidden(identity) || ![identities containsObject:identity]) continue;
        UIAction *choice = [UIAction actionWithTitle:identity image:nil identifier:nil handler:^(UIAction *action) {
            SGRHomePinShelf(weakList, identity);
        }];
        choice.state = [identity isEqualToString:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:choice];
    }
    if (!current.length && items.count < 2) return nil;
    return [UIMenu menuWithTitle:SGL(@"settings.home.layout.choose_first", @"Choose first shelf") image:[UIImage systemImageNamed:@"pin"]
                     identifier:nil options:0 children:items];
}

UIMenu *SGRHomeOptionsMenu(UICollectionView *list) {
    NSMutableArray<UIMenuElement *> *options = [NSMutableArray array];
    if (SGRHomeCanEditShelves(list)) {
        UIMenu *pin = SGEnabled(SGRKeyHomeTopPicks) ? pinMenu(list) : nil;
        if (pin) [options addObject:pin];
        NSMutableArray<UIAction *> *hidden = [NSMutableArray array];
        NSString *saved = SGRHomeTopPicksActive() ? SGString(SGRKeyHomeTopPicksFrom) : nil;
        __weak UICollectionView *weakList = list;
        for (NSString *name in SGRHomeShelvesSeen()) {
            if (!SGRHomeShelfHidden(name)) continue;
            BOOL pinned = [name isEqual:saved];
            UIAction *restore = [UIAction actionWithTitle:name image:pinned ? [UIImage systemImageNamed:@"pin.fill"] : nil
                identifier:nil handler:^(UIAction *action) {
                SGRHomeSetShelfHidden(weakList, name, NO);
            }];
            if (pinned) restore.subtitle = SGL(@"settings.home.layout.pin", @"Keep at the top");
            [hidden addObject:restore];
        }
        if (hidden.count) [options addObject:[UIMenu menuWithTitle:SGL(@"settings.home.layout.restore", @"Restore shelf")
            image:[UIImage systemImageNamed:@"eye"] identifier:nil options:0 children:hidden]];
    }
    [options addObject:[UIAction actionWithTitle:SGL(@"settings.home.layout.customize", @"Customize Home")
        image:[UIImage systemImageNamed:@"slider.horizontal.3"] identifier:nil handler:^(UIAction *action) {
            UIViewController *owner = SGTopController();
            if (owner) SGShowPage(owner, SGRHomeSettingsPage());
        }]];
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:options];
}

#pragma mark - the large card

static char kPartsKey, kCoverKey;

@interface SGRHomeCardSample : NSObject
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) UIColor *color;
@property (nonatomic, strong) SGRHomePageTint *page;
@end
@implementation SGRHomeCardSample
@end

@interface SGRLargeCardParts : NSObject
@property (nonatomic, strong) UIView *surface;
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, weak) UIImageView *source;
@property (nonatomic, copy) NSString *coverLabel;
@property (nonatomic, strong) NSObject *coverHold;
@property (nonatomic, strong) CAGradientLayer *shade;
@property (nonatomic, strong) CALayer *stackMask;
@property (nonatomic, strong) UILabel *lead, *second, *eyebrow;
@property (nonatomic, strong) SGRHomeCardSample *sample;
@property (nonatomic) BOOL themed;
@property (nonatomic, strong) CAGradientLayer *record;
@property (nonatomic, strong) CAShapeLayer *grooves;
@property (nonatomic, copy) NSArray<UILabel *> *theirs;   // Spotify's labels made transparent, to bring back
@end
@implementation SGRLargeCardParts
@end

static UILabel *footerLabel(UIFont *font, UIColor *color) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.userInteractionEnabled = NO;
    label.accessibilityElementsHidden = YES;   // the button reads the whole card out already
    return label;
}

// Spotify's labels with text, top to bottom: its first line, then its second (the kind over the name on a
// "More like" card, the name over "Album • Artist" in Recents), then the sponsored line when there is one.
static NSArray<UILabel *> *spotifyLabels(UIView *card, SGRLargeCardParts *parts) {
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(card, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || v == parts.lead || v == parts.second || v == parts.eyebrow) return;
        if (((UILabel *)v).text.length && SGShownUnder(v, card)) [labels addObject:(UILabel *)v];
    });
    return [labels sortedArrayUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat ya = [a convertRect:a.bounds toView:card].origin.y, yb = [b convertRect:b.bounds toView:card].origin.y;
        return ya < yb ? NSOrderedAscending : ya > yb ? NSOrderedDescending : NSOrderedSame;
    }];
}

static void restore(UIView *card, SGRLargeCardParts *parts) {
    if (SGRHomeCinema()) SGRHomeCinemaClear(card);
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kCoverKey);
    if (holder.alpha == 0) holder.alpha = 1;
    card.layer.cornerRadius = 0;
    card.layer.masksToBounds = NO;
    [parts.cover removeFromSuperview];
    [parts.surface removeFromSuperview];
    [parts.lead removeFromSuperview];
    [parts.second removeFromSuperview];
    [parts.eyebrow removeFromSuperview];
    for (UILabel *label in parts.theirs) label.alpha = 1;
    objc_setAssociatedObject(card, &kPartsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void setColor(SGRLargeCardParts *parts, UIColor *color, BOOL animated) {
    if (SGRHomeCinema() && parts.surface.superview) {
        UIView *card = parts.surface.superview;
        SGRHomeCinemaPanel(card, parts.surface, card.layer.cornerRadius, color);
        return;
    }
    if (parts.themed) return;
    color = color ?: SGRElevated(UIColor.blackColor);
    if ([parts.surface.backgroundColor isEqual:color]) return;
    if (!animated || !parts.surface.window) {
        parts.surface.backgroundColor = color;
        return;
    }
    SGRAnimate(SGRMotionFade, ^{ parts.surface.backgroundColor = color; }, nil);
}

void SGRHomeResetLargeCard(UIView *card) {
    SGRLargeCardParts *parts = objc_getAssociatedObject(card, &kPartsKey);
    if (!parts.themed) return;
    parts.themed = NO;
    parts.lead.textColor = SGRPrimary();
    parts.eyebrow.textColor = parts.second.textColor = SGRSecondary();
    setColor(parts, parts.sample.color, NO);
}

static SGRHomePageTint *pageForFirstCard(UIView *card) {
    UIView *cell = card;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    UICollectionView *shelf = sg_largeShelf;
    if (!cell || !shelf || ![cell isDescendantOfView:shelf]) return nil;
    NSIndexPath *path = [shelf indexPathForCell:(UICollectionViewCell *)cell];
    if (!path || path.item != 0) return nil;
    UIView *list = shelf.superview;
    while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
    return SGRHomeTintForList((UICollectionView *)list);
}

static void tintCard(UIView *card, UIImageView *cover) {
    SGRLargeCardParts *parts = objc_getAssociatedObject(card, &kPartsKey);
    UIImage *image = cover.image;
    if (!parts) return;
    SGRHomePageTint *page = pageForFirstCard(card);
    if (!image || !SGEnabled(SGRKeyHomeTopPicksColour)) {
        parts.sample = nil;
        setColor(parts, nil, NO);
        page.color = nil;
        return;
    }
    SGRHomeCardSample *sample = parts.sample;
    if (sample.image == image) {
        // A cell can be styled before it has an index path. Once bound, the sample never follows a filter change.
        if (!sample.page) sample.page = page;
        if (sample.color && page == sample.page) page.color = sample.color;
        return;
    }
    sample = [SGRHomeCardSample new];
    sample.image = image;
    sample.page = page;
    parts.sample = sample;
    // Returning to the same feed can replace the bitmap before its color is ready.
    // Crossfade straight from that feed's last tint. A new filter owns a fresh binding.
    setColor(parts, nil, NO);
    __weak UIView *weakCard = card;
    // Top picks is the Home look's, whose cards take the strong tint.
    SGRHomeTintForCover(image, YES, ^(UIColor *color) {
        UIView *strongCard = weakCard;
        // A card reused for another cover in the meantime has asked for that one.
        SGRLargeCardParts *now = objc_getAssociatedObject(strongCard, &kPartsKey);
        if (now.sample != sample || now.cover.image != image || ![now.source isDescendantOfView:strongCard]) return;
        sample.color = color;
        setColor(now, color, YES);
        if (sample.page && sample.page == pageForFirstCard(strongCard)) sample.page.color = color;
    });
}

// A dark pressing slips out of the right edge of the jacket. The reflections
// are static, and each sleeve only rebuilds its grooves when the size changes.
static void prepareSleeve(SGRLargeCardParts *parts) {
    parts.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.50].CGColor,
                           (id)[UIColor colorWithWhite:0 alpha:0.23].CGColor,
                           (id)[UIColor colorWithWhite:1 alpha:0.10].CGColor];
    parts.shade.locations = @[@0, @0.54, @1];
    parts.surface.layer.borderWidth = 0.5;
    parts.surface.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.15].CGColor;
    parts.surface.layer.cornerRadius = 22;
    parts.surface.layer.cornerCurve = kCACornerCurveContinuous;
    parts.record = [CAGradientLayer layer];
    parts.record.type = kCAGradientLayerConic;
    parts.record.startPoint = CGPointMake(0.5, 0.5);
    parts.record.endPoint = CGPointMake(0.5, 0);
    UIColor *ink = [UIColor colorWithWhite:0.035 alpha:1], *glint = [UIColor colorWithWhite:0.29 alpha:1];
    parts.record.colors = @[(id)ink.CGColor, (id)ink.CGColor, (id)glint.CGColor, (id)ink.CGColor, (id)ink.CGColor,
                            (id)ink.CGColor, (id)glint.CGColor, (id)ink.CGColor, (id)ink.CGColor];
    parts.record.locations = @[@0, @0.11, @0.18, @0.24, @0.50, @0.61, @0.68, @0.74, @1];
    parts.record.borderColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    parts.record.borderWidth = 0.5;
    parts.grooves = [CAShapeLayer layer];
    parts.grooves.fillColor = nil;
    parts.grooves.strokeColor = [UIColor colorWithWhite:1 alpha:0.13].CGColor;
    parts.grooves.lineWidth = 0.5;
    [parts.record addSublayer:parts.grooves];
    [parts.surface.layer addSublayer:parts.record];
    // A banner is all some loaders expose. Keep the jacket opaque and
    // square even then, so the record only peeks out at its outer edge.
    parts.cover.backgroundColor = ink;
    parts.cover.contentMode = UIViewContentModeScaleAspectFill;
    parts.cover.layer.cornerRadius = 9;
    parts.cover.layer.borderWidth = 0.5;
    parts.cover.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.13].CGColor;
    parts.eyebrow = footerLabel([UIFont systemFontOfSize:11 weight:UIFontWeightBold], SGRSecondary());
    parts.eyebrow.adjustsFontSizeToFitWidth = YES;
    parts.eyebrow.minimumScaleFactor = 0.86;
    parts.second.numberOfLines = 2;
}

static void layoutSleeve(UIView *card, SGRLargeCardParts *parts) {
    CGFloat w = card.bounds.size.width, h = card.bounds.size.height;
    BOOL rtl = card.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat pad = round(w * 0.055), side = floor(MIN(w * 0.43, h * 0.78));
    CGFloat artX = round(w * 0.46), textWidth = MAX(1, artX - pad - 12);
    CGFloat x = rtl ? w - pad - textWidth : pad;
    CGRect art = CGRectMake(rtl ? w - artX - side : artX, floor((h - side) / 2), side, side);
    if (!CGRectEqualToRect(parts.cover.frame, art)) parts.cover.frame = art;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    parts.shade.startPoint = CGPointMake(rtl ? 1 : 0, 0.82);
    parts.shade.endPoint = CGPointMake(rtl ? 0 : 1, 0.18);
    CGFloat vinyl = MAX(0, side - 6);
    if (parts.record.bounds.size.width != vinyl) {
        parts.record.bounds = CGRectMake(0, 0, vinyl, vinyl);
        parts.record.cornerRadius = vinyl / 2;
        parts.grooves.frame = parts.record.bounds;
        UIBezierPath *path = [UIBezierPath bezierPath];
        for (CGFloat inset = 3; inset < vinyl * 0.23; inset += 2.5) {
            [path appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectInset(parts.record.bounds, inset, inset)]];
        }
        parts.grooves.path = path.CGPath;
    }
    parts.record.position = CGPointMake(CGRectGetMidX(art) + (rtl ? -1 : 1) * round(side * 0.20), CGRectGetMidY(art));
    [CATransaction commit];

    if (parts.eyebrow.superview != card) [card addSubview:parts.eyebrow];
    NSTextAlignment alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    parts.eyebrow.textAlignment = parts.lead.textAlignment = parts.second.textAlignment = alignment;
    CGFloat point = MIN(26, MAX(17, round(w * 0.065)));
    if (parts.lead.font.pointSize != point) parts.lead.font = [UIFont systemFontOfSize:point weight:UIFontWeightBold];
    CGFloat tag = parts.eyebrow.text.length ? ceil(parts.eyebrow.font.lineHeight) + 8 : 0;
    CGFloat detail = parts.second.text.length ? ceil([parts.second sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height) + 5 : 0;
    CGFloat space = MAX(0, h - 2 * pad - tag - detail);
    CGFloat title = MIN(space, ceil([parts.lead sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height));
    CGFloat y = floor((h - tag - title - detail) / 2);
    parts.eyebrow.frame = CGRectMake(x, y, textWidth, MAX(0, tag - 8));
    parts.lead.frame = CGRectMake(x, y + tag, textWidth, title);
    parts.second.frame = CGRectMake(x, y + tag + title + 5, textWidth, MAX(0, detail - 5));
}

// Spotify sends both “Single / Song – Artist” and “Song / Single • Artist”.
// Keep unknown and translated strings intact unless a media label is recognised.
// Two offset edges behind the original square distinguish a collection from a lone cover.
// One masked surface lets both edges and the narrow lower lip follow the existing palette.
static void focusStack(SGRLargeCardParts *parts, CGFloat side) {
    if (!parts.stackMask) {
        parts.stackMask = [CALayer layer];
        for (NSInteger i = 0; i < 3; i++) {
            CALayer *sheet = [CALayer layer];
            sheet.backgroundColor = UIColor.whiteColor.CGColor;
            sheet.cornerRadius = 8;
            sheet.cornerCurve = kCACornerCurveContinuous;
            [parts.stackMask addSublayer:sheet];
        }
        parts.surface.layer.mask = parts.stackMask;
        parts.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.42].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0.09].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0.25].CGColor];
        parts.shade.locations = @[@0, @0.04, @1];
    }
    if (parts.stackMask.bounds.size.width == side) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    parts.stackMask.frame = CGRectMake(0, 0, side, side + 11);
    for (NSInteger i = 0; i < 3; i++) {
        CGFloat inset = (2 - i) * 6;
        parts.stackMask.sublayers[i].frame = CGRectMake(inset, i * 4, side - 2 * inset, side + (i == 2 ? 3 : 0));
    }
    [CATransaction commit];
}

// Encore can briefly clear the whole shelf as Home slides away. Keep the existing copy and
// its tint only while the same card is leaving. A replacement image always wins immediately.
static BOOL holdDepartingCover(UIView *card, SGRLargeCardParts *parts) {
    if (!card.window || !parts.coverLabel.length || ![parts.coverLabel isEqualToString:card.accessibilityLabel]) return NO;
    UIViewController *page = SGRNavigationPage(card);
    id<UIViewControllerTransitionCoordinator> transition = page.navigationController.transitionCoordinator;
    if (!transition.isAnimated || [transition viewControllerForKey:UITransitionContextFromViewControllerKey] != page) return NO;
    if (parts.coverHold) return YES;

    NSObject *hold = [NSObject new];
    parts.coverHold = hold;
    __weak UIView *weakCard = card;
    return [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        UIView *live = weakCard;
        SGRLargeCardParts *now = objc_getAssociatedObject(live, &kPartsKey);
        if (now.coverHold != hold) return;
        now.coverHold = nil;
        // On completion or cancellation, an empty source is an ordinary placeholder again.
        if (now.source.image) return;
        now.cover.image = nil;
        now.coverLabel = nil;
        tintCard(live, now.cover);
    }];
}

static void updateCardCover(UIView *card, SGRLargeCardParts *parts, UIImageView *source) {
    UIImage *art = parts.record || SGRHomeCinema() ? SGRHomeSquareCover(source) : source.image;
    if (!art && parts.cover.image && parts.source == source && holdDepartingCover(card, parts)) return;
    parts.coverHold = nil;
    if (parts.source != source || parts.cover.image != art) parts.coverLabel = art ? card.accessibilityLabel : nil;
    parts.source = source;
    if (parts.cover.image != art) parts.cover.image = art;
}

static BOOL styleLargeCard(UIView *card);
BOOL SGRHomeStyleLargeCard(UIView *card) {
    CFTimeInterval began = SGRHomeProbeBegin();
    BOOL styled = styleLargeCard(card);
    SGRHomeProbeEnd(SGRHomeProbeLargeCard, began);
    return styled;
}
static BOOL styleLargeCard(UIView *card) {
    SGRLargeCardParts *parts = objc_getAssociatedObject(card, &kPartsKey);
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kCoverKey);
    UIImageView *cover = nil;
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) cover = (UIImageView *)sub;
    }
    // Confirm shelf membership first. Compact covers and shortcut tiles can have the same width.
    if (!SGRHomeInTopPicks(card) || card.bounds.size.width < (SGRFocus() ? 120 : kLargeCard) || !cover) {
        if (parts) restore(card, parts);
        return NO;
    }
    if (!parts) {
        parts = [SGRLargeCardParts new];
        parts.surface = [UIView new];
        parts.surface.userInteractionEnabled = NO;
        parts.surface.backgroundColor = SGRElevated(UIColor.blackColor);
        // A slight catchlight on the upper edge and a darker caption area over the sampled color.
        // The tint can still crossfade behind this layer as artwork arrives.
        parts.shade = [CAGradientLayer layer];
        parts.shade.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.14].CGColor,
                               (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                               (id)[UIColor colorWithWhite:0 alpha:0.34].CGColor];
        parts.shade.locations = @[@0, @0.68, @1];
        [parts.surface.layer addSublayer:parts.shade];
        // Gallery keeps the artwork square and unmasked. The colour sampled for Home
        // continues under a dark caption so even a white cover has legible type.
        if (SGRGallery()) {
            parts.shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.34].CGColor,
                                   (id)[UIColor colorWithWhite:0 alpha:0.56].CGColor];
            parts.shade.locations = @[@0, @1];
        }
        UIFontTextStyle caption = SGRGallery() ? UIFontTextStyleHeadline : SGRFocus() ? UIFontTextStyleFootnote : UIFontTextStyleSubheadline;
        parts.lead = footerLabel(SGCategoryCappedFont(caption, UIFontWeightSemibold, UIContentSizeCategoryLarge), SGRPrimary());
        parts.second = footerLabel(SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryLarge), SGRSecondary());
        // Keep the entire source square, including mix numbers and titles printed near the edge.
        parts.cover = [UIImageView new];
        parts.cover.accessibilityIdentifier = SGRPageZoomArtworkID;
        parts.cover.contentMode = UIViewContentModeScaleAspectFit;
        parts.cover.layer.cornerCurve = kCACornerCurveContinuous;
        parts.cover.layer.cornerRadius = SGRGallery() ? 0 : SGRFocus() ? 8 : SGRRadiusCard - kMat;
        parts.cover.clipsToBounds = YES;
        parts.cover.userInteractionEnabled = NO;
        if (SGRHomeShowcase()) prepareSleeve(parts);
        parts.cover.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(card, &kPartsKey, parts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign home: top picks card %@ styled", NSStringFromCGRect(card.bounds)); });
    }
    // On every pass: the block is replaced, so a cover taken into another card tells the card it is in now, and a
    // card given a new image view is followed from this pass on.
    __weak UIView *weakCard = card;
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongCard = weakCard;
        if (!strongCard || ![view isDescendantOfView:strongCard]) return;
        SGRLargeCardParts *now = objc_getAssociatedObject(strongCard, &kPartsKey);
        if (now.source != view) return;
        updateCardCover(strongCard, now, view);
        tintCard(strongCard, now.cover);
    });
    CALayer *layer = card.layer;
    CGFloat radius = parts.record ? 22 : SGRGallery() ? 20 : SGRFocus() ? 0 : SGRRadiusCard;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    if (!layer.masksToBounds) layer.masksToBounds = YES;
    // Spotify still handles input and loading through its own view.
    if (holder.alpha != 0) holder.alpha = 0;
    updateCardCover(card, parts, cover);

    if (parts.surface.superview != card) [card insertSubview:parts.surface atIndex:0];
    if (!CGRectEqualToRect(parts.surface.frame, card.bounds)) parts.surface.frame = card.bounds;
    // Above the surface and under Spotify's views, which draw nothing over it but keep their place for touches.
    if (parts.cover.superview != card) [card insertSubview:parts.cover aboveSubview:parts.surface];
    CGRect shade = parts.surface.bounds;
    if (SGRGallery()) {
        shade.origin.y = MIN(shade.size.width, shade.size.height);
        shade.size.height -= shade.origin.y;
    }
    if (!CGRectEqualToRect(parts.shade.frame, shade)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        parts.shade.frame = shade;
        [CATransaction commit];
    }
    CGFloat side = card.bounds.size.width - 2 * kMat;
    CGRect square = CGRectMake(kMat, kMat, side, side);
    if (SGRGallery()) {
        side = card.bounds.size.width;
        square = CGRectMake(0, 0, side, side);
    } else if (SGRFocus()) {
        side = card.bounds.size.width;
        focusStack(parts, side);
        square = CGRectMake(0, 8, side, side);
    }
    if (!parts.record && !CGRectEqualToRect(parts.cover.frame, square)) parts.cover.frame = square;
    if (SGRHomeCinema()) {
        if (!parts.record && parts.cover.layer.cornerRadius != SGRCinemaCoverRadius(side))
            parts.cover.layer.cornerRadius = SGRCinemaCoverRadius(side);
        if (!parts.themed && !SGRThemeStyle) parts.surface.backgroundColor = SGRHomeCinemaFill();
        SGRHomeCinemaPanel(card, parts.surface, radius, parts.sample.color);
    } else if (!parts.record) SGRModeFinishCover(parts.cover);

    NSArray<UILabel *> *theirs = spotifyLabels(card, parts);
    for (UILabel *label in theirs) {
        if (label.alpha != 0) label.alpha = 0;
    }
    if (![parts.theirs isEqualToArray:theirs]) {
        for (UILabel *label in parts.theirs) {
            if (![theirs containsObject:label]) label.alpha = 1;
        }
        parts.theirs = theirs;
    }
    // Spotify's lines in Spotify's order, the first bold and the rest on one line ("Album" over "Name – Artist"
    // for a card of three). A sponsored card's "Limited ads" is an ad's line and stays out.
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (UILabel *label in theirs) {
        if (![label.accessibilityIdentifier containsString:@"SponsoredLabel"]) [lines addObject:label.text];
    }
    NSString *lead = lines.firstObject;
    NSString *second = lines.count > 1 ? [[lines subarrayWithRange:NSMakeRange(1, lines.count - 1)] componentsJoinedByString:@" – "] : nil;
    if (parts.record || SGRGallery()) {
        NSString *kind = SGRHomeSleeveCaption(&lead, &second, parts.record != nil);
        if (parts.record) {
            NSString *tag = (kind ?: SGL(@"settings.home.top_picks.title", @"Top picks")).localizedUppercaseString;
            if (![parts.eyebrow.text isEqualToString:tag]) {
                parts.eyebrow.attributedText = [[NSAttributedString alloc] initWithString:tag attributes:@{NSKernAttributeName: @1.1}];
            }
        } else if (!second.length) {
            second = kind;
        }
    }
    // The wider card has room for up to four lines beside the art.
    NSInteger lineCount = parts.record ? (second.length ? 3 : 4) : (second.length ? 1 : 2);
    if (parts.lead.numberOfLines != lineCount) parts.lead.numberOfLines = lineCount;
    if (![parts.lead.text isEqualToString:lead]) parts.lead.text = lead;
    if (second ? ![parts.second.text isEqualToString:second] : parts.second.text != nil) parts.second.text = second;
    if (parts.lead.superview != card) [card addSubview:parts.lead];
    if (parts.second.superview != card) [card addSubview:parts.second];

    if (SGRThemeStyle) {
        SGRThemePalette *palette = SGRThemeForPage(@"home");
        parts.themed = YES;
        SGRThemeStyle(parts.surface, nil, SGRHomeCinema() ? SGRHomeCinemaFill() : palette.card);
        SGRThemeStyle(parts.lead, palette.primary, nil);
        SGRThemeStyle(parts.second, palette.secondary, nil);
        if (parts.eyebrow) SGRThemeStyle(parts.eyebrow, palette.secondary, nil);
    } else if (parts.themed) SGRHomeResetLargeCard(card);
    if (parts.record) {
        layoutSleeve(card, parts);
        tintCard(card, parts.cover);
        return YES;
    }
    // Center the lines in the actual space below the art. The native card can be taller than our estimate.
    // A two-line UILabel centers a short line by itself.
    CGFloat top = CGRectGetMaxY(square), available = MAX(0, card.bounds.size.height - top);
    BOOL stack = SGRFocus() && !SGRGallery();
    CGFloat x = stack ? 0 : kFooterInset, width = MAX(0, card.bounds.size.width - x * 2);
    CGFloat secondHeight = second.length ? ceil(parts.second.font.lineHeight) : 0;
    CGFloat detail = second.length ? secondHeight + kFooterGap : 0;
    CGFloat leadHeight = MIN(MAX(0, available - detail), ceil(parts.lead.font.lineHeight * lineCount));
    if (stack) {
        // Keep one-line and two-line captions on the same first baseline. Single-line
        // artist summaries already have the mix name printed on the cover.
        if (!second.length) leadHeight = MIN(leadHeight, ceil([parts.lead sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height));
        if (!parts.themed) parts.lead.textColor = second.length ? SGRPrimary() : [UIColor colorWithWhite:0.80 alpha:1];
    }
    CGFloat y = top + (stack ? MIN(8, MAX(0, available - leadHeight - detail)) : floor(MAX(0, available - leadHeight - detail) / 2));
    CGRect leadFrame = CGRectMake(x, y, width, leadHeight);
    CGRect secondFrame = CGRectMake(x, CGRectGetMaxY(leadFrame) + kFooterGap, width, secondHeight);
    if (!CGRectEqualToRect(parts.lead.frame, leadFrame)) parts.lead.frame = leadFrame;
    if (!CGRectEqualToRect(parts.second.frame, secondFrame)) parts.second.frame = secondFrame;
    tintCard(card, parts.cover);
    return YES;
}

BOOL SGRHomeInTopPicks(UIView *view) {
    static Class shelf;
    if (!shelf) shelf = NSClassFromString(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UIView *v = view; v; v = v.superview) {
        if (shelf && [v isKindOfClass:shelf]) return objc_getAssociatedObject(((UICollectionView *)v).collectionViewLayout, &kLargeKey) != nil;
    }
    return NO;
}

SGModRow *SGRHomeTopPicksRow(void) {
    return SGWithSymbol(SGSwitchRow(SGL(@"settings.home.top_picks.title", @"Top picks"), SGL(@"settings.home.top_picks.subtitle", @"Home's first shelf above the shortcuts, as large cards in their covers' colors"), SGRKeyHomeTopPicks), @"rectangle.stack");
}

%ctor {
    if (!SGRedesignedUI() || !SGRHomeLook() || !SGEnabled(SGRKeyHomeTopPicks)) return;
    sg_active = YES;
    [NSNotificationCenter.defaultCenter addObserverForName:SGRHomeShelvesChanged object:nil queue:nil usingBlock:^(NSNotification *note) {
        sg_pinRevision++;
        UICollectionView *list = SGRHomeShelfList(sg_largeShelf) ?: sg_feedOwner;
        if (list) {
            SGRHomeShelfPositions *positions = positionsFor(list);
            resetSelection(list, positions);
            // A reset can leave every visible cell at its original size. UIKit
            // need not ask for another fit before it requests the grid's frame.
            if (positions.receipt && positions.receipt == SGRHomeArtworkSlots(list, NULL, NULL, NULL) &&
                !SGRHomeTopPicksFrom()) {
                positions.restoreFirst = YES;
                topFromFeed(list, NO);
            }
        } else sg_blocksKnown = NO;
    }];
    sg_showHeading = SGFlag(SGRKeyHomeTopPicksHeading, SGRFocus());
    %init;
}
