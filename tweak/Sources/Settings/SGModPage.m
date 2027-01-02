#import "SGModPage.h"
#import "SGPageStyle.h"
#import "SGGlowSwitch.h"
#import "SGSettingsSearch.h"
#import "Core/SGActionMotion.h"
#import "Core/SGCore.h"

#ifndef __IPHONE_17_0
// UIKit calls it from iOS 13 on (back-deployed); the iOS 16.5 SDK the tweak builds with does not declare it.
@interface UIViewController (SGModPageIsAppearing)
- (void)viewIsAppearing:(BOOL)animated;
@end
#endif

NSString *SGRestartNoteText(void) {
    return SGL(@"settings.page.restart_note", @"Changes apply after you restart Spotify.");
}

@implementation SGModRow
@end

@implementation SGModSection
@end

SGModRow *SGSwitchRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.key = key;
    row.defaultOn = YES;
    return row;
}

SGModRow *SGHideRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = SGSwitchRow(title, subtitle, key);
    row.defaultOn = NO;
    return row;
}

SGModRow *SGShownRow(NSString *title, NSString *subtitle, NSString *hideKey) {
    SGModRow *row = SGHideRow(title, subtitle, hideKey);
    row.inverted = YES;
    return row;
}

// A switch for something the mod adds rather than takes away: off until it is asked for.
SGModRow *SGOptionRow(NSString *title, NSString *subtitle, NSString *key) {
    SGModRow *row = SGSwitchRow(title, subtitle, key);
    row.defaultOn = NO;
    return row;
}

SGModRow *SGBlockSwitchRow(NSString *title, NSString *subtitle, BOOL (^get)(void), void (^set)(BOOL on)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.readSwitch = get;
    row.storeSwitch = set;
    return row;
}

SGModRow *SGFlagRow(NSString *title, NSString *key) {
    SGModRow *row = SGHideRow(title, nil, key);
    row.flag = YES;
    return row;
}

// A flag Spotify ships on: the switch forces it off.
SGModRow *SGKillRow(NSString *title, NSString *key) {
    SGModRow *row = SGFlagRow(title, key);
    row.forceOff = YES;
    return row;
}

SGModRow *SGStatRow(NSString *title, NSString *(^value)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.value = value;
    return row;
}

SGModRow *SGActionRow(NSString *title, NSString *subtitle, void (^action)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.action = action;
    return row;
}

// Red, with a warning symbol. SGFillCell tints the title and the symbol; the cell below takes the
// color down to the subtitle too, so the whole row reads as the warning it is.
SGModRow *SGWarningRow(NSString *title, NSString *subtitle, void (^action)(void)) {
    SGModRow *row = SGActionRow(title, subtitle, action);
    row.color = SGRed();
    row.symbol = @"exclamationmark.triangle.fill";
    return row;
}

// No subtitle: a list of pages reads as a list, not as a wall of explanations.
SGModRow *SGPageRow(NSString *title, UIViewController *(^page)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.page = page;
    return row;
}

static NSUInteger selectedChoiceIndex(NSString *key, NSUInteger count, NSInteger fallback) {
    if (!count) return NSNotFound;
    NSInteger index = SGInt(key, fallback);
    if (index >= 0 && (NSUInteger)index < count) return (NSUInteger)index;
    return fallback >= 0 && (NSUInteger)fallback < count ? (NSUInteger)fallback : 0;
}

#import "SGVisualGallery.inc"
#import "SGVisualChoicePage.inc"

// The list a choice row opens: the names it was given, each over its note where it has one, a green
// checkmark against the one set. Picking one writes the index, tells the row, and goes back, where the row
// it came from reads the new name out and the page it sits on rebuilds around it.
@interface SGChoicePage : SGPage
@property (nonatomic, copy) UIImage *(^thumbnail)(NSUInteger index);
@property (nonatomic, copy) NSDictionary<NSNumber *, UIImage *> *previews;
- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key choices:(NSArray<NSString *> *)choices notes:(NSArray<NSString *> *)notes
                       footer:(NSString *)footer fallback:(NSInteger)fallback chosen:(void (^)(NSInteger index))chosen;
@end

@implementation SGChoicePage {
    NSString *_key;
    NSArray<NSString *> *_choices, *_notes;
    NSInteger _fallback;
    void (^_chosen)(NSInteger index);
    UIView *_footer;
}

- (instancetype)initWithTitle:(NSString *)title key:(NSString *)key choices:(NSArray<NSString *> *)choices notes:(NSArray<NSString *> *)notes
                       footer:(NSString *)footer fallback:(NSInteger)fallback chosen:(void (^)(NSInteger index))chosen {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = title;
    _key = key;
    _choices = choices;
    _notes = notes;
    _fallback = fallback;
    _chosen = chosen;
    _footer = footer ? SGNote(footer) : nil;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.tableFooterView = _footer;
    if (!_thumbnail) return;
    __weak SGChoicePage *weakPage = self;
    UIImage *(^thumbnail)(NSUInteger) = _thumbnail;
    NSUInteger count = _choices.count;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableDictionary *images = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < count; i++) @autoreleasepool {
            if (!weakPage) return;
            UIImage *image = thumbnail(i);
            if (image) images[@(i)] = image;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGChoicePage *page = weakPage;
            page.previews = images;
            [page.tableView reloadData];
        });
    });
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (_footer) SGFitNote(self.tableView, _footer, 16, 24);
}


- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_choices.count;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"choice");
    NSUInteger index = (NSUInteger)path.row;
    UIListContentConfiguration *content = SGPrepareCell(cell, _choices[index], index < _notes.count ? _notes[index] : nil, nil, nil);
    if (_thumbnail) {
        content.image = _previews[@(index)];
        content.imageProperties.maximumSize = CGSizeMake(36, 60);
        content.imageProperties.reservedLayoutSize = CGSizeMake(36, 60);
        content.imageProperties.cornerRadius = 6;
        content.imageProperties.tintColor = SGGrey();
    }
    cell.contentConfiguration = content;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    BOOL selected = index == selectedChoiceIndex(_key, _choices.count, _fallback);
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    if (selected) {
        UIImageView *tick = SGSymbolView(@"checkmark", 13, UIImageSymbolWeightSemibold, 16);
        tick.tintColor = SGAccentMark();
        cell.accessoryView = tick;
    }
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    SGSetInt(_key, path.row);
    if (_chosen) _chosen(path.row);
    [table reloadData];
    [self.navigationController popViewControllerAnimated:YES];
}

@end

// No key on the row: the key lives in the blocks, so the page draws the row as the link it is
// rather than as a switch. The notes and the callback are read off the row when its list opens, so they
// can be set after this returns.
SGModRow *SGChoiceRow(NSString *title, NSString *subtitle, NSString *key, NSArray<NSString *> *choices, NSInteger fallback) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.choice = YES;
    row.value = ^NSString *{
        NSUInteger index = selectedChoiceIndex(key, choices.count, fallback);
        return index == NSNotFound ? nil : choices[index];
    };
    __weak SGModRow *weakRow = row;
    row.page = ^UIViewController *{
        SGModRow *item = weakRow;
        if (item.visualPreview && choices.count)
            return visualChoicePage(item, choices, key, selectedChoiceIndex(key, choices.count, fallback), NSNotFound);
        SGChoicePage *page = [[SGChoicePage alloc] initWithTitle:title key:key choices:choices notes:weakRow.choiceNotes footer:weakRow.choiceFooter fallback:fallback chosen:weakRow.chosen];
        page.thumbnail = weakRow.choiceThumbnail;
        return page;
    };
    return row;
}

SGModRow *SGSliderRow(NSString *title, NSString *subtitle, double minimum, double maximum, double step,
                      double (^get)(void), void (^set)(double value), NSString *(^format)(double value)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.minimum = minimum;
    row.maximum = maximum;
    row.step = step;
    row.number = get;
    row.setNumber = set;
    row.format = format;
    return row;
}

// The page builds the button and its menu, since it is the page that reads the rows again.
SGModRow *SGMenuRow(NSString *title, NSArray<NSString *> *choices, NSString *(^value)(void), void (^chosen)(NSInteger index)) {
    SGModRow *row = SGStatRow(title, value);
    row.menu = choices;
    row.chosen = chosen;
    return row;
}

#pragma mark - the color sheet

// Holds the picker's callback for as long as the sheet is up: the checkmark is the one way a color is stored.
@interface SGColorSheet : NSObject
@property (nonatomic, weak) UIColorPickerViewController *picker;
@property (nonatomic, copy) void (^picked)(NSInteger rgb);
@end

@implementation SGColorSheet

- (void)confirm {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [self.picker.selectedColor getRed:&r green:&g blue:&b alpha:&a];
    NSInteger rgb = (lround(MIN(1, MAX(0, r)) * 255) << 16) | (lround(MIN(1, MAX(0, g)) * 255) << 8) | lround(MIN(1, MAX(0, b)) * 255);
    void (^picked)(NSInteger rgb) = self.picked;
    [self.picker.navigationController dismissViewControllerAnimated:YES completion:nil];
    if (picked) picked(rgb);
}

- (void)cancel {
    [self.picker.navigationController dismissViewControllerAnimated:YES completion:nil];
}

@end

// Made from a CGColor: either look's accent hooks swap Spotify's green as UIColor makes it from components, and
// this color has to stay the one asked for, Spotify's green included, to show what a preset is.
UIColor *SGColorRGB(NSInteger rgb) {
    CGColorRef cg = CGColorCreateSRGB(((rgb >> 16) & 0xFF) / 255.0, ((rgb >> 8) & 0xFF) / 255.0, (rgb & 0xFF) / 255.0, 1);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

void SGPickColor(NSString *title, NSInteger initial, void (^picked)(NSInteger rgb)) {
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.navigationItem.title = title;
    picker.supportsAlpha = NO;
    picker.selectedColor = SGColorRGB(initial);
    SGColorSheet *sheet = [SGColorSheet new];
    sheet.picker = picker;
    sheet.picked = picked;
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"checkmark"] style:UIBarButtonItemStyleDone target:sheet action:@selector(confirm)];
    done.accessibilityLabel = SGL(@"common.done", @"Done");
    picker.navigationItem.rightBarButtonItem = done;
    // Inside a navigation controller the picker drops its own close button, so the bar carries one.
    picker.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:sheet action:@selector(cancel)];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    SGPresentDark(nav);
    objc_setAssociatedObject(nav, @selector(confirm), sheet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [SGTopController() presentViewController:nav animated:YES completion:nil];
}

SGModRow *SGLinkRow(NSString *title, NSString *subtitle, NSString *url) {
    return SGActionRow(title, subtitle, ^{ SGOpenURL(url); });
}

// A value on the right and a tap: the Updates row reads its status out of About/Update.m every tick,
// and a tap asks the site again instead of waiting for the six hour cache to lapse.
SGModRow *SGStatActionRow(NSString *title, NSString *subtitle, NSString *(^value)(void), void (^action)(void)) {
    SGModRow *row = [SGModRow new];
    row.title = title;
    row.subtitle = subtitle;
    row.value = value;
    row.action = action;
    return row;
}

SGModSection *SGSection(NSString *title, NSArray<SGModRow *> *rows) {
    SGModSection *s = [SGModSection new];
    s.title = title;
    s.rows = rows;
    return s;
}

SGModSection *SGNotedSection(NSString *title, NSArray<SGModRow *> *rows, NSString *footer) {
    SGModSection *s = SGSection(title, rows);
    s.footer = footer;
    return s;
}

SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) {
    row.symbol = symbol;
    return row;
}

SGModRow *SGWithTile(SGModRow *row, NSString *symbol, UIColor *color) {
    row.tint = color;
    return SGWithSymbol(row, symbol);
}

static char kPageNewIdentifier;

SGModRow *SGWithNew(SGModRow *row, NSString *identifier) {
    row.markedNewAs = identifier;
    UIViewController *(^build)(void) = row.page;
    if (build && !row.choice) row.page = ^UIViewController *{
        UIViewController *page = build();
        if (page) objc_setAssociatedObject(page, &kPageNewIdentifier, identifier, OBJC_ASSOCIATION_COPY_NONATOMIC);
        return page;
    };
    return row;
}

SGModRow *SGSearchKeywords(SGModRow *row, NSString *keywords) {
    row.searchKeywords = keywords;
    return row;
}

SGModRow *SGSearchIdentified(SGModRow *row, NSString *identifier) {
    row.searchIdentifier = identifier;
    return row;
}

#pragma mark - the New mark

static BOOL isNew(NSString *identifier) {
    if (!identifier.length) return NO;
    NSDictionary *seen = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeySeenNew];
    return ![seen[identifier] boolValue];
}

// Remembers the row as seen; answers whether it was new until now.
static BOOL markSeen(NSString *identifier) {
    if (!isNew(identifier)) return NO;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *seen = [NSMutableDictionary dictionaryWithDictionary:[store dictionaryForKey:SGKeySeenNew] ?: @{}];
    seen[identifier] = @YES;
    [store setObject:seen forKey:SGKeySeenNew];
    return YES;
}

void SGMarkVisitedPageSeen(UIViewController *page) {
    markSeen(objc_getAssociatedObject(page, &kPageNewIdentifier));
}

void SGMarkFeatureSeen(NSString *identifier) { markSeen(identifier); }

// White bold caption2 on a system blue capsule, drawn into an image with 3pt of clear room before it, which the
// no-break space ahead of it in the title widens to the gap between the two and keeps it on the title's last word.
static UIImage *newBadge(void) {
    UIFontDescriptor *descriptor = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleCaption2] fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold];
    NSDictionary *attributes = @{NSFontAttributeName: [UIFont fontWithDescriptor:descriptor size:0], NSForegroundColorAttributeName: UIColor.whiteColor};
    NSString *text = SGL(@"settings.common.new", @"New");
    CGSize size = [text sizeWithAttributes:attributes];
    CGFloat lead = 3, height = ceil(size.height + 3), width = MAX(height, ceil(size.width + 12));
    UIColor *fill = [UIColor.systemBlueColor resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    // Share one capsule across the rows until the language or text style changes.
    static NSDictionary *lastAttributes;
    static NSString *lastText;
    static UIColor *lastFill;
    static UIImage *image;
    if (image && [lastAttributes isEqual:attributes] && [lastText isEqual:text] && [lastFill isEqual:fill]) return image;
    UIImage *badge = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(lead + width, height)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [fill setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(lead, 0, width, height) cornerRadius:height / 2] fill];
        [text drawAtPoint:CGPointMake(lead + (width - size.width) / 2, (height - size.height) / 2) withAttributes:attributes];
    }];
    lastFill = fill;
    lastText = [text copy];
    lastAttributes = attributes;
    image = [badge imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    return image;
}

// The title as VoiceOver reads it.
static NSString *spokenTitle(SGModRow *row) {
    return isNew(row.markedNewAs) ? [NSString stringWithFormat:@"%@, %@", row.title, SGL(@"settings.common.new", @"New")] : row.title;
}

// The hint is already spoken separately. Give VoiceOver the title, New mark,
// original description and stacked value without repeating the visible hint.
static void speakRow(UITableViewCell *cell, SGModRow *row, NSString *detail) {
    if (!cell.accessibilityHint && !isNew(row.markedNewAs)) {
        cell.accessibilityLabel = nil;
        return;
    }
    cell.accessibilityLabel = detail.length ? [NSString stringWithFormat:@"%@, %@", spokenTitle(row), detail] : spokenTitle(row);
}

// The mark after the title, in the title's own font and color, centered on its capitals.
static void showNew(SGModRow *row, UIListContentConfiguration *content) {
    if (!isNew(row.markedNewAs)) return;
    UIFont *font = content.textProperties.font;
    NSMutableAttributedString *title = [[NSMutableAttributedString alloc] initWithString:[row.title stringByAppendingString:@"\u00A0"]
                                                                              attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: content.textProperties.color}];
    NSTextAttachment *badge = [NSTextAttachment new];
    badge.image = newBadge();
    CGSize size = badge.image.size;
    badge.bounds = CGRectMake(0, round((font.capHeight - size.height) / 2), size.width, size.height);
    [title appendAttributedString:[NSAttributedString attributedStringWithAttachment:badge]];
    content.attributedText = title;
}

// A row just seen loses its mark where it is, before anything the use of it reloads.
static void dropNew(UITableViewCell *cell, SGModRow *row) {
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    if (![content isKindOfClass:UIListContentConfiguration.class]) return;
    content.attributedText = nil;
    content.text = row.title;
    cell.contentConfiguration = content;
    speakRow(cell, row, content.secondaryText);
}

// Keep a long value from squeezing a title into a column of single words on a compact screen.
static CGFloat valueLimit(UITableView *table, SGModRow *row, BOOL tiles) {
    CGFloat width = table.bounds.size.width - table.layoutMargins.left - table.layoutMargins.right;
    width -= tiles && row.symbol ? SGTileRowInset : 16;
    width -= 16 + 12;  // trailing margin and space between the title and accessory
    if (row.info) width -= 44;
    if (row.page) width -= 22;
    else if (row.swatch) width -= 24;
    return MAX(54, MIN(170, floor(width * 0.45)));
}

static void sizeValue(UILabel *label, CGFloat limit) {
    [label sizeToFit];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.bounds = CGRectMake(0, 0, MIN(limit, label.bounds.size.width), label.bounds.size.height);
}

// At the accessibility sizes a row's value goes under its title (stackedValue), and the accessories that
// would carry it beside the title show none.
static NSString *stackedValue(SGModRow *row, NSString *value) {
    if (!value.length) return row.subtitle;
    return row.subtitle.length ? [NSString stringWithFormat:@"%@\n%@", row.subtitle, value] : value;
}

static NSString *rowDetail(NSString *detail, NSString *hint) {
    if (!hint.length) return detail;
    return detail.length ? [NSString stringWithFormat:@"%@\n%@", hint, detail] : hint;
}

// Two views in reading order, centred on the height: the first at the left end and the second at the right,
// swapped right to left.
@interface SGReadingPairView : UIView
@property (nonatomic, strong) UIView *first;
@property (nonatomic, strong) UIView *second;
@end

@implementation SGReadingPairView
- (instancetype)initWithFirst:(UIView *)first second:(UIView *)second gap:(CGFloat)gap {
    CGFloat height = MAX(first.bounds.size.height, second.bounds.size.height);
    if ((self = [super initWithFrame:CGRectMake(0, 0, first.bounds.size.width + gap + second.bounds.size.width, height)])) {
        _first = first;
        _second = second;
        [self addSubview:first];
        [self addSubview:second];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat firstWidth = _first.bounds.size.width, secondWidth = _second.bounds.size.width;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _first.center = CGPointMake(rtl ? width - firstWidth / 2 : firstWidth / 2, height / 2);
    _second.center = CGPointMake(rtl ? secondWidth / 2 : width - secondWidth / 2, height / 2);
}
@end

static UIView *valueAndChevron(NSString *text, CGFloat limit) {
    UILabel *label = [UILabel new];
    label.font = SGTitleFont();
    label.textColor = SGGrey();
    label.text = text;
    sizeValue(label, limit);
    return [[SGReadingPairView alloc] initWithFirst:label second:SGChevronView() gap:6];
}

// What a row with a value and no page shows on the right: the value, after a swatch of the row's color
// when it has one, rounded like the cards and edged with a hairline so a dark color still shows on them.
// The swatch is drawn into an image, past the accent hooks on layer backgrounds (see SGColorRGB).
static UIView *valueView(SGModRow *row, NSString *value, CGFloat limit) {
    UILabel *label = [UILabel new];
    label.font = SGTitleFont();
    label.textColor = SGGrey();
    label.text = value;
    sizeValue(label, limit);
    if (!row.swatch) return label;
    CGFloat side = 16;
    UIColor *fill = row.swatch();
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [fill setFill];
        [context fillRect:CGRectMake(0, 0, side, side)];
    }];
    UIImageView *swatch = [[UIImageView alloc] initWithImage:image];
    swatch.clipsToBounds = YES;
    swatch.layer.cornerRadius = 4;
    swatch.layer.cornerCurve = kCACornerCurveContinuous;
    swatch.layer.borderWidth = 1 / UIScreen.mainScreen.scale;
    swatch.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.3].CGColor;
    return [[SGReadingPairView alloc] initWithFirst:swatch second:label gap:8];
}

// On means the row's own override is in place; anything else, including the opposite override
// somebody set from the All flags page, reads as off.
static BOOL flagRowOn(SGModRow *row) {
    id value = SGFlagOverride(row.key);
    return value && [value boolValue] != row.forceOff;
}

// A flag something of the mod's forces (Core/SGFlagForce.h: the redesign, the ad blocking): its row
// shows what is forced and takes no touch, so the flag has one place to change.
static BOOL flagRowLocked(SGModRow *row) {
    return row.flag && SGLockedFlagValue(row.key, NULL) != nil;
}

// What a locked row shows: the forced value, read the row's way, so a Disable Canvas row reads on
// while Canvas is forced off.
static BOOL lockedRowOn(SGModRow *row) {
    id value = SGLockedFlagValue(row.key, NULL);
    return value ? [value boolValue] != row.forceOff : YES;
}

// A dependency follows the switch as displayed, including an inverted key
// or a flag forced by another setting.
static BOOL switchIsOn(SGModRow *row, BOOL locked) {
    if (row.readSwitch) return row.readSwitch();
    if (!row.flag) return SGFlag(row.key, row.defaultOn) != row.inverted;
    BOOL beats = NO;
    if (locked) SGLockedFlagValue(row.key, &beats);
    return locked && (beats || !SGFlagOverride(row.key)) ? lockedRowOn(row) : flagRowOn(row);
}

#pragma mark - the slider row

// On the row's step, counted from its minimum, without the float noise of getting there.
static double snapped(SGModRow *row, double value) {
    if (row.step > 0) value = row.minimum + round(round((value - row.minimum) / row.step) * row.step * 1e6) / 1e6;
    return MAX(row.minimum, MIN(row.maximum, value));
}

// A step at a time for VoiceOver, or a twentieth of the range where the steps are too fine to swipe through.
@interface SGModSlider : UISlider
@property (nonatomic) float spokenStep;
@end

@implementation SGModSlider

- (void)accessibilityIncrement {
    self.value += self.spokenStep;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)accessibilityDecrement {
    self.value -= self.spokenStep;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

@end

// The Audio effects page's slider row (Shared/AudioEffects/AudioEffectsPage.m), for any page: the title and the
// value over a slider in the accent color, a subtitle between them when there is one, each step stored
// as the thumb reaches it.
@interface SGModSliderCell : UITableViewCell
+ (CGFloat)heightFor:(SGModRow *)row detail:(NSString *)detail width:(CGFloat)width tiled:(BOOL)tiled;
- (void)showRow:(SGModRow *)row detail:(NSString *)detail tiled:(BOOL)tiled;
// The number again, after something else on the page changed it (a Reset row); never under a finger.
- (void)readNumber;
@end

@implementation SGModSliderCell {
    SGModRow *_row;
    UILabel *_title, *_subtitle, *_value;
    SGModSlider *_slider;
    UIImageView *_tile, *_newMark;
    CGFloat _markWidth;
    double _shown;
    BOOL _detents;   // few enough steps that the thumb jumps between them as it is dragged
}

static const CGFloat kSliderTop = 13, kSliderGap = 2, kSliderHeight = 44, kSliderBottom = 5;

// Only the description shares its width with the tile. The finger can travel across the whole card.
+ (CGFloat)heightFor:(SGModRow *)row detail:(NSString *)detail width:(CGFloat)width tiled:(BOOL)tiled {
    CGFloat leading = tiled ? SGTileRowInset : 16;
    CGFloat mark = isNew(row.markedNewAs) ? newBadge().size.width + 5 : 0;
    CGFloat height = SGSliderTextHeightWithFonts(row.title, detail, MAX(1, width - leading - 16 - mark), SGStatusFont(), SGTitleFont());
    return kSliderTop + MAX(height, tiled ? SGTileSide : 0) + kSliderGap + kSliderHeight + kSliderBottom;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:identifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _title = [UILabel new];
    _title.isAccessibilityElement = NO;
    _subtitle = [UILabel new];
    _subtitle.isAccessibilityElement = NO;
    _value = [UILabel new];
    _value.textAlignment = NSTextAlignmentRight;
    _value.isAccessibilityElement = NO;
    _tile = [UIImageView new];
    _tile.isAccessibilityElement = NO;
    [self.contentView addSubview:_tile];
    _slider = [SGModSlider new];
    _newMark = [UIImageView new];
    _newMark.isAccessibilityElement = NO;
    [self.contentView addSubview:_newMark];
    [_slider addTarget:self action:@selector(moved) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(released) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    for (UIView *view in @[_title, _subtitle, _value, _slider]) [self.contentView addSubview:view];
    return self;
}

- (void)showRow:(SGModRow *)row detail:(NSString *)detail tiled:(BOOL)tiled {
    _row = row;
    _tile.image = tiled ? (row.tint ? SGTileImageTinted(row.symbol, row.tint) : SGTileImage(row.symbol)) : nil;
    self.separatorInset = UIEdgeInsetsMake(0, tiled ? SGTileRowInset : 16, 0, 0);
    _title.textColor = SGPagePrimary();
    _subtitle.textColor = _value.textColor = SGGrey();
    _slider.maximumTrackTintColor = SGPageTrack();
    _slider.enabled = YES;   // a row waiting on a switch turns it off again (showWaiting)
    _slider.userInteractionEnabled = YES;
    NSInteger count = row.step > 0 ? (NSInteger)lround((row.maximum - row.minimum) / row.step) : 0;
    _detents = count > 0 && count <= 24;
    _title.font = SGStatusFont();
    _subtitle.font = SGTitleFont();
    _value.font = SGMonospacedDigitsFont(SGStatusFont());
    _title.text = row.title;
    _subtitle.text = detail;
    _subtitle.hidden = !detail.length;
    _slider.minimumTrackTintColor = SGGreen();
    _slider.minimumValue = (float)row.minimum;
    _slider.maximumValue = (float)row.maximum;
    _slider.spokenStep = (float)(count > 0 && count <= 40 ? row.step : snapped(row, row.minimum + (row.maximum - row.minimum) / 20) - row.minimum);
    _shown = snapped(row, row.number());
    _slider.value = (float)_shown;
    _newMark.image = isNew(row.markedNewAs) ? newBadge() : nil;
    _markWidth = _newMark.image ? _newMark.image.size.width + 5 : 0;
    _slider.accessibilityLabel = spokenTitle(row);
    _slider.accessibilityHint = detail;
    [self showValue];
}

- (void)showValue {
    _value.text = _row.format ? _row.format(_shown) : [NSString stringWithFormat:@"%g", _shown];
    _slider.accessibilityValue = _value.text;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.contentView.bounds.size.width, side = 16;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat leading = _tile.image ? SGTileRowInset : side;
    CGFloat y = SGLayOutSliderText(_title, _value, _subtitle, rtl ? side + _markWidth : leading, kSliderTop, MAX(1, width - leading - side - _markWidth));
    if (_newMark.image) {
        CGSize size = _newMark.image.size;
        _newMark.frame = CGRectMake(rtl ? side : width - side - size.width,
            kSliderTop + round((_title.font.lineHeight - size.height) / 2), size.width, size.height);
    }
    if (_tile.image) {
        _tile.frame = CGRectMake(rtl ? width - side - SGTileSide : side, kSliderTop, SGTileSide, SGTileSide);
        y = MAX(y, kSliderTop + SGTileSide);
    }
    _slider.frame = CGRectMake(side, y + kSliderGap, MAX(1, width - 2 * side), kSliderHeight);
}

- (void)moved {
    double value = snapped(_row, _slider.value);
    if (_detents) _slider.value = (float)value;
    if (value == _shown) return;
    _shown = value;
    // Keep the thumb and readout still during this gesture. Reclaim the width on reload.
    if (markSeen(_row.markedNewAs)) {
        _newMark.image = nil;
        _slider.accessibilityLabel = _row.title;
    }
    if (_row.setNumber) _row.setNumber(value);
    [self showValue];
}

- (void)released {
    [_slider setValue:(float)_shown animated:YES];
}

- (void)readNumber {
    if (!_row.number || _slider.isTracking) return;
    double value = snapped(_row, _row.number());
    if (value == _shown) return;
    _shown = value;
    [_slider setValue:(float)value animated:YES];
    [self showValue];
}

@end

#pragma mark - rows waiting on a switch

static SGModRow *switchForRow(NSArray<SGModSection *> *sections, SGModRow *row) {
    for (SGModSection *section in sections) for (SGModRow *other in section.rows)
        if (other != row && [other.key isEqualToString:row.waitsOn]) return other;
    return nil;
}

// Follow the chain to the highest switch that is off. A dependency whose
// switch is absent still gates its row, but has no target to reveal.
BOOL SGWaitingOnSwitch(NSArray<SGModSection *> *sections, SGModRow *row, SGModRow **blocker) {
    if (blocker) *blocker = nil;
    BOOL waiting = NO;
    NSMutableSet<NSString *> *seen = nil;
    while (row.waitsOn && ![seen containsObject:row.waitsOn]) {
        SGModRow *parent = switchForRow(sections, row);
        BOOL on = parent ? switchIsOn(parent, flagRowLocked(parent)) : SGFlag(row.waitsOn, NO);
        if (!on) {
            waiting = YES;
            if (blocker) *blocker = parent;
        }
        if (!parent.waitsOn) break;
        if (!seen) seen = [NSMutableSet set];
        [seen addObject:row.waitsOn];
        row = parent;
    }
    return waiting;
}

static NSString *waitingHint(NSArray<SGModSection *> *sections, SGModRow *row) {
    SGModRow *blocker = nil;
    if (!SGWaitingOnSwitch(sections, row, &blocker)) return nil;
    if (!blocker.title.length) return SGL(@"common.off", @"Off");
    return [NSString stringWithFormat:SGL(@"settings.page.waiting.a11y", @"Turn on %@ first."), blocker.title];
}

static NSArray<UIView *> *controlsIn(UITableViewCell *cell) {
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithArray:cell.contentView.subviews];
    if (cell.accessoryView) {
        [views addObject:cell.accessoryView];
        [views addObjectsFromArray:cell.accessoryView.subviews];
    }
    return [views filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(UIView *view, NSDictionary *bindings) {
        return [view isKindOfClass:UIControl.class];
    }]];
}

// A row waiting on a switch reads dimmed, the way a control that is off does, and its own switch, slider or
// button takes no touch, so a tap lands on the row and nudges the switch it waits on instead (-nudgeAt:).
static void showWaiting(UITableViewCell *cell, NSString *hint) {
    // Leave the explanation legible while dimming the control.
    cell.contentView.alpha = hint ? .82 : 1;
    cell.accessoryView.alpha = hint ? .4 : 1;
    cell.accessibilityHint = hint;
    if (!hint) return;
    for (UIControl *control in controlsIn(cell)) {
        control.enabled = NO;
        control.userInteractionEnabled = NO;
        if (![control isKindOfClass:UISlider.class]) control.accessibilityHint = hint;
    }
}

// The row's card turns the gray of a pressed row and fades back to its own over `fade`, after `hold`: how a
// switch to turn on first shows under Reduce Motion, and how a row found by searching shows where it is.
static void light(UITableViewCell *cell, NSTimeInterval hold, NSTimeInterval fade) {
    UIColor *card = cell.backgroundColor;
    cell.backgroundColor = UIColor.systemGray4Color;
    [UIView animateWithDuration:fade delay:hold options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{
        cell.backgroundColor = card;
    } completion:nil];
}

#pragma mark - the page

@implementation SGModPage {
    NSArray<SGModSection *> *_sections;
    NSArray<NSArray<SGModRow *> *> *_shown;   // each section's rows that show now (SGModRow.visible)
    NSString *_introText, *_footerText;
    UIView *_intro;
    UIView *_footer;
    BOOL _live, _hasVisibilityRules;
    NSIndexPath *_nudgeAfterScroll;   // the switch a waiting row's tap is scrolling to
    NSString *_reveal;                // the title of the row to light once the page appears (-revealRowTitled:)
    NSIndexPath *_revealed;           // that row, scrolled to as the page appeared, lit once it has
    BOOL _appeared;                   // the page has shown once: the field is hidden at most then (searchStartsHidden)
    UIView *_head;                    // the table's header while the page has a banner: _headTop, then the banner
    UIView *_headTop;                 // the search field's own header, nil without one
    __weak UIView *_selectedIcon;
}

- (NSArray<SGModSection *> *)sections {
    return _sections;
}

static NSArray<SGModSection *> *groupedSections(NSArray<SGModSection *> *sections) {
    // Keep ungrouped sections (including warnings) in place. Consecutive categories
    // share a card. Build their pages on demand, after Pixie has attached its row.
    NSMutableArray<SGModSection *> *directory = nil;
    NSMutableArray<SGModRow *> *links = nil;
    for (NSUInteger i = 0; i < sections.count; i++) {
        SGModSection *section = sections[i];
        SGModRow *link = section.category;
        if (!link) {
            if (links) [directory addObject:SGSection(nil, links)];
            links = nil;
            [directory addObject:section];
            continue;
        }
        if (!directory) directory = [[sections subarrayWithRange:NSMakeRange(0, i)] mutableCopy];
        if (!links) links = [NSMutableArray array];
        if (!link.subtitle.length) link.subtitle = [[section.rows valueForKey:@"title"] componentsJoinedByString:@" · "];
        NSString *name = section.title;
        SGModSection *contents = SGNotedSection(nil, section.rows, section.footer);
        link.categoryContents = contents;
        link.page = ^UIViewController *{
            SGModPage *child = [[SGModPage alloc] initWithTitle:name intro:nil sections:@[contents] footer:nil];
            child.tiles = YES;
            return child;
        };
        [links addObject:link];
    }
    if (links) [directory addObject:SGSection(nil, links)];
    return directory ?: sections;
}

- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray<SGModSection *> *)sections footer:(NSString *)footer {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = title;
    _footerText = [footer copy];
    [self updateIntro:intro sections:sections];
    return self;
}

- (void)updateIntro:(NSString *)intro sections:(NSArray<SGModSection *> *)sections {
    _sections = groupedSections(sections);
    _introText = [intro copy];
    // Search reads sections and tests their visibility itself. Only a displayed
    // table needs a second snapshot, note views and a live refresh policy.
    if (!self.isViewLoaded) return;
    [self prepareRows];
    if (!self.searchable) self.tableView.tableHeaderView = _intro;
    self.refreshSelector = _live || self.ticked ? @selector(tick) : NULL;
    [self.tableView reloadData];
}

- (void)prepareRows {
    _shown = [self rowsToShow];
    _intro = _introText && !self.searchable ? SGNote(_introText) : nil;
    // Any row with a value, a test of when it shows, a number or a menu keeps a ticker running: a page row's
    // value can move while the page shows (a download's percentage beside the chevron), a row can come or go
    // by itself (a download that finished brings its Remove row), and a Reset row can move a slider.
    _live = NO;
    for (SGModSection *s in _sections) for (SGModRow *row in s.rows)
        if (row.value || row.visible || row.number) { _live = YES; return; }
}

- (NSArray<NSArray<SGModRow *> *> *)rowsToShow {
    _hasVisibilityRules = NO;
    NSMutableArray<NSArray<SGModRow *> *> *shown = [NSMutableArray arrayWithCapacity:_sections.count];
    for (SGModSection *s in _sections) {
        // Section rows are copied on assignment. Share that immutable snapshot
        // until a hidden row actually requires a filtered array.
        NSArray<SGModRow *> *all = s.rows ?: @[];
        NSMutableArray<SGModRow *> *filtered = nil;
        NSUInteger index = 0;
        for (SGModRow *row in all) {
            if (row.visible) _hasVisibilityRules = YES;
            if (row.visible && !row.visible()) {
                if (!filtered) filtered = [[all subarrayWithRange:NSMakeRange(0, index)] mutableCopy];
            } else if (filtered) [filtered addObject:row];
            index++;
        }
        [shown addObject:filtered ?: all];
    }
    return shown;
}

// The rows that are to show now fade in where they sit and the others fade out, and whatever came in is
// scrolled toward, by half a screen at most: it opens under the switch that brought it, which may be the page's
// last row, and a long run of rows does not carry the page far from that switch. A section whose rows all go takes its heading and note with it, and
// they come back with its first row, so the whole section is faded rather than its rows. Answers whether
// anything moved; `done` runs once it has, and only then. Scrolling happens only when `scroll`: rows that
// come by themselves do not move the page under the eye.
- (BOOL)showRows:(BOOL)scroll then:(void (^)(void))done {
    NSArray<NSArray<SGModRow *> *> *next = [self rowsToShow];
    if ([next isEqualToArray:_shown]) return NO;
    NSMutableArray<NSIndexPath *> *gone = [NSMutableArray array], *coming = [NSMutableArray array];
    NSMutableIndexSet *flipped = [NSMutableIndexSet indexSet];
    [_sections enumerateObjectsUsingBlock:^(SGModSection *s, NSUInteger section, BOOL *stop) {
        NSArray<SGModRow *> *before = self->_shown[section], *after = next[section];
        if ((before.count == 0) != (after.count == 0)) {
            [flipped addIndex:section];
            for (NSUInteger i = 0; i < after.count; i++) [coming addObject:[NSIndexPath indexPathForRow:(NSInteger)i inSection:(NSInteger)section]];
            return;
        }
        [before enumerateObjectsUsingBlock:^(SGModRow *row, NSUInteger i, BOOL *stop) {
            if (![after containsObject:row]) [gone addObject:[NSIndexPath indexPathForRow:(NSInteger)i inSection:(NSInteger)section]];
        }];
        [after enumerateObjectsUsingBlock:^(SGModRow *row, NSUInteger i, BOOL *stop) {
            if (![before containsObject:row]) [coming addObject:[NSIndexPath indexPathForRow:(NSInteger)i inSection:(NSInteger)section]];
        }];
    }];
    NSPredicate *notFlipped = [NSPredicate predicateWithBlock:^BOOL(NSIndexPath *path, NSDictionary *bindings) {
        return ![flipped containsIndex:(NSUInteger)path.section];
    }];
    UITableView *table = self.tableView;
    [table performBatchUpdates:^{
        self->_shown = next;
        // A section is reloaded whole, or its rows moved, never both in one batch.
        [table reloadSections:flipped withRowAnimation:UITableViewRowAnimationFade];
        [table deleteRowsAtIndexPaths:[gone filteredArrayUsingPredicate:notFlipped] withRowAnimation:UITableViewRowAnimationFade];
        [table insertRowsAtIndexPaths:[coming filteredArrayUsingPredicate:notFlipped] withRowAnimation:UITableViewRowAnimationFade];
    } completion:^(BOOL finished) {
        if (scroll && coming.count) {
            CGRect rows = CGRectNull;
            for (NSIndexPath *path in coming) rows = CGRectUnion(rows, [table rectForRowAtIndexPath:path]);
            [self scrollToward:rows];
        }
        if (done) done();
    }];
    return YES;
}

// By as much as brings `rows` into view, but half the room at most either way, and never past the content.
- (void)scrollToward:(CGRect)rows {
    UITableView *table = self.tableView;
    UIEdgeInsets inset = table.adjustedContentInset;
    CGFloat room = table.bounds.size.height - inset.top - inset.bottom;
    CGFloat top = table.contentOffset.y + inset.top, bottom = top + room, move = 0;
    if (CGRectGetMaxY(rows) > bottom) move = MIN(CGRectGetMaxY(rows) - bottom, CGRectGetMinY(rows) - top);
    else if (CGRectGetMinY(rows) < top) move = CGRectGetMinY(rows) - top;
    move = MAX(-room / 2, MIN(move, room / 2));
    CGFloat most = MAX(-inset.top, table.contentSize.height + inset.bottom - table.bounds.size.height);
    CGFloat y = MAX(-inset.top, MIN(table.contentOffset.y + move, most));
    if (fabs(y - table.contentOffset.y) >= 1) [table setContentOffset:CGPointMake(table.contentOffset.x, y) animated:YES];
}

- (void)refreshVisibility {
    if (!self.isViewLoaded) return;
    [self showRows:YES then:nil];
    [self refreshVisibleRows:NO];
}

- (NSIndexPath *)pathOfRow:(SGModRow *)row {
    for (NSUInteger section = 0; section < _shown.count; section++) {
        NSUInteger index = [_shown[section] indexOfObjectIdenticalTo:row];
        if (index != NSNotFound) return [NSIndexPath indexPathForRow:(NSInteger)index inSection:(NSInteger)section];
    }
    return nil;
}

// A tap on a row waiting on a switch: the switch is brought into view if it is not, then nudged.
- (void)nudgeSwitch:(SGModRow *)row {
    NSIndexPath *path = [self pathOfRow:row];
    if (!path) return;
    UITableView *table = self.tableView;
    CGRect shown = UIEdgeInsetsInsetRect(table.bounds, table.adjustedContentInset);
    if (CGRectContainsRect(shown, [table rectForRowAtIndexPath:path])) {
        [self nudgeAt:path];
        return;
    }
    _nudgeAfterScroll = path;
    [table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionNone animated:YES];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    NSIndexPath *path = _nudgeAfterScroll;
    _nudgeAfterScroll = nil;
    if (path) [self nudgeAt:path];
}

// The switch leans 6pt toward on and springs back, with a light tap, so the eye and the finger find what to
// turn on first. Each nudge starts from wherever the last one has the switch, so taps in a row never jump it.
// With Reduce Motion nothing moves: the switch's row lights up for a moment instead.
- (void)nudgeAt:(NSIndexPath *)path {
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:path];
    UIView *toggle = controlsIn(cell).lastObject;
    if (!toggle) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, toggle);
    if (UIAccessibilityIsReduceMotionEnabled()) {
        light(cell, 0.1, 0.4);
        return;
    }
    BOOL rtl = [UIView userInterfaceLayoutDirectionForSemanticContentAttribute:toggle.semanticContentAttribute] == UIUserInterfaceLayoutDirectionRightToLeft;
    UIViewPropertyAnimator *lean = [[UIViewPropertyAnimator alloc] initWithDuration:0.12 controlPoint1:CGPointMake(0.23, 1) controlPoint2:CGPointMake(0.32, 1) animations:^{
        toggle.transform = CGAffineTransformMakeTranslation(rtl ? -6 : 6, 0);
    }];
    [lean addCompletion:^(UIViewAnimatingPosition position) {
        UIViewPropertyAnimator *back = [[UIViewPropertyAnimator alloc] initWithDuration:0.4 dampingRatio:0.35 animations:^{
            toggle.transform = CGAffineTransformIdentity;
        }];
        [back startAnimation];
    }];
    [lean startAnimation];
}

// The row a switch or an ⓘ belongs to, by the cell it sits in: rows coming and going move the rows under
// them, so a position remembered when the cell was made may be stale.
- (NSIndexPath *)pathOf:(UIView *)control {
    UIView *view = control;
    while (view && ![view isKindOfClass:UITableViewCell.class]) view = view.superview;
    return view ? [self.tableView indexPathForCell:(UITableViewCell *)view] : nil;
}

- (void)viewDidLoad {
    [self prepareRows];
    _footer = _footerText ? SGNote(_footerText) : nil;
    [super viewDidLoad];
    self.tableView.tableHeaderView = _intro;
    self.tableView.tableFooterView = _footer;
    if (self.searchable) {
        _intro = nil;
        SGSettingsSearchAttach(self);
    }
    if (self.banner) [self headWithBanner];
}

// The banner under the search field, in one header view, or the header by itself. The field's header leaves the
// table before it joins the new one: a table takes the header it is losing out of whatever holds it.
- (void)headWithBanner {
    UITableView *table = self.tableView;
    _intro = nil;
    _headTop = self.searchable ? table.tableHeaderView : nil;
    table.tableHeaderView = nil;
    _head = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, _headTop.bounds.size.height)];
    if (_headTop) [_head addSubview:_headTop];
    _head.preservesSuperviewLayoutMargins = YES;
    [_head addSubview:self.banner];
    table.tableHeaderView = _head;
}

// A table's header keeps the height it is given, so it is sized to the field and to what the banner asks for at
// the table's width. Only the size is compared, as in SGFitNote: the table moves the header itself.
- (void)fitHead {
    UITableView *table = self.tableView;
    UIView *banner = self.banner;
    CGFloat width = table.bounds.size.width, top = _headTop.bounds.size.height;
    CGFloat height = ceil([banner sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    _headTop.frame = CGRectMake(0, 0, width, top);
    banner.frame = CGRectMake(0, top, width, height);
    CGSize size = CGSizeMake(width, top + height);
    if (CGSizeEqualToSize(_head.bounds.size, size)) return;
    _head.frame = (CGRect){_head.frame.origin, size};
    table.tableHeaderView = _head;
}

- (void)revealRowTitled:(NSString *)title {
    _reveal = [title copy];
    if (!_appeared || !self.viewIfLoaded.window) return;
    [self scrollToReveal];
    [self lightRevealed];
}

// The row is put in the middle of the page before the page shows, so the push does not end on a jump.
- (void)scrollToReveal {
    NSString *title = _reveal;
    _reveal = nil;
    _revealed = nil;
    if (!title) return;
    for (NSUInteger section = 0; section < _shown.count && !_revealed; section++) {
        [_shown[section] enumerateObjectsUsingBlock:^(SGModRow *row, NSUInteger i, BOOL *stop) {
            if (![row.title isEqualToString:title]) return;
            self->_revealed = [NSIndexPath indexPathForRow:(NSInteger)i inSection:(NSInteger)section];
            *stop = YES;
        }];
    }
    if (!_revealed) return;
    [self.tableView layoutIfNeeded];
    [self.tableView scrollToRowAtIndexPath:_revealed atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
}

- (void)lightRevealed {
    NSIndexPath *path = _revealed;
    _revealed = nil;
    if (!path) return;
    [self.tableView layoutIfNeeded];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:path];
    if (!cell) return;
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, cell);
    light(cell, 0.4, 1.0);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_reveal) [self scrollToReveal];
    [self lightRevealed];
}

// Where the page's insets are first known. A row being revealed or a page already scrolled keeps its place.
- (void)viewIsAppearing:(BOOL)animated {
    [super viewIsAppearing:animated];
    BOOL first = !_appeared;
    _appeared = YES;
    if (!first || !self.searchStartsHidden || _reveal || _revealed) return;
    UISearchController *search = SGSettingsSearchField(self);
    if (!search || search.active || search.searchBar.searchTextField.isFirstResponder) return;
    UITableView *table = self.tableView;
    [table layoutIfNeeded];
    CGFloat top = -table.adjustedContentInset.top;
    if (table.contentOffset.y > top + 0.5) return;
    // A banner stays in sight under the hidden field, the gap over a first section with no heading with it.
    CGFloat edge = _head ? CGRectGetMinY(_head.frame) + _headTop.bounds.size.height : CGRectGetMaxY(table.tableHeaderView.frame);
    if (!_head && !_sections.firstObject.title && _shown.firstObject.count)
        edge += [self tableView:table heightForHeaderInSection:0];
    table.contentOffset = CGPointMake(table.contentOffset.x, top + edge);
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    if (_intro) SGFitNote(self.tableView, _intro, 24, 0);
    if (_head) [self fitHead];
    if (_footer) SGFitNote(self.tableView, _footer, 16, 24);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Reloaded whether or not anything ticks: a choice row is showing whatever was picked on the
    // page it opened, which is gone by the time this one comes back, and may bring rows or take them.
    _shown = [self rowsToShow];
    [self.tableView reloadData];
    [self scrollToReveal];
    // The counters climb while the page is open; the labels are written straight into the cells so
    // that a reload never lands under a switch being dragged. SGPage owns their foreground clock.
    self.refreshSelector = _live || self.ticked ? @selector(tick) : NULL;
}

// Each second: the rows that come and go by themselves, then every value, slider and menu in view.
- (void)tick {
    if (!self.isViewLoaded) return;
    if (_hasVisibilityRules) [self showRows:NO then:nil];
    [self readValues];
    if (self.ticked) self.ticked();
}

static BOOL sameText(NSString *a, NSString *b) {
    return a == b || [a isEqualToString:b];
}

- (void)replaceAccessory:(UIView *)accessory inCell:(UITableViewCell *)cell hint:(NSString *)hint {
    cell.accessoryView = accessory;
    // A replacement button inherits the same disabled state as its row.
    if (hint) showWaiting(cell, hint);
}

- (void)readValues {
    [self refreshVisibleRows:YES];
}

- (void)refreshVisibleRows:(BOOL)readValues {
    // A blocker can change even if the row stays disabled. Reload just the
    // affected rows so automatic and hand-measured heights both follow.
    UITableView *table = self.tableView;
    BOOL stacked = readValues && SGAccessibilityTextSize();
    NSMutableArray<NSIndexPath *> *changed = nil;
    for (UITableViewCell *cell in table.visibleCells) {
        NSIndexPath *path = [table indexPathForCell:cell];
        if (!path) continue;   // a row fading out
        SGModRow *row = [self rowAt:path];
        NSString *hint = row.waitsOn ? waitingHint(_sections, row) : nil;
        if (!sameText(cell.accessibilityHint, hint)) {
            if (!changed) changed = [NSMutableArray array];
            [changed addObject:path];
            continue;
        }
        if (!readValues) continue;
        // Sample each visible row once. The same value feeds the large-text subtitle, accessory and menu.
        if ([cell isKindOfClass:SGModSliderCell.class]) {
            [(SGModSliderCell *)cell readNumber];
            continue;
        }
        if (!row.value) continue;
        NSString *text = row.value();
        if (stacked && [cell.contentConfiguration isKindOfClass:UIListContentConfiguration.class]) {
            UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
            NSString *detail = stackedValue(row, text);
            NSString *subtitle = rowDetail(detail, hint);
            if (!sameText(content.secondaryText, subtitle)) {
                content.secondaryText = subtitle;
                cell.contentConfiguration = content;
                speakRow(cell, row, detail);
            }
            if (!row.menu) continue;
        }
        if (row.menu) {
            UIButton *menu = (UIButton *)cell.accessoryView;
            if ([menu isKindOfClass:UIButton.class] && !menu.isTracking && !sameText(menu.accessibilityValue, text))
                [self replaceAccessory:[self menuButtonFor:row value:text] inCell:cell hint:hint];
            continue;
        }
        if (row.page) {
            // valueAndChevron is sized to its text, so a new text gets a new one.
            UIView *link = row.info ? cell.accessoryView.subviews.lastObject : cell.accessoryView;
            UILabel *shown = (UILabel *)link.subviews.firstObject;
            if (![shown isKindOfClass:UILabel.class] || sameText(shown.text, text)) continue;
            link = valueAndChevron(text, valueLimit(table, row, self.tiles));
            [self replaceAccessory:row.info ? [self infoButtonBeside:link] : link inCell:cell hint:hint];
            continue;
        }
        if (row.swatch) {
            UILabel *shown = (UILabel *)cell.accessoryView.subviews.lastObject;
            if ([shown isKindOfClass:UILabel.class] && !sameText(shown.text, text))
                [self replaceAccessory:valueView(row, text, valueLimit(table, row, self.tiles)) inCell:cell hint:hint];
            continue;
        }
        UILabel *label = (UILabel *)cell.accessoryView;
        if (![label isKindOfClass:UILabel.class] || sameText(label.text, text)) continue;
        label.text = text;
        sizeValue(label, valueLimit(table, row, self.tiles));
        [cell setNeedsLayout];
    }
    if (changed.count) [table reloadRowsAtIndexPaths:changed withRowAnimation:UITableViewRowAnimationFade];
}

- (SGModRow *)rowAt:(NSIndexPath *)path {
    return _shown[(NSUInteger)path.section][(NSUInteger)path.row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    return (NSInteger)_sections.count;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)_shown[(NSUInteger)section].count;
}

// A slider row is laid out by hand; every other row sizes itself.
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    SGModRow *row = [self rowAt:path];
    if (!row.number) return UITableViewAutomaticDimension;
    NSString *detail = rowDetail(row.subtitle, waitingHint(_sections, row));
    return [SGModSliderCell heightFor:row detail:detail width:table.bounds.size.width - table.layoutMargins.left - table.layoutMargins.right
                                tiled:self.tiles && row.symbol];
}

// A section with no row showing has no heading, note or gap: they would sit over no card.
- (BOOL)isEmpty:(NSInteger)section {
    return _shown[(NSUInteger)section].count == 0;
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSString *title = _sections[(NSUInteger)section].title;
    return title && ![self isEmpty:section] ? SGSectionHeader(table, title) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    if ([self isEmpty:section]) return CGFLOAT_MIN;
    return _sections[(NSUInteger)section].title ? SGSectionHeaderHeight() : SGSectionGap;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    NSString *footer = _sections[(NSUInteger)section].footer;
    return footer && ![self isEmpty:section] ? SGSectionFooter(table, footer) : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    NSString *footer = _sections[(NSUInteger)section].footer;
    return footer && ![self isEmpty:section] ? SGSectionFooterHeight(table, footer) : CGFLOAT_MIN;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGModRow *row = [self rowAt:path];
    NSString *hint = waitingHint(_sections, row);
    if (row.number) {
        SGModSliderCell *cell = [table dequeueReusableCellWithIdentifier:@"slider"] ?: [[SGModSliderCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"slider"];
        cell.backgroundColor = SGCardBackground();
        [cell showRow:row detail:rowDetail(row.subtitle, hint) tiled:self.tiles && row.symbol];
        showWaiting(cell, hint);
        return cell;
    }
    // A checked row's cells set their own accessory and traits, which no other row resets.
    UITableViewCell *cell = SGDequeueCell(table, row.checked ? @"checked" : @"row");
    BOOL stacked = row.value && SGAccessibilityTextSize();
    NSString *value = row.value ? row.value() : nil;
    NSString *detail = stacked ? stackedValue(row, value) : row.subtitle;
    UIListContentConfiguration *content = SGPrepareCell(cell, row.title, rowDetail(detail, hint), row.color, row.color ? row.symbol : nil);
    if (row.categoryContents) content.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    if (row.color) content.secondaryTextProperties.color = row.color;
    else if (hint) content.secondaryTextProperties.color = SGPagePrimary();
    BOOL tile = row.symbol && !row.color && self.tiles;
    if (tile && row.tileImage) content.image = row.tileImage;
    else if (tile) SGApplyTile(content, row.symbol, row.tileGlyph, row.tint);
    else if (!row.color) content.image = nil;
    showNew(row, content);
    cell.contentConfiguration = content;
    cell.separatorInset = UIEdgeInsetsMake(0, tile ? SGTileRowInset : row.symbol && row.color ? 48 : 16, 0, 0);

    if (row.key || row.readSwitch) {
        BOOL locked = flagRowLocked(row);
        BOOL on = switchIsOn(row, locked);
        UIControl *toggle;
        if (row.glows) {
            SGGlowSwitch *glow = [SGGlowSwitch new];
            glow.on = on;
            glow.accessibilityLabel = spokenTitle(row);
            toggle = glow;
        } else {
            UISwitch *plain = [UISwitch new];
            plain.onTintColor = SGGreen();
            plain.on = on;
            plain.accessibilityLabel = spokenTitle(row);
            toggle = plain;
        }
        toggle.enabled = !locked;
        // A disabled switch would swallow the tap; letting it through is what gets the row asked.
        toggle.userInteractionEnabled = !locked;
        [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = row.info ? [self infoButtonBeside:toggle] : toggle;
        cell.selectionStyle = locked ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    } else if (row.page) {
        UIView *link = row.value && !stacked ? valueAndChevron(value, valueLimit(table, row, self.tiles)) : SGChevronView();
        cell.accessoryView = row.info ? [self infoButtonBeside:link] : link;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (row.menu) {
        cell.accessoryView = [self menuButtonFor:row value:value];
        if (row.visualPreview) cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (row.value) {
        cell.accessoryView = stacked ? nil : valueView(row, value, valueLimit(table, row, self.tiles));
        cell.selectionStyle = row.action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    } else if (row.action) {
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    if (row.checked) {
        BOOL checked = row.checked();
        // SGChoicePage's checkmark.
        UIImageView *tick = checked ? SGSymbolView(@"checkmark", 13, UIImageSymbolWeightSemibold, 16) : nil;
        tick.tintColor = SGAccentMark();
        cell.accessoryView = tick;
        cell.accessibilityTraits = UIAccessibilityTraitButton | (checked ? UIAccessibilityTraitSelected : 0);
    }
    showWaiting(cell, hint);
    speakRow(cell, row, detail);
    if (hint) cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

// Only the configured image moves. Leave the title, New badge and accessories in place.
- (void)pulseIconInCell:(UITableViewCell *)cell {
    UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
    if (!cell.window || ![content isKindOfClass:UIListContentConfiguration.class] || !content.image) return;
    UIView *icon = SGFirstView(cell.contentView, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIImageView.class] && !view.hidden && view.alpha > 0.01 &&
               [((UIImageView *)view).image isEqual:content.image];
    });
    if (!icon) return;
    if (_selectedIcon != icon) [_selectedIcon.layer removeAnimationForKey:SGActionPulseKey];
    _selectedIcon = icon;
    SGActionPulse(icon.layer, SGActionSelect);
}

- (void)tableView:(UITableView *)table didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    if ([_selectedIcon isDescendantOfView:cell]) {
        [_selectedIcon.layer removeAnimationForKey:SGActionPulseKey];
        _selectedIcon = nil;
    }
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    SGModRow *row = [self rowAt:path];
    SGModRow *blocker = nil;
    if (SGWaitingOnSwitch(_sections, row, &blocker)) {
        [table deselectRowAtIndexPath:path animated:NO];
        if (blocker) [self nudgeSwitch:blocker];
        return;
    }
    if (flagRowLocked(row)) {
        [table deselectRowAtIndexPath:path animated:YES];
        [self explainLock];
        return;
    }
    if (row.visualPreview && row.menu.count) {
        [table deselectRowAtIndexPath:path animated:YES];
        [self showVisualMenu:row startingAt:NSNotFound];
        return;
    }
    // A switch is seen when it is flipped and a menu when it is picked from, not when their row is touched.
    if (!row.key && !row.readSwitch && !row.menu && !row.number && !row.visualPreview) {
        UITableViewCell *cell = [table cellForRowAtIndexPath:path];
        if (markSeen(row.markedNewAs)) dropNew(cell, row);
        if (row.symbol && (row.page || row.action)) [self pulseIconInCell:cell];
    }
    if (row.page) SGShowPage(self,row.page());
    if (!row.action) return;
    row.action();
    [table deselectRowAtIndexPath:path animated:YES];
    [self readValues];
}

- (void)showVisualMenu:(SGModRow *)row startingAt:(NSInteger)index {
    if (self.presentedViewController || !row.visualPreview || !row.menu.count) return;
    SGVisualChoiceController *picker = (id)SGVisualChoicePage(row, index);
    __weak typeof(self) weakSelf = self;
    picker.afterSet = ^{
        SGModPage *owner = weakSelf;
        [owner tick];
        if (row.markedNewAs) {
            for (UITableViewCell *cell in owner.tableView.visibleCells) {
                NSIndexPath *path = [owner.tableView indexPathForCell:cell];
                if (path && [owner rowAt:path] == row) dropNew(cell, row);
            }
        }
    };
    SGShowPage(self, picker);
}

// A menu row's value as a pop-up button, the way Settings draws one: the name in gray over the up and down
// chevrons, the menu opening on the first touch and anchored to the button, so it points at the row on iPad.
// A pick runs the row's block and every row is read again, the ones that follow from it with it.
- (UIButton *)menuButtonFor:(SGModRow *)row value:(NSString *)current {
    NSMutableArray<UIAction *> *items = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    [row.menu enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
        UIAction *item = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
            markSeen(row.markedNewAs);
            if (row.chosen) row.chosen((NSInteger)i);
            [weakSelf.tableView reloadData];
        }];
        item.state = [name isEqualToString:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:item];
    }];
    UIButtonConfiguration *look = [UIButtonConfiguration plainButtonConfiguration];
    NSString *shown = SGAccessibilityTextSize() ? nil : current;   // under the title instead
    look.attributedTitle = shown ? [[NSAttributedString alloc] initWithString:shown attributes:@{NSFontAttributeName: SGTitleFont()}] : nil;
    look.image = [UIImage systemImageNamed:row.visualPreview ? @"rectangle.stack" : @"chevron.up.chevron.down"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:row.visualPreview ? 15 : 11 weight:UIImageSymbolWeightSemibold]];
    look.imagePlacement = NSDirectionalRectEdgeTrailing;
    look.imagePadding = 5;
    look.baseForegroundColor = SGGrey();
    look.contentInsets = NSDirectionalEdgeInsetsMake(8, 8, 8, 0);
    UIButton *button = [UIButton buttonWithConfiguration:look primaryAction:nil];
    button.menu = [UIMenu menuWithChildren:items];
    // A tap previews. Keep the native menu on a long press for a direct pick.
    button.showsMenuAsPrimaryAction = !row.visualPreview;
    if (row.visualPreview) {
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
            [weakSelf showVisualMenu:row startingAt:NSNotFound];
        }] forControlEvents:UIControlEventTouchUpInside];
    }
    button.accessibilityLabel = spokenTitle(row);
    button.accessibilityValue = current;
    [button sizeToFit];
    CGFloat limit = valueLimit(self.tableView, row, self.tiles);
    button.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    button.bounds = CGRectMake(0, 0, MAX(44, MIN(button.bounds.size.width, limit)), MAX(44, button.bounds.size.height));
    return button;
}

// Give the information button a 44pt target while keeping its visible glyph clear of the switch.
- (UIView *)infoButtonBeside:(UIView *)toggle {
    UIButton *info = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *symbol = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    [info setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:symbol] forState:UIControlStateNormal];
    info.tintColor = SGGrey();
    info.accessibilityLabel = SGL(@"settings.page.info.a11y", @"About this setting");
    [info addTarget:self action:@selector(infoTapped:) forControlEvents:UIControlEventTouchUpInside];
    [toggle sizeToFit];
    info.frame = CGRectMake(0, 0, 44, 44);
    return [[SGReadingPairView alloc] initWithFirst:info second:toggle gap:0];
}

- (void)infoTapped:(UIButton *)button {
    NSIndexPath *path = [self pathOf:button];
    if (!path) return;
    SGModRow *row = [self rowAt:path];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:row.title message:row.info preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

// A UISwitch or an SGGlowSwitch, both answering isOn.
- (void)toggled:(UIControl *)toggle {
    BOOL on = [(UISwitch *)toggle isOn];
    NSIndexPath *path = [self pathOf:toggle];
    if (!path) return;
    SGModRow *row = [self rowAt:path];
    if (markSeen(row.markedNewAs)) dropNew([self.tableView cellForRowAtIndexPath:path], row);
    if (row.storeSwitch) row.storeSwitch(on);
    else if (row.flag) SGSetFlagOverride(row.key, on ? @(!row.forceOff) : nil);
    else SGSetEnabled(row.key, on != row.inverted);
    if (row.changed) row.changed(on);
    // A glowing switch is let finish its slide before the reload puts a new one in its place; rows coming
    // or going are let finish first too.
    NSTimeInterval wait = [toggle isKindOfClass:SGGlowSwitch.class] ? 0.45 : 0;
    void (^reload)(void) = ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self.tableView reloadData]; });
    };
    BOOL moved = [self showRows:YES then:row.changed ? reload : nil];
    [self refreshVisibleRows:NO];
    if (row.changed && !moved) reload();
    if (on && row.warning) [self warn:row];
}

// A locked row will not move, and nothing on it says why.
- (void)explainLock {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:SGL(@"settings.page.locked.alert.title", @"Overridden by another setting")
                         message:SGL(@"settings.page.locked.alert.message", @"Another switch is forcing this flag, so the row shows what it forces instead of taking a value of its own.")
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)warn:(SGModRow *)row {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[row.title stringByAppendingString:SGL(@"settings.page.unstable.alert.title", @" is unstable")]
                                                                  message:row.warning
                                                           preferredStyle:UIAlertControllerStyleAlert];
    if (SGRepoURL) [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.page.unstable.action.open_github", @"Open GitHub") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGOpenURL(SGRepoURL);
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

@end
