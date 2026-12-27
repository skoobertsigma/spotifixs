// Run against the actual release sheet on the simulator and in a Catalyst window.
static UIButton *checkWhatsNewLayout(UIView *sheet, CGFloat narrowRTLWidth) {
    if (narrowRTLWidth) {
        sheet.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionRightToLeft;
        sheet.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    }
    [sheet updateTraitsIfNeeded];
    [sheet layoutIfNeeded];
    UIScrollView *scroll = nil;
    UIButton *done = nil;
    for (UIView *view in sheet.subviews) {
        if ([view isKindOfClass:UIScrollView.class]) scroll = (id)view;
        if ([view isKindOfClass:UIButton.class]) done = (id)view;
    }
    HARNESS_CHECK(scroll && done && done.enabled && done.bounds.size.height >= 44);
    BOOL rtl = scroll.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    if (narrowRTLWidth) {
        HARNESS_CHECK(fabs(scroll.bounds.size.width - narrowRTLWidth) <= 1 && rtl &&
                      UIContentSizeCategoryIsAccessibilityCategory(scroll.traitCollection.preferredContentSizeCategory));
    }
    UIStackView *column = nil;
    for (UIView *view in scroll.subviews) if ([view isKindOfClass:UIStackView.class]) column = (id)view;
    HARNESS_CHECK(column && column.bounds.size.width <= 561 && fabs(column.bounds.size.width - done.bounds.size.width) <= 1);
    HARNESS_CHECK(fabs(column.bounds.size.width - MIN(560, scroll.bounds.size.width - 48)) <= 1);
    HARNESS_CHECK(column.arrangedSubviews.firstObject.accessibilityTraits & UIAccessibilityTraitHeader);
    NSUInteger headings = 0, bullets = 0;
    for (UIView *view in column.arrangedSubviews) {
        if (![view isKindOfClass:UIStackView.class]) continue;
        UIStackView *row = (id)view;
        HARNESS_CHECK(row.effectiveUserInterfaceLayoutDirection == scroll.effectiveUserInterfaceLayoutDirection);
        NSArray<UIView *> *parts = row.arrangedSubviews;
        HARNESS_CHECK(parts.count == 2 && !parts.firstObject.isAccessibilityElement);
        UILabel *words = (id)parts.lastObject;
        HARNESS_CHECK([words isKindOfClass:UILabel.class] && words.text.length);
        if ([parts.firstObject isKindOfClass:UIImageView.class]) {
            HARNESS_CHECK(words.accessibilityTraits & UIAccessibilityTraitHeader);
            ++headings;
            continue;
        }
        ++bullets;
        UILabel *dot = (id)parts.firstObject;
        HARNESS_CHECK([dot isKindOfClass:UILabel.class] && [dot.text isEqualToString:@"•"]);
        CGFloat glyph = [dot sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width;
        CGFloat gap = rtl ? CGRectGetMinX(dot.frame) - CGRectGetMaxX(words.frame)
                          : CGRectGetMinX(words.frame) - CGRectGetMaxX(dot.frame);
        CGFloat leading = rtl ? CGRectGetWidth(row.bounds) - CGRectGetMaxX(dot.frame) : CGRectGetMinX(dot.frame);
        if (fabs(leading) > 1 || fabs(dot.bounds.size.width - glyph) > 1 || fabs(gap - 10) > 1 ||
            words.bounds.size.width < column.bounds.size.width - glyph - 11)
            HARNESS_FAIL(@"Note in %.1f pt column, RTL %d, bullet %@ (glyph %.1f), body %@",
                         column.bounds.size.width, rtl, NSStringFromCGRect(dot.frame), glyph, NSStringFromCGRect(words.frame));
        CGFloat needed = [words sizeThatFits:CGSizeMake(words.bounds.size.width + .5, CGFLOAT_MAX)].height;
        HARNESS_CHECK(words.numberOfLines == 0 && words.bounds.size.height + 1 >= needed);
        if (UIContentSizeCategoryIsAccessibilityCategory(scroll.traitCollection.preferredContentSizeCategory))
            HARNESS_CHECK(words.font.pointSize > 17);
    }
    HARNESS_CHECK(headings > 0 && bullets == SGWhatsNewChanges().count);
    HARNESS_CHECK(scroll.clipsToBounds && CGRectGetMaxY(scroll.frame) + 16 <= CGRectGetMinY(done.frame) + .5);
    CGRect pinned = done.frame;
    CGFloat end = MAX(-scroll.adjustedContentInset.top,
                      scroll.contentSize.height - scroll.bounds.size.height + scroll.adjustedContentInset.bottom);
    [scroll setContentOffset:CGPointMake(scroll.contentOffset.x, end) animated:NO];
    [scroll layoutIfNeeded];
    UIView *last = column.arrangedSubviews.lastObject;
    CGRect visible = [last convertRect:last.bounds toView:done.superview];
    HARNESS_CHECK(CGRectEqualToRect(done.frame, pinned) && CGRectGetMaxY(visible) > CGRectGetMinY(scroll.frame) &&
                  CGRectGetMaxY(visible) <= CGRectGetMaxY(scroll.frame) + .5);
    return done;
}
