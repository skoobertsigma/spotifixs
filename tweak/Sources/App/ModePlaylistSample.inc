#import "Redesigned/Kit/SGRHeaderInfo.h"

// Draw the same marks and controls as a playlist, using only the photo and
// track that the picker already holds. No playlist lookup or live controls.
@interface SGModePlaylistSample : UIView
- (void)showMode:(SGVisualMode)mode title:(NSString *)title artwork:(UIImage *)artwork
            song:(NSString *)song artist:(NSString *)artist;
@end

@implementation SGModePlaylistSample {
    SGVisualMode _mode;
    CAGradientLayer *_wash;
    CALayer *_plate, *_line;
    BOOL _plateContrast;
    UIImageView *_cover, *_thumb, *_dots;
    UILabel *_heading, *_song, *_artist;
    UIView *_actions, *_row;
    UIButton *_shuffle, *_play, *_more;
    BOOL _flat;
    NSString *_playLabel;
    CGFloat _playWidth;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _wash = [CAGradientLayer layer];
    _wash.locations = @[@0, @.56, @1];
    [self.layer addSublayer:_wash];
    _cover = [UIImageView new];
    _thumb = [UIImageView new];
    for (UIImageView *image in @[_cover, _thumb]) {
        image.clipsToBounds = YES;
        image.contentMode = UIViewContentModeScaleAspectFill;
        image.layer.cornerCurve = kCACornerCurveContinuous;
    }
    _heading = [UILabel new];
    _song = [UILabel new];
    _artist = [UILabel new];
    for (UILabel *label in @[_heading, _song, _artist]) label.adjustsFontForContentSizeCategory = YES;
    _dots = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis"]];
    _dots.contentMode = UIViewContentModeCenter;
    _row = [UIView new];
    for (UIView *view in @[_thumb, _song, _artist, _dots]) [_row addSubview:view];
    _line = [CALayer layer];
    _actions = [UIView new];
    _shuffle = [UIButton buttonWithType:UIButtonTypeCustom];
    _play = [UIButton buttonWithType:UIButtonTypeCustom];
    _more = [UIButton buttonWithType:UIButtonTypeCustom];
    [_shuffle setImage:[UIImage systemImageNamed:@"shuffle"] forState:UIControlStateNormal];
    [_more setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
    [_play setImage:[UIImage systemImageNamed:@"play.fill"] forState:UIControlStateNormal];
    _playLabel = [NSString stringWithFormat:@" %@ ", SGL(@"settings.artist.play.header", @"Play")];
    _play.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    CGFloat text = ceil([_playLabel sizeWithAttributes:@{NSFontAttributeName:_play.titleLabel.font}].width);
    _playWidth = MAX(148, text + 52);
    for (UIButton *button in @[_shuffle, _play, _more]) {
        button.userInteractionEnabled = NO;
        button.isAccessibilityElement = NO;
        [_actions addSubview:button];
    }
    for (UIView *view in @[_cover, _heading, _actions, _row]) [self addSubview:view];
    [self.layer addSublayer:_line];
    return self;
}

- (void)showMode:(SGVisualMode)mode title:(NSString *)title artwork:(UIImage *)artwork
            song:(NSString *)song artist:(NSString *)artist {
    _cover.image = _thumb.image = artwork;
    _heading.text = title;
    _song.text = song;
    _artist.text = artist;
    UIFont *heading = [UIFont systemFontOfSize:23 weight:UIFontWeightBold];
    if (SGInt(SGKeyAppFont, -1) == -1) heading = SGRModeLabelFontFor(mode, heading, UIFontWeightBold);
    _heading.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2]
        scaledFontForFont:heading maximumPointSize:30 compatibleWithTraitCollection:self.traitCollection];
    _song.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]
        scaledFontForFont:[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold]
        maximumPointSize:21 compatibleWithTraitCollection:self.traitCollection];
    _artist.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:14] maximumPointSize:18 compatibleWithTraitCollection:self.traitCollection];
    _flat = SGFlag(SGRKeyFlatHeaderButtons, NO);
    BOOL light = mode == SGModeAeroDay || mode == SGModeLunaXP;
    UIColor *paper = light ? UIColor.whiteColor : UIColor.blackColor;
    UIColor *ink = light ? SGColorRGB(0x082947) : UIColor.whiteColor;
    _heading.textColor = _song.textColor = _dots.tintColor = _shuffle.tintColor = _more.tintColor = ink;
    _artist.textColor = [ink colorWithAlphaComponent:.8];
    _play.tintColor = mode ? SGRModePlayInk(mode) : UIColor.blackColor;
    [_play setTitleColor:_play.tintColor forState:UIControlStateNormal];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wash.colors = @[(id)UIColor.clearColor.CGColor, (id)[paper colorWithAlphaComponent:.8].CGColor, (id)paper.CGColor];
    _line.backgroundColor = [ink colorWithAlphaComponent:.14].CGColor;
    if (_mode != mode) {
        [_line.sublayers.firstObject removeFromSuperlayer];
        _mode = mode;
        [_plate removeFromSuperlayer];
        _plate = nil;
    }
    [CATransaction commit];
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    // A window's contrast can propagate after the picker's system notification.
    if (previous.accessibilityContrast != self.traitCollection.accessibilityContrast) [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    if (w < 188 || h < 180) return;
    BOOL rtl = self.semanticContentAttribute == UISemanticContentAttributeForceRightToLeft;
    BOOL leading = SGRModePlaylistLeading(_mode);
    CGFloat inset = round(w * .065), content = w - 2 * inset;
    CGFloat first = ceil(_song.font.lineHeight), second = ceil(_artist.font.lineHeight);
    CGFloat rowHeight = MAX(66, first + second + 20);
    _row.frame = CGRectMake(inset - 8, h - rowHeight - 14, content + 16, rowHeight);
    CGFloat rowWidth = _row.bounds.size.width;
    _thumb.frame = CGRectMake(rtl ? rowWidth - 56 : 14, floor((rowHeight - 42)/2), 42, 42);
    _dots.frame = CGRectMake(rtl ? 12 : rowWidth - 40, 0, 28, rowHeight);
    _song.textAlignment = _artist.textAlignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    _song.frame = CGRectMake(rtl ? 44 : 66, floor((rowHeight - first - second)/2), rowWidth - 110, first);
    _artist.frame = CGRectMake(_song.frame.origin.x, CGRectGetMaxY(_song.frame), _song.bounds.size.width, second);
    // The live header keeps centered buttons in place in RTL. Its packed
    // rows mirror, and a Play label that cannot fit becomes a single glyph.
    CGFloat key = MIN(42, floor((content - 32)/3)), gap = 16;
    BOOL mirror = rtl && leading, compact = _playWidth + 2 * (key + gap) > content;
    CGFloat play = compact ? key : _playWidth, span = play + 2 * (key + gap);
    if (compact == (_play.currentTitle.length > 0))
        [_play setTitle:compact ? nil : _playLabel forState:UIControlStateNormal];
    CGFloat x = leading ? (rtl ? w - inset - span : inset) : round((w - span)/2);
    _actions.frame = CGRectMake(x, CGRectGetMinY(_row.frame) - 62, span, 52);
    _shuffle.frame = CGRectMake(mirror ? span - key : 0, (52 - key)/2, key, key);
    _more.frame = CGRectMake(mirror ? 0 : span - key, (52 - key)/2, key, key);
    _play.frame = CGRectMake(key + gap, (52 - key)/2, play, key);
    CGFloat titleHeight = ceil(_heading.font.lineHeight);
    _heading.textAlignment = leading ? (rtl ? NSTextAlignmentRight : NSTextAlignmentLeft) : NSTextAlignmentCenter;
    _heading.frame = CGRectMake(inset, CGRectGetMinY(_actions.frame) - titleHeight - 9, content, titleHeight);
    CGFloat space = CGRectGetMinY(_heading.frame) - 10;
    CGFloat side = MIN(146, MAX(0, floor(space - 6)));
    _cover.hidden = side < 38;
    _cover.frame = CGRectMake(round((w - side)/2), round((space - side)/2), side, side);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _cover.layer.cornerRadius = SGRModeCoverRadiusFor(_mode, side);
    _thumb.layer.cornerRadius = SGRModeCoverRadiusFor(_mode, 42);
    _wash.frame = self.bounds;
    BOOL increased = UIAccessibilityDarkerSystemColorsEnabled() ||
        self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    if (!_plate || (_mode && increased != _plateContrast)) {
        [_plate removeFromSuperlayer];
        _plateContrast = increased;
        if (_mode) {
            CAGradientLayer *plate = SGRModePlateFor(_mode, SGRModePlay);
            plate.colors = SGRModePlaylistPlayColors(plate.colors, _play.tintColor, increased);
            _plate = plate;
        } else {
            _plate = [CALayer layer];
            _plate.backgroundColor = UIColor.whiteColor.CGColor;
        }
        [_play.layer insertSublayer:_plate atIndex:0];
    }
    _plate.frame = _play.bounds;
    _plate.cornerRadius = SGRModeSurfaceRadiusFor(_mode, SGRModePlay, key);
    _line.frame = CGRectMake(CGRectGetMinX(_row.frame) + CGRectGetMinX(_song.frame),
                             CGRectGetMaxY(_row.frame) + 3, _song.bounds.size.width, .5);
    SGRModeConnectKeys(_actions, _flat ? SGModeNormal : _mode, _shuffle, _play, _more, YES);
    SGRModeMarkPlaying(_row, _row, _mode, _mode != SGModeNormal);
    SGRModeMarkSeparator(_line, _mode, rtl);
    [CATransaction commit];
}
@end
