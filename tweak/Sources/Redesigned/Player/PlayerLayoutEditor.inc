// The visible preview and the regular settings rows use the same actions.
// Keep titles, choice order and persisted sides in sync for RTL languages.
static NSString *layoutTitle(SGRLayoutItem item) {
    switch (item) {
        case SGRLayoutAdd: return SGL(@"settings.player.title_add_side.title", @"Add button position");
        case SGRLayoutMore: return SGL(@"settings.player.title_more_side.title", @"More button position");
        case SGRLayoutShuffle: return SGL(@"settings.player.layout.shuffle", @"Shuffle position");
        case SGRLayoutRepeat: return SGL(@"settings.player.layout.repeat", @"Repeat position");
        default: return nil;
    }
}

static NSString *layoutKey(SGRLayoutItem item) {
    switch (item) {
        case SGRLayoutAdd: return SGRKeyPlayerTitleAddSide;
        case SGRLayoutMore: return SGRKeyPlayerTitleMoreSide;
        case SGRLayoutShuffle: return SGRKeyPlayerHideShuffle;
        case SGRLayoutRepeat: return SGRKeyPlayerHideRepeat;
        default: return nil;
    }
}

static NSArray<NSString *> *layoutChoices(SGRLayoutItem item) {
    NSString *left = SGL(@"settings.lyrics.pip.left", @"Left"), *right = SGL(@"settings.lyrics.pip.right", @"Right");
    BOOL rtl = [UIView userInterfaceLayoutDirectionForSemanticContentAttribute:UISemanticContentAttributeUnspecified]
        == UIUserInterfaceLayoutDirectionRightToLeft;
    NSArray *sides = rtl ? @[right, left] : @[left, right];
    if (item == SGRLayoutShuffle || item == SGRLayoutRepeat)
        return [sides arrayByAddingObject:SGL(@"settings.player.elements.hidden", @"Hidden")];
    return sides;
}

static SGRLayoutPosition layoutPosition(SGRLayoutItem item) {
    if (item == SGRLayoutShuffle || item == SGRLayoutRepeat)
        return SGRLayoutOptionPosition(item, SGHidden(SGRKeyPlayerSwapOptions), SGHidden(layoutKey(item)));
    if (!SGHidden(SGRKeyPlayerCenterTitle)) return SGRLayoutTrailing;
    NSInteger stored = SGInt(layoutKey(item), item == SGRLayoutAdd ? 0 : 1);
    return stored == 0 ? SGRLayoutLeading : SGRLayoutTrailing;
}

static void layoutRefresh(SGRPlayerPage *page) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerLayoutDidChange object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerTitleMenuDidUpdateNotification object:nil];
    SGRPlayerLookChanged();
    [page.preview reloadLook];
    [page.tableView reloadData];
    SGRPlayHaptic(SGRHapticSelection);
}

static void layoutSet(SGRPlayerPage *page, SGRLayoutItem item, SGRLayoutPosition position) {
    if (!page || item == SGRLayoutNone) return;
    if (item == SGRLayoutShuffle || item == SGRLayoutRepeat) {
        SGSetEnabled(layoutKey(item), position == SGRLayoutHidden);
        if (position != SGRLayoutHidden) SGSetEnabled(SGRKeyPlayerSwapOptions, SGRLayoutSwapFor(item, position));
    } else {
        SGSetInt(layoutKey(item), position);
        SGSetEnabled(SGRKeyPlayerCenterTitle, YES);
    }
    layoutRefresh(page);
}

static SGModRow *layoutRow(SGRLayoutItem item, SGRPlayerPage *(^host)(void)) {
    NSArray<NSString *> *choices = layoutChoices(item);
    SGModRow *row = SGMenuRow(layoutTitle(item), choices, ^NSString *{
        return choices[layoutPosition(item)];
    }, ^(NSInteger index) {
        layoutSet(host(), item, (SGRLayoutPosition)index);
    });
    SGWithNew(row, [@"160.layout." stringByAppendingString:layoutKey(item)]);
    return SGSearchIdentified(row, layoutKey(item));
}

static void layoutPick(SGRPlayerPage *page, SGRLayoutItem item, UIView *source) {
    if (!page.viewIfLoaded.window || page.presentedViewController || !source.window) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:layoutTitle(item) message:nil
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak SGRPlayerPage *owner = page;
    [layoutChoices(item) enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
        [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            layoutSet(owner, item, (SGRLayoutPosition)index);
        }]];
    }];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = source;
    sheet.popoverPresentationController.sourceRect = source.bounds;
    SGPresentDark(sheet);
    [page presentViewController:sheet animated:YES completion:nil];
}

static SGModRow *layoutResetRow(SGRPlayerPage *(^host)(void)) {
    NSString *title = SGL(@"settings.player.layout.reset", @"Reset player layout");
    SGModRow *row = SGActionRow(title, nil, ^{
        SGRPlayerPage *page = host();
        if (!page.viewIfLoaded.window || page.presentedViewController) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:SGL(@"settings.player.layout.confirm", @"Restore the source line, title alignment, button positions and Shuffle and Repeat visibility?")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.reset", @"Reset") style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *action) {
                for (NSString *key in @[SGRKeyPlayerHideContext, SGRKeyPlayerCenterTitle, SGRKeyPlayerTitleAddSide,
                                         SGRKeyPlayerTitleMoreSide, SGRKeyPlayerHideShuffle, SGRKeyPlayerHideRepeat, SGRKeyPlayerSwapOptions])
                    [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
                SGPrefsChanged();
                layoutRefresh(host());
            }]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        SGPresentDark(alert);
        [page presentViewController:alert animated:YES completion:nil];
    });
    return SGWithSymbol(row, @"arrow.counterclockwise");
}
