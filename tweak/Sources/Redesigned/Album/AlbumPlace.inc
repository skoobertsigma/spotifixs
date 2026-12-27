static NSString *const kPageIdentifier = @"CreativeWorkPlatform.CreativeWorkTemplateView";

// Where a cell of a list is: the page it is on, and whether it is a row of the page's own list rather than a card
// inside one of its carousels -- a card is a cell of the same class, and the row that carries the carousel decides
// for it (Artist/ArtistSections.x). Worked out once the cell is in a window and kept on it, since a cell never
// leaves its list nor the list its page; every cell of the class asks on every pass, Home's and Search's included.
@interface SGRAlbumPlace : NSObject
@property (nonatomic, weak) UIView *page;
@property (nonatomic) BOOL pageCell;
// pagesFound when no page was found: a cell measured before Spotify names its page looks again once one turns up.
@property (nonatomic) NSInteger pagesFound;
@end

@implementation SGRAlbumPlace
@end

static char kPlaceKey, kUnnamedRowsKey;
static NSInteger pagesFound;
static __weak UIView *lastPage;

// A collection can mount before the template has an identifier. Keep weak
// references only to those early rows. The first named pass wakes them even
// when Spotify has not inserted, reused or measured another cell.
static void wakeUnnamedAlbumRows(UIView *list) {
    NSHashTable<UIView *> *waiting = objc_getAssociatedObject(list, &kUnnamedRowsKey);
    if (!waiting) return;
    objc_setAssociatedObject(list, &kUnnamedRowsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (UIView *cell in waiting)
        if (cell.superview.superview == list) [cell setNeedsLayout];
}

static SGRAlbumPlace *placeOf(UIView *cell) {
    SGRAlbumPlace *place = objc_getAssociatedObject(cell, &kPlaceKey);
    if (place.page || (place && place.pagesFound == pagesFound)) return place;
    place = [SGRAlbumPlace new];
    BOOL nested = NO;
    for (UIView *v = cell; v; v = v.superview) {
        if (v != cell && [v isKindOfClass:UICollectionViewCell.class]) nested = YES;
        if ([v.accessibilityIdentifier isEqualToString:kPageIdentifier]) {
            place.page = v;
            place.pageCell = !nested;
            break;
        }
    }
    if (place.page && place.page != lastPage) {
        lastPage = place.page;
        pagesFound++;
    }
    place.pagesFound = pagesFound;
    if (!cell.window) return place;
    if (!place.page && !nested && [cell.superview isKindOfClass:UICollectionView.class]) {
        UIView *list = cell.superview.superview;
        if (SGClassNamed(list.class, @"CreativeWorkTemplateListView")) {
            NSHashTable *waiting = objc_getAssociatedObject(list, &kUnnamedRowsKey);
            if (!waiting) {
                waiting = [NSHashTable weakObjectsHashTable];
                objc_setAssociatedObject(list, &kUnnamedRowsKey, waiting, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [waiting addObject:cell];
            return place;
        }
    }
    objc_setAssociatedObject(cell, &kPlaceKey, place, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return place;
}

UIView *SGRAlbumPageOf(UIView *view) {
    if ([view isKindOfClass:UICollectionViewCell.class]) return placeOf(view).page;
    for (UIView *v = view; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:kPageIdentifier]) return v;
    }
    return nil;
}

static BOOL isPageCell(UIView *cell) {
    SGRAlbumPlace *place = placeOf(cell);
    return place.pageCell && place.page;
}
