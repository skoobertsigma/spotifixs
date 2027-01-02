#import "Settings/SGModPage.h"
#import "harness-fail.h"

// Compare cards within one run instead of keeping SDK-specific golden images.
static void checkAlbumSamples(SGModRow *row, NSUInteger count) {
    HARNESS_CHECK(row.visualPreview && row.chosen && count);
    CGSize size = CGSizeMake(390, 844);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = .5;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    NSMutableSet *cards = [NSMutableSet set];
    NSString *saved = row.value();
    for (NSUInteger index = 0; index < count; index++) @autoreleasepool {
        UIView *view = row.visualPreview(index, size);
        HARNESS_CHECK(CGSizeEqualToSize(view.bounds.size, size) && !view.userInteractionEnabled);
        view.contentScaleFactor = 1;
        [view setNeedsDisplay];
        [view.layer displayIfNeeded];
        [cards addObject:[renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
            [view.layer renderInContext:context.CGContext];
        }]];
        HARNESS_CHECK(!view.layer.animationKeys.count && [row.value() isEqual:saved]);
    }
    if (cards.count != count) HARNESS_FAIL(@"%@ rendered %lu distinct cards for %lu choices",
        row.title, (unsigned long)cards.count, (unsigned long)count);
}
