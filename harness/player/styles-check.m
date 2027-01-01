// Include the same factory, drawing and controls as the phone. The session
// that talks to Spotify and owns the playback clock stays outside this test.
#define SGR_STYLE_SURFACES_ONLY 1
#import "Redesigned/Player/PlayerStyles.m"
#import "../harness-fail.h"

NSString *SGL(NSString *key, NSString *english) { return english; }
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
BOOL SGRedesignedUI(void) { return YES; }

static BOOL repeating(CALayer *layer) {
    for (NSString *key in layer.animationKeys)
        if ([layer animationForKey:key].repeatCount > 1) return YES;
    for (CALayer *child in layer.sublayers)
        if (repeating(child)) return YES;
    return NO;
}

// The seek control only asks for a point in its own coordinates.
@interface StyleTouch : NSObject
@property (nonatomic) CGPoint point;
@end
@implementation StyleTouch
- (CGPoint)locationInView:(UIView *)view { return _point; }
@end

static void checkSeek(SGRStyleSurface *view) {
    UIControl *seek = view.seek;
    HARNESS_CHECK(seek.enabled && seek.isAccessibilityElement && (seek.accessibilityTraits & UIAccessibilityTraitAdjustable));
    HARNESS_CHECK([seek.accessibilityValue isEqual:@"1:15"]);
    __block double committed = -1;
    view.commitSeek = ^(double seconds) { committed = seconds; };
    [seek accessibilityIncrement];
    HARNESS_CHECK(committed == 85);
    [seek accessibilityDecrement];
    HARNESS_CHECK(committed == 65);

    // Probe actual hit targets, including both arcs and the vertical timeline.
    CGFloat first = 2, last = -1;
    CGPoint start = CGPointZero, finish = CGPointZero;
    for (int i = 0; i <= 40; i++) for (int j = 0; j <= 12; j++) {
        CGPoint p = CGPointMake((.5 + i) * seek.bounds.size.width / 41, (.5 + j) * seek.bounds.size.height / 13);
        CGPoint point = [seek convertPoint:p toView:view];
        if ([view hitTest:point withEvent:nil] != seek) continue;
        CGFloat f = [view fractionAtPoint:point];
        HARNESS_CHECK(isfinite(f) && f >= 0 && f <= 1);
        if (f < first) { first = f; start = p; }
        if (f > last) { last = f; finish = p; }
    }
    if (first > .1 || last < .9) HARNESS_FAIL(@"%@ seek reaches %.3f to %.3f", view.class, first, last);
    committed = -1;
    StyleTouch *touch = [StyleTouch new];
    touch.point = start;
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)touch withEvent:nil]);
    HARNESS_CHECK(fabs(view.fraction - first) < .001 && committed == -1);
    touch.point = finish;
    HARNESS_CHECK([seek continueTrackingWithTouch:(id)touch withEvent:nil]);
    HARNESS_CHECK(fabs(view.fraction - last) < .001 && committed == -1);
    [seek endTrackingWithTouch:(id)touch withEvent:nil];
    HARNESS_CHECK(fabs(committed - last * 300) < .01);
    committed = -1;
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)touch withEvent:nil]);
    [seek endTrackingWithTouch:nil withEvent:nil];
    HARNESS_CHECK(committed == -1);
    // A queue occurrence change invalidates the old drag, even if UIKit
    // later delivers its final touch on the new copy of the same song.
    HARNESS_CHECK(SGRTrackOccurrenceMatches(@"song", @"a", @"song", nil));
    HARNESS_CHECK(SGRTrackOccurrenceMatches(@"song", @"a", @"song", @"a"));
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(@"song", @"a", @"song", @"b"));
    HARNESS_CHECK(!SGRTrackOccurrenceMatches(@"song", @"a", @"other", @"a"));
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)touch withEvent:nil]);
    [seek cancelTrackingWithEvent:nil];
    [seek endTrackingWithTouch:(id)touch withEvent:nil];
    HARNESS_CHECK(committed == -1);
    [view displayPosition:-1 duration:300];
    [seek accessibilityDecrement];
    HARNESS_CHECK(committed == 0 && view.fraction == 0);
    [view displayPosition:600 duration:300];
    [seek accessibilityIncrement];
    HARNESS_CHECK(committed == 300 && view.fraction == 1);
    [view displayPosition:NAN duration:INFINITY];
    [seek accessibilityIncrement];
    HARNESS_CHECK(committed == 300 && !seek.enabled && view.fraction == 0 && [view.elapsed.text isEqual:@"0:00"]);
    [view displayPosition:75 duration:300];
}

static void checkSurface(UIWindow *window, NSInteger style, CGSize phone, UIEdgeInsets margins) {
    BOOL cinema = style == SGRStyleCinema;
    UIView *host = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, phone}];
    [window addSubview:host];
    SGRStyleSurface *view = SGRMakeStyle(style, phone, NO);
    placeStyle(view, phone, margins);
    [host addSubview:view];
    HARNESS_CHECK((view.bounds.size.width > view.bounds.size.height) == cinema);
    HARNESS_CHECK(fabs(view.frame.size.width - phone.width) < .01 && fabs(view.frame.size.height - phone.height) < .01);
    view.title.text = @"A long track title in a narrow space";
    view.artist.text = @"Performer and featured artist";
    view.album.text = @"Album";
    view.lyric.text = @"First line";
    view.nextLyric.text = @"Next line";
    view.art.image = [UIImage systemImageNamed:@"music.note"];
    [view updateContent];
    [view displayPosition:75 duration:300];
    [view layoutIfNeeded];
    HARNESS_CHECK(!view.preview && view.userInteractionEnabled && view.fraction == .25);
    HARNESS_CHECK([view.elapsed.text isEqual:@"1:15"]);
    HARNESS_CHECK([view.total.text isEqual:view.showsRemaining ? @"\u22123:45" : @"5:00"]);
    for (UIView *label in @[view.artist, view.title, view.elapsed, view.total]) {
        if (label.hidden || CGRectIsEmpty(label.bounds) || !CGRectIntersectsRect(view.bounds, [label convertRect:label.bounds toView:view]))
            HARNESS_FAIL(@"%@ missing label %@", view.class, label);
    }
    for (UIControl *button in @[view.play, view.previous, view.next, view.styles, view.close, view.heart, view.lyricsButton]) {
        if ((button == view.heart || button == view.lyricsButton) && button.hidden) continue;
        CGPoint point = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:host];
        HARNESS_CHECK(CGRectContainsPoint(UIEdgeInsetsInsetRect(host.bounds, margins), point));
        UIView *hit = [host hitTest:point withEvent:nil];
        if (!button.accessibilityLabel.length || !(hit == button || [hit isDescendantOfView:button]))
            HARNESS_FAIL(@"%@ %@ button missed at %@, hit %@", view.class, button.accessibilityLabel, NSStringFromCGPoint(point), hit);
    }
    checkSeek(view);
    view.moving = YES;
    if (style == SGRStyleVinyl) HARNESS_CHECK(repeating(view.art.layer));
    if (style == SGRStyleArc) {
        view.lyric.text = @"A different line";
        [view updateContent];
        BOOL pulse = NO;
        for (CALayer *bar in view.seek.layer.sublayers)
            if ([bar animationForKey:@"line"]) pulse = YES;
        HARNESS_CHECK(pulse && !repeating(view.layer));
    }
    view.paused = YES;
    HARNESS_CHECK([view.play.accessibilityLabel isEqual:@"Play"] && !repeating(view.layer));
    if (style == SGRStyleArc) for (CALayer *bar in view.seek.layer.sublayers) HARNESS_CHECK(![bar animationForKey:@"line"]);
    view.paused = NO;
    HARNESS_CHECK([view.play.accessibilityLabel isEqual:@"Pause"]);
    view.moving = NO;
    HARNESS_CHECK(!repeating(view.layer));
    view.moving = YES;
    [host removeFromSuperview];
    HARNESS_CHECK(!repeating(view.layer));
}

static void checkReading(UIWindow *window) {
    SGRStyleReading *page = [[SGRStyleReading alloc] initWithFrame:CGRectMake(0, 0, 320, 568)];
    page.margins = UIEdgeInsetsMake(20, 0, 0, 0);
    page.upNext.text = @"A song in the queue";
    [window addSubview:page];
    [page displayPosition:75 duration:300];
    [page layoutIfNeeded];
    HARNESS_CHECK(page.styles.hidden && !page.close.hidden && CGRectContainsRect(page.bounds, page.upNext.frame));
    HARNESS_CHECK(CGRectGetMinY(page.stage.frame) > CGRectGetMaxY(page.art.frame));
    HARNESS_CHECK(CGRectGetMaxY(page.stage.frame) <= CGRectGetMinY(page.seek.frame));
    HARNESS_CHECK(CGRectGetMinY(page.upNext.frame) > CGRectGetMaxY(page.play.frame));
    checkSeek(page);
    CGFloat height = page.stage.bounds.size.height;
    page.upNext.hidden = YES;
    [page setNeedsLayout];
    [page layoutIfNeeded];
    HARNESS_CHECK(page.stage.bounds.size.height > height);
    [page removeFromSuperview];
}

// The Catalyst window's titlebar and height should not change the phone fixture.
@interface StyleGalleryPhone : SGRStyleGallery
@end
@implementation StyleGalleryPhone
- (UIEdgeInsets)safeAreaInsets { return UIEdgeInsetsMake(47, 0, 34, 0); }
@end

static void checkGallery(UIWindow *window, BOOL rtl) {
    SGRStyleGallery *gallery = [[StyleGalleryPhone alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    gallery.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    __block NSInteger set = -1, backs = 0, previews = 0;
    gallery.onSet = ^(NSInteger index) { set = index; };
    gallery.onBack = ^{ backs++; };
    gallery.makePreview = ^UIView *(NSInteger index, CGSize size) {
        previews++;
        HARNESS_CHECK(size.width == 390 && size.height == 844);
        SGRStyleSurface *sample = SGRMakeStyle(index, size, YES);
        HARNESS_CHECK(sample.preview && !sample.userInteractionEnabled && !sample.moving);
        if (index != SGRStyleCinema) return sample;
        UIView *wrapper = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        placeStyle(sample, size, sample.margins);
        [wrapper addSubview:sample];
        return wrapper;
    };
    gallery.selectedIndex = SGRStyleArc;
    gallery.options = [UIMenu menuWithChildren:@[[UIAction actionWithTitle:@"Option" image:nil identifier:nil handler:^(UIAction *action) {}]]];
    [window addSubview:gallery];
    [gallery layoutIfNeeded];
    SGRStylePages *pages = [gallery valueForKey:@"pages"];
    UIPageControl *dots = [gallery valueForKey:@"dots"];
    UIButton *edit = [gallery valueForKey:@"edit"];
    HARNESS_CHECK(gallery.accessibilityViewIsModal && pages.pagingEnabled && pages.delegate == gallery);
    HARNESS_CHECK(edit.enabled && edit.showsMenuAsPrimaryAction && edit.menu.children.count == 1);
    HARNESS_CHECK(dots.numberOfPages == SGRStyleCount() && dots.currentPage == SGRStyleArc);
    HARNESS_CHECK(previews == 3 && !repeating(pages.layer));
    CGFloat stride = pages.bounds.size.width;
    HARNESS_CHECK(stride > 0 && stride < gallery.bounds.size.width);
    HARNESS_CHECK(fabs(pages.contentOffset.x - stride * (rtl ? 1 : 5)) < 1);
    pages.contentOffset = CGPointMake(stride * (rtl ? 2 : 4), 0);
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleBedside && dots.currentPage == SGRStyleBedside);
    HARNESS_CHECK(previews == 4 && set == -1 && !backs);
    dots.currentPage = SGRStyleVinyl;
    [dots sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleVinyl && [dots.accessibilityLabel isEqual:SGRStyleName(SGRStyleVinyl)]);
    NSInteger before = previews;
    [gallery reloadPreviews];
    HARNESS_CHECK(previews == before + 3 && gallery.selectedIndex == SGRStyleVinyl && !repeating(pages.layer));
    [[gallery valueForKey:@"apply"] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(set == SGRStyleVinyl);
    for (NSInteger index = 0; index < SGRStyleCount(); index++) {
        gallery.selectedIndex = index;
        [gallery layoutIfNeeded];
        HARNESS_CHECK(dots.currentPage == index && [dots.accessibilityLabel isEqual:SGRStyleName(index)]);
        UIView *card = nil;
        for (UIView *child in pages.subviews) if (child.tag == index + 1) card = child;
        HARNESS_CHECK(card.subviews.count == 1 && !card.userInteractionEnabled && card.clipsToBounds);
        HARNESS_CHECK(fabs(card.center.x - CGRectGetMidX(pages.bounds)) < 1 && !repeating(card.layer));
    }
    [[gallery valueForKey:@"back"] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(backs == 1 && set == SGRStyleVinyl && [gallery accessibilityPerformEscape] && backs == 2);
    [gallery removeFromSuperview];
}

@interface StyleCheckScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation StyleCheckScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{
        HARNESS_CHECK(SGRStyleCount() == 7);
        for (NSInteger style = 0; style < SGRStyleCount(); style++) @autoreleasepool {
            printf("Checking %s\n", SGRStyleName(style).UTF8String);
            fflush(stdout);
            checkSurface(self.window, style, CGSizeMake(320, 568), UIEdgeInsetsMake(20, 0, 0, 0));
            checkSurface(self.window, style, CGSizeMake(430, 932), UIEdgeInsetsMake(59, 0, 34, 0));
        }
        checkReading(self.window);
        checkGallery(self.window, NO);
        checkGallery(self.window, YES);
        puts("player styles: 7 surfaces, seek and gallery -- PASS");
        fflush(stdout);
        exit(0);
    });
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
