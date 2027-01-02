#import "SGLockScreenSample.h"

NSString *const SGLockSampleTitle = @"Paper Lanterns", *const SGLockSampleArtist = @"The Quiet Harbor";
const SGLockSampleLine SGLockSampleLines[] = {
    {@"We hung our wishes on paper lanterns", @"and watched them drift across the bay", @"Colgamos nuestros deseos en farolillos de papel"},
    {@"and watched them drift across the bay", @"Every light a little promise", @"y los vimos flotar por la bahía"},
    {@"Every light a little promise", @"the morning couldn't take away", @"Cada luz, una pequeña promesa"},
};

@implementation SGLockScreenSample {
    UILabel *_clock, *_date;
    UIView *_card, *_home;
    CAGradientLayer *_dusk;
}

- (instancetype)initWithSize:(CGSize)size card:(UIView *)card {
    if (!(self = [super initWithFrame:(CGRect){CGPointZero, size}])) return nil;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _dusk = [CAGradientLayer layer];
    _dusk.colors = @[(id)[UIColor colorWithRed:.10 green:.15 blue:.32 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.39 green:.29 blue:.56 alpha:1].CGColor,
                     (id)[UIColor colorWithRed:.12 green:.09 blue:.21 alpha:1].CGColor];
    _dusk.startPoint = CGPointMake(.15, 0);
    _dusk.endPoint = CGPointMake(.85, 1);
    [self.layer addSublayer:_dusk];
    _wallpaper = [UIImageView new];
    _wallpaper.contentMode = UIViewContentModeScaleAspectFill;
    _picture = [UIImageView new];
    _picture.clipsToBounds = YES;
    _picture.layer.cornerCurve = kCACornerCurveContinuous;
    _date = [UILabel new];
    _clock = [UILabel new];
    // One localized snapshot. A card never owns a time source or observes the app.
    NSDate *now = NSDate.date;
    NSDateFormatter *formatter = [NSDateFormatter new];
    [formatter setLocalizedDateFormatFromTemplate:@"EEEEdMMMM"];
    _date.text = [formatter stringFromDate:now];
    [formatter setLocalizedDateFormatFromTemplate:@"jmm"];
    formatter.dateFormat = [[formatter.dateFormat stringByReplacingOccurrencesOfString:@"a" withString:@""]
                            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _clock.text = [formatter stringFromDate:now];
    for (UILabel *label in @[_date, _clock]) {
        label.textAlignment = NSTextAlignmentCenter;
        label.textColor = [UIColor colorWithWhite:1 alpha:.92];
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = .55;
    }
    _card = card;
    _home = [UIView new];
    _home.backgroundColor = [UIColor colorWithWhite:1 alpha:.8];
    _home.layer.cornerRadius = 2.5;
    for (UIView *view in @[_wallpaper, _picture, _date, _clock, _card, _home]) [self addSubview:view];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _dusk.frame = self.bounds;
    [CATransaction commit];
    // A still of a breathing background can already carry a scale transform.
    _wallpaper.bounds = (CGRect){CGPointZero, self.bounds.size};
    _wallpaper.center = CGPointMake(w / 2, h / 2);
    CGFloat scale = MIN(1.3, MIN(w / 380, h / 780));
    _date.font = [UIFont systemFontOfSize:18 * scale weight:UIFontWeightSemibold];
    UIFontDescriptor *rounded = [[UIFont systemFontOfSize:84 * scale weight:UIFontWeightSemibold].fontDescriptor
                                 fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    _clock.font = [UIFont fontWithDescriptor:rounded size:84 * scale];
    _date.frame = CGRectMake(w * .05, h * .045, w * .9, 23 * scale);
    _clock.frame = CGRectMake(0, CGRectGetMaxY(_date.frame) - 5 * scale, w, 94 * scale);
    _home.frame = CGRectMake(w * .33, h - MIN(16, h * .045), w * .34, 5);

    CGFloat width = MIN(448, w * .93);
    CGSize fits = [_card systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                      withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat height = MIN(160, ceil(fits.height));
    CGFloat top = MIN(h * .68, h * .94 - height);
    _card.frame = CGRectMake((w - width) / 2, top, width, height);
    // Preserve the clip's full 3:4 canvas. In shorter windows, fit its
    // lyric-safe region between the clock and the media controls.
    CGFloat start = CGRectGetMaxY(_clock.frame);
    CGFloat span = MAX(0, top - start);
    CGFloat side = _squareCover ? MIN(w * .82, span * .87) : MIN(w, span * .94);
    CGFloat depth = _squareCover ? side : side * 4 / 3;
    _picture.frame = CGRectMake((w - side) / 2, start + (span - depth) / 2, side, depth);
    _picture.layer.cornerRadius = _squareCover ? side * .064 : 0;
}
@end
