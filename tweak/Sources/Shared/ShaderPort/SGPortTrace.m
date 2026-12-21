#import "SGPortTrace.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Core/SGFileHash.h"

// One word can cross a line break. Keep the ink positions in the same
// coordinate system as the single rasterized passage, including RTL runs.
typedef struct {
    CGRect box;
    double start, end;
    BOOL rtl;
} TraceSpan;

static BOOL collectSpans(NSLayoutManager *layout, NSTextContainer *container, NSRange chars,
                         SGKaraokeWord *word, NSMutableData *spans) {
    NSRange glyphs = [layout glyphRangeForCharacterRange:chars actualCharacterRange:NULL];
    NSUInteger first = spans.length / sizeof(TraceSpan);
    CGFloat width = 0;
    while (glyphs.length) {
        NSRange row;
        [layout lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:&row];
        NSRange part = NSIntersectionRange(row, glyphs);
        if (!part.length) return NO;
        CGRect box = [layout boundingRectForGlyphRange:part inTextContainer:container];
        unsigned char level = 0;
        [layout getGlyphsInRange:NSMakeRange(part.location, 1) glyphs:NULL properties:NULL
                characterIndexes:NULL bidiLevels:&level];
        if (!CGRectIsEmpty(box)) {
            TraceSpan span = {box, 0, 0, (level & 1) != 0};
            [spans appendBytes:&span length:sizeof span];
            width += box.size.width;
        }
        glyphs.location += part.length;
        glyphs.length -= part.length;
    }
    if (width <= 0) return NO;
    TraceSpan *parts = spans.mutableBytes;
    double cursor = word.start;
    for (NSUInteger i = first; i < spans.length / sizeof(TraceSpan); ++i) {
        parts[i].start = cursor;
        cursor += (word.end - word.start) * parts[i].box.size.width / width;
        parts[i].end = cursor;
    }
    return YES;
}

// Typeset the entire line once so joined syllables, ligatures, wrapping and
// fallback scripts share the same baseline in the dim and illuminated layers.
static UIImage *traceMask(NSString *text, NSArray<SGKaraokeWord *> *words, NSMutableData *spans) {
    const CGFloat width = 422;
    NSTextStorage *storage = [[NSTextStorage alloc] initWithString:text];
    NSLayoutManager *layout = [NSLayoutManager new];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:CGSizeMake(width, CGFLOAT_MAX)];
    container.lineFragmentPadding = 0;
    [layout addTextContainer:container];
    [storage addLayoutManager:layout];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = NSTextAlignmentCenter;
    style.lineSpacing = 1;
    CGRect used;
    for (NSInteger em = 44; ; em -= 2) {
        [storage setAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:em weight:UIFontWeightBold],
                                NSParagraphStyleAttributeName:style, NSForegroundColorAttributeName:UIColor.whiteColor}
                         range:NSMakeRange(0, text.length)];
        [layout ensureLayoutForTextContainer:container];
        used = [layout usedRectForTextContainer:container];
        if (!CGRectIsEmpty(used) && CGRectGetMaxY(used) <= 142 && used.size.width <= width + 1) break;
        if (em <= 26) return nil;
    }
    NSUInteger cursor = 0;
    for (SGKaraokeWord *word in words) {
        if (cursor && !word.joined) cursor++;
        NSRange range = NSMakeRange(cursor, word.text.length);
        if (!collectSpans(layout, container, range, word, spans)) return nil;
        cursor = NSMaxRange(range);
    }
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = NO;
    CGSize size = CGSizeMake(width, ceil(CGRectGetMaxY(used)) + 2);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [layout drawGlyphsForGlyphRange:[layout glyphRangeForTextContainer:container] atPoint:CGPointZero];
    }];
}

static CGFloat smooth(double x) { return x * x * (3 - 2 * x); }

// Borrow just the cast of the image. A dark cover must never dim sung words.
static void traceInk(CGImageRef artwork, CGColorSpaceRef space, CGFloat *ink) {
    unsigned char pixel[4] = {0};
    CGContextRef sample = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (sample) {
        CGContextSetInterpolationQuality(sample, kCGInterpolationHigh);
        CGContextDrawImage(sample, CGRectMake(0, 0, 1, 1), artwork);
        CGContextRelease(sample);
    }
    CGFloat peak = MAX(pixel[0], MAX(pixel[1], pixel[2]));
    for (int i = 0; i < 3; ++i) ink[i] = 1 - .09 * (peak - pixel[i]) / MAX(48., peak);
}

static void drawTrace(CGContextRef c, UIImage *mask, NSData *spans, CGGradientRef edge,
                      const CGFloat *ink, double ms, double start, double end, double rate) {
    CGFloat enter = smooth(SGPortTraceProgress(ms, start - 65 * rate, start + 145 * rate));
    CGFloat leave = 1 - smooth(SGPortTraceProgress(ms, end - 165 * rate, end));
    if (enter * leave <= 0) return;

    CGContextSaveGState(c);
    CGFloat height = mask.size.height;
    CGRect bounds = (CGRect){CGPointZero, mask.size};
    // The card uses UIKit's top-left coordinates. Quartz masks are bottom-up.
    CGContextTranslateCTM(c, 29, round(474 - height * .5) + 3 * (1 - enter) - 3 * (1 - leave));
    CGContextTranslateCTM(c, 0, height);
    CGContextScaleCTM(c, 1, -1);
    CGContextClipToMask(c, bounds, mask.CGImage);
    CGContextScaleCTM(c, 1, -1);
    CGContextTranslateCTM(c, 0, -height);
    CGContextSetAlpha(c, enter * leave);
    CGContextSetRGBFillColor(c, 1, 1, 1, .31);
    CGContextFillRect(c, bounds);
    CGContextSetRGBFillColor(c, ink[0], ink[1], ink[2], 1);
    const TraceSpan *parts = spans.bytes;
    for (NSUInteger i = 0; i < spans.length / sizeof(TraceSpan); ++i) {
        TraceSpan part = parts[i];
        CGFloat fraction = SGPortTraceProgress(ms, part.start, part.end);
        if (fraction <= 0) continue;
        CGRect box = CGRectInset(part.box, -.5, 0);
        if (fraction >= 1) {
            CGContextFillRect(c, box);
            continue;
        }
        CGFloat feather = MIN(10., box.size.width * .27);
        CGFloat distance = fraction * (box.size.width + 2 * feather);
        CGFloat x = part.rtl ? CGRectGetMaxX(box) - distance : CGRectGetMinX(box) + distance;
        CGContextSaveGState(c);
        CGContextClipToRect(c, box);
        CGContextDrawLinearGradient(c, edge, CGPointMake(x + (part.rtl ? 2 : -2) * feather, 0),
            CGPointMake(x, 0), kCGGradientDrawsBeforeStartLocation);
        CGContextRestoreGState(c);
    }
    CGContextRestoreGState(c);
}

@implementation SGPortTrace {
    NSArray<SGKaraokeWord *> *_words;
    NSString *_text;
    SGPortCueClock _clock;
    NSInteger _endMs;
}

- (instancetype)initWithLine:(SGKaraokeLine *)line nextLead:(NSInteger)next
                       clock:(SGPortCueClock)clock estimates:(BOOL)estimates {
    if (!(self = [super init])) return nil;
    if (!isfinite(clock.rate) || clock.rate <= 0 || !line.words.count || line.words.count > 160 ||
        !(line.timing == SGKaraokeTimingWords || (estimates && line.timing == SGKaraokeTimingLine))) return nil;
    _text = SGKaraokeLineText(line);
    if (!_text.length || _text.length > 512 ||
        [_text rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet].location == NSNotFound) return nil;
    // Published words are immutable. Capture their array, never the mutable
    // translation or backing fields. Include each boundary in the cache key.
    _words = [line.words copy];
    NSMutableArray *signature = [NSMutableArray arrayWithObjects:_text, @(clock.rate), nil];
    NSInteger previous = -1;
    for (SGKaraokeWord *word in _words) {
        if (!word.text.length || word.start < 0 || word.start < previous || word.end <= word.start ||
            word.end > SGKaraokeMaxTimeMs) return nil;
        previous = word.start;
        [signature addObject:@[@(word.text.length), @(word.joined), @(word.start), @(word.end)]];
    }
    _clock = clock;
    _endMs = SGPortTraceEnd(_words.lastObject.end, next);
    if (_endMs - _words.firstObject.start < 300 * clock.rate) return nil;
    _sliceEndMs = SGPortTraceSliceEnd(MIN(line.start, _words.firstObject.start), _endMs, clock.positionMs, clock.rate);
    if (_sliceEndMs <= clock.positionMs) return nil;
    [signature addObject:@(_endMs)];
    [signature addObject:@(_sliceEndMs)];
    NSData *key = [NSJSONSerialization dataWithJSONObject:signature options:0 error:nil];
    if (!key) return nil;
    _identity = SGDataSHA256(key);
    return self;
}

- (BOOL)writeFile:(NSURL *)file artwork:(CGImageRef)artwork motion:(SGLyricsCardOverlay)motion
          current:(BOOL (^)(void))current {
    long endMs = MIN(_sliceEndMs, _words.lastObject.end);
    SGPortCueClock clock = _clock;
    BOOL (^fresh)(void) = ^BOOL{
        return current() && SGPortTraceFresh(clock, CACurrentMediaTime(), endMs);
    };
    if (!artwork || !fresh()) return NO;
    NSMutableData *spans = [NSMutableData data];
    UIImage *mask = traceMask(_text, _words, spans);
    if (!mask || !fresh()) return NO;
    // A request can follow the preview considerably later. Start from the
    // song clock at encoding time rather than replaying the start of the line.
    double rate = _clock.rate;
    double from = _clock.positionMs + (CACurrentMediaTime() - _clock.sampledAt) * rate * 1000.;
    double remaining = (_sliceEndMs - from) / (rate * 1000.);
    int32_t seconds = (int32_t)MIN(8., ceil(remaining + .5));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat ink[3];
    traceInk(artwork, space, ink);
    const CGFloat colors[] = { ink[0],ink[1],ink[2],1, ink[0],ink[1],ink[2],0 };
    CGGradientRef edge = CGGradientCreateWithColorComponents(space, colors, NULL, 2);
    CGColorSpaceRelease(space);
    if (!edge) return NO;
    const CGFloat *tint = ink;
    double start = _words.firstObject.start, end = _endMs;
    BOOL result = SGLyricsClipWriteTimedCard(file, artwork, seconds, ^(CGContextRef c, CGFloat phase) {
        double elapsed = phase * seconds * 1000.;
        if (motion) motion(c, elapsed / SGLyricsCardLoopMs);
        drawTrace(c, mask, spans, edge, tint, from + elapsed * rate, start, end, rate);
    }, fresh);
    CGGradientRelease(edge);
    return result;
}
@end
