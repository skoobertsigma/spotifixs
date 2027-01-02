// Asserts the line under the cover's fit and clock offline (Redesigned/Player/PlayerLyricFit.m): a line that fits,
// one that shrinks, one that splits into portions of whole words (word timed and not, syllable spans and CJK spans
// written without spaces), and the wait to the next transition at different speeds and delays, with held lines and
// overlapping lines, and the translation under the line (PlayerLyricLine.h): shown, absent, off, repeating the line,
// arriving late, and left out where the room does not hold it, and when the line takes Spotify's own preview's place
// (SGRPlayerHidesPreview). The contract's own numbers are asserted, not the
// constants that carry them. Exits 1 on any failure.
#import <UIKit/UIKit.h>
#import "Redesigned/Player/PlayerLyricFit.h"
#import "Redesigned/Player/PlayerStylesClock.h"
#import "Redesigned/Player/PlayerLyricLine.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Shared/ShaderPort/SGPortTrace.h"
#import "../harness-fail.h"

static const CGFloat kWidth = 200;
// The contract: the smallest share of the font before splitting.
static const CGFloat kMinScale = 0.85;

static UIFont *font(void) { return [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]; }

static CGFloat widthOf(NSString *text, CGFloat scale) {
    return [text sizeWithAttributes:@{NSFontAttributeName : SGRLyricFontAtScale(font(), scale)}].width;
}

// A word as a source times it: its own text, from `start` to `end`, joined to the one before when the source wrote
// them as one run (a syllable of a word it split, or a character of an unspaced script).
static SGKaraokeWord *word(NSString *text, NSInteger start, NSInteger end, BOOL joined) {
    SGKaraokeWord *one = [SGKaraokeWord new];
    one.text = text;
    one.start = start;
    one.end = end;
    one.joined = joined;
    return one;
}

// A line of `words` from `start` to `end`.
static SGKaraokeLine *makeWords(NSArray<SGKaraokeWord *> *words, NSInteger start, NSInteger end, BOOL wordTimed) {
    SGKaraokeLine *line = [SGKaraokeLine new];
    line.words = words;
    line.start = start;
    line.end = end;
    line.timing = wordTimed ? SGKaraokeTimingWords : SGKaraokeTimingLine;
    return line;
}

// Words of `texts`, one after another from `start` to `end`, as a word-timed line when `wordTimed` and with its words
// joined (no spaces between them, as an unspaced script's) when `joined`.
static SGKaraokeLine *makeLine(NSArray<NSString *> *texts, NSInteger start, NSInteger end, BOOL wordTimed,
                               BOOL joined) {
    NSMutableArray<SGKaraokeWord *> *words = [NSMutableArray array];
    NSInteger step = (end - start) / (NSInteger)MAX(texts.count, 1);
    for (NSUInteger i = 0; i < texts.count; i++) {
        [words addObject:word(texts[i], start + (NSInteger)i * step, start + (NSInteger)(i + 1) * step, joined)];
    }
    return makeWords(words, start, end, wordTimed);
}

// The real AVAssetWriter lives in the lyrics-clip harness. Inspect the
// production trace overlay here, before compression, with UIKit shaping.
BOOL SGLyricsClipWriteTimedCard(NSURL *file, CGImageRef card, int32_t seconds, SGLyricsCardOverlay draw,
                                BOOL (^current)(void)) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 480, 640, 8, 480 * 4, rgb,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    HARNESS_CHECK(c && seconds > 0 && seconds <= 8);
    unsigned char *pixels = CGBitmapContextGetData(c);
    // SGLyricsClip flips the bitmap context into UIKit coordinates before
    // calling the overlay. The same transform puts the ink in the lower band.
    CGContextTranslateCTM(c, 0, CGBitmapContextGetHeight(c));
    CGContextScaleCTM(c, 1, -1);
    // Seek past the first of two identical words. The first must be bright,
    // the second dim, and the clean tail must contain no glyphs at all.
    for (int frame = 0; frame < 2; frame++) {
        CGContextClearRect(c, CGRectMake(0, 0, 480, 640));
        draw(c, frame ? .999 : 0);
        unsigned left = 0, right = 0;
        for (int y = 0; y < 640; y++) {
            for (int x = 0; x < 480; x++) {
                unsigned alpha = pixels[(y * 480 + x) * 4 + 3];
                if (alpha) HARNESS_CHECK(y >= 400 && y <= 550);
                if (x < 240) left += alpha;
                else right += alpha;
            }
        }
        if (frame) HARNESS_CHECK(left == 0 && right == 0);
        else HARNESS_CHECK(right > 0 && left > right * 2);
    }
    CGContextRelease(c);
    return YES;
}

static void verifyLockTrace(void) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 1)];
    UIImage *art = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.blackColor setFill];
        UIRectFill(CGRectMake(0, 0, 1, 1));
    }];
    SGPortCueClock clock = {1200, CACurrentMediaTime(), 1};
    SGKaraokeLine *line = makeWords(@[word(@"moon", 0, 1000, NO), word(@"moon", 4000, 6000, NO)], 0, 6000, YES);
    SGPortTrace *trace = [[SGPortTrace alloc] initWithLine:line nextLead:6100 clock:clock estimates:NO];
    HARNESS_CHECK(trace && trace.sliceEndMs == 6100);
    HARNESS_CHECK(![trace writeFile:nil artwork:art.CGImage motion:nil current:^BOOL{ return NO; }]);
    HARNESS_CHECK([trace writeFile:nil artwork:art.CGImage motion:nil current:^BOOL{ return YES; }]);
    line.timing = SGKaraokeTimingLine;
    HARNESS_CHECK(![[SGPortTrace alloc] initWithLine:line nextLead:-1 clock:clock estimates:NO]);
    HARNESS_CHECK([[SGPortTrace alloc] initWithLine:line nextLead:-1 clock:clock estimates:YES]);
    line.timing = SGKaraokeTimingNone;
    HARNESS_CHECK(![[SGPortTrace alloc] initWithLine:line nextLead:-1 clock:clock estimates:YES]);
    line = makeWords(@[word(@"invalid", 1000, 500, NO)], 1000, 4000, YES);
    HARNESS_CHECK(![[SGPortTrace alloc] initWithLine:line nextLead:-1 clock:clock estimates:YES]);
}

static NSString *textOf(SGKaraokeLine *line) { return SGKaraokeLineText(line); }

static NSTimeInterval waitAtWidth(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger delay,
                                  double rate, CGFloat width, BOOL compact) {
    NSInteger boundary;
    NSInteger index = SGRLyricLineAt(lines, position - delay, compact, &boundary);
    if (index != NSNotFound) {
        NSArray<SGRLyricPortion *> *parts = SGRLyricPortionsInRows(lines[index], width, font(), compact ? 1 : 2);
        NSUInteger next = (NSUInteger)SGRLyricPortionAt(parts, position - delay) + 1;
        if (next < parts.count) boundary = MIN(boundary, parts[next].start);
    }
    return SGRLyricLineWait(boundary, position, delay, rate);
}

static NSTimeInterval waitFor(NSArray<SGKaraokeLine *> *lines, NSInteger position, NSInteger delay, double rate) {
    return waitAtWidth(lines, position, delay, rate, kWidth, NO);
}

// Older players do not answer the optional transport selectors.
@interface LineReport : NSObject
@property (nonatomic) BOOL isPlaying, isPaused;
@property (nonatomic) double playbackSpeed, position, positionAsOfTimestamp;
@end
@implementation LineReport
@end
@interface BufferingReport : LineReport
@property (nonatomic) BOOL isLoading, isBuffering;
@end
@implementation BufferingReport
@end

static LineReport *report;
static SPTPlayerState *SGPlayerState(void) { return (id)report; }
NSInteger SGKaraokeDelayMs(void) { return 0; }

// Keep the production timer and observer methods. A tick only needs to pick
// the visible compact line here, so changes can be checked without a window.
@interface SGRLyricLineView : NSObject
- (void)tick;
- (void)checkReports:(NSArray<SGKaraokeLine *> *)lines;
@end
@implementation SGRLyricLineView {
    NSTimer *_timer;
    BOOL _running, _fits, _timed, _armed;
    double _armedMs, _armedRate;
    NSInteger _armedUntilMs, _armedDelayMs;
    CFTimeInterval _armedAt;
    NSArray<SGKaraokeLine *> *_lines;
    NSInteger _index, _ticks;
}
- (BOOL)obscuredByPlayer { return NO; }
#include "line-clock.inc"

- (void)tick {
    ++_ticks;
    NSInteger position = SGPlayerClockPositionMs(SGPlayerState());
    NSInteger boundary;
    _index = SGRLyricLineAt(_lines, position, YES, &boundary);
    [self armTimerForBoundary:boundary position:position delay:0 at:CACurrentMediaTime()];
}

- (void)checkReports:(NSArray<SGKaraokeLine *> *)lines {
    _lines = lines;
    _running = _fits = _timed = YES;
    report = [LineReport new];
    report.isPlaying = YES;
    report.position = .995;  // Five milliseconds before the compact line clears.
    report.playbackSpeed = 1;
    [self tick];
    HARNESS_CHECK(_timer.valid && _armedUntilMs == 1000 && _index == 0);
    HARNESS_CHECK(SGPlayerClockPositionMs(nil) == -1);
    for (NSNumber *bad in @[@(-1), @(NAN), @(INFINITY), @(-INFINITY), @(1e100)]) {
        NSTimer *prior = _timer;
        report.position = bad.doubleValue;
        HARNESS_CHECK(SGPlayerClockPositionMs(SGPlayerState()) == -1);
        [self playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(!prior.valid && !_timer && !_armed && _index == 0);
        report.position = .995;
        [self playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(_timer.valid && _armedMs == 995 && _armedUntilMs == 1000);
    }
    for (NSNumber *speed in @[@0, @(-1), @(NAN), @(INFINITY), @(-INFINITY)]) {
        NSTimer *prior = _timer;
        report.playbackSpeed = speed.doubleValue;
        [self playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(!prior.valid && !_timer && _armed && _armedRate == 0 && _index == 0);
        NSInteger ticks = _ticks;
        [self playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(_ticks == ticks);
        report.playbackSpeed = .5;
        [self playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK(_timer.valid && _armedRate == .5 && _index == 0);
    }

    BufferingReport *state = [BufferingReport new];
    state.isPlaying = YES;
    state.position = report.position;
    state.playbackSpeed = 2;
    report = state;
    state.isLoading = YES;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == 0);
    state.isLoading = NO;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(_timer.valid && _armedRate == 2);

    // A change in buffering alone only sends a report. Even a small seek
    // should move the saved position without starting the timer.
    state.isBuffering = YES;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == 0);
    state.position = .996;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _armedMs == 996 && _index == 0);
    state.position = 1;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == NSNotFound);
    state.position = 1.5;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == 1);
    state.position = .995;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == 0);
    state.isBuffering = NO;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(_timer.valid && _armedRate == 2 && _armedUntilMs == 1000);
    state.isPaused = YES;
    state.positionAsOfTimestamp = 1.5;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == 1);
    _running = NO;
    state.isPaused = NO;
    [self playerStateDidReport:SGPlayerState()];
    HARNESS_CHECK(!_timer && _index == 1);
    report = nil;
}
@end

// Measure the actual two answers needed at a lyric handoff. Check every
// result first, then time alternating passes. Never gate on runner speed.
static void checkPublishedClock(NSUInteger count) {
    NSMutableArray *source = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) {
        NSInteger start = (NSInteger)i * 1800;
        if (i && i % 11 == 0) start -= 1800; // simultaneous voices
        if (i && i % 23 == 0) start -= 2400; // a late provider cue
        [source addObject:makeLine(@[@"one", @"two"], start, start + (i % 7 ? 1250 : 3900), YES, NO)];
    }
    NSArray *sheet = [source copy];
    enum { samples = 4096 };
    NSInteger positions[samples], expected[samples], deadlines[samples];
    uint32_t seed = 41;
    for (NSUInteger i = 0; i < samples; ++i) {
        seed = seed * 1664525u + 1013904223u;
        positions[i] = (NSInteger)(seed % (count * 1800 + 16000)) - 8000;
        expected[i] = SGKaraokeLeadLine(sheet, positions[i]);
        deadlines[i] = SGKaraokeMsToChange(sheet, positions[i], -1);
    }
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    NSInteger next;
    NSInteger first = SGKaraokePublishedLead(sheet, positions[0], &next);
    double setup = CFAbsoluteTimeGetCurrent() - start;
    HARNESS_CHECK(first == expected[0] && next == deadlines[0]);
    for (NSUInteger i = 0; i < samples; ++i) {
        NSInteger ms = positions[i];
        SGKaraokeLeadInterval span = SGKaraokePublishedInterval(sheet, ms);
        HARNESS_CHECK(span.index == expected[i] && span.from <= ms && span.until > ms);
        if (span.from != NSIntegerMin) HARNESS_CHECK(SGKaraokeLeadLine(sheet, span.from) == span.index);
        if (span.until != NSIntegerMax) HARNESS_CHECK(SGKaraokeLeadLine(sheet, span.until) != span.index);
        HARNESS_CHECK(SGKaraokePublishedLead(sheet, ms, &next) == expected[i] && next == deadlines[i]);
    }
    double costs[2] = {0,0};
    for (NSUInteger pass = 0; pass < 4; ++pass) {
        BOOL indexed = pass == 1 || pass == 2;
        start = CFAbsoluteTimeGetCurrent();
        for (NSUInteger i = 0; i < samples; ++i) {
            NSInteger ms = positions[i];
            NSInteger lead = indexed ? SGKaraokePublishedLead(sheet, ms, &next) : SGKaraokeLeadLine(sheet, ms);
            if (!indexed) next = SGKaraokeMsToChange(sheet, ms, -1);
            HARNESS_CHECK(lead == expected[i] && next == deadlines[i]);
        }
        costs[indexed] += CFAbsoluteTimeGetCurrent() - start;
    }
    printf("Lead + deadline, %lu lines, %u seeks per method: setup %.3f ms, scan %.3f ms, indexed %.3f ms\n",
        (unsigned long)count, 2u * samples, setup * 1000, costs[0] * 1000, costs[1] * 1000);
}

// Replay the same progression and seeks through the old scans, the shared
// index, and the production interval lookup. All three must agree. A visible
// change can be later than a lock-screen break, never earlier than a word.
static void checkStyleClock(NSUInteger count) {
    NSMutableArray<SGKaraokeLine *> *rows = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) {
        NSInteger t = i * 2100;
        SGKaraokeLine *line = makeLine(@[@"a", @"b", @"c", @"d", @"e"], t, t + (i % 7 ? 1800 : 3700), YES, NO);
        if (i % 3 == 1) line.backing = makeLine(@[@"a", @"b"], t + 730, t + 2570, YES, NO);
        [rows addObject:line];
    }
    NSArray<SGKaraokeLine *> *sheet = rows.copy;
    enum { samples = 4096 };
    NSInteger positions[samples];
    uint64_t checksums[3] = {0};
    double times[3] = {0};
    for (NSInteger i = 0; i < samples; i++)
        positions[i] = (i % 29 == 0 ? i * 24777 : i * 197) % ((NSInteger)count * 2100) - 500;
    for (NSInteger pass = 0; pass < 6; ++pass) {
        NSInteger method = pass < 3 ? pass : 5 - pass;
        SGKaraokeLeadInterval lead = {0};
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        for (NSInteger i = 0; i < samples; i++) {
            NSInteger ms = positions[i];
            if (!method) {
                lead.index = SGKaraokeLeadLine(sheet, ms);
                NSInteger wait = SGKaraokeMsToChange(sheet, ms, lead.index);
                lead.until = wait < 0 ? NSIntegerMax : ms + wait;
            } else lead = method == 1 ? SGKaraokePublishedInterval(sheet, ms) : SGRStyleLead(sheet, lead, ms);
            SGKaraokeLine *line = lead.index >= 0 ? sheet[lead.index] : nil;
            NSInteger until = lead.until;
            NSInteger part = SGRStyleWord(line.words, ms, &until);
            NSInteger echo = SGRStyleResponse(line.backing, YES, ms, &until);
            HARNESS_CHECK(until > ms);
            checksums[method] += (uint64_t)((lead.index + 1) * 64 + (part + 1) * 4 + echo + 1);
        }
        times[method] += CFAbsoluteTimeGetCurrent() - start;
    }
    HARNESS_CHECK(checksums[0] == checksums[1] && checksums[0] == checksums[2]);
    printf("Style clock %lu lines, %u samples: scans %.3f ms, index %.3f ms, interval %.3f ms\n",
        (unsigned long)count, 2u * samples, times[0] * 1000, times[1] * 1000, times[2] * 1000);
    // Replay every *scheduled* event. No jump may skip a visible change,
    // including a backing voice that outlasts the primary or several starts.
    SGKaraokeLeadInterval lead = {0};
    NSInteger next = -500, last = -1, wordIndex = -1, echoIndex = -1;
    while (next != NSIntegerMax) {
        NSInteger ms = next;
        lead = SGRStyleLead(sheet, lead, ms);
        HARNESS_CHECK(lead.index == SGKaraokeLeadLine(sheet, ms));
        SGKaraokeLine *line = lead.index >= 0 ? sheet[lead.index] : nil;
        next = lead.until;
        NSInteger part = SGRStyleWord(line.words, ms, &next);
        NSInteger echo = SGRStyleResponse(line.backing, YES, ms, &next);
        HARNESS_CHECK(next > ms);
        HARNESS_CHECK(ms == -500 || last != lead.index || wordIndex != part || echoIndex != echo);
        if (next != NSIntegerMax) {
            HARNESS_CHECK(SGKaraokeLeadLine(sheet, next - 1) == lead.index);
            NSInteger boundary = NSIntegerMax;
            HARNESS_CHECK(SGRStyleWord(line.words, next - 1, &boundary) == part);
            HARNESS_CHECK(SGRStyleResponse(line.backing, YES, next - 1, &boundary) == echo);
        }
        last = lead.index;
        wordIndex = part;
        echoIndex = echo;
    }
}

int main(void) {
    CGRect content = CGRectMake(32, 0, 329, 852);
    CGRect slot = SGRPlayerLineAboveBar(content, 520, 557, 17);
    HARNESS_CHECK(CGRectEqualToRect(slot, CGRectMake(32, 525, 329, 17)));
    HARNESS_CHECK(CGRectGetMaxY(SGRPlayerLineAboveBar(content, 520, 547, 17)) == 539);
    HARNESS_CHECK(CGRectIsNull(SGRPlayerLineAboveBar(content, 520, 546, 17)));
    HARNESS_CHECK(CGRectIsNull(SGRPlayerLineAboveBar(content, 840, 877, 17)));
    for (NSArray<NSNumber *> *metrics in @[@[@23,@18], @[@21,@17]]) {
        CGFloat row = metrics[0].doubleValue, translation = metrics[1].doubleValue;
        for (NSInteger count = 0; count <= 2; count++) {
            CGFloat tr = translation;
            HARNESS_CHECK(SGRPlayerCompactRows((count + 1) * row - .25, row, &tr) == count);
            tr = translation;
            HARNESS_CHECK(SGRPlayerCompactRows(count * row, row, &tr) == count && tr == 0);
        }
        CGFloat tr = translation;
        HARNESS_CHECK(SGRPlayerCompactRows(2 * row + translation - .25, row, &tr) == 2 && tr == 0);
        tr = translation;
        HARNESS_CHECK(SGRPlayerCompactRows(2 * row + translation, row, &tr) == 2 && tr == translation);
    }
    @autoreleasepool {
        checkPublishedClock(120);
        checkPublishedClock(512);
        checkStyleClock(120);
        checkStyleClock(512);
        verifyLockTrace();
        // The contract's own numbers, not the constants that carry them.
        HARNESS_CHECK(SGRLyricMinScale == 0.85);
        HARNESS_CHECK(SGRLyricMinWait == 0.02 && SGRLyricReportSlack == 100);

        // A line that fits is one portion at full size, and the same line, width and font is kept.
        SGKaraokeLine *shortLine = makeLine(@[ @"hold", @"me", @"close" ], 0, 3000, YES, NO);
        NSArray<SGRLyricPortion *> *fits = SGRLyricPortions(shortLine, kWidth, font());
        HARNESS_CHECK(fits.count == 1);
        HARNESS_CHECK(fits.firstObject.scale == 1);
        HARNESS_CHECK([fits.firstObject.text isEqualToString:textOf(shortLine)]);
        HARNESS_CHECK(SGRLyricPortions(shortLine, kWidth, font()) == fits);
        // A different width is measured for itself.
        HARNESS_CHECK(SGRLyricPortions(shortLine, 60, font()) != fits);
        // A different font is measured for itself: a new text size or Bold Text never reads the last font's portions.
        UIFont *larger = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
        HARNESS_CHECK(SGRLyricPortions(shortLine, kWidth, larger) != fits);
        UIFont *bold = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
        HARNESS_CHECK(SGRLyricPortions(shortLine, kWidth, bold) != fits);
        // A line an empty label has no width for yet is not measured.
        HARNESS_CHECK(SGRLyricPortions(shortLine, 0, font()).count == 1);
        HARNESS_CHECK(SGRLyricPortions(shortLine, 0, font()).firstObject.scale == 1);

        // A line just wider than one row uses its second row, at full size.
        NSString *tight = @"one two three four";
        SGKaraokeLine *tightLine = makeLine([tight componentsSeparatedByString:@" "], 0, 4000, NO, NO);
        CGFloat full = widthOf(textOf(tightLine), 1);
        CGFloat shrunkWidth = widthOf(textOf(tightLine), 0.88);
        NSArray<SGRLyricPortion *> *shrunk = SGRLyricPortions(tightLine, shrunkWidth, font());
        HARNESS_CHECK(shrunk.count == 1);
        HARNESS_CHECK(shrunk.firstObject.scale == 1);
        HARNESS_CHECK([shrunk.firstObject.text isEqualToString:textOf(tightLine)]);
        HARNESS_CHECK(full > shrunkWidth);
        SGKaraokeLine *wideWord = makeLine(@[@"extraordinary"], 0, 4000, NO, NO);
        SGRLyricPortion *alone = SGRLyricPortions(wideWord, widthOf(@"extraordinary", .9), font()).firstObject;
        HARNESS_CHECK(alone.scale >= kMinScale && alone.scale < 1 && [alone.text isEqual:@"extraordinary"]);

        // Far too narrow: successive portions of whole words, each one fitting at 85%, nothing dropped.
        NSString *longText = @"and every word I ever said comes back to me tonight";
        SGKaraokeLine *longLine = makeLine([longText componentsSeparatedByString:@" "], 1000, 5000, YES, NO);
        CGFloat narrow = 100;
        NSArray<SGRLyricPortion *> *split = SGRLyricPortions(longLine, narrow, font());
        HARNESS_CHECK(split.count > 1);
        NSMutableArray<NSString *> *kept = [NSMutableArray array];
        for (SGRLyricPortion *portion in split) {
            HARNESS_CHECK(portion.scale == 1);
            HARNESS_CHECK([portion.text boundingRectWithSize:CGSizeMake(narrow, CGFLOAT_MAX)
                  options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName:font()} context:nil].size.height <= 2 * ceil(font().lineHeight));
            [kept addObject:portion.text];
        }
        HARNESS_CHECK([[kept componentsJoinedByString:@" "] isEqualToString:textOf(longLine)]);

        // Word timed: the portion holding the word being sung, and the next one from its own first word.
        HARNESS_CHECK(SGRLyricPortionAt(split, 1000) == 0);
        HARNESS_CHECK(SGRLyricPortionAt(split, split[1].start - 1) == 0);
        HARNESS_CHECK(SGRLyricPortionAt(split, split[1].start) == 1);
        HARNESS_CHECK(SGRLyricPortionAt(split, 4999) == (NSInteger)split.count - 1);
        HARNESS_CHECK(split[1].start > split.firstObject.start);
        HARNESS_CHECK(split.lastObject.end == 5000);
        // Earlier than any of them: the first, not the last.
        HARNESS_CHECK(SGRLyricPortionAt(split, 0) == 0);

        // Not word timed: the line's own time shared out evenly, one share per portion.
        SGKaraokeLine *plain = makeLine([longText componentsSeparatedByString:@" "], 0, 4000, NO, NO);
        NSArray<SGRLyricPortion *> *plainPortions = SGRLyricPortions(plain, narrow, font());
        HARNESS_CHECK(plainPortions.count == split.count);
        for (NSUInteger i = 0; i < plainPortions.count; i++) {
            HARNESS_CHECK(plainPortions[i].start == (NSInteger)(i * 4000 / plainPortions.count));
            HARNESS_CHECK(plainPortions[i].end == (NSInteger)((i + 1) * 4000 / plainPortions.count));
        }
        HARNESS_CHECK(SGRLyricPortionAt(plainPortions, 0) == 0);
        HARNESS_CHECK(SGRLyricPortionAt(plainPortions, plainPortions[1].start - 1) == 0);
        HARNESS_CHECK(SGRLyricPortionAt(plainPortions, plainPortions[1].start) == 1);

        // A word a source times syllable by syllable: "beau", "ti", "ful" are one word, so no portion cuts it, and
        // the label shows it as "beautiful" with no space the source did not have.
        SGKaraokeLine *syllables = makeWords(@[
            word(@"beau", 0, 100, NO), word(@"ti", 100, 200, YES), word(@"ful", 200, 400, YES)
        ], 0, 400, YES);
        HARNESS_CHECK([textOf(syllables) isEqualToString:@"beautiful"]);
        NSArray<SGRLyricPortion *> *syllablePortions = SGRLyricPortions(syllables, 1000, font());
        HARNESS_CHECK(syllablePortions.count == 1);
        HARNESS_CHECK([syllablePortions.firstObject.text isEqualToString:@"beautiful"]);

        // The same syllables beside a word that does not fit: the word they spell stays in one portion whole.
        SGKaraokeLine *syllablesBeside = makeWords(@[
            word(@"and", 0, 200, NO), word(@"beau", 200, 300, NO), word(@"ti", 300, 400, YES),
            word(@"ful", 400, 600, YES), word(@"night", 600, 900, NO),
        ], 0, 900, YES);
        CGFloat beautiful = widthOf(@"beautiful", kMinScale);
        NSArray<SGRLyricPortion *> *besidePortions = SGRLyricPortions(syllablesBeside, beautiful + 1, font());
        HARNESS_CHECK(besidePortions.count > 1);
        for (SGRLyricPortion *portion in besidePortions) {
            HARNESS_CHECK([portion.text rangeOfString:@"beauti"].location == NSNotFound
                          || [portion.text rangeOfString:@"beautiful"].location != NSNotFound);
            HARNESS_CHECK([portion.text rangeOfString:@"ful"].location == NSNotFound
                          || [portion.text rangeOfString:@"beautiful"].location != NSNotFound);
        }
        NSMutableArray<NSString *> *besideJoined = [NSMutableArray array];
        for (SGRLyricPortion *portion in besidePortions) [besideJoined addObject:portion.text];
        HARNESS_CHECK([[besideJoined componentsJoinedByString:@" "] isEqualToString:textOf(syllablesBeside)]);

        // CJK written without spaces, where a source holds several characters in one span: split between the
        // characters, so no portion is wider than the label, and nothing inserted between them.
        NSMutableArray<SGKaraokeWord *> *spans = [NSMutableArray array];
        NSInteger at = 0;
        for (NSString *span in @[ @"君の名前を", @"呼んでいる夜", @"の向こうで光" ]) {
            [spans addObject:word(span, at, at + (NSInteger)span.length * 100, spans.count > 0)];
            at += (NSInteger)span.length * 100;
        }
        SGKaraokeLine *cjkLine = makeWords(spans, 0, at, YES);
        NSString *cjkText = @"君の名前を呼んでいる夜の向こうで光";
        HARNESS_CHECK([textOf(cjkLine) isEqualToString:cjkText]);
        NSArray<SGRLyricPortion *> *cjkPortions = SGRLyricPortions(cjkLine, 60, font());
        HARNESS_CHECK(cjkPortions.count > 1);
        NSMutableString *joined = [NSMutableString string];
        for (SGRLyricPortion *portion in cjkPortions) {
            HARNESS_CHECK([portion.text rangeOfString:@" "].location == NSNotFound);
            HARNESS_CHECK(portion.scale == 1);
            [joined appendString:portion.text];
        }
        HARNESS_CHECK([joined isEqualToString:cjkText]);
        // A span holding several characters is cut across its own time, not shown only from the span's start: some
        // portion begins inside one of the source spans.
        BOOL cutInsideSpan = NO;
        for (SGRLyricPortion *portion in cjkPortions) {
            for (SGKaraokeWord *span in spans) {
                if (portion.start > span.start && portion.start < span.end) cutInsideSpan = YES;
            }
        }
        HARNESS_CHECK(cutInsideSpan);

        // The wait: the next line 300 ms off is aimed at, with no tolerance.
        SGKaraokeLine *first = makeLine(@[ @"one" ], 0, 1000, NO, NO);
        SGKaraokeLine *second = makeLine(@[ @"two" ], 1300, 2000, NO, NO);
        NSArray<SGKaraokeLine *> *lines = @[ first, second ];
        [[SGRLyricLineView new] checkReports:lines];
        HARNESS_CHECK(fabs(waitFor(lines, 1000, 0, 1) - 0.3) < 0.001);
        HARNESS_CHECK(fabs(waitFor(lines, 1000, 0, 2) - 0.15) < 0.001);
        HARNESS_CHECK(fabs(waitFor(lines, 1100, 0, 0.5) - 0.4) < 0.001);
        HARNESS_CHECK(fabs(waitFor(lines, 1000, 0, 0.5) - 0.6) < 0.001);
        // Only Compact clears at the first end. Large lines hold through gaps.
        HARNESS_CHECK(fabs(waitFor(lines, 1200, 0, 1) - 0.1) < 0.001);
        HARNESS_CHECK(fabs(waitFor(lines, 1200, 250, 1) - 0.35) < 0.001);
        HARNESS_CHECK(fabs(waitAtWidth(lines, 1200, 250, 1, kWidth, YES) - 0.05) < 0.001);
        HARNESS_CHECK(fabs(waitAtWidth(lines, 700, 100, 1, kWidth, YES) - 0.4) < 0.001);
        HARNESS_CHECK(fabs(waitFor(@[second], 0, 0, 1) - 1.3) < 0.001);
        HARNESS_CHECK(fabs(waitFor(lines, 0, 0, 1) - 1.3) < 0.001);
        HARNESS_CHECK(waitFor(lines, 1000, 0, 0) == 0);
        HARNESS_CHECK(waitFor(lines, 1000, 0, NAN) == 0);
        HARNESS_CHECK(waitFor(lines, 1000, 0, INFINITY) == 0);
        HARNESS_CHECK(waitFor(@[first, makeLine(@[@"soon"], 2005, 4000, NO, NO)], 2000, 0, 1) == 0.02);
        HARNESS_CHECK(SGRLyricLineWait(2005, 2010, 0, 1) == 0.02);
        NSArray *gap = @[first, makeLine(@[@"later"], 61000, 62000, NO, NO)];
        HARNESS_CHECK(waitFor(gap, 1000, 0, 1) == 60);
        HARNESS_CHECK(waitFor(gap, 61000, 0, 1) == 0);
        HARNESS_CHECK(waitAtWidth(gap, 61000, 0, 1, kWidth, YES) == 1);
        HARNESS_CHECK(waitAtWidth(gap, 62000, 0, 1, kWidth, YES) == 0);
        // One word per row, two per portion, a new portion every 300 ms.
        NSMutableArray<NSString *> *las = [NSMutableArray array];
        for (NSUInteger i = 0; i < 6; i++) [las addObject:@"la"];
        SGKaraokeLine *worded = makeLine(las, 0, 900, YES, NO);
        CGFloat three = widthOf(@"la", 1) + 1;
        NSArray<SGRLyricPortion *> *wordedPortions = SGRLyricPortions(worded, three, font());
        HARNESS_CHECK(wordedPortions.count == 3);
        HARNESS_CHECK([wordedPortions[1].text isEqual:@"la la"] && wordedPortions[1].scale == 1);
        HARNESS_CHECK(wordedPortions[1].start == 300 && wordedPortions[2].start == 600);
        HARNESS_CHECK(fabs(waitAtWidth(@[worded], 0, 0, 1, three, NO) - 0.3) < 0.001);
        HARNESS_CHECK(fabs(waitAtWidth(@[worded], 300, 0, 1, three, NO) - 0.3) < 0.001);
        HARNESS_CHECK(fabs(waitAtWidth(@[worded], 300, 0, 2, three, NO) - 0.15) < 0.001);
        HARNESS_CHECK(waitFor(@[], 0, 0, 1) == 0);
        HARNESS_CHECK(waitFor(lines, -1, 0, 1) == 0);

        // A resume reported at the very place the song stopped re-arms at once: the paused timer is the wrong one.
        const NSInteger armed = 1000;
        HARNESS_CHECK(SGRLyricRearmNeeded(armed, 0, armed, 1, 0.05));
        HARNESS_CHECK(SGRLyricRearmNeeded(armed, 0, armed, 0.5, 0.05));
        // A pause is the same, and so is a new speed at the same place.
        HARNESS_CHECK(SGRLyricRearmNeeded(armed, 1, armed, 0, 0.05));
        HARNESS_CHECK(SGRLyricRearmNeeded(armed, 1, armed, 2, 0.05));
        // Armed while playing, a report where the armed timer was heading asks for nothing.
        HARNESS_CHECK(!SGRLyricRearmNeeded(armed, 1, armed + 200, 1, 0.2));
        // Paused, any move of the place is a seek, however small; the same place is not.
        HARNESS_CHECK(!SGRLyricRearmNeeded(armed, 0, armed, 0, 5));
        HARNESS_CHECK(SGRLyricRearmNeeded(armed, 0, armed + 1, 0, 5));
        // Playing, only a report away from where the armed timer was heading beyond 100 ms is a seek.
        HARNESS_CHECK(!SGRLyricRearmNeeded(armed, 1, armed + 300, 1, 0.2));
        HARNESS_CHECK(SGRLyricRearmNeeded(armed, 1, armed + 301, 1, 0.2));

        // Overlapping lines: the first is still sung after the second has begun, so SGKaraokeLeadLine keeps it. Its
        // own sung end is the next thing to come, and the start already passed is never aimed at again.
        SGKaraokeLine *held = makeLine(@[ @"held" ], 0, 3000, NO, NO);
        SGKaraokeLine *over = makeLine(@[ @"over" ], 800, 1400, NO, NO);
        NSArray<SGKaraokeLine *> *overlapping = @[ held, over ];
        HARNESS_CHECK(SGKaraokeLeadLine(overlapping, 1000) == 0);
        // A shader samples a published sheet many times in a single syllable.
        // Check the handoff, a rewind, a negative offset and a new sheet
        // arriving at the same position while the player is paused.
        NSInteger until;
        for (NSNumber *sample in @[@(-200), @0, @800, @1000, @1001, @1400, @2999, @3000, @800]) {
            NSInteger ms = sample.integerValue;
            HARNESS_CHECK(SGKaraokePublishedLead(overlapping, ms, &until) == SGKaraokeLeadLine(overlapping, ms));
            HARNESS_CHECK(until == SGKaraokeMsToChange(overlapping, ms, -1));
        }
        NSArray *replacement = @[makeLine(@[@"new"], 900, 2100, NO, NO)];
        HARNESS_CHECK(SGKaraokePublishedLead(replacement, 800, &until) == -1 && until == 100);
        HARNESS_CHECK(SGKaraokePublishedLead(replacement, 900, &until) == 0);
        // The short overlapping voice never takes the lead. Its end must not wake the player.
        HARNESS_CHECK(waitFor(overlapping, 1000, 0, 1) == 2);
        HARNESS_CHECK(fabs(waitFor(overlapping, 1400, 0, 1) - 1.6) < 0.001);
        for (NSInteger ms = 800; ms < 1400; ms += 50)
            HARNESS_CHECK(fabs(waitFor(overlapping, ms, 0, 1) - (3000 - ms) / 1000.0) < 0.001);

        // A line ending in an emoji (two UTF-16 units) keeps it whole, as the last character of a word and as a
        // word of its own, in one portion and split across several.
        SGKaraokeLine *emojiLine = makeLine(@[ @"hold", @"me", @"close", @"😀" ], 0, 4000, YES, NO);
        NSArray<SGRLyricPortion *> *emojiFit = SGRLyricPortions(emojiLine, kWidth * 4, font());
        HARNESS_CHECK(emojiFit.count == 1 && [emojiFit.firstObject.text isEqualToString:@"hold me close 😀"]);
        NSArray<SGRLyricPortion *> *emojiSplit = SGRLyricPortions(emojiLine, widthOf(@"hold me", kMinScale) + 1, font());
        HARNESS_CHECK(emojiSplit.count > 1 && [emojiSplit.lastObject.text hasSuffix:@"😀"]);
        NSMutableArray<NSString *> *emojiTexts = [NSMutableArray array];
        for (SGRLyricPortion *portion in emojiSplit) [emojiTexts addObject:portion.text];
        HARNESS_CHECK([[emojiTexts componentsJoinedByString:@" "] isEqualToString:@"hold me close 😀"]);
        SGKaraokeLine *emojiWord = makeLine(@[ @"love😀" ], 0, 1000, NO, NO);
        HARNESS_CHECK([SGRLyricPortions(emojiWord, kWidth, font()).firstObject.text isEqualToString:@"love😀"]);

        // The translation under the line (PlayerLyricLine.h): none while the line has none, then the one that arrives
        // later on the same line, trimmed; none with translations off, and none for one that only repeats the line.
        SGKaraokeLine *sung = makeLine(@[ @"Woke", @"up", @"feeling", @"damned" ], 0, 2000, YES, NO);
        HARNESS_CHECK(SGRPlayerLineTranslation(sung, YES) == nil);
        sung.translation = @" 저주받은 기분으로 깼어\n";
        HARNESS_CHECK([SGRPlayerLineTranslation(sung, YES) isEqualToString:@"저주받은 기분으로 깼어"]);
        HARNESS_CHECK(SGRPlayerLineTranslation(sung, NO) == nil);
        sung.translation = @"Woke up, feeling DAMNED!";
        HARNESS_CHECK(SGRPlayerLineTranslation(sung, YES) == nil);
        sung.translation = @" \n";
        HARNESS_CHECK(SGRPlayerLineTranslation(sung, YES) == nil);

        // Spotify's own preview under the cover, in a player taller than wide: hidden with the line off, whatever the
        // track has, so the cover keeps its whole square; with the line on, only while the line has synced lines.
        HARNESS_CHECK(SGRPlayerHidesPreview(YES, YES, YES));
        HARNESS_CHECK(SGRPlayerHidesPreview(NO, YES, YES));
        HARNESS_CHECK(SGRPlayerHidesPreview(NO, YES, NO));
        HARNESS_CHECK(!SGRPlayerHidesPreview(YES, NO, YES));
        // A track the line has no synced lines for keeps Spotify's preview, its only lyrics.
        HARNESS_CHECK(!SGRPlayerHidesPreview(YES, YES, NO));
        // Wider than tall, the preview is Spotify's.
        HARNESS_CHECK(!SGRPlayerHidesPreview(NO, NO, NO));

        // Giving the previews back: none while the line takes their place; then every one hidden, the one a list
        // keeps for reuse (out of any view) included, and none twice.
        NSHashTable<UIView *> *hidden = [NSHashTable weakObjectsHashTable];
        UIView *cell = [UIView new], *onScreen = [UIView new], *pooled = [UIView new];
        [cell addSubview:onScreen];
        [hidden addObject:onScreen];
        [hidden addObject:pooled];
        HARNESS_CHECK(SGRPlayerPreviewsToGiveBack(hidden, YES).count == 0);
        NSArray<UIView *> *given = SGRPlayerPreviewsToGiveBack(hidden, NO);
        HARNESS_CHECK(given.count == 2 && [given containsObject:onScreen] && [given containsObject:pooled]);
        HARNESS_CHECK(SGRPlayerPreviewsToGiveBack(hidden, NO).count == 0);

        printf("player lyric line: all checks passed\n");
        return 0;
    }
}
