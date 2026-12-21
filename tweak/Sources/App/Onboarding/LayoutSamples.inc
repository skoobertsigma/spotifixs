// Included by LayoutChoice.m. Snapshot only the images and words Spotify has
// already displayed. Scrolling or reusing a cell must not change the comparison.
#import "Redesigned/Home/Home.h"
#import "Redesigned/Home/HomeArtwork.h"
#import "Redesigned/Home/HomeCaptions.inc"

@interface SGLayoutSample : NSObject
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, copy) NSString *title, *detail, *kind;
@property (nonatomic) NSInteger tone;
@end

@implementation SGLayoutSample
@end

// Sample once, from an already decoded cover. Darken the average to keep
// white captions legible even for an all-white record.
static NSInteger layoutTone(CGImageRef image) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef g = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!g) return 0x262626;
    CGContextSetInterpolationQuality(g, kCGInterpolationMedium);
    CGContextDrawImage(g, CGRectMake(0, 0, 1, 1), image);
    CGContextRelease(g);
    return ((20 + pixel[0] / 5) << 16) | ((20 + pixel[1] / 5) << 8) | (20 + pixel[2] / 5);
}

static SGLayoutSample *layoutSampleFromCard(UIView *card) {
    // HomeTopPicks and HomeTiles keep Spotify's originals at alpha zero.
    // Read those originals, skipping the replacement labels and any glyphs.
    __block UIImage *image = nil;
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(card, ^(UIView *part) {
        if ([part isKindOfClass:UIImageView.class] &&
            [part.superview.accessibilityIdentifier isEqualToString:@"Encore.ImageView"] && SGShownUnder(part, card)) {
            UIImage *cover = SGRHomeSquareCover((UIImageView *)part);
            if (cover.isSymbolImage || !cover.CGImage) return;
            CGFloat w = CGImageGetWidth(cover.CGImage), h = CGImageGetHeight(cover.CGImage);
            if (MIN(w, h) >= 40 && fabs(w - h) <= w * 0.05) image = cover;
        } else if ([part isKindOfClass:UILabel.class] && !part.accessibilityElementsHidden &&
                   ![part.accessibilityIdentifier containsString:@"SponsoredLabel"] && SGShownUnder(part, card)) {
            UILabel *label = (UILabel *)part;
            if (label.text.length) [labels addObject:label];
        }
    });
    if (!image || !labels.count) return nil;
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat y1 = SGFrameIn(a, card).origin.y, y2 = SGFrameIn(b, card).origin.y;
        return y1 < y2 ? NSOrderedAscending : y1 > y2 ? NSOrderedDescending : NSOrderedSame;
    }];
    SGLayoutSample *sample = [SGLayoutSample new];
    sample.image = image;
    NSString *title = labels[0].text, *detail = nil;
    if (labels.count > 1) detail = labels[1].text;
    if (labels.count > 2) detail = [detail stringByAppendingFormat:@" – %@", labels[2].text];
    sample.kind = SGRHomeSleeveCaption(&title, &detail, YES);
    sample.title = title;
    sample.detail = detail ?: @"";
    return sample;
}

static void appendLayoutSample(NSMutableArray<SGLayoutSample *> *samples, SGLayoutSample *sample) {
    if (!sample) return;
    for (SGLayoutSample *other in samples) {
        if (other.image.CGImage == sample.image.CGImage) return;
        // A shortcut can be a smaller copy of the same album, with no artist line.
        if ([other.title isEqualToString:sample.title] &&
            (!other.detail.length || !sample.detail.length || [other.detail isEqualToString:sample.detail])) return;
    }
    [samples addObject:sample];
}

static NSArray<SGLayoutSample *> *layoutSamples(void) {
    if (!NSThread.isMainThread) return @[];
    UIView *feed = SGRHomePreviewFeed();
    if (!feed || feed.hidden) return @[];
    const NSUInteger limit = 8;
    NSMutableArray<SGLayoutSample *> *samples = [NSMutableArray array];
    NSMutableArray<SGLayoutSample *> *shortcuts = [NSMutableArray array];
    SGFirstView(feed, ^BOOL(UIView *part) {
        BOOL card = [part.accessibilityIdentifier isEqualToString:@"Components.UI.HomeCard"];
        BOOL tile = shortcuts.count < limit && [part.accessibilityIdentifier isEqualToString:@"Shortcut.Card.Home"];
        if ((card || tile) && SGShownUnder(part, feed)) {
            appendLayoutSample(card ? samples : shortcuts, layoutSampleFromCard(part));
        }
        return samples.count == limit;
    });
    for (SGLayoutSample *tile in shortcuts) {
        if (samples.count == limit) break;
        appendLayoutSample(samples, tile);
    }
    for (SGLayoutSample *sample in samples) sample.tone = layoutTone(sample.image.CGImage);
    return [samples copy];
}
