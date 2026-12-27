#import "SGRTheme.h"
#import "Core/SGLocalize.h"
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Navbar/BarTint.h"

static NSString *presetTitle(NSDictionary *preset) {
    if (preset[@"name"]) return preset[@"name"];
    if ([preset[@"id"] isEqual:SGRThemeLight]) return SGL(@"settings.theme.light", @"Light");
    if ([preset[@"id"] isEqual:SGRThemeArtwork]) return SGL(@"settings.theme.artwork", @"Artwork tint");
    return SGL(@"settings.theme.dark", @"Default dark");
}

static NSArray *roleTitles(void) {
    return @[SGL(@"settings.theme.canvas", @"Background"), SGL(@"settings.theme.card", @"Card"),
        SGL(@"settings.theme.primary", @"Primary text"), SGL(@"settings.theme.secondary", @"Secondary text"),
        SGL(@"settings.appearance.accent.header", @"Accent"), SGL(@"settings.appearance.glass_tint.title", @"Glass tint")];
}

static NSArray *pageTitles(void) {
    return @[SGL(@"settings.theme.base", @"All pages"), SGL(@"settings.home.title", @"Home"),
        SGL(@"settings.library.title", @"Library"), SGL(@"settings.theme.detail", @"Detail pages"),
        SGL(@"settings.player.title", @"Player")];
}

typedef NS_ENUM(NSInteger, ThemeSection) { Presets, Manage, Colors, Reset, SectionCount };

@interface SGRThemeSettings : SGPage
@end

@implementation SGRThemeSettings {
    NSArray<NSDictionary *> *_presets;
    NSDictionary *_active;
    NSInteger _pageIndex;
    SGRThemePalette *_preview;
    UIView *_banner, *_card;
    UILabel *_name, *_saved;
    CGFloat _textWidth, _titleHeight, _savedHeight;
    UIContentSizeCategory _sizeCategory;
    UIButton *_scope;
    UIImageView *_symbol;
}

- (NSString *)pageKey { return _pageIndex ? SGRThemePages[_pageIndex - 1] : nil; }

- (void)viewDidLoad {
    [super viewDidLoad];
    _banner = [UIView new];
    _card = [UIView new];
    _card.layer.cornerRadius = 16;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _name = [UILabel new];
    _name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    _name.adjustsFontForContentSizeCategory = YES;
    _name.numberOfLines = 2;
    if (SGCurrentVisualMode()) {
        _saved = [UILabel new];
        _saved.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
        _saved.adjustsFontForContentSizeCategory = YES;
        _saved.numberOfLines = 2;
        _saved.text = SGL(@"settings.theme.saved_preview", @"Preview for Normal mode");
        [_card addSubview:_saved];
    }
    _scope = [UIButton buttonWithType:UIButtonTypeSystem];
    _scope.showsMenuAsPrimaryAction = YES;
    _scope.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    _scope.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    _scope.titleLabel.adjustsFontForContentSizeCategory = YES;
    _symbol = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.note"]];
    _symbol.contentMode = UIViewContentModeCenter;
    _symbol.layer.cornerRadius = 12;
    [_card addSubview:_symbol];
    [_card addSubview:_name];
    [_card addSubview:_scope];
    [_banner addSubview:_card];
    [self.tableView addSubview:_banner];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGRThemeStored object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGPageThemeDidChange object:nil];
    [self refresh:nil];
}

- (void)refresh:(NSNotification *)note {
    NSDictionary *document = SGRThemeDocument();
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in SGRThemeTemplates) [items addObject:SGRThemePreset(key)];
    [items addObjectsFromArray:document[@"custom"]];
    _presets = items;
    if (![_active[@"id"] isEqual:document[@"active"]]) _pageIndex = 0;
    _active = SGRThemePreset(document[@"active"]);
    _preview = SGRThemePreview(self.pageKey);
    _banner.backgroundColor = _preview.canvas;
    _card.backgroundColor = _preview.card;
    _symbol.backgroundColor = _preview.glass;
    _symbol.tintColor = _preview.accent;
    _name.textColor = _preview.primary;
    NSString *title = presetTitle(_active);
    if (![_name.text isEqual:title]) {
        _name.text = title;
        _textWidth = 0;
    }
    _saved.textColor = _preview.secondary;
    _scope.tintColor = _preview.secondary;
    [_scope setTitle:pageTitles()[_pageIndex] forState:UIControlStateNormal];
    _scope.enabled = _active[@"name"] != nil;
    [_scope setImage:_scope.enabled ? [UIImage systemImageNamed:@"chevron.down"] : nil forState:UIControlStateNormal];
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weak = self;
    for (NSString *title in pageTitles()) {
        NSInteger index = actions.count;
        UIAction *action = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *choice) {
            SGRThemeSettings *page = weak;
            if (!page) return;
            page->_pageIndex = index;
            [page refresh:nil];
        }];
        action.state = index == _pageIndex ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    _scope.menu = [UIMenu menuWithChildren:actions];
    [self.tableView reloadData];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UITableView *table = self.tableView;
    CGFloat cardWidth = table.layoutMarginsGuide.layoutFrame.size.width;
    BOOL rtl = table.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL plain = cardWidth < 256 || UIContentSizeCategoryIsAccessibilityCategory(table.traitCollection.preferredContentSizeCategory);
    CGFloat width = MAX(1, cardWidth - (plain ? 24 : 80)), x = plain || rtl ? 12 : 68;
    UIContentSizeCategory category = table.traitCollection.preferredContentSizeCategory;
    if (_textWidth != width || ![_sizeCategory isEqual:category]) {
        _textWidth = width;
        _sizeCategory = category;
        _titleHeight = ceil([_name sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
        _savedHeight = _saved ? ceil([_saved sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) + 3 : 0;
    }
    CGFloat title = _titleHeight, saved = _savedHeight;
    CGFloat scope = MAX(44, ceil(_scope.titleLabel.font.lineHeight));
    CGFloat height = saved + title + scope + 16;
    _card.frame = CGRectMake(table.layoutMargins.left, 8, cardWidth, height);
    _symbol.hidden = plain;
    _symbol.frame = CGRectMake(rtl ? cardWidth-56 : 12, (height - 44) / 2, 44, 44);
    _saved.textAlignment = _name.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _saved.frame = CGRectMake(x, 12, width, MAX(0, saved - 3));
    _name.frame = CGRectMake(x, 12 + saved, width, title);
    _scope.frame = CGRectMake(x, 12 + title + saved, width, scope);
    SGPositionPinnedPreview(table, _banner, height + 16);
    SGInsetForBars(table);
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return SectionCount; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case Presets: return _presets.count;
        case Manage: return _active[@"name"] ? 3 : 1;
        case Colors: return _active[@"name"] ? SGRThemeRoles.count : 0;
        case Reset: return _active[@"name"] ? 2 : 1;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    SGVisualMode mode = SGCurrentVisualMode();
    if (section == Presets && mode != SGModeNormal) {
        NSString *title = SGModeFilmStyle(mode) ? SGModeCinema(mode)->film : SGClassicModeTitles()[mode];
        return [NSString stringWithFormat:SGL(@"settings.theme.mode_active", @"%@ is active. Switch to Normal and restart Spotify to use your saved theme."), title];
    }
    if (section == Manage && _presets.count == SGRThemeLimit + SGRThemeTemplates.count)
        return SGL(@"settings.theme.limit", @"Delete a custom theme before creating another.");
    if (section == Colors && _active[@"name"])
        return SGL(@"settings.theme.hint", @"Choose a page in the preview. Swipe a color to inherit it. Colors adjust for contrast.");
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"theme");
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.userInteractionEnabled = YES;
    if (path.section == Presets) {
        NSDictionary *preset = _presets[path.row];
        SGFillCell(cell, presetTitle(preset), nil, nil, nil);
        if ([preset[@"id"] isEqual:_active[@"id"]]) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
            cell.tintColor = SGAccentMark();
        }
    } else if (path.section == Manage) {
        NSArray *titles = @[SGL(@"settings.theme.duplicate", @"Duplicate theme"), SGL(@"settings.theme.rename", @"Rename theme"),
            SGL(@"settings.theme.delete", @"Delete theme")];
        BOOL full = path.row == 0 && _presets.count == SGRThemeLimit + SGRThemeTemplates.count;
        cell.userInteractionEnabled = !full;
        SGFillCell(cell, titles[path.row], nil, full ? SGGrey() : path.row == 2 ? SGRed() : nil,
                   (@[@"plus.square.on.square", @"pencil", @"trash"])[path.row]);
    } else if (path.section == Colors) {
        NSString *role = SGRThemeRoles[path.row];
        NSInteger rgb = _preview.requested[role].integerValue;
        BOOL inherited = _pageIndex && !_active[@"pages"][self.pageKey][role];
        SGFillCell(cell, roleTitles()[path.row], inherited ? SGL(@"settings.theme.inherit", @"Inherit") :
            [NSString stringWithFormat:@"#%06lX", (long)rgb], nil, nil);
        cell.accessoryView = SGRBarTintSwatch(rgb);
    } else {
        NSString *reset = _pageIndex ? SGL(@"settings.theme.reset_page", @"Reset page colors") :
            SGL(@"settings.theme.reset_template", @"Restore original theme colors");
        SGFillCell(cell, path.row || !_active[@"name"] ? SGL(@"settings.theme.reset_dark", @"Return to default dark") : reset,
                   nil, nil, @"arrow.counterclockwise");
    }
    return cell;
}

- (void)manage:(NSInteger)row {
    NSString *identifier = _active[@"id"];
    BOOL deleting = row == 2;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:deleting ?
        SGL(@"settings.theme.confirm", @"Delete this theme?") : SGL(@"settings.theme.name", @"Theme name")
        message:deleting ? presetTitle(_active) : nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    if (deleting) {
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *action) { SGRThemeDelete(identifier); }]];
    } else {
        __weak UIAlertController *weakAlert = alert;
        UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *action) {
                NSString *name = weakAlert.textFields.firstObject.text;
                if (row) SGRThemeRename(identifier, name);
                else SGRThemeDuplicate(identifier, name);
            }];
        save.enabled = row != 0;
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            if (row) field.text = self->_active[@"name"];
            else field.placeholder = presetTitle(self->_active);
            [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
                save.enabled = SGRThemeValidName(weakAlert.textFields.firstObject.text);
            }] forControlEvents:UIControlEventEditingChanged];
        }];
        [alert addAction:save];
    }
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *identifier = _active[@"id"], *page = self.pageKey;
    if (path.section == Presets) SGRThemeSelect(_presets[path.row][@"id"]);
    else if (path.section == Manage) [self manage:path.row];
    else if (path.section == Colors) {
        NSString *role = SGRThemeRoles[path.row];
        SGPickColor(roleTitles()[path.row], _preview.requested[role].integerValue, ^(NSInteger rgb) {
            SGRThemeSetColor(identifier, page, role, @(rgb));
        });
    } else if (path.row || !_active[@"name"]) SGRThemeSelect(SGRThemeDark);
    else SGRThemeReset(identifier, page);
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if (path.section != Colors) return nil;
    NSString *identifier = _active[@"id"], *page = self.pageKey, *role = SGRThemeRoles[path.row];
    if (!(page ? _active[@"pages"][page] : _active[@"roles"])[role]) return nil;
    UIContextualAction *inherit = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal
        title:SGL(@"settings.theme.inherit", @"Inherit") handler:^(UIContextualAction *action, UIView *source, void (^finish)(BOOL)) {
            finish(SGRThemeSetColor(identifier, page, role, nil));
        }];
    return [UISwipeActionsConfiguration configurationWithActions:@[inherit]];
}
@end

UIViewController *SGRThemeSettingsPage(void) {
    SGRThemeSettings *settings = [[SGRThemeSettings alloc] initWithStyle:UITableViewStyleInsetGrouped];
    settings.title = SGL(@"settings.theme.title", @"Theme");
    return settings;
}
