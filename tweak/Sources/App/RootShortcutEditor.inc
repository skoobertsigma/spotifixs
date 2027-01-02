#import "RootShortcutPicker.inc"

@interface SGEditableShortcut : SGRootShortcut
@property (nonatomic, readonly) UIButton *minus, *grip;
@property (nonatomic) BOOL gripOnLeft;
@end

@implementation SGEditableShortcut {
    CAShapeLayer *_corner;
}

- (instancetype)initWithItem:(SGShortcutItem *)item {
    if (!(self = [super initWithItem:item])) return nil;
    self.accessibilityHint = SGL(@"settings.shortcuts.instructions", @"Drag a shortcut to move it. Drag its corner to resize it.");
    _minus = [UIButton buttonWithType:UIButtonTypeSystem];
    _minus.accessibilityLabel = SGL(@"settings.shortcuts.remove", @"Remove shortcut");
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightBold];
    [_minus setImage:[UIImage systemImageNamed:@"minus.circle.fill" withConfiguration:config] forState:UIControlStateNormal];
    _minus.tintColor = SGPagePrimary();
    _minus.backgroundColor = UIColor.clearColor;
    [self addSubview:_minus];
    _grip = [UIButton buttonWithType:UIButtonTypeCustom];
    _grip.accessibilityLabel = SGL(@"settings.shortcuts.resize", @"Resize shortcut");
    _corner = [CAShapeLayer layer];
    _corner.strokeColor = SGQuietText().CGColor;
    _corner.lineWidth = 3.5;
    _corner.fillColor = nil;
    _corner.lineCap = kCALineCapRound;
    _corner.actions = @{@"path": NSNull.null};
    [_grip.layer addSublayer:_corner];
    [self addSubview:_grip];
    return self;
}

// At the highest density the corner controls approach the center of
// the icon. Keep its center available to pick up or open the tile.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (!hit || hit == self) return hit;
    CGFloat dx = fabs(point.x - CGRectGetMidX(self.bounds));
    CGFloat dy = fabs(point.y - CGRectGetMidY(self.bounds));
    if (dx <= MIN(22, self.bounds.size.width / 4) && dy <= MIN(22, self.bounds.size.height / 4))
        return self;
    return hit;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL rtl = self.superview.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _minus.frame = CGRectMake(rtl ? w - 26 : -10, -10, 36, 36);
    CGFloat hit = MIN(44, floor(MIN(w, h) * .60));
    _grip.frame = CGRectMake(_gripOnLeft ? 0 : w - hit, h - hit, hit, hit);
    CGFloat x = _gripOnLeft ? 6 : hit - 6;
    CGFloat sign = _gripOnLeft ? 1 : -1;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(x + sign * 14, hit - 6)];
    [path addQuadCurveToPoint:CGPointMake(x, hit - 20) controlPoint:CGPointMake(x, hit - 6)];
    _corner.path = path.CGPath;
}
@end

// A quick flick on a tile scrolls the whole list. Only a deliberate hold
// picks it up. A drag begun on the corner belongs to the resize recognizer.
@interface SGShortcutScrollView : UIScrollView
@end
@implementation SGShortcutScrollView
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
    return [view isKindOfClass:UIControl.class] || [super touchesShouldCancelInContentView:view];
}
@end

@interface SGShortcutEditor : UIViewController <UIGestureRecognizerDelegate>
- (instancetype)initWithLayout:(SGShortcutLayout *)layout completion:(void (^)(SGShortcutLayout *))completion;
@end

@implementation SGShortcutEditor {
    SGShortcutLayout *_draft;
    void (^_completion)(SGShortcutLayout *);
    UIScrollView *_scroll;
    UILabel *_hint, *_columnsName;
    UISegmentedControl *_columns;
    UIBarButtonItem *_add;
    NSMutableArray<SGRootShortcut *> *_tiles;
    SGShortcutMetrics _metrics;
    BOOL _rtl;
    CGFloat _width, _top;
    SGEditableShortcut *_active;
    BOOL _resizing;
    NSUInteger _startIndex, _startWidth, _startHeight, _startSpan;
    NSArray<NSValue *> *_locations;
    CGPoint _startPoint, _startCenter;
    UIGestureRecognizer *_gesture;
    CADisplayLink *_edgeScroll;
    UISelectionFeedbackGenerator *_feedback;
}

- (instancetype)initWithLayout:(SGShortcutLayout *)layout completion:(void (^)(SGShortcutLayout *))completion {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _draft = layout.draft;
    _completion = [completion copy];
    self.title = SGL(@"settings.shortcuts.edit", @"Edit shortcuts");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SGPageBackground();
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(done)];
    _add = [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.shortcuts.add", @"Add shortcut")
        style:UIBarButtonItemStylePlain target:self action:@selector(add)];
    UIBarButtonItem *reset = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.counterclockwise"]
        style:UIBarButtonItemStylePlain target:self action:@selector(reset)];
    reset.accessibilityLabel = SGL(@"settings.shortcuts.reset", @"Restore default shortcuts");
    self.toolbarItems = @[reset, [UIBarButtonItem flexibleSpaceItem], _add];

    _scroll = [SGShortcutScrollView new];
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scroll.delaysContentTouches = NO;
    _scroll.canCancelContentTouches = YES;
    [self.view addSubview:_scroll];
    _columnsName = [UILabel new];
    _columnsName.text = SGL(@"settings.shortcuts.columns", @"Columns");
    _columnsName.textColor = SGPagePrimary();
    _columnsName.numberOfLines = 0;
    [_scroll addSubview:_columnsName];
    _columns = [[UISegmentedControl alloc] initWithItems:@[]];
    _columns.accessibilityLabel = _columnsName.text;
    [_columns addTarget:self action:@selector(columnsChanged) forControlEvents:UIControlEventValueChanged];
    [_scroll addSubview:_columns];
    _hint = [UILabel new];
    _hint.textColor = SGQuietText();
    _hint.numberOfLines = 0;
    [_scroll addSubview:_hint];
    _feedback = [UISelectionFeedbackGenerator new];
    _tiles = [NSMutableArray array];
    [self reloadTiles];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:NO animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (_active) [self finishDrag:YES];
}

- (void)cancel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)done {
    if (_active) [self finishDrag:NO];
    [_draft save];
    if (_completion) _completion(_draft);
    _completion = nil;
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)reset {
    if (_active) return;
    [_draft reset];
    [self reloadTiles];
    [_scroll setContentOffset:CGPointZero animated:!UIAccessibilityIsReduceMotionEnabled()];
}

- (void)add { [self pickReplacing:nil]; }

- (void)pickReplacing:(SGShortcutItem *)old {
    if (_active) return;
    NSArray *available = _draft.availableRows;
    if (!available.count) return;
    __weak typeof(self) weakSelf = self;
    SGShortcutPicker *picker = [[SGShortcutPicker alloc] initWithRows:available choose:^(SGModRow *row) {
        SGShortcutEditor *editor = weakSelf;
        if (!editor) return;
        [editor->_draft addRow:row replacing:old];
        [editor reloadTiles];
        [editor.view layoutIfNeeded];
        if (!old) [editor->_scroll scrollRectToVisible:editor->_tiles.lastObject.frame animated:NO];
    }];
    [self.navigationController setToolbarHidden:YES animated:YES];
    [self.navigationController pushViewController:picker animated:YES];
}

- (void)reloadTiles {
    for (SGRootShortcut *tile in _tiles) [tile removeFromSuperview];
    [_tiles removeAllObjects];
    for (SGShortcutItem *item in _draft.visibleItems) {
        SGEditableShortcut *tile = [[SGEditableShortcut alloc] initWithItem:item];
        [tile addTarget:self action:@selector(options:) forControlEvents:UIControlEventTouchUpInside];
        [tile.minus addTarget:self action:@selector(remove:) forControlEvents:UIControlEventTouchUpInside];
        [tile.grip addTarget:self action:@selector(gripTapped:) forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer *move = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
        move.minimumPressDuration = .17;
        move.delegate = self;
        [tile addGestureRecognizer:move];
        UIPanGestureRecognizer *size = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
        size.maximumNumberOfTouches = 1;
        size.delegate = self;
        [tile.grip addGestureRecognizer:size];
        [_scroll addSubview:tile];
        [_tiles addObject:tile];
    }
    [self updateControls];
    [self.view setNeedsLayout];
}

- (void)updateControls {
    _add.enabled = _draft.availableRows.count > 0;
    _hint.text = !_tiles.count ? SGL(@"settings.shortcuts.empty", @"Add a shortcut to get started.")
        : !_add.enabled ? SGL(@"settings.shortcuts.all_added", @"All available shortcuts are here.")
        : SGL(@"settings.shortcuts.instructions", @"Drag a shortcut to move it. Drag its corner to resize it.");
    _columns.enabled = _tiles.count && !SGAccessibilityTextSize();
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect space = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    if (space.size.width < 100) return;
    _scroll.frame = space;
    if (_active && fabs(_width - (space.size.width - 32)) > .5) [self finishDrag:YES];
    _width = space.size.width - 32;
    _rtl = self.view.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _columnsName.font = SGSectionHeaderFont();
    _hint.font = SGTitleFont();
    NSUInteger count = shortcutColumns(_width);
    if (_columns.numberOfSegments != count) {
        [_columns removeAllSegments];
        for (NSUInteger i = 0; i < count; i++) [_columns insertSegmentWithTitle:@(i + 1).stringValue atIndex:i animated:NO];
    }
    _columns.selectedSegmentIndex = SGAccessibilityTextSize() ? 0 : (NSInteger)MIN(_draft.columns, count) - 1;
    CGFloat title = ceil([_columnsName sizeThatFits:CGSizeMake(_width, CGFLOAT_MAX)].width);
    CGFloat control = MAX(110, count * 43);
    BOOL stack = SGAccessibilityTextSize() || title + control + 14 > _width;
    CGFloat h = stack ? ceil([_columnsName sizeThatFits:CGSizeMake(_width, CGFLOAT_MAX)].height) : 44;
    _columnsName.frame = CGRectMake(_rtl && !stack ? 16 + control + 12 : 16, 12, stack ? _width : _width - control - 12, h);
    _columns.frame = CGRectMake(stack || _rtl ? 16 : 16 + _width - control, stack ? 18 + h : 12, stack ? _width : control, 44);
    CGFloat hintHeight = ceil([_hint sizeThatFits:CGSizeMake(_width, CGFLOAT_MAX)].height);
    _hint.frame = CGRectMake(16, CGRectGetMaxY(_columns.frame) + 10, _width, hintHeight);
    _top = CGRectGetMaxY(_hint.frame) + 22;
    [self arrange:NO];
}

- (void)columnsChanged {
    if (_active || _columns.selectedSegmentIndex < 0) return;
    _draft.columns = (NSUInteger)_columns.selectedSegmentIndex + 1;
    [self arrange:YES];
}

- (void)arrange:(BOOL)animated {
    if (!_width) return;
    _metrics = placeShortcuts(_tiles, _draft.columns, _width, CGPointMake(16, _top), _rtl);
    CGSize content = CGSizeMake(_scroll.bounds.size.width, _top + _metrics.height + 24);
    if (!CGSizeEqualToSize(content, _scroll.contentSize)) _scroll.contentSize = content;
    void (^place)(void) = ^{
        for (SGRootShortcut *tile in self->_tiles) {
            if (tile == self->_active && !self->_resizing) continue;
            // Put the grip where the user can expand into the row. During
            // resizing its side stays fixed until the user lifts their finger.
            SGEditableShortcut *editable = (SGEditableShortcut *)tile;
            if (tile != self->_active) {
                CGFloat middle = CGRectGetMidX(tile.placement) - (16 + self->_width / 2);
                BOOL left = fabs(middle) < .5 ? self->_rtl : middle > 0;
                if (editable.gripOnLeft != left) {
                    editable.gripOnLeft = left;
                    [editable setNeedsLayout];
                }
            }
            if (!CGRectEqualToRect(tile.frame, tile.placement)) tile.frame = tile.placement;
        }
    };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) place();
    else [UIView animateWithDuration:.24 delay:0 usingSpringWithDamping:.88 initialSpringVelocity:0
        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
        animations:place completion:nil];
    if (!_active) [self updateAccessibility];
}

- (void)remove:(UIButton *)sender {
    if (_active) return;
    SGEditableShortcut *tile = (SGEditableShortcut *)sender.superview;
    [_draft removeItem:tile.item];
    [_tiles removeObject:tile];
    [tile removeFromSuperview];
    [self updateControls];
    [self arrange:YES];
    [self.view setNeedsLayout];
}

- (void)gripTapped:(UIButton *)sender { [self options:(SGEditableShortcut *)sender.superview]; }

// The same operations are available with a tap, Switch Control or VoiceOver.
// Use the actual on-screen spans, including a last tile that filled a row.
- (void)updateAccessibility {
    for (SGRootShortcut *tile in _tiles) {
        tile.accessibilityValue = [NSString stringWithFormat:SGL(@"settings.shortcuts.size", @"%ld wide by %ld tall"),
            (long)tile.span, (long)tile.item.height];
    }
    _scroll.accessibilityElements = [@[_columnsName, _columns, _hint] arrayByAddingObjectsFromArray:_tiles];
}

- (void)options:(SGEditableShortcut *)tile {
    if (_active || self.presentedViewController) return;
    NSUInteger i = [_tiles indexOfObjectIdenticalTo:tile];
    if (i == NSNotFound) return;
    NSString *dimensions = [NSString stringWithFormat:@"%@  %lu     %@  %lu",
        SGL(@"settings.shortcuts.width", @"Width"), (unsigned long)tile.span,
        SGL(@"settings.shortcuts.height", @"Height"), (unsigned long)tile.item.height];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:tile.item.row.title message:dimensions
        preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^action)(NSString *, void (^)(SGShortcutEditor *)) = ^(NSString *title, void (^change)(SGShortcutEditor *)) {
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *selected) {
            SGShortcutEditor *editor = weakSelf;
            if (!editor || ![editor->_tiles containsObject:tile]) return;
            change(editor);
            [editor arrange:YES];
        }]];
    };
    if (tile.span > 1) action(SGL(@"settings.shortcuts.narrower", @"Make narrower"), ^(SGShortcutEditor *editor) {
        tile.item.width = tile.span - 1;
    });
    if (tile.span < _metrics.columns) action(SGL(@"settings.shortcuts.wider", @"Make wider"), ^(SGShortcutEditor *editor) {
        tile.item.width = tile.span + 1;
    });
    if (tile.item.height > 1) action(SGL(@"settings.shortcuts.shorter", @"Make shorter"), ^(SGShortcutEditor *editor) {
        tile.item.height--;
    });
    if (tile.item.height < SGShortcutMaxHeight) action(SGL(@"settings.shortcuts.taller", @"Make taller"), ^(SGShortcutEditor *editor) {
        tile.item.height++;
    });
    if (i) action(SGL(@"settings.shortcuts.earlier", @"Move earlier"), ^(SGShortcutEditor *editor) {
        [editor moveTile:tile toIndex:i - 1];
    });
    if (i + 1 < _tiles.count) action(SGL(@"settings.shortcuts.later", @"Move later"), ^(SGShortcutEditor *editor) {
        [editor moveTile:tile toIndex:i + 1];
    });
    if (_add.enabled) action(SGL(@"settings.shortcuts.replace", @"Replace shortcut"), ^(SGShortcutEditor *editor) {
        [editor pickReplacing:tile.item];
    });
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"settings.shortcuts.remove", @"Remove shortcut")
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *selected) { [weakSelf remove:tile.minus]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = tile;
    sheet.popoverPresentationController.sourceRect = tile.bounds;
    SGPresentDark(sheet);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)moveTile:(SGEditableShortcut *)tile toIndex:(NSUInteger)index {
    [_draft moveItem:tile.item toIndex:index];
    [_tiles removeObjectIdenticalTo:tile];
    [_tiles insertObject:tile atIndex:index];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    return !_active && touch.view == gesture.view;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return other == _scroll.panGestureRecognizer && [gesture isKindOfClass:UIPanGestureRecognizer.class];
}

- (void)drag:(UIGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        if (_active || !_metrics.columns) return;
        _resizing = [gesture isKindOfClass:UIPanGestureRecognizer.class];
        _active = (SGEditableShortcut *)(_resizing ? gesture.view.superview : gesture.view);
        _gesture = gesture;
        _startIndex = [_tiles indexOfObjectIdenticalTo:_active];
        _startCenter = _active.center;
        _startPoint = [gesture locationInView:_scroll];
        _startWidth = _active.item.width;
        _startSpan = _active.span;
        _startHeight = _active.item.height;
        if (_resizing) {
            CGPoint delta = [(UIPanGestureRecognizer *)gesture translationInView:_scroll];
            _startPoint.x -= delta.x;
            _startPoint.y -= delta.y;
        } else {
            // Stable targets keep the tile under the finger from swapping back
            // and forth when two differently sized neighbors trade places.
            NSMutableArray *targets = [NSMutableArray arrayWithCapacity:_tiles.count];
            for (SGRootShortcut *tile in _tiles) [targets addObject:[NSValue valueWithCGRect:tile.placement]];
            _locations = targets;
        }
        [_scroll bringSubviewToFront:_active];
        _active.highlighted = NO;
        _active.layer.borderColor = SGAccentMark().CGColor;
        _active.layer.borderWidth = 2;
        _columns.enabled = NO;
        self.navigationController.modalInPresentation = YES;
        [_feedback selectionChanged];
    }
    if (gesture != _gesture) return;
    if (gesture.state == UIGestureRecognizerStateChanged || gesture.state == UIGestureRecognizerStateBegan) {
        [self followFinger];
    } else {
        [self finishDrag:gesture.state != UIGestureRecognizerStateEnded];
    }
}

- (void)followFinger {
    CGPoint point = [_gesture locationInView:_scroll];
    CGFloat dx = point.x - _startPoint.x, dy = point.y - _startPoint.y;
    if (_resizing) {
        NSInteger width = (NSInteger)_startSpan + lround((_active.gripOnLeft ? -dx : dx) / _metrics.dx);
        NSInteger height = (NSInteger)_startHeight + lround(dy / _metrics.dy);
        NSUInteger span = (NSUInteger)MAX(1, MIN((NSInteger)_metrics.columns, width));
        NSUInteger rows = (NSUInteger)MAX(1, MIN(SGShortcutMaxHeight, height));
        NSUInteger stored = span == _startSpan ? _startWidth : span;
        if (stored != _active.item.width || rows != _active.item.height) {
            _active.item.width = stored;
            _active.item.height = rows;
            [self arrange:YES];
            [_feedback selectionChanged];
        }
    } else {
        _active.center = CGPointMake(_startCenter.x + dx, _startCenter.y + dy);
        NSUInteger target = NSNotFound;
        for (NSUInteger i = 0; i < _locations.count; i++) {
            if (CGRectContainsPoint(_locations[i].CGRectValue, point)) { target = i; break; }
        }
        if (target == NSNotFound && point.y > CGRectGetMaxY(_locations.lastObject.CGRectValue)) target = _tiles.count - 1;
        if (target != NSNotFound && _tiles[target] != _active) {
            [self moveTile:_active toIndex:target];
            [self arrange:YES];
            [_feedback selectionChanged];
        }
    }

    if ([self edgeVelocity] != 0) {
        if (!_edgeScroll) {
            _edgeScroll = [CADisplayLink displayLinkWithTarget:self selector:@selector(scrollEdge:)];
            [_edgeScroll addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        }
    } else [self stopEdgeScroll];
}

- (CGFloat)edgeVelocity {
    if (!_active) return 0;
    CGFloat y = [_gesture locationInView:_scroll].y - _scroll.contentOffset.y;
    CGFloat h = _scroll.bounds.size.height;
    if (y < 44 && _scroll.contentOffset.y > 0) return -MIN(1, (44 - y) / 44) * h;
    if (y > h - 44 && _scroll.contentOffset.y + h < _scroll.contentSize.height)
        return MIN(1, (y - h + 44) / 44) * h;
    return 0;
}

- (void)scrollEdge:(CADisplayLink *)clock {
    CGFloat speed = [self edgeVelocity];
    if (!speed || !self.view.window) { [self stopEdgeScroll]; return; }
    CGFloat end = MAX(0, _scroll.contentSize.height - _scroll.bounds.size.height);
    CGFloat next = _scroll.contentOffset.y + speed * (clock.targetTimestamp - clock.timestamp);
    _scroll.contentOffset = CGPointMake(0, MAX(0, MIN(end, next)));
    [self followFinger];
}

- (void)stopEdgeScroll {
    [_edgeScroll invalidate];
    _edgeScroll = nil;
}

- (void)finishDrag:(BOOL)cancelled {
    [self stopEdgeScroll];
    if (cancelled) {
        if (_resizing) {
            _active.item.width = _startWidth;
            _active.item.height = _startHeight;
        } else [self moveTile:_active toIndex:_startIndex];
    }
    _active.layer.borderWidth = 0;
    _active = nil;
    _gesture = nil;
    _locations = nil;
    self.navigationController.modalInPresentation = NO;
    _columns.enabled = _tiles.count && !SGAccessibilityTextSize();
    [self arrange:YES];
}
@end
