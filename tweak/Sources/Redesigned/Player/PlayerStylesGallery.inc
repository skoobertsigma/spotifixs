// One page is the card width plus the gap. Let a drag start on either
// exposed neighbor without changing UIKit's native paging distance.
@interface SGRStylePages : UIScrollView
@end

@implementation SGRStylePages
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint(self.superview.bounds, [self convertPoint:point toView:self.superview]);
}
@end

@interface SGRStyleGallery : UIView <UIScrollViewDelegate>
@property (nonatomic) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onSet)(NSInteger index);
@property (nonatomic, copy) void (^onBack)(void);
@property (nonatomic, strong) UIMenu *options;
@property (nonatomic, copy) UIView *(^makePreview)(NSInteger index, CGSize size);
- (void)reloadPreviews;
@end

@implementation SGRStyleGallery {
    UILabel *_heading, *_name;
    UIButton *_back, *_edit, *_apply;
    UIPageControl *_dots;
    UIView *_viewport;
    SGRStylePages *_pages;
    UIView *_cards[3];
    CGSize _phone;
    CGFloat _scale, _stride;
    BOOL _rtl, _positioning;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.blackColor;
    self.accessibilityViewIsModal = YES;
    self.accessibilityIdentifier = @"spotifix.player.styles";

    _heading = [UILabel new];
    _name = [UILabel new];
    for (UILabel *label in @[_heading, _name]) {
        label.textAlignment = NSTextAlignmentCenter;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .7;
        label.adjustsFontForContentSizeCategory = YES;
        [self addSubview:label];
    }
    _heading.text = SGL(@"player.styles.title", @"Styles");
    _heading.textColor = UIColor.whiteColor;
    _heading.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
        scaledFontForFont:[UIFont systemFontOfSize:20 weight:UIFontWeightBold] maximumPointSize:28];
    _heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    _name.textColor = [UIColor colorWithWhite:.72 alpha:1];
    _name.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:14 weight:UIFontWeightMedium] maximumPointSize:20];

    _viewport = [UIView new];
    _viewport.clipsToBounds = YES;
    _viewport.accessibilityElementsHidden = YES;
    [self addSubview:_viewport];
    _pages = [SGRStylePages new];
    _pages.clipsToBounds = NO;
    _pages.pagingEnabled = YES;
    _pages.showsHorizontalScrollIndicator = NO;
    _pages.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _pages.delegate = self;
    [_viewport addSubview:_pages];
    for (NSInteger slot = 0; slot < 3; slot++) {
        UIView *card = _cards[slot] = [UIView new];
        card.userInteractionEnabled = NO;
        card.clipsToBounds = YES;
        card.layer.cornerCurve = kCACornerCurveContinuous;
        [_pages addSubview:card];
    }

    _dots = [UIPageControl new];
    _dots.numberOfPages = SGRStyleCount();
    _dots.currentPageIndicatorTintColor = UIColor.whiteColor;
    _dots.pageIndicatorTintColor = [UIColor colorWithWhite:.4 alpha:1];
    [_dots addTarget:self action:@selector(choosePage) forControlEvents:UIControlEventValueChanged];
    [self addSubview:_dots];

    _back = [UIButton buttonWithType:UIButtonTypeSystem];
    _edit = [UIButton buttonWithType:UIButtonTypeSystem];
    _apply = [UIButton buttonWithType:UIButtonTypeSystem];
    for (UIButton *button in @[_back, _edit, _apply]) {
        button.backgroundColor = [UIColor colorWithWhite:button == _apply ? .19 : .13 alpha:1];
        button.tintColor = UIColor.whiteColor;
        button.layer.cornerCurve = kCACornerCurveContinuous;
        button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        button.titleLabel.adjustsFontForContentSizeCategory = YES;
        button.titleLabel.adjustsFontSizeToFitWidth = YES;
        button.titleLabel.minimumScaleFactor = .55;
        [self addSubview:button];
    }
    _back.accessibilityLabel = SGL(@"menu.dropdown.back", @"Back");
    [_back setImage:[UIImage systemImageNamed:@"chevron.backward"] forState:UIControlStateNormal];
    [_back addTarget:self action:@selector(goBack) forControlEvents:UIControlEventTouchUpInside];
    [_edit setTitle:SGL(@"player.styles.edit", @"Edit") forState:UIControlStateNormal];
    _edit.showsMenuAsPrimaryAction = YES;
    [_apply setTitle:SGL(@"player.styles.set", @"Set") forState:UIControlStateNormal];
    [_apply addTarget:self action:@selector(applyChoice) forControlEvents:UIControlEventTouchUpInside];
    self.accessibilityElements = @[_back, _heading, _dots, _edit, _apply];
    self.selectedIndex = 0;
    return self;
}

- (void)setOptions:(UIMenu *)options {
    _options = options;
    _edit.menu = options;
    _edit.enabled = options.children.count > 0;
}

- (void)goBack { if (_onBack) _onBack(); }
- (BOOL)accessibilityPerformEscape { [self goBack]; return YES; }
- (void)applyChoice { if (_onSet) _onSet(_selectedIndex); }
- (void)choosePage { self.selectedIndex = _dots.currentPage; }

// Mirror the physical pages only. The names, page control and saved index
// all stay in the same logical order.
- (NSInteger)mirrored:(NSInteger)index {
    return _rtl ? SGRStyleCount() - 1 - index : index;
}

- (void)fillCards {
    if (!_makePreview || _stride <= 0) return;
    NSInteger center = [self mirrored:_selectedIndex];
    for (NSInteger page = center - 1; page <= center + 1; page++) {
        if (page < 0 || page >= SGRStyleCount()) continue;
        UIView *card = _cards[page % 3];
        NSInteger index = [self mirrored:page];
        if (card.tag == index + 1) continue;
        [card.subviews.firstObject removeFromSuperview];
        card.tag = index + 1;
        card.bounds = CGRectMake(0, 0, _phone.width * _scale, _phone.height * _scale);
        card.center = CGPointMake((page + .5) * _stride, CGRectGetMidY(_pages.bounds));
        card.layer.cornerRadius = MIN(32, card.bounds.size.width * .10);
        UIView *sample = _makePreview(index, _phone);
        if (!sample) continue;
        sample.bounds = (CGRect){CGPointZero, _phone};
        sample.center = CGPointMake(CGRectGetMidX(card.bounds), CGRectGetMidY(card.bounds));
        sample.transform = CGAffineTransformMakeScale(_scale, _scale);
        [card addSubview:sample];
    }
}

- (void)reloadPreviews {
    for (NSInteger slot = 0; slot < 3; slot++) {
        [_cards[slot].subviews.firstObject removeFromSuperview];
        _cards[slot].tag = 0;
    }
    [self fillCards];
}

- (void)showIndex:(NSInteger)index {
    _selectedIndex = MAX(0, MIN(index, SGRStyleCount() - 1));
    _name.text = SGRStyleName(_selectedIndex);
    _dots.currentPage = _selectedIndex;
    _dots.accessibilityLabel = _name.text;
    [self fillCards];
}

- (void)setSelectedIndex:(NSInteger)index {
    [self showIndex:index];
    if (_stride > 0) _pages.contentOffset = CGPointMake([self mirrored:_selectedIndex] * _stride, 0);
}

- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (_positioning || _stride <= 0) return;
    NSInteger page = lround(scroll.contentOffset.x / _stride);
    if (page >= 0 && page < SGRStyleCount() && page != [self mirrored:_selectedIndex])
        [self showIndex:[self mirrored:page]];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w < 120 || h < 180) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat title = ceil(_heading.font.lineHeight), sub = ceil(_name.font.lineHeight);
    CGFloat header = MAX(52, title + sub + 8), button = MIN(60, MAX(44, ceil(_apply.titleLabel.font.lineHeight + 18)));
    CGFloat center = CGRectGetMidX(safe), top = CGRectGetMinY(safe), end = CGRectGetMaxY(safe) - button - 6;
    CGFloat margin = MIN(44, w * .075), half = floor((w - 2 * margin - 8) / 2);
    _back.frame = CGRectMake(rtl ? CGRectGetMaxX(safe) - 56 : CGRectGetMinX(safe) + 12, top + (header - 44) / 2, 44, 44);
    _back.layer.cornerRadius = 22;
    CGFloat headingY = top + (header - title - sub) / 2;
    _heading.frame = CGRectMake(CGRectGetMinX(safe) + 58, headingY, w - 116, title);
    _name.frame = CGRectMake(CGRectGetMinX(safe) + 58, headingY + title, w - 116, sub);
    _edit.frame = CGRectMake(rtl ? center + 4 : center - half - 4, end, half, button);
    _apply.frame = CGRectMake(rtl ? center - half - 4 : center + 4, end, half, button);
    _edit.layer.cornerRadius = _apply.layer.cornerRadius = button / 2;
    _dots.frame = CGRectMake(CGRectGetMinX(safe), end - 44, w, 44);

    CGFloat available = MAX(1, end - 44 - top - header - 6);
    CGSize phone = self.bounds.size;
    if (phone.width > 560 || phone.height < phone.width * 1.45) phone = CGSizeMake(390, 844);
    CGFloat scale = MIN(w * .74 / phone.width, available / phone.height);
    CGFloat stride = round(phone.width * scale + MIN(18, w * .045));
    CGFloat viewport = MIN(w, stride * 1.32);
    _viewport.frame = CGRectMake(center - viewport / 2, top + header + 6, viewport, available);
    CGRect pageFrame = CGRectMake((viewport - stride) / 2, 0, stride, available);
    if (CGSizeEqualToSize(_phone, phone) && _scale == scale && _rtl == rtl && CGRectEqualToRect(_pages.frame, pageFrame)) return;
    _positioning = YES;
    _phone = phone;
    _rtl = rtl;
    _scale = scale;
    _stride = stride;
    _pages.frame = pageFrame;
    _pages.contentSize = CGSizeMake(stride * SGRStyleCount(), available);
    _pages.contentOffset = CGPointMake([self mirrored:_selectedIndex] * stride, 0);
    _positioning = NO;
    [self reloadPreviews];
}
@end
