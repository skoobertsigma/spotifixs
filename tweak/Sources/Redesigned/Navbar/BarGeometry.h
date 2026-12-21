// Point geometry shared by the expanded glass bar and its settings preview.
#import <UIKit/UIKit.h>

static const CGFloat SGRBarPlatterInsetPt = 21, SGRBarApartItemWidthPt = 62, SGRBarPlatterGapPt = 12;

// UIKit fills the available width with five or more icons. Give each up to 64 pt,
// leaving narrow phones, named tabs, split groups and larger accessibility sizes alone.
static inline CGFloat SGRIconRowInset(CGFloat width, NSUInteger count, NSUInteger apartCount, BOOL iconsOnly,
                                      UITraitCollection *traits) {
    if (count < 5 || apartCount || !iconsOnly || traits.horizontalSizeClass != UIUserInterfaceSizeClassCompact ||
        traits.layoutDirection == UITraitEnvironmentLayoutDirectionRightToLeft ||
        UIContentSizeCategoryIsAccessibilityCategory(traits.preferredContentSizeCategory)) return 0;
    return MAX(0, floor((width - 64 * count) / 2 - SGRBarPlatterInsetPt));
}

static inline void SGRExpandedBarFrames(CGRect bounds, NSUInteger apartCount, CGRect *main, CGRect *apart) {
    *main = bounds;
    *apart = CGRectZero;
    if (!apartCount) return;
    CGFloat width = MIN(bounds.size.width / 2, apartCount * SGRBarApartItemWidthPt + 2 * SGRBarPlatterInsetPt);
    CGRectDivide(bounds, apart, main, width, CGRectMaxXEdge);
    main->size.width += 2 * SGRBarPlatterInsetPt - SGRBarPlatterGapPt;
}
