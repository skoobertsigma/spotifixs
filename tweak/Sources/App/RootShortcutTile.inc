static UIImage *shortcutIcon(SGModRow *row) {
    if (row.tileImage) return row.tileImage;
    UIColor *tint = row.tint ?: UIColor.systemGrayColor;
    UIImage *icon = row.tileGlyph ? SGTileImageWithGlyph(row.tileGlyph, tint) : SGTileImageTinted(row.symbol, tint);
    return icon ?: SGTileImageTinted(@"gearshape.fill", tint);
}

@interface SGRootShortcut : UIControl
@property (nonatomic, readonly) SGShortcutItem *item;
@property (nonatomic, readonly) UILabel *label;
@property (nonatomic) CGRect placement;
@property (nonatomic) NSUInteger span;
- (instancetype)initWithItem:(SGShortcutItem *)item;
@end

@implementation SGRootShortcut {
    UIImageView *_icon;
}
- (instancetype)initWithItem:(SGShortcutItem *)item {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _item = item;
    _icon = [[UIImageView alloc] initWithImage:shortcutIcon(item.row)];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _label = [UILabel new];
    _label.text = item.row.title;
    _label.textColor = SGPagePrimary();
    _label.minimumScaleFactor = .82;
    _label.adjustsFontSizeToFitWidth = YES;
    [self addSubview:_icon];
    [self addSubview:_label];
    self.backgroundColor = SGCardBackground();
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.cornerRadius = 18;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = item.row.title;
    self.accessibilityIdentifier = item.row.searchIdentifier;
    self.accessibilityHint = SGL(@"settings.shortcuts.hint", @"Touch and hold to edit shortcuts.");
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? .65 : 1;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    BOOL large = SGAccessibilityTextSize();
    BOOL rtl = self.superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    BOOL tall = _item.height > 1;
    _label.hidden = !large && !tall && w < 90;
    _label.numberOfLines = large ? 0 : 2;
    if (_label.hidden) {
        _icon.frame = CGRectMake(floor((w - 32) / 2), floor((h - 32) / 2), 32, 32);
    } else if (large || (!tall && w >= 132)) {
        CGFloat edge = w >= 170 ? 15 : 11;
        CGFloat inset = edge + 30 + (w >= 170 ? 12 : 8);
        _icon.frame = CGRectMake(rtl ? w - edge - 30 : edge, floor((h - 30) / 2), 30, 30);
        _label.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
        _label.frame = CGRectMake(rtl ? edge : inset, 0, MAX(1, w - edge - inset), h);
    } else {
        CGFloat side = tall ? MIN(46, w * .48) : 25;
        CGFloat gap = tall ? 9 : 4;
        CGFloat textWidth = MAX(1, w - 12);
        CGFloat text = MIN(MAX(0, h - side - gap - 8), ceil([_label sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height));
        CGFloat top = floor((h - text - gap - side) / 2);
        _icon.frame = CGRectMake((w - side) / 2, top, side, side);
        _label.textAlignment = NSTextAlignmentCenter;
        _label.frame = CGRectMake(6, top + side + gap, textWidth, text);
    }
}
@end

typedef struct {
    CGFloat dx, dy, height;
    NSUInteger columns;
} SGShortcutMetrics;

static NSUInteger shortcutColumns(CGFloat width) {
    // Keep a useful hit area even on a narrow split screen.
    return MAX(1, MIN(SGShortcutMaxColumns, (NSInteger)floor((width + kGap) / (60 + kGap))));
}

// The root and editor use identical tiles, spans, type metrics and packing.
// Only the slot positions are recalculated during a drag, never a page factory.
static SGShortcutMetrics placeShortcuts(NSArray<SGRootShortcut *> *buttons, NSUInteger requested,
                                        CGFloat width, CGPoint origin, BOOL rtl) {
    BOOL large = SGAccessibilityTextSize();
    unsigned columns = large ? 1 : (unsigned)MIN(requested, shortcutColumns(width));
    SGShortcutSlot slots[MAX(1, buttons.count)];
    for (NSUInteger i = 0; i < buttons.count; i++) {
        SGShortcutItem *item = buttons[i].item;
        slots[i] = (SGShortcutSlot){(unsigned)item.width, (unsigned)item.height, 0, 0};
    }
    unsigned lines = SGPackShortcuts(slots, buttons.count, columns);
    CGFloat dx = (width + kGap) / columns;
    UIFont *regular = SGSectionHeaderFont(), *small = SGTitleFont();
    CGFloat unit = MAX(58, ceil(regular.lineHeight * 2) + 20);
    if (dx - kGap < 132 && dx - kGap >= 90) unit = MAX(unit, ceil(small.lineHeight * 2) + 39);
    for (NSUInteger i = 0; i < buttons.count; i++) {
        SGRootShortcut *tile = buttons[i];
        CGFloat w = slots[i].width * dx - kGap;
        UIFont *font = (w < 132 && !large) ? small : regular;
        if (tile.label.font != font) tile.label.font = font;
        if (large) {
            tile.label.numberOfLines = 0;
            CGFloat text = [tile.label sizeThatFits:CGSizeMake(MAX(1, w - 72), CGFLOAT_MAX)].height;
            unit = MAX(unit, ceil(text) + 20);
        }
    }
    CGFloat dy = unit + kGap;
    for (NSUInteger i = 0; i < buttons.count; i++) {
        SGShortcutSlot slot = slots[i];
        unsigned column = rtl ? columns - slot.column - slot.width : slot.column;
        SGRootShortcut *tile = buttons[i];
        tile.span = slot.width;
        tile.placement = CGRectMake(origin.x + column * dx, origin.y + slot.line * dy,
                                    slot.width * dx - kGap, slot.height * dy - kGap);
    }
    return (SGShortcutMetrics){dx, dy, lines ? lines * dy - kGap : 0, columns};
}
