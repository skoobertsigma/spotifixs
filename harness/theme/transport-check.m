// Exercise real rendering without Spotify, artwork or a simulated phone.
#import "Redesigned/Kit/SGRModeRail.h"
#import "Redesigned/Kit/SGRModeTransport.h"
#import "../shared/mode-color.h"
#import "../harness-fail.h"

BOOL SGRedesignedUI(void) { return YES; }

static void checkKeys(SGVisualMode mode, CGFloat width, BOOL rtl, BOOL page) {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0,0,width,68)];
    row.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    CGFloat playWidth = page && width >= 300 ? 148 : 44;
    UIView *play = [[UIView alloc] initWithFrame:CGRectMake((width-playWidth)/2,12,playWidth,44)];
    UIView *previous = [[UIView alloc] initWithFrame:CGRectMake(rtl ? width-48 : 4,12,44,44)];
    UIView *next = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 4 : width-48,12,44,44)];
    [row addSubview:previous];
    [row addSubview:play];
    [row addSubview:next];
    CGRect original = play.frame;
    play.isAccessibilityElement = YES;
    play.accessibilityLabel = @"Play";
    if (!page) {
        SGRModePlaceKey(previous, mode, NO, 34, 0);
        SGRModePlaceKey(play, mode, YES, 44, 0);
        SGRModePlaceKey(next, mode, NO, 34, 0);
        CALayer *face = play.layer.sublayers.firstObject;
        HARNESS_CHECK(face.contents && previous.layer.sublayers.firstObject.contents);
        HARNESS_CHECK(previous.layer.sublayers.firstObject.contents == next.layer.sublayers.firstObject.contents);
        HARNESS_CHECK(CGRectEqualToRect(face.frame, play.bounds) && !face.animationKeys.count);
        id image = face.contents;
        SGRModePlaceKey(play, mode, YES, 44, 0);
        HARNESS_CHECK(face.contents == image && play.layer.sublayers.count == 1);
        SGRModePlaceKey(play, mode, YES, 34, 4);
        HARNESS_CHECK(face.contents != image && CGRectGetMidY(face.frame) == 26);
    }
    SGRModeConnectKeys(row, mode, previous, play, next, page);
    CAShapeLayer *strip = (id)row.layer.sublayers.firstObject;
    HARNESS_CHECK([strip isKindOfClass:CAShapeLayer.class] && strip.path);
    HARNESS_CHECK(CGRectContainsRect(row.bounds, strip.frame) && !strip.animationKeys.count);
    HARNESS_CHECK(CGRectContainsRect(CGRectInset(strip.bounds, -.01, -.01), CGPathGetPathBoundingBox(strip.path)));
    CGPathRef path = strip.path;
    for (int i = 0; i < 20; ++i) SGRModeConnectKeys(row, mode, previous, play, next, page);
    HARNESS_CHECK(strip.path == path && row.layer.sublayers.count == 4);
    HARNESS_CHECK(CGRectEqualToRect(original, play.frame) && play.isAccessibilityElement);
    HARNESS_CHECK([play.accessibilityLabel isEqual:@"Play"]);
    HARNESS_CHECK([row hitTest:play.center withEvent:nil] == play);
    previous.hidden = YES;
    SGRModeConnectKeys(row, mode, previous, play, next, page);
    HARNESS_CHECK(!CGRectIntersectsRect(previous.frame, strip.frame));
    next.hidden = YES;
    SGRModeConnectKeys(row, mode, previous, play, next, page);
    HARNESS_CHECK(!strip.superlayer && row.layer.sublayers.count == 3);
    previous.hidden = next.hidden = NO;
    SGRModeConnectKeys(row, mode, previous, play, next, page);
    SGRModeConnectKeys(row, SGModeNormal, previous, play, next, page);
    HARNESS_CHECK(row.layer.sublayers.count == 3);
    SGRModePlaceKey(play, SGModeNormal, YES, 44, 0);
    HARNESS_CHECK(!play.layer.sublayers.count);
}

static void checkMeasuredKeys(SGVisualMode mode) {
    // Real playlist geometry, with a 16pt gap on either side of Play.
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0,0,390,58)];
    UIView *shuffle = [[UIView alloc] initWithFrame:CGRectMake(20,5,48,48)];
    UIView *play = [[UIView alloc] initWithFrame:CGRectMake(84,5,148,48)];
    UIView *add = [[UIView alloc] initWithFrame:CGRectMake(248,5,48,48)];
    [row addSubview:shuffle];
    [row addSubview:play];
    [row addSubview:add];
    SGRModeConnectKeys(row, mode, shuffle, play, add, YES);
    CALayer *strip = row.layer.sublayers.firstObject;
    HARNESS_CHECK(strip.sublayers.count == 4);
    HARNESS_CHECK(strip.sublayers.lastObject.bounds.size.width == 10);
    // A hidden symbol inside a visible player slot cannot keep the strip alive.
    UIView *key = [[UIView alloc] initWithFrame:shuffle.bounds];
    [shuffle addSubview:key];
    SGRModeConnectKeys(row, mode, key, play, nil, NO);
    HARNESS_CHECK(strip.superlayer == row.layer);
    key.hidden = YES;
    SGRModeConnectKeys(row, mode, key, play, nil, NO);
    HARNESS_CHECK(!strip.superlayer && !shuffle.hidden);
    // Top-aligned DJ skips share their clamped center with the glyph.
    for (CGFloat side = 44; side <= 56; side += 4) {
        key.bounds = CGRectMake(0,0,side,side);
        CGFloat requested = (64 - side) / 2;
        CGFloat actual = SGRModePlaceKey(key, mode, NO, 48, requested);
        CALayer *face = key.layer.sublayers.firstObject;
        HARNESS_CHECK(actual == MIN(requested, MAX(0, (side - 48) / 2)));
        HARNESS_CHECK(CGRectGetMidY(face.frame) == CGRectGetMidY(key.bounds) + actual);
        HARNESS_CHECK(SGRModePlaceKey(key, mode, NO, 48, requested) == actual);
    }
}

static void checkTrack(SGVisualMode mode, NSMutableArray<CAShapeLayer *> *outlines) {
    UIView *cell = [UIView new];
    UIView *first = [[UIView alloc] initWithFrame:CGRectMake(0,0,320,64)];
    UIView *second = [[UIView alloc] initWithFrame:CGRectMake(0,0,430,64)];
    SGRModeMarkPlaying(cell, first, mode, YES);
    CAShapeLayer *band = (id)first.layer.sublayers.firstObject;
    HARNESS_CHECK(band && band.path && !band.animationKeys.count);
    SGRModeMarkPlaying(cell, first, mode, YES);
    HARNESS_CHECK(first.layer.sublayers.count == 1);
    SGRModeMarkPlaying(cell, second, mode, YES);
    HARNESS_CHECK(!first.layer.sublayers.count && second.layer.sublayers.count == 1);
    HARNESS_CHECK(band == second.layer.sublayers.firstObject);
    HARNESS_CHECK(CGRectContainsRect(band.bounds, CGPathGetPathBoundingBox(band.path)));
    for (CAShapeLayer *other in outlines) HARNESS_CHECK(!CGPathEqualToPath(other.path, band.path));
    [outlines addObject:band];
    SGRModeMarkPlaying(cell, nil, mode, NO);
    HARNESS_CHECK(!second.layer.sublayers.count);
    CALayer *line = [CALayer layer];
    line.frame = CGRectMake(76,63.5,220,.5);
    SGRModeMarkSeparator(line, mode, NO);
    CALayer *mark = line.sublayers.firstObject;
    HARNESS_CHECK(mark && mark.position.x < 20);
    SGRModeMarkSeparator(line, mode, YES);
    HARNESS_CHECK(line.sublayers.count == 1 && mark.position.x > 200);
    SGRModeMarkSeparator(line, SGModeNormal, NO);
    HARNESS_CHECK(!line.sublayers.count);
}

int main(void) {
    @autoreleasepool {
        HARNESS_CHECK(!SGRModeRailHeight(SGModeNormal));
        NSMutableArray<CAShapeLayer *> *rails = [NSMutableArray array];
        NSMutableArray<CAShapeLayer *> *outlines = [NSMutableArray array];
        for (SGVisualMode mode = SGModeAeroDay; mode < SGModeCount; ++mode) @autoreleasepool {
            CGFloat height = SGRModeRailHeight(mode);
            HARNESS_CHECK(height > 0);
            for (NSNumber *n in @[@4, @21, @47.5, @343, @725]) {
                CAShapeLayer *mask = SGRModeRailMask(mode, CGSizeMake(n.doubleValue, height));
                HARNESS_CHECK(mask.path && !CGPathIsEmpty(mask.path));
                HARNESS_CHECK(CGRectContainsRect(CGRectInset(mask.bounds,-.01,-.01), CGPathGetPathBoundingBox(mask.path)));
                if (n.doubleValue == 343) {
                    for (CAShapeLayer *previous in rails) HARNESS_CHECK(!CGPathEqualToPath(previous.path, mask.path));
                    [rails addObject:mask];
                }
            }
            checkTrack(mode, outlines);
            checkMeasuredKeys(mode);
            for (NSNumber *width in @[@154, @320, @430, @768]) {
                for (int rtl = 0; rtl <= 1; ++rtl) {
                    checkKeys(mode, width.doubleValue, rtl, NO);
                    checkKeys(mode, width.doubleValue, rtl, YES);
                }
            }
        }
        HARNESS_CHECK(rails.count == SGModeCount - 1 && outlines.count == rails.count);
        printf("PASS %lu transport and playlist modes, unique rails and row outlines, reuse, compact widths and RTL\n", (unsigned long)rails.count);
    }
    return 0;
}
