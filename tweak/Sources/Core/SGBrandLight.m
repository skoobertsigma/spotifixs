#import "SGBrandLight.h"
#import "SGBrand.h"

@implementation SGBrandLightView {
    UIView *_bars[5];
    BOOL _live;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    for (int i = 0; i < 5; i++) {
        _bars[i] = [UIView new];
        _bars[i].backgroundColor = [UIColor colorWithWhite:1 alpha:0.52];
        _bars[i].layer.cornerRadius = 1.5;
        [self addSubview:_bars[i]];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    const CGFloat peaks[] = {6, 12, 16, 9, 5};
    for (int i = 0; i < 5; i++) {
        CGFloat h = _live ? peaks[i] : 3;
        _bars[i].frame = CGRectMake(i * 4, (self.bounds.size.height - h) / 2, 3, h);
    }
}

- (void)setLive:(BOOL)live animated:(BOOL)animated {
    if (_live == live) return;
    _live = live;
    void (^update)(void) = ^{
        for (int i = 0; i < 5; i++) {
            UIColor *color = i < 2 ? SGBrandMirror() : i < 4 ? SGBrandLilac() : SGBrandSpot();
            self->_bars[i].backgroundColor = live ? color : [UIColor colorWithWhite:1 alpha:0.52];
        }
        [self setNeedsLayout];
        [self layoutIfNeeded];
    };
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) update();
    else [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                         animations:update completion:nil];
}
@end
