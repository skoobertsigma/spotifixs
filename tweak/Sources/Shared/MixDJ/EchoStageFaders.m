#import "EchoStageFaders.h"
#import "EchoStageLayout.h"

// Keep the same control and accessibility focus when opening the full mixer.
@interface SGEchoBandFader : UIControl <UIGestureRecognizerDelegate>
@property (nonatomic) int level;
@property (nonatomic) BOOL expanded;
@property (nonatomic, readonly) BOOL adjusting;
@end

@implementation SGEchoBandFader {
    UIView *_track, *_fill, *_knob;
    UILabel *_value;
    CGFloat _grabOffset;
    int _initial;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:.16];
    _fill = [UIView new];
    _knob = [UIView new];
    _value = [UILabel new];
    _value.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightSemibold];
    _value.textAlignment = NSTextAlignmentCenter;
    _value.isAccessibilityElement = NO;
    for (UIView *part in @[_track, _fill, _knob, _value]) {
        part.userInteractionEnabled = NO;
        [self addSubview:part];
    }
    _track.layer.cornerRadius = _fill.layer.cornerRadius = 3;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    self.exclusiveTouch = YES;
    // UIControl tracking alone loses a vertical drag to the enclosing sheet.
    UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    drag.minimumPressDuration = 0;
    drag.allowableMovement = CGFLOAT_MAX;
    drag.delegate = self;
    [self addGestureRecognizer:drag];
    _level = -1;
    self.level = 100;
    return self;
}

- (void)tintColorDidChange {
    [super tintColorDidChange];
    _fill.backgroundColor = _knob.backgroundColor = _value.textColor = self.tintColor;
}

- (void)setLevel:(int)level {
    level = SGEchoBound(level, 0, 100);
    if (_level == level) return;
    _level = level;
    self.accessibilityValue = _value.text = [NSString stringWithFormat:@"%d%%", level];
    [self setNeedsLayout];
}

- (void)setExpanded:(BOOL)expanded {
    if (_expanded == expanded) return;
    _expanded = expanded;
    [self setNeedsLayout];
}

- (SGEchoRail)rail { return SGEchoRailFit(self.bounds.size.height, _expanded); }

- (void)layoutSubviews {
    [super layoutSubviews];
    SGEchoRail rail = self.rail;
    CGFloat x = round(CGRectGetMidX(self.bounds)), top = rail.top, bottom = rail.bottom;
    CGFloat y = SGEchoRailY(rail, _level);
    _track.frame = CGRectMake(x - 3, top - 3, 6, bottom - top + 6);
    _fill.frame = CGRectMake(x - 3, y - 3, 6, bottom - y + 6);
    _knob.layer.cornerRadius = _expanded ? 10 : 6;
    _knob.frame = _expanded ? CGRectMake(x - 10, y - 15, 20, 30) : CGRectMake(x - 11, y - 6, 22, 12);
    _value.frame = CGRectMake(0, 0, self.bounds.size.width, _expanded ? 24 : 18);
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return point.y >= CGRectGetMaxY(_value.frame) && [super pointInside:point withEvent:event];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (_adjusting || gesture.state != UIGestureRecognizerStatePossible) return NO;
    CGFloat y = [touch locationInView:self].y;
    _grabOffset = SGEchoRailOffset(self.rail, _level, y);
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    // Both the scroll view and the page sheet can pan. Only defer pans
    // above this rail, so the gaps and labels still scroll normally.
    return [other isKindOfClass:UIPanGestureRecognizer.class] && [self isDescendantOfView:other.view];
}

- (void)drag:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        _initial = _level;
        _adjusting = YES;
    }
    if (!_adjusting) return;
    BOOL cancelled = gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed;
    int level = cancelled ? _initial : SGEchoRailLevel(self.rail, [gesture locationInView:self].y, _grabOffset);
    BOOL changed = level != _level;
    self.level = level;
    if (cancelled || gesture.state == UIGestureRecognizerStateEnded) {
        _adjusting = NO;
        [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
    } else if (changed) [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)accessibilityIncrement {
    self.level += 5;
    [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
}

- (void)accessibilityDecrement {
    self.level -= 5;
    [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
}
@end

@implementation SGEchoStageFaders {
    SGEchoBandFader *_faders[SGEchoBands];
    UIButton *_buttons[SGEchoBands];
    UILabel *_names[SGEchoBands];
    NSInteger _selection;
    BOOL _expanded;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _selection = NSNotFound;
    for (int i = 0; i < SGEchoBands; i++) {
        SGEchoBandFader *fader = _faders[i] = [SGEchoBandFader new];
        fader.tag = i;
        fader.accessibilityIdentifier = [NSString stringWithFormat:@"echo.stage.fader.%d", i];
        [fader addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
        [fader addTarget:self action:@selector(finished:) forControlEvents:UIControlEventEditingDidEnd];
        [self addSubview:fader];
        UIButtonConfiguration *style = [UIButtonConfiguration plainButtonConfiguration];
        style.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, 19, 0);
        UIButton *button = _buttons[i] = [UIButton buttonWithConfiguration:style primaryAction:nil];
        button.tag = i;
        [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:button];
        UILabel *title = _names[i] = [UILabel new];
        title.textAlignment = NSTextAlignmentCenter;
        title.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = .72;
        title.isAccessibilityElement = NO;
        [button addSubview:title];
    }
    [self reloadSources];
    return self;
}

- (void)reloadSources {
    UIImageSymbolConfiguration *symbol = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    for (int i = 0; i < SGEchoBands; i++) {
        _names[i].text = _buttons[i].accessibilityLabel = _faders[i].accessibilityLabel = SGEchoBandName(i);
        UIButtonConfiguration *style = _buttons[i].configuration;
        style.image = [UIImage systemImageNamed:SGEchoBandSymbol(i) withConfiguration:symbol];
        _buttons[i].configuration = style;
    }
}

- (void)changed:(SGEchoBandFader *)fader {
    if (self.edited) self.edited(fader.tag, fader.level, NO);
}

- (void)finished:(SGEchoBandFader *)fader {
    if (self.edited) self.edited(fader.tag, fader.level, YES);
}

- (void)choose:(UIButton *)sender {
    if (self.selected) self.selected(sender.tag);
}

- (BOOL)adjusting {
    for (int i = 0; i < SGEchoBands; i++) if (_faders[i].adjusting) return YES;
    return NO;
}

- (void)showScene:(SGEchoScene)scene selection:(NSInteger)selection {
    for (int i = 0; i < SGEchoBands; i++) _faders[i].level = scene.point[i].level;
    if (_selection == selection) return;
    _selection = selection;
    UIColor *accent = [UIColor colorWithRed:.57 green:.9 blue:1 alpha:1];
    UIColor *normal = [UIColor colorWithWhite:1 alpha:selection < 0 ? .92 : .62];
    for (int i = 0; i < SGEchoBands; i++) {
        UIColor *ink = i == selection ? accent : normal;
        _faders[i].tintColor = _buttons[i].tintColor = _names[i].textColor = ink;
        _buttons[i].accessibilityTraits = UIAccessibilityTraitButton | (i == selection ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    if (_expanded == expanded) return;
    _expanded = expanded;
    void (^change)(void) = ^{
        for (int i = 0; i < SGEchoBands; i++) {
            self->_faders[i].expanded = expanded;
        }
        [self setNeedsLayout];
        [self layoutIfNeeded];
    };
    if (animated && !UIAccessibilityIsReduceMotionEnabled() && UIView.inheritedAnimationDuration == 0) {
        [UIView animateWithDuration:.45 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                         animations:change completion:nil];
    } else change();
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width / SGEchoBands, height = self.bounds.size.height;
    CGFloat rail = MAX(0, height - (_expanded ? 60 : 48));
    CGFloat target = SGEchoRailWidth(width);
    for (int i = 0; i < SGEchoBands; i++) {
        _faders[i].frame = CGRectMake(i * width + (width - target) / 2, 0, target, rail);
        _buttons[i].frame = CGRectMake(i * width, rail, width, height - rail);
        _names[i].frame = CGRectMake(1, height - rail - 22, MAX(0, width - 2), 18);
    }
}
@end
