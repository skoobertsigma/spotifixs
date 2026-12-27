// The hairline under a playlist's track row (applyRow in Redesigned/Playlist/PlaylistRows.x): a 402x64 Encore.ListRow
// with its 48pt artwork 16pt in from the leading edge (trees/clean/playlist/02.txt). Left to right the line runs from
// 12pt after the artwork to 16pt short of the right edge; right to left the artwork is on the right and the line runs
// from 16pt in from the left edge to 12pt before the artwork. This file includes the generated rows source to reach the
// static function. Exits nonzero on the first failed check.
#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#ifdef SGR_PLAYLIST_APP
#import "../shared/bars-check.h"
#import "../shared/bars-player.h"
#import "Redesigned/Kit/SGRRestyle.h"

static id coldAllocation(id cls, SEL cmd) { HARNESS_FAIL(@"cold OFF allocated playing bars"); }
static IMP savedAlloc;
@interface BarsCoverController : UIViewController <UIPopoverPresentationControllerDelegate>
@end
@implementation BarsCoverController
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller
                                                              traitCollection:(UITraitCollection *)traits { return UIModalPresentationNone; }
@end

static void checkCoveredRow(UIView *bars, dispatch_block_t then) {
    UIWindow *window = bars.window;
    CALayer *bar = bars.layer.sublayers.firstObject;
    HARNESS_CHECK(window.isKeyWindow && bar.animationKeys.count);
    BarsCoverController *cover = [BarsCoverController new];
    cover.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [window.rootViewController presentViewController:cover animated:NO completion:^{
        UIViewController *tip = [UIViewController new];
        tip.modalPresentationStyle = UIModalPresentationPopover;
        tip.preferredContentSize = CGSizeMake(80, 44);
        tip.popoverPresentationController.delegate = cover;
        tip.popoverPresentationController.sourceView = cover.view;
        tip.popoverPresentationController.sourceRect = CGRectMake(100,60,1,1);
        tip.popoverPresentationController.permittedArrowDirections = UIPopoverArrowDirectionUp;
        [cover presentViewController:tip animated:NO completion:^{
            CGRect mark = [bars convertRect:bars.bounds toView:window];
            HARNESS_CHECK(window.isKeyWindow && bars.window == window && cover.view.window == window);
            HARNESS_CHECK(CGRectContainsRect([cover.view convertRect:cover.view.bounds toView:window], mark));
            HARNESS_CHECK(!CGRectIntersectsRect([tip.view convertRect:tip.view.bounds toView:window], mark));
            SGRPlayingBarsVisibilityChanged();
            HARNESS_CHECK(!bar.animationKeys.count);
            [window.rootViewController dismissViewControllerAnimated:NO completion:^{
                SGRPlayingBarsVisibilityChanged();
                HARNESS_CHECK(bar.animationKeys.count);
                then();
            }];
        }];
    }];
}
void playlistBarsCold(void) {
    HARNESS_CHECK(![NSUserDefaults.standardUserDefaults objectForKey:SGRKeyPlayingBars]);
    Class cls = object_getClass(SGRPlayingBarsView.class);
    savedAlloc = class_getMethodImplementation(cls, @selector(alloc));
    class_addMethod(cls, @selector(alloc), (IMP)coldAllocation, "@@:");
}
void playlistBarsCheck(UIView *cell, UIView *neighbor, UIView *art, UIImageView *host) {
    SGRFixturePlayingTrack(@"spotify:track:5673WA8EEUSPx1ir26lhGW");
    UIView *stack = [[UIView alloc] initWithFrame:art.superview.bounds];
    [art.superview addSubview:stack];
    UIView *wrapper = barsSignal(stack, YES);
    UIView *inactive = barsSignal(SGRFindByIdentifier(neighbor, @"Encore.ListRow", NULL), NO);
    BarsFixtureStatefulAnimationView *paint = (id)wrapper.subviews.firstObject;
    for (UIView *v in @[cell,neighbor]) { [v setNeedsLayout]; [v layoutIfNeeded]; }
    HARNESS_CHECK(!barsIn(cell) && !paint.alphaWrites);
    class_replaceMethod(object_getClass(SGRPlayingBarsView.class), @selector(alloc), savedAlloc, "@@:");
    barsToggle(YES);
    SGRPlayingBarsView *bars = barsIn(cell);
    HARNESS_CHECK(bars && bars.superview == art.superview && CGRectEqualToRect(bars.frame, art.frame));
    HARNESS_CHECK(!barsIn(neighbor) && inactive.alpha == 0 && inactive.subviews.firstObject.alpha == .625);
    UIImageView *latest = nil;
    for (UIColor *color in @[UIColor.redColor, UIColor.orangeColor]) {
        [latest removeFromSuperview];
        latest = [[UIImageView alloc] initWithFrame:host.bounds];
        latest.backgroundColor = color;
        [host addSubview:latest];
        [cell setNeedsLayout]; [cell layoutIfNeeded];
        HARNESS_CHECK(barsIn(cell) == bars && paint.alpha == 0 && wrapper.alpha == .75);
        HARNESS_CHECK([art.superview.subviews indexOfObject:art] < [art.superview.subviews indexOfObject:bars]);
    }
    dispatch_block_t transfer = ^{
        barsToggle(NO);
        HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625 && host.subviews.lastObject == latest);
        stack.hidden = YES;
        wrapper.alpha = 1;
        barsToggle(YES);
        HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
        stack.hidden = NO;
        stack.alpha = 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            HARNESS_CHECK(!barsIn(cell) && wrapper.alpha == 1 && paint.alpha == .625);
            stack.alpha = 1;
            dispatch_async(dispatch_get_main_queue(), ^{
                HARNESS_CHECK(barsIn(cell) && paint.alpha == 0);
                SGRFixturePlayingTrack(@"spotify:track:0000000000000000000001");
                wrapper.alpha = 0;
                inactive.bounds = CGRectMake(0,0,12,12);
                inactive.alpha = .75;
                dispatch_async(dispatch_get_main_queue(), ^{
                    HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
                    HARNESS_CHECK(barsIn(neighbor) && inactive.subviews.firstObject.alpha == 0);
                    wrapper.alpha = 1;
                    inactive.bounds = CGRectZero;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        HARNESS_CHECK(barsIn(cell) && paint.alpha == 0 && !barsIn(neighbor) && inactive.subviews.firstObject.alpha == .625);
                        wrapper.alpha = 0;
                        [(UICollectionViewCell *)cell prepareForReuse];
                        cell.accessibilityIdentifier = @"Playlist.NonTrack";
                        dispatch_async(dispatch_get_main_queue(), ^{
                            HARNESS_CHECK(!barsIn(cell) && paint.alpha == .625);
                            barsToggle(NO);
                            NSLog(@"[harness] PASS playlist playing bars");
                            exit(0);
                        });
                    });
                });
            });
        });
    };
    checkAccentDelivery(bars, NO, ^{ checkCoveredRow(bars, transfer); });
}
#else
#include "gen/PlaylistRows.m"

__attribute__((constructor(101))) static void sgr_rowsDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

@interface MarkerProbe : UIView
@property(nonatomic) NSUInteger reads;
@end
@implementation MarkerProbe
- (NSString *)accessibilityIdentifier {
    _reads++;
    return [super accessibilityIdentifier];
}
@end

static CGRect hairlineOf(BOOL rtl, NSString *identifier) {
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 64)];
    UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
    row.accessibilityIdentifier = identifier;
    cell.semanticContentAttribute = row.semanticContentAttribute = direction;
    [cell addSubview:row];
    UIView *art = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 402 - 16 - 48 : 16, 8, 48, 48)];
    art.accessibilityIdentifier = @"Encore.ImageView";
    [row addSubview:art];
    row.traitOverrides.displayScale = 3;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 6, 370, 22)];
    title.accessibilityIdentifier = @"Track.Row.Content.Title";
    title.lineBreakMode = NSLineBreakByClipping;
    [row addSubview:title];
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 31, 370, 20)];
    subtitle.accessibilityIdentifier = @"Track.Row.Content.Subtitle";
    [row addSubview:subtitle];
    UIView *menu = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 16 : 342, 10, 44, 44)];
    menu.accessibilityIdentifier = @"Components.UI.ContextMenuButton";
    [row addSubview:menu];
    MarkerProbe *probe = [MarkerProbe new];
    [row addSubview:probe];
    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 312 : 76, 34, 14, 14)];
    badge.accessibilityIdentifier = @"Components.UI.ExplicitIcon";
    [row addSubview:badge];
    UIView *signal = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 310 : 76, 9, 16, 16)];
    signal.accessibilityIdentifier = @"Components.UI.PlayIndicator";
    [row addSubview:signal];
    probe.reads = 0;
    HARNESS_CHECK(applyRow(cell, NO));
    HARNESS_CHECK(probe.reads == 1);
    HARNESS_CHECK(CGRectEqualToRect(title.frame, CGRectMake(rtl ? 68 : 96, 6, 238, 22)));
    HARNESS_CHECK(CGRectEqualToRect(subtitle.frame, CGRectMake(rtl ? 68 : 94, 31, 240, 20)));
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail && [subtitle.textColor isEqual:SGRSecondary()]);
    badge.hidden = signal.hidden = YES;
    HARNESS_CHECK(applyRow(cell, NO));
    HARNESS_CHECK(title.frame.size.width == 258 && subtitle.frame.size.width == 258);
    UIView *holder = [[UIView alloc] initWithFrame:row.bounds];
    [row addSubview:holder];
    UIView *age = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 86 : 300, 20, 16, 20)];
    age.accessibilityIdentifier = @"Components.UI.19andOverIcon";
    [holder addSubview:age];
    HARNESS_CHECK(applyRow(cell, NO));
    HARNESS_CHECK(CGRectEqualToRect(title.frame, CGRectMake(rtl ? 106 : 76, 6, 220, 22)));
    HARNESS_CHECK(CGRectEqualToRect(subtitle.frame, CGRectMake(rtl ? 106 : 76, 31, 220, 20)));
    holder.hidden = YES;
    HARNESS_CHECK(applyRow(cell, NO));
    HARNESS_CHECK(title.frame.size.width == 258 && subtitle.frame.size.width == 258);
    [age removeFromSuperview];
    UIView *replacement = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 106 : 280, 31, 16, 16)];
    replacement.accessibilityIdentifier = age.accessibilityIdentifier;
    [row addSubview:replacement];
    HARNESS_CHECK(applyRow(cell, NO));
    HARNESS_CHECK(title.frame.size.width == 258 && subtitle.frame.size.width == 200);
    title.transform = subtitle.transform = CGAffineTransformMakeScale(0.9, 0.9);
    probe.reads = 0;
    HARNESS_CHECK(applyRow(cell, NO) && probe.reads == 0);
    CALayer *line = nil;
    for (CALayer *layer in row.layer.sublayers) if (CGRectGetHeight(layer.frame) < 1) line = layer;
    if (!line || line.hidden || CGRectGetWidth(line.frame) < 1)
        HARNESS_FAIL(@"%@: the row has no hairline (%@)", rtl ? @"right to left" : @"left to right", line ? NSStringFromCGRect(line.frame) : @"none");
    HARNESS_CHECK(CGColorEqualToColor(line.backgroundColor, SGRHairline().CGColor));
    HARNESS_CHECK(!line.sublayers.count && !line.borderWidth);
    HARNESS_CHECK(art.layer.cornerRadius == SGRRadiusThumb && !art.layer.borderWidth && !art.layer.sublayers.count);
    CGRect frame = line.frame;
    [row removeFromSuperview];
    UIView *next = [[UIView alloc] initWithFrame:cell.bounds];
    next.accessibilityIdentifier = identifier;
    [cell addSubview:next];
    HARNESS_CHECK(applyRow(cell, NO) && line.superlayer == next.layer);
    clearPlaylistRow(cell);
    HARNESS_CHECK(!line.superlayer && !objc_getAssociatedObject(cell, &kLineKey) && !objc_getAssociatedObject(cell, &kRowKey));
    clearPlaylistRow(cell);
    return frame;
}

static void expect(NSString *what, CGRect line, CGFloat from, CGFloat to) {
    if (fabs(CGRectGetMinX(line) - from) > 0.01 || fabs(CGRectGetMaxX(line) - to) > 0.01) {
        HARNESS_FAIL(@"%@: the hairline spans %.1f..%.1f, expected %.1f..%.1f", what, CGRectGetMinX(line), CGRectGetMaxX(line), from, to);
    }
    NSLog(@"[harness] %@: hairline %.1f..%.1f", what, CGRectGetMinX(line), CGRectGetMaxX(line));
}

static void checkRowReuse(BOOL rtl) {
    UIView *cell = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 64)];
    UIView *row = [[UIView alloc] initWithFrame:cell.bounds];
    row.accessibilityIdentifier = @"Track.Row";
    cell.semanticContentAttribute = row.semanticContentAttribute =
        rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    [cell addSubview:row];
    CGRect wide = CGRectMake(0, 6, 402, 22), shortLine = CGRectMake(104, 31, 160, 20);
    UILabel *title = [[UILabel alloc] initWithFrame:wide];
    UILabel *subtitle = [[UILabel alloc] initWithFrame:shortLine];
    title.accessibilityIdentifier = @"Track.Row.Content.Title";
    subtitle.accessibilityIdentifier = @"Track.Row.Content.Subtitle";
    title.lineBreakMode = subtitle.lineBreakMode = NSLineBreakByClipping;
    title.textColor = UIColor.greenColor;
    subtitle.textColor = UIColor.orangeColor;
    [row addSubview:title];
    [row addSubview:subtitle];
    UIView *signal = [[UIView alloc] initWithFrame:CGRectMake(rtl ? 382 : 8, 52, 12, 12)];
    signal.accessibilityIdentifier = @"Components.UI.PlayIndicator";
    [row addSubview:signal];
    NSUInteger nativeLayers = row.layer.sublayers.count;
    HARNESS_CHECK(applyRow(cell, YES));
    CALayer *line = objc_getAssociatedObject(cell, &kLineKey);
    HARNESS_CHECK(line.superlayer == row.layer && !line.sublayers.count && row.layer.sublayers.count == nativeLayers + 1);
    SGRPlaylistTextFit *first = objc_getAssociatedObject(cell, &kTitleFit);
    SGRPlaylistTextFit *second = objc_getAssociatedObject(cell, &kSubtitleFit);
    HARNESS_CHECK(first.ownsFrame && second && !second.ownsFrame && CGRectEqualToRect(subtitle.frame, shortLine));
    for (int i = 0; i < 12; ++i) HARNESS_CHECK(applyRow(cell, YES));
    HARNESS_CHECK(first == objc_getAssociatedObject(cell, &kTitleFit) && second == objc_getAssociatedObject(cell, &kSubtitleFit));
    HARNESS_CHECK(line.superlayer == row.layer && row.layer.sublayers.count == nativeLayers + 1 && [title.textColor isEqual:UIColor.greenColor]);
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail && [subtitle.textColor isEqual:SGRSecondary()]);
    signal.hidden = YES;
    title.numberOfLines = 2;
    HARNESS_CHECK(applyRow(cell, YES));
    HARNESS_CHECK(line.superlayer == row.layer && row.layer.sublayers.count == nativeLayers + 1 && title.lineBreakMode == NSLineBreakByClipping);
    signal.hidden = NO;
    title.numberOfLines = 1;
    HARNESS_CHECK(applyRow(cell, YES));
    HARNESS_CHECK(line.superlayer == row.layer && !line.sublayers.count && row.layer.sublayers.count == nativeLayers + 1);
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail && [title.textColor isEqual:UIColor.greenColor]);
    clearPlaylistRow(cell);
    HARNESS_CHECK(!line.superlayer && CGRectEqualToRect(title.frame, wide) && CGRectEqualToRect(subtitle.frame, shortLine));
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByClipping && subtitle.lineBreakMode == NSLineBreakByClipping);
    HARNESS_CHECK([subtitle.textColor isEqual:UIColor.orangeColor]);

    // A native rebind can update just one property before the next layout.
    HARNESS_CHECK(applyRow(cell, YES));
    title.lineBreakMode = NSLineBreakByTruncatingHead;
    subtitle.textColor = UIColor.blueColor;
    HARNESS_CHECK(applyRow(cell, YES));
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingTail && [subtitle.textColor isEqual:SGRSecondary()]);
    [subtitle removeFromSuperview];
    UILabel *replacement = [[UILabel alloc] initWithFrame:shortLine];
    replacement.accessibilityIdentifier = subtitle.accessibilityIdentifier;
    replacement.lineBreakMode = NSLineBreakByClipping;
    replacement.textColor = UIColor.magentaColor;
    [row addSubview:replacement];
    HARNESS_CHECK(applyRow(cell, YES));
    HARNESS_CHECK([subtitle.textColor isEqual:UIColor.blueColor] && subtitle.lineBreakMode == NSLineBreakByClipping);
    HARNESS_CHECK([replacement.textColor isEqual:SGRSecondary()] && replacement.lineBreakMode == NSLineBreakByTruncatingTail);
    // Values written by the next owner after our last layout must survive cleanup.
    replacement.textColor = UIColor.redColor;
    replacement.lineBreakMode = NSLineBreakByTruncatingMiddle;
    title.frame = shortLine;
    clearPlaylistRow(cell);
    HARNESS_CHECK([replacement.textColor isEqual:UIColor.redColor] && replacement.lineBreakMode == NSLineBreakByTruncatingMiddle);
    HARNESS_CHECK(title.lineBreakMode == NSLineBreakByTruncatingHead && CGRectEqualToRect(title.frame, shortLine));
    HARNESS_CHECK(!objc_getAssociatedObject(cell, &kTitleFit) && !objc_getAssociatedObject(cell, &kSubtitleFit));
}

int main(int argc, char *argv[]) {
    @autoreleasepool {
#ifdef SGR_PLAYLIST_DETAIL
        extern void checkPlaylistDetails(void);
        checkPlaylistDetails();
        [NSNotificationCenter.defaultCenter postNotificationName:SGWillRestartNotification object:nil];
#endif
        expect(@"left to right", hairlineOf(NO, @"Encore.ListRow"), 76, 386);
        expect(@"right to left", hairlineOf(YES, @"Encore.ListRow"), 16, 326);
        expect(@"liked artist", hairlineOf(NO, @"Track.Row"), 76, 386);
        checkRowReuse(NO);
        checkRowReuse(YES);
        NSLog(@"[harness] PASS rows");
        fprintf(stderr, "[harness] PASS rows\n");
    }
    return 0;
}
#endif
