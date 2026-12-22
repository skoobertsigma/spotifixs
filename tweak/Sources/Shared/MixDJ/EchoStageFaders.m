#import "EchoStageFaders.h"

// A column owns the entire touch target above its instrument button. Keep the
// same control and accessibility focus when the map opens into the full mixer.
@interface SGEchoBandFader : UIControl
@property (nonatomic) int level;
@property (nonatomic) BOOL expanded;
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
    _value.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
    _value.textAlignment = NSTextAlignmentCenter;
    _value.alpha = _knob.alpha = 0;
    for (UIView *part in @[_track, _fill, _knob, _value]) {
        part.userInteractionEnabled = NO;
        [self addSubview:part];
    }
    _track.layer.cornerRadius = _fill.layer.cornerRadius = 3;
    _knob.layer.cornerRadius = 10;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    self.exclusiveTouch = YES;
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
    _value.alpha = _knob.alpha = expanded ? 1 : 0;
    [self setNeedsLayout];
}

- (CGFloat)top { return _expanded ? 44 : 5; }
- (CGFloat)bottom { return MAX(self.top + 1, self.bounds.size.height - (_expanded ? 18 : 5)); }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat x = round(CGRectGetMidX(self.bounds)), top = self.top, bottom = self.bottom;
    CGFloat y = bottom - (bottom - top) * _level / 100;
    _track.frame = CGRectMake(x - 3, top - 3, 6, bottom - top + 6);
    _fill.frame = CGRectMake(x - 3, y - 3, 6, bottom - y + 6);
    _knob.frame = CGRectMake(x - 10, y - 15, 20, 30);
    _value.frame = CGRectMake(0, 0, self.bounds.size.width, 24);
}

- (void)follow:(UITouch *)touch {
    CGFloat y = [touch locationInView:self].y - _grabOffset;
    int level = SGEchoBound((int)lround(100 * (self.bottom - y) / (self.bottom - self.top)), 0, 100);
    if (level == _level) return;
    self.level = level;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    _initial = _level;
    // Grabbing the knob anywhere keeps the current level. Tapping the rail
    // jumps straight there and can continue as a drag.
    CGFloat delta = [touch locationInView:self].y - _knob.center.y;
    _grabOffset = fabs(delta) <= (_expanded ? 15 : 4) ? delta : 0;
    [self follow:touch];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [self follow:touch];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    if (touch) [self follow:touch];
    [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    self.level = _initial;
    [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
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
        [fader addTarget:self action:@selector(changed:) forControlEvents:UIControlEventValueChanged];
        [fader addTarget:self action:@selector(finished:) forControlEvents:UIControlEventEditingDidEnd];
        [self addSubview:fader];
        UIButtonConfiguration *style = [UIButtonConfiguration plainButtonConfiguration];
        style.contentInsets = NSDirectionalEdgeInsetsZero;
        UIButton *button = _buttons[i] = [UIButton buttonWithConfiguration:style primaryAction:nil];
        button.tag = i;
        [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:button];
        UILabel *title = _names[i] = [UILabel new];
        title.textAlignment = NSTextAlignmentCenter;
        title.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = .72;
        title.alpha = 0;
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
            self->_names[i].alpha = expanded ? 1 : 0;
            UIButtonConfiguration *style = self->_buttons[i].configuration;
            style.contentInsets = NSDirectionalEdgeInsetsMake(0, 0, expanded ? 20 : 0, 0);
            self->_buttons[i].configuration = style;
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
    CGFloat rail = MAX(0, height - (_expanded ? 60 : 44));
    for (int i = 0; i < SGEchoBands; i++) {
        _faders[i].frame = CGRectMake(i * width, 0, width, rail);
        _buttons[i].frame = CGRectMake(i * width, rail, width, height - rail);
        _names[i].frame = CGRectMake(1, height - rail - 22, MAX(0, width - 2), 18);
    }
}
@end
