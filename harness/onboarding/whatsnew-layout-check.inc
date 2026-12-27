// Run against the actual release sheet on the simulator and in a Catalyst window.
static CGFloat checkLargestNoteSize(UIView *sheet, UIStackView *column) {
    CGFloat ordinaryHeight = column.bounds.size.height;
    CGFloat ordinaryBody = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:column.traitCollection].pointSize;
    UIContentSizeCategory largest = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    sheet.traitOverrides.preferredContentSizeCategory = largest;
    [sheet updateTraitsIfNeeded];
    [sheet layoutIfNeeded];
    HARNESS_CHECK([column.traitCollection.preferredContentSizeCategory isEqual:largest]);
    CGFloat body = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:column.traitCollection].pointSize;
#if TARGET_OS_MACCATALYST
    // Some Catalyst runtimes report AX5 but return the desktop font at every size.
    // Only on those hosts, lay out the real labels with the phone's AX5 metrics.
    if (body == ordinaryBody) {
        body = 53;
        for (UIView *view in column.arrangedSubviews) {
            if ([view isKindOfClass:UILabel.class]) {
                UILabel *label = (id)view;
                // The brand title caps at 1.6×. The version uses Subheadline.
                label.font = [label.font fontWithSize:view == column.arrangedSubviews.firstObject ? 28 * 1.6 : 49];
            } else if ([view isKindOfClass:UIStackView.class]) {
                for (UILabel *label in ((UIStackView *)view).arrangedSubviews) {
                    if (![label isKindOfClass:UILabel.class]) continue;
                    label.font = [label.font fontWithSize:(label.accessibilityTraits & UIAccessibilityTraitHeader) ? 60 : body];
                }
            }
        }
        [sheet layoutIfNeeded];
        puts("Catalyst fixed typography: checked iOS AX5 layout with 53pt body text");
    }
#endif
    HARNESS_CHECK(body > ordinaryBody && column.bounds.size.height > ordinaryHeight);
    return body;
}

static UIButton *checkWhatsNewLayout(UIView *sheet, CGFloat narrowRTLWidth) {
    if (narrowRTLWidth) {
        sheet.traitOverrides.layoutDirection = UITraitEnvironmentLayoutDirectionRightToLeft;
        sheet.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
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
    UIStackView *column = nil;
    for (UIView *view in scroll.subviews) if ([view isKindOfClass:UIStackView.class]) column = (id)view;
    CGFloat largestBody = 0;
    if (narrowRTLWidth) {
        HARNESS_CHECK(column && fabs(scroll.bounds.size.width - narrowRTLWidth) <= 1 && rtl &&
                      [column.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryLarge]);
        largestBody = checkLargestNoteSize(sheet, column);
    }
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
        HARNESS_CHECK(words.adjustsFontForContentSizeCategory && dot.adjustsFontForContentSizeCategory);
        if (UIContentSizeCategoryIsAccessibilityCategory(scroll.traitCollection.preferredContentSizeCategory))
            HARNESS_CHECK(words.font.pointSize > 17 && dot.font.pointSize > 17);
        if (narrowRTLWidth) {
            HARNESS_CHECK([words.traitCollection.preferredContentSizeCategory isEqual:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge]);
            HARNESS_CHECK([dot.traitCollection.preferredContentSizeCategory isEqual:words.traitCollection.preferredContentSizeCategory]);
            if (fabs(words.font.pointSize - largestBody) > .5 || fabs(dot.font.pointSize - largestBody) > .5)
                HARNESS_FAIL(@"AX5 Body expected %.1f pt, got text %.1f and bullet %.1f", largestBody,
                             words.font.pointSize, dot.font.pointSize);
        }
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
