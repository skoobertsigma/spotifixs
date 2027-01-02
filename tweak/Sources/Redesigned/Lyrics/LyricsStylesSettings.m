// A gallery card uses the same timed rows as the player. Only the visible
// part of the sample is built, and the held word is drawn once at a fixed time.
#import "Settings/SGModPage.h"
#import "Redesigned/Kit/SGRPalette.h"
#import "SGRKaraokeViewPrivate.h"

@interface SGRLyricsPreviewView : UIView
@property (nonatomic, strong) SGRLyricsPreviewOptions *sample;
@end

@implementation SGRLyricsPreviewOptions

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _look = SGRLyricsLookNow();
    _drawingStyle = SGRLyricsDrawingStyleForID(SGRLyricsStyleNow());
    _colorMode = SGRLyricsColorModeNow();
    // Give "Follow the cover" a representative hue even with no artwork loaded.
    _cover = SGRNonTokenRGB(.32, .19, .30);
    _weight = -1;
    return self;
}

- (UIView *)viewWithSize:(CGSize)size {
    SGRLyricsPreviewView *view = [[SGRLyricsPreviewView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    view.sample = self;
    [view setNeedsLayout];
    return view;
}

@end

@implementation SGRLyricsPreviewView {
    UIView *_lines;
    CGSize _drawnSize;
}

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    CAGradientLayer *field = (id)self.layer;
    field.startPoint = CGPointMake(0.2, 0);
    field.endPoint = CGPointMake(0.8, 1);
    _lines = [UIView new];
    [self addSubview:_lines];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size, _drawnSize) || !_sample || size.width <= 2 * kMargin || size.height <= 0) return;
    _drawnSize = size;
    [UIView performWithoutAnimation:^{
        [self drawSampleInSize:size];
    }];
}

- (void)drawSampleInSize:(CGSize)size {
    CAGradientLayer *field = (id)self.layer;
    field.colors = @[(id)_sample.cover.CGColor, (id)SGRNonTokenRGB(.13, .13, .25).CGColor, (id)SGRNonTokenRGB(.06, .18, .23).CGColor];
    for (UIView *line in _lines.subviews) [line removeFromSuperview];
    _lines.frame = self.bounds;
    CGFloat edge = 0.1;
    CAGradientLayer *fade = [CAGradientLayer layer];
    fade.frame = _lines.bounds;
    fade.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.whiteColor.CGColor,
                    (id)UIColor.whiteColor.CGColor, (id)UIColor.clearColor.CGColor];
    fade.locations = @[@0, @(edge), @(1 - edge), @1];
    _lines.layer.mask = fade;

    SGRLyricsLook look = _sample.look;
    SGRKaraokeStyle *style = [[SGRKaraokeStyle alloc] initWithPreview:_sample];
    style.duet = _sample.weight < 0;
    NSArray<SGKaraokeLine *> *lines = style.duet ? SGRLyricsSampleLines() : SGRLyricsSampleLinesWithExtras();
    CGFloat width = size.width - 2 * kMargin;
    if (style.duet) width = floor(width * kVocalGroupShare);
    NSInteger count = (NSInteger)lines.count;
    NSInteger radius = karaokeContextRadius(look.context);
    CGFloat height = [UIFont systemFontOfSize:look.size weight:UIFontWeightBold].lineHeight;
    CGFloat anchor = karaokeAnchor(look.anchor, size.height, height, 0, edge);
    // Repeat the short sample on either side so "3 lines each side" and
    // "All lines" show their different treatment of the fourth line.
    for (NSInteger direction = 1; direction >= -1; direction -= 2) {
        CGFloat y = direction > 0 ? anchor : anchor - look.spacing;
        for (NSInteger distance = direction > 0 ? 0 : 1; distance <= 2 * count; distance++) {
            if (direction > 0 ? y >= size.height : y <= 0) break;
            NSInteger index = (1 + direction * distance + 2 * count) % count;
            style.waitingSample = distance != 0;
            SGRKaraokeLineView *row = [[SGRKaraokeLineView alloc] initWithLine:lines[index] width:width style:style
                                                                       under:nil blurred:NO sweepsEstimates:NO];
            CGFloat h = row.bounds.size.height;
            if (!distance) {
                // Keep all three texts visible on a short landscape card.
                y = anchor = MIN(anchor, MAX(size.height * edge, size.height * (1 - edge) - h));
                row.active = YES;
                [row showTime:5360];
            } else {
                row.transform = CGAffineTransformMakeScale(kDimScale, kDimScale);
                row.alpha = distance <= radius ? 1 : 0.16;
                CGFloat steps = distance + (direction < 0 ? kBlurBehind : kBlurAhead);
                [row setFrozenBlur:MIN(steps, kMaxBlur) * look.blur];
            }
            row.center = CGPointMake(row.right ? size.width - kMargin : kMargin, y + direction * h / 2);
            [_lines addSubview:row];
            y += direction * (h + look.spacing);
        }
    }
}

@end

UIViewController *SGRLyricsStylesSettingsPage(void) {
    NSArray<NSString *> *identifiers = SGRLyricsStyleIDs();
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:identifiers.count];
    for (NSString *identifier in identifiers) [names addObject:SGRLyricsStyleName(identifier)];
    SGModRow *row = SGMenuRow(SGL(@"settings.lyricsstyle.title", @"Lyrics styles"), names,
        ^NSString *{ return SGRLyricsStyleName(SGRLyricsStyleNow()); },
        ^(NSInteger index) { SGRSetLyricsStyle(identifiers[index]); });
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) {
        SGRLyricsPreviewOptions *sample = [SGRLyricsPreviewOptions new];
        sample.drawingStyle = SGRLyricsDrawingStyleForID(identifiers[index]);
        return [sample viewWithSize:size];
    };
    return SGVisualChoicePage(row, NSNotFound);
}
