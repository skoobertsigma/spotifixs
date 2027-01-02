@interface _TtC16Home_CarouselKit29TouchCancellingCollectionView : UICollectionView @end
@implementation _TtC16Home_CarouselKit29TouchCancellingCollectionView @end
@interface _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton : UIButton @end
@implementation _TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton @end
@interface FixtureHome_EvoPageImpl13HomeStructure : UIView @end
@implementation FixtureHome_EvoPageImpl13HomeStructure @end

@interface FixtureTopCard : NSObject <UICollectionViewDataSource>
@end
@implementation FixtureTopCard
- (NSInteger)collectionView:(UICollectionView *)list numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)list cellForItemAtIndexPath:(NSIndexPath *)path {
    return [list dequeueReusableCellWithReuseIdentifier:@"card" forIndexPath:path];
}
@end

static SGModRow *settingsRow(NSString *name) {
#include "shelves.inc"
    if (!name) return from;
    for (SGModRow *row in rows) if ([row.title isEqual:name]) return row;
    return nil;
}

static NSIndexPath *slot(NSInteger section) {
    return [NSIndexPath indexPathForItem:0 inSection:section];
}

static UIView *headingButton(UICollectionView *list, NSInteger section) {
    return SGFirstView([list cellForItemAtIndexPath:slot(section)], ^BOOL(UIView *v) {
        return SGClassNamed(v.class, @"NoIntrinsicContentSizeButton");
    });
}

static UIAction *restoreChoice(UICollectionView *list, NSString *name) {
    for (UIMenuElement *item in SGRHomeOptionsMenu(list).children) {
        if (![item isKindOfClass:UIMenu.class] || ![item.title isEqual:@"Restore shelf"]) continue;
        for (UIAction *choice in ((UIMenu *)item).children) if ([choice.title isEqual:name]) return choice;
    }
    return nil;
}

static UIContextMenuConfiguration *menuAt(UIView *button, CGPoint point) {
    for (id interaction in button.interactions) {
        if (![interaction isKindOfClass:UIContextMenuInteraction.class]) continue;
        UIContextMenuInteraction *menu = interaction;
        UIContextMenuConfiguration *config = [menu.delegate contextMenuInteraction:menu configurationForMenuAtLocation:point];
        if (config) return config;
    }
    return nil;
}

static UIAccessibilityCustomAction *choice(UIView *button, NSString *name) {
    [button layoutIfNeeded];
    for (UIAccessibilityCustomAction *action in button.accessibilityCustomActions) if ([action.name isEqual:name]) return action;
    return nil;
}

static void perform(UIView *button, NSString *name) {
    UIAccessibilityCustomAction *action = choice(button, name);
    if (!action || !action.actionHandler(action)) HARNESS_FAIL(@"%@ unavailable on %@: %@, hidden %@", name,
        ((UILabel *)[button viewWithTag:2]).text, [button.accessibilityCustomActions valueForKey:@"name"], SGRHomeHiddenShelves());
}

static void checkShortcuts(_TtC19Home_FunkisPageImpl20FunkisViewController *home, UIControl *music, UIControl *following) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    BOOL top = SGRHomeLook() && SGEnabled(SGRKeyHomeTopPicks);
    BOOL aside = top && !SGHidden(SGRKeyHomeTopPicksHeading);
    NSString *use = @"Use for Top Picks", *reset = @"Reset to First shelf", *hide = @"Hide shelf", *restore = @"Restore hidden shelves";
    NSString *group = @"More like …";
    [prefs removeObjectForKey:SGRKeyHomeTopPicksFrom];
    [prefs removeObjectForKey:SGRHomeShelfHideKey(@"First")];
    [prefs removeObjectForKey:SGRHomeShelfHideKey(group)];
    SGPrefsChanged();
    selectChip(following, NO);
    feed = @[@[@"shortcuts"], @[@"shelf", @[@"", @"First"]], @[@"shelf", @[@"More like", @"Artist"]]];
    UICollectionViewLayout *layout = [[UICollectionViewCompositionalLayout alloc]
        initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> env) {
            NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1]
                heightDimension:[NSCollectionLayoutDimension estimatedDimension:84]];
            return [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup verticalGroupWithLayoutSize:size
                subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]]];
        }];
    UICollectionView *list = addFeed(home, layout);
    list.traitOverrides.displayScale = 2;
    list.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityLarge;
    list.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    [list registerClass:_TtC12Element_List18CollectionViewCell.class forCellWithReuseIdentifier:@"shelf"];
    __block BOOL opened = NO;
    FixtureTopCard *cards = [FixtureTopCard new];
    UICollectionViewDiffableDataSource *source = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:list
        cellProvider:^UICollectionViewCell *(UICollectionView *collection, NSIndexPath *path, id item) {
            UICollectionViewCell *cell = [collection dequeueReusableCellWithReuseIdentifier:@"shelf" forIndexPath:path];
            [cell.contentView.subviews.firstObject removeFromSuperview];
            UIView *element = [[FixtureHome_EvoPageImpl13HomeStructure alloc] initWithFrame:CGRectMake(0, 0, 320, 84)];
            [cell.contentView addSubview:element];
            Class cls = path.section ? _TtC16Home_CarouselKit29TouchCancellingCollectionView.class : UICollectionView.class;
            BOOL carousel = path.section == 1 && feed.count > 3;
            UICollectionViewLayout *inner = carousel ? [[UICollectionViewCompositionalLayout alloc]
                initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> env) {
                    NSCollectionLayoutSize *size = [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension absoluteDimension:100]
                        heightDimension:[NSCollectionLayoutDimension absoluteDimension:84]];
                    return [NSCollectionLayoutSection sectionWithGroup:[NSCollectionLayoutGroup horizontalGroupWithLayoutSize:size
                        subitems:@[[NSCollectionLayoutItem itemWithLayoutSize:size]]]];
                }] : [UICollectionViewFlowLayout new];
            UICollectionView *shelf = [[cls alloc] initWithFrame:element.bounds collectionViewLayout:inner];
            if (carousel) {
                [shelf registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"card"];
                shelf.dataSource = cards;
            }
            [element addSubview:shelf];
            if (!path.section) return cell;
            UIView *heading = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 64)];
            heading.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
            heading.accessibilityIdentifier = @"Components.UI.SectionHeadingHome";
            [shelf addSubview:heading];
            UIButton *button = [[_TtCOOOE11Home_ECMKitO19LegacyUI_ECMCoreKit10Components18SectionHeadingHome2UI7Private28NoIntrinsicContentSizeButton alloc] initWithFrame:heading.bounds];
            [heading addSubview:button];
            for (NSInteger i = 0; i < 2; i++) {
                UILabel *line = [[UILabel alloc] initWithFrame:CGRectMake(50, i ? 20 : 0, 270, i ? 36 : 18)];
                line.accessibilityIdentifier = @"Encore.Label-internal";
                line.font = [UIFont systemFontOfSize:i ? 22 : 12];
                line.text = feed[path.section][1][i];
                line.tag = i + 1;
                [button addSubview:line];
            }
            if (path.section == 2) {
                UIButton *info = [[UIButton alloc] initWithFrame:CGRectMake(0, 20, 44, 44)];
                info.accessibilityIdentifier = @"Encore.Button.Tertiary";
                [heading addSubview:info];
                UIControl *all = [[UIControl alloc] initWithFrame:info.frame];
                all.accessibilityIdentifier = @"Components.UI.NavigationButtonHome";
                all.accessibilityLabel = @"Show all";
                [all addAction:[UIAction actionWithHandler:^(UIAction *a) { opened = YES; }] forControlEvents:UIControlEventPrimaryActionTriggered];
                [heading addSubview:all];
            }
            return cell;
        }];
    void (^apply)(NSInteger) = ^(NSInteger start) {
        NSDiffableDataSourceSnapshot *snapshot = [NSDiffableDataSourceSnapshot new];
        for (NSInteger i = 0; i < (NSInteger)feed.count; i++) {
            [snapshot appendSectionsWithIdentifiers:@[@(start+i)]];
            [snapshot appendItemsWithIdentifiers:@[@(start+i)]];
        }
        __block BOOL applied = NO;
        [source applySnapshot:snapshot animatingDifferences:NO completion:^{ applied = YES; }];
        waitFor(@"shelf snapshot", ^BOOL{ [list layoutIfNeeded]; return applied && headingButton(list, 2) != nil; });
    };
    void (^expectTop)(NSInteger, NSString *) = ^(NSInteger section, NSString *event) {
        if (waitUntil(^BOOL{
            [list layoutIfNeeded];
            for (NSInteger i = 1; i <= 2; i++) {
                UIView *button = headingButton(list, i);
                if (!button || SGRHomeInTopPicks(button) != (i == section)) return NO;
                if (SGRHomeSectionCollapsed([list cellForItemAtIndexPath:slot(i)]) ||
                    [layout layoutAttributesForItemAtIndexPath:slot(i)].size.height <= 0) return NO;
                if ((button.superview.alpha == 0) != (aside && i == section)) return NO;
            }
            if (section && !SGHidden(SGRKeyHomeHideShortcuts)) {
                CGRect grid = [layout layoutAttributesForItemAtIndexPath:slot(0)].frame;
                CGRect large = [layout layoutAttributesForItemAtIndexPath:slot(section)].frame;
                if (CGRectGetMaxY(large) > CGRectGetMinY(grid)) return NO;
            }
            return YES;
        })) return;
        NSMutableString *details = [NSMutableString stringWithFormat:@"pin %@, offset %.1f, grid %.1f",
            SGRHomeTopPicksFrom(), list.contentOffset.y, [layout layoutAttributesForItemAtIndexPath:slot(0)].frame.origin.y];
        for (NSInteger i = 1; i <= 2; i++) {
            UIView *button = headingButton(list, i);
            CGRect frame = [layout layoutAttributesForItemAtIndexPath:slot(i)].frame;
            [details appendFormat:@", %ld: y %.1f h %.1f button %d top %d collapsed %d alpha %.1f",
                (long)i, frame.origin.y, frame.size.height, button != nil, SGRHomeInTopPicks(button),
                SGRHomeSectionCollapsed([list cellForItemAtIndexPath:slot(i)]), button.superview.alpha];
        }
        HARNESS_FAIL(@"live Top Picks at %ld after %@ (%@)", (long)section, event, details);
    };
    apply(0);
    [home viewDidLayoutSubviews];
    expectTop(top ? 1 : 0, @"initial snapshot");
    HARNESS_CHECK(([layout layoutAttributesForItemAtIndexPath:slot(0)].size.height == 0) == SGHidden(SGRKeyHomeHideShortcuts));
    UIView *button = headingButton(list, 2);
    CGPoint titlePoint = CGPointMake(180, 32);
    if (!SGRHomeLook()) {
        HARNESS_CHECK(!menuAt(button, titlePoint) && !choice(button, use) && !choice(button, reset));
        return;
    }
    UIView *info = SGFirstView(button.superview, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqual:@"Encore.Button.Tertiary"]; });
    HARNESS_CHECK(info && !menuAt(button, [info convertPoint:CGPointMake(22, 22) toView:button]));
    UIContextMenuConfiguration *config = menuAt(button, titlePoint);
    HARNESS_CHECK(config);
    UIContextMenuActionProvider provider = [config valueForKey:@"actionProvider"];
    NSArray *titles = [provider(@[]).children valueForKey:@"title"];
    HARNESS_CHECK(([titles isEqual:top ? @[use, hide] : @[hide]]));
    HARNESS_CHECK([[button.accessibilityCustomActions valueForKey:@"name"] isEqual:[@[@"Show all"] arrayByAddingObjectsFromArray:titles]]);
    perform(button, @"Show all");
    HARNESS_CHECK(opened);
    UIAccessibilityCustomAction *stale = choice(button, hide);
    CGPoint offset = list.contentOffset;
    list.contentOffset = CGPointMake(0, CGRectGetMaxY([layout layoutAttributesForItemAtIndexPath:slot(2)].frame));
    HARNESS_CHECK(!stale.actionHandler(stale));
    list.contentOffset = offset;
    UILabel *over = (id)[button viewWithTag:1];
    over.text = @"For fans of";
    HARNESS_CHECK(!stale.actionHandler(stale) && !provider(@[]));
    over.hidden = YES;
    HARNESS_CHECK([SGRHomeShelfIdentity(button.superview.superview) isEqual:@"Artist"]);
    over.hidden = NO;
    over.text = @"More like";
    button.superview.accessibilityElementsHidden = YES;
    HARNESS_CHECK(!menuAt(button, titlePoint) && !stale.actionHandler(stale));
    button.superview.accessibilityElementsHidden = NO;
    button.superview.alpha = 0;
    HARNESS_CHECK(!SGRHomeShelfIdentity(button.superview.superview) && !stale.actionHandler(stale));
    button.superview.alpha = 1;
    button.superview.hidden = YES;
    HARNESS_CHECK(!stale.actionHandler(stale));
    button.superview.hidden = NO;
    [button setNeedsLayout];
    selectChip(music, YES);
    selectChip(following, YES);
    [home viewDidLayoutSubviews];
    HARNESS_CHECK(!menuAt(button, titlePoint) && !stale.actionHandler(stale));
    selectChip(following, NO);
    [home viewDidLayoutSubviews];
    if (top) {
        perform(button, use);
        expectTop(2, @"pinning from the heading");
        HARNESS_CHECK([settingsRow(nil).value() isEqual:group] && [[prefs stringForKey:SGRKeyHomeTopPicksFrom] isEqual:group]);
        HARNESS_CHECK([settingsRow(nil).menu containsObject:group] && [prefs dictionaryForKey:SGRKeyHomeShelvesSeen][group]);
        if (aside) HARNESS_CHECK(!menuAt(headingButton(list, 2), titlePoint));
        else HARNESS_CHECK(!choice(headingButton(list, 2), use) && choice(headingButton(list, 2), reset));
        perform(headingButton(list, 1), reset);
        expectTop(1, @"resetting from the heading");
        HARNESS_CHECK([settingsRow(nil).value() isEqual:@"First shelf"] && ![prefs objectForKey:SGRKeyHomeTopPicksFrom]);
        perform(headingButton(list, 2), use);
        expectTop(2, @"pinning again");
        // The Focus menu and Settings share one source. Hidden pins must never be
        // active, and restoring an old selection must not undo a newer choice.
        SGRHomeSetShelfHidden(list, group, YES);
        HARNESS_CHECK(SGRHomeShelfHidden(group) && !SGRHomeTopPicksFrom());
        HARNESS_CHECK([[prefs stringForKey:SGRKeyHomeTopPicksFrom] isEqual:group]);
        HARNESS_CHECK([settingsRow(nil).value() isEqual:@"First shelf"]);
        waitFor(@"hidden pin falls back to the first visible shelf", ^BOOL{
            [list layoutIfNeeded];
            return [layout layoutAttributesForItemAtIndexPath:slot(2)].size.height == 0 &&
                SGRHomeInTopPicks(headingButton(list, 1));
        });
        UIAction *bringBack = restoreChoice(list, group);
        HARNESS_CHECK(bringBack.image && [bringBack.subtitle isEqual:@"Keep at the top"]);
        [bringBack performWithSender:list target:nil];
        HARNESS_CHECK([SGRHomeTopPicksFrom() isEqual:group]);
        expectTop(2, @"restoring from the menu");
        settingsRow(group).storeSwitch(NO);
        HARNESS_CHECK(!SGRHomeTopPicksFrom());
        settingsRow(restore).action();
        HARNESS_CHECK([SGRHomeTopPicksFrom() isEqual:group]);
        expectTop(2, @"restoring from Settings");
        SGRHomeSetShelfHidden(list, group, YES);
        SGRHomePinShelf(list, @"First");
        bringBack = restoreChoice(list, group);
        HARNESS_CHECK(bringBack && !bringBack.image && !bringBack.subtitle);
        [bringBack performWithSender:list target:nil];
        HARNESS_CHECK([SGRHomeTopPicksFrom() isEqual:@"First"]);
        expectTop(1, @"restoring with a newer pin");
        SGRHomePinShelf(list, group);
        SGRHomeSetShelfHidden(list, group, YES);
        SGRHomePinShelf(list, nil);
        settingsRow(group).storeSwitch(YES);
        HARNESS_CHECK(!SGRHomeTopPicksFrom());
        expectTop(1, @"restoring after a reset");
        settingsRow(group).storeSwitch(NO);
        SGModRow *picker = settingsRow(nil);
        picker.chosen([picker.menu indexOfObject:group]);
        HARNESS_CHECK([SGRHomeTopPicksFrom() isEqual:group] && !SGRHomeShelfHidden(group));
        expectTop(2, @"choosing a hidden shelf");
        feed = @[@[@"shortcuts"], @[@"shelf", @[@"", @"First"]], @[@"shelf", @[@"", @"Today"]]];
        apply(10);
        expectTop(0, @"loading a feed without the pin");
        HARNESS_CHECK(!stale.actionHandler(stale));
        perform(headingButton(list, 2), reset);
        expectTop(1, @"resetting the missing pin");
    }
    if (!aside) {
        perform(headingButton(list, 2), hide);
        waitFor(@"live hide", ^BOOL{ [list layoutIfNeeded]; return [layout layoutAttributesForItemAtIndexPath:slot(2)].size.height == 0; });
        NSString *name = top ? @"Today" : group;
        SGModRow *row = settingsRow(name);
        HARNESS_CHECK(row.inverted && [prefs boolForKey:row.key]);
        perform(headingButton(list, 1), restore);
        expectTop(top ? 1 : 0, @"restoring from the heading");
        HARNESS_CHECK(![prefs boolForKey:row.key]);
        perform(headingButton(list, 2), hide);
        perform(headingButton(list, 1), hide);
        waitFor(@"last shelf hidden", ^BOOL{
            [list layoutIfNeeded];
            return [layout layoutAttributesForItemAtIndexPath:slot(1)].size.height == 0 &&
                [layout layoutAttributesForItemAtIndexPath:slot(2)].size.height == 0;
        });
        SGModRow *bulk = settingsRow(restore);
        HARNESS_CHECK(bulk.visible());
        bulk.action();
        expectTop(top ? 1 : 0, @"restoring all shelves");
        HARNESS_CHECK(!bulk.visible() && ![prefs boolForKey:row.key]);
        settingsRow(@"First").storeSwitch(NO);
        waitFor(@"Settings hide", ^BOOL{ [list layoutIfNeeded]; return [layout layoutAttributesForItemAtIndexPath:slot(1)].size.height == 0; });
        settingsRow(@"First").storeSwitch(YES);
        waitFor(@"Settings restore", ^BOOL{
            [list layoutIfNeeded];
            return [layout layoutAttributesForItemAtIndexPath:slot(1)].size.height > 0 && choice(headingButton(list, 1), hide) != nil;
        });
        expectTop(top ? 1 : 0, @"showing First in Settings");
    }
    if (aside && !SGHidden(SGRKeyHomeHideShortcuts)) {
        NSMutableArray *longFeed = [feed mutableCopy];
        for (NSInteger i = 3; i < 24; i++)
            [longFeed addObject:@[@"shelf", @[@"", [NSString stringWithFormat:@"Shelf %ld", (long)i]]]];
        feed = longFeed;
        __block NSDictionary *firstHistory;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        id observer = [center addObserverForName:NSUserDefaultsDidChangeNotification object:prefs queue:nil usingBlock:^(NSNotification *note) {
            if (!NSThread.isMainThread || firstHistory) return;
            NSDictionary *history = [prefs dictionaryForKey:SGRKeyHomeShelvesSeen];
            if (history[@"Shelf 22"] || history[@"Shelf 23"]) firstHistory = history;
        }];
        apply(20);
        expectTop(1, @"loading the long feed");
        [center removeObserver:observer];
        HARNESS_CHECK(firstHistory[@"Shelf 22"] && firstHistory[@"Shelf 23"]);
        // Classic at 320pt uses the 200pt minimum card width. The artwork
        // ends one 6pt mat above that width, followed by a 58pt caption.
        // This fixture has no boundary header or top inset.
        const CGFloat topHeight = 200 - 6 + 58;
        const CGFloat feedHeight = topHeight + 23 * 84;
        UICollectionView *carousel = (id)headingButton(list, 1).superview.superview;
        HARNESS_CHECK([carousel isKindOfClass:UICollectionView.class]);
        CGSize card = [carousel.collectionViewLayout layoutAttributesForItemAtIndexPath:slot(0)].size;
        HARNESS_CHECK(CGSizeEqualToSize(card, CGSizeMake(200, topHeight)));
        HARNESS_CHECK([layout layoutAttributesForItemAtIndexPath:slot(1)].size.height == topHeight);
        // Cross the shelf boundary and leave its final 12pt visible before returning.
        for (NSNumber *offset in @[@720, @256, @(topHeight - 12), @0]) {
            list.contentOffset = CGPointMake(0, offset.doubleValue);
            if (offset.integerValue == 720) [layout invalidateLayout];
            [list layoutIfNeeded];
            HARNESS_CHECK(list.contentOffset.y == offset.doubleValue);
            HARNESS_CHECK(list.contentSize.height == feedHeight);
            HARNESS_CHECK([layout layoutAttributesForItemAtIndexPath:slot(1)].size.height == topHeight);
        }
        expectTop(1, @"scrolling back to the top");
        CGPoint beforePin = list.contentOffset;
        perform(headingButton(list, 2), use);
        expectTop(2, @"pinning in the long feed");
        // A prefetched cell can still have a heading after UIKit scrolls past it.
        // Both shelves must actually be on screen after the old card shrinks.
        if (!waitUntil(^BOOL{
            [list layoutIfNeeded];
            NSArray *visible = list.indexPathsForVisibleItems;
            return CGPointEqualToPoint(list.contentOffset, beforePin) &&
                [layout layoutAttributesForItemAtIndexPath:slot(1)].size.height == 84 &&
                list.contentSize.height == 24 * 84 &&
                [visible containsObject:slot(1)] && [visible containsObject:slot(2)];
        })) {
            HARNESS_FAIL(@"long-feed pin offset %@ -> %@, inset %.1f, content %.1f, grid %@, First %@, Today %@, last %@, visible %@",
                NSStringFromCGPoint(beforePin), NSStringFromCGPoint(list.contentOffset), list.adjustedContentInset.top,
                list.contentSize.height, NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(0)].frame),
                NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(1)].frame),
                NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(2)].frame),
                NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(23)].frame),
                [[list.indexPathsForVisibleItems valueForKey:@"section"] componentsJoinedByString:@","]);
        }
        [list scrollToItemAtIndexPath:slot(13) atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
        // A prefetched heading can offer Reset before the scroll commits. Check
        // that both shelves used by the next actions are in the live viewport.
        __block BOOL scrollReturned = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ scrollReturned = YES; });
        waitFor(@"offscreen first shelf", ^BOOL{
            [list layoutIfNeeded];
            if (!scrollReturned || !SGRHomeArtworkSlots(list, NULL, NULL, NULL)) return NO;
            NSArray *visible = list.indexPathsForVisibleItems;
            return ![visible containsObject:slot(1)] && ![visible containsObject:slot(2)] &&
                [visible containsObject:slot(13)] && [visible containsObject:slot(14)] &&
                choice(headingButton(list, 13), reset) != nil;
        });
        void (^expectOffscreen)(NSInteger, BOOL, NSString *) = ^(NSInteger first, BOOL hidden, NSString *event) {
            if (waitUntil(^BOOL{
                [list layoutIfNeeded];
                CGRect grid = [layout layoutAttributesForItemAtIndexPath:slot(0)].frame;
                CGRect topFrame = [layout layoutAttributesForItemAtIndexPath:slot(first)].frame;
                CGRect unrelated = [layout layoutAttributesForItemAtIndexPath:slot(14)].frame;
                if (topFrame.size.height <= 0 || CGRectGetMaxY(topFrame) > CGRectGetMinY(grid) ||
                    (unrelated.size.height == 0) != hidden) return NO;
                NSArray *paths = list.indexPathsForVisibleItems;
                if (![paths containsObject:slot(13)] || [paths containsObject:slot(first)]) return NO;
                // Catalyst can retain the shortcuts cell in the visible set after
                // moving the grid. It has no heading. Check both the layout and
                // the actual cell, so an overlapping grid still fails this test.
                if (CGRectIntersectsRect(grid, list.bounds) || CGRectIntersectsRect(topFrame, list.bounds)) return NO;
                UICollectionViewCell *shortcuts = [list cellForItemAtIndexPath:slot(0)];
                if (shortcuts.window && CGRectIntersectsRect([shortcuts convertRect:shortcuts.bounds toView:list], list.bounds)) return NO;
                UICollectionViewCell *anchor = [list cellForItemAtIndexPath:slot(13)];
                if (!anchor.window || !CGRectIntersectsRect([anchor convertRect:anchor.bounds toView:list], list.bounds)) return NO;
                for (NSIndexPath *path in paths) {
                    if (path.section == 0) continue;
                    UIView *visible = headingButton(list, path.section);
                    if (!visible || SGRHomeInTopPicks(visible) || visible.superview.alpha != 1 ||
                        [layout layoutAttributesForItemAtIndexPath:path].size.height != 84) return NO;
                }
                return YES;
            })) return;
            NSMutableString *details = [NSMutableString stringWithFormat:@"offset %.1f, grid %@, top %@, shelf 14 %@",
                list.contentOffset.y, NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(0)].frame),
                NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(first)].frame),
                NSStringFromCGRect([layout layoutAttributesForItemAtIndexPath:slot(14)].frame)];
            for (NSIndexPath *path in list.indexPathsForVisibleItems) {
                UIView *heading = headingButton(list, path.section);
                UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
                [details appendFormat:@", %ld: frame %@ h %.1f heading %d top %d alpha %.1f", (long)path.section,
                    NSStringFromCGRect([cell convertRect:cell.bounds toView:list]),
                    [layout layoutAttributesForItemAtIndexPath:path].size.height, heading != nil,
                    SGRHomeInTopPicks(heading), heading.superview.alpha];
            }
            HARNESS_FAIL(@"%@: %@", event, details);
        };
        perform(headingButton(list, 13), reset);
        expectOffscreen(1, NO, @"reset from deep in the feed");
        perform(headingButton(list, 14), hide);
        expectOffscreen(1, YES, @"unrelated hide preserves offscreen first shelf");
        perform(headingButton(list, 13), restore);
        expectOffscreen(1, NO, @"unrelated restore preserves offscreen first shelf");
        settingsRow(@"First").storeSwitch(NO);
        expectOffscreen(2, NO, @"first eligible shelf advances when hidden");
        settingsRow(@"First").storeSwitch(YES);
        expectOffscreen(1, NO, @"restored first shelf wins without scrolling");
        puts("PASS offscreen first shelf after reset, hide and restore");
    }
    puts("PASS shelf shortcuts");
}
