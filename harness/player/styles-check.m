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

static CABasicAnimation *playhead(CALayer *layer) {
    CABasicAnimation *sweep = (id)[layer animationForKey:@"playhead"];
    if (sweep) return sweep;
    for (CALayer *child in layer.sublayers) {
        sweep = playhead(child);
        if (sweep) return sweep;
    }
    return nil;
}

static void checkSweep(SGRStyleSurface *view) {
    view.moving = YES;
    CFTimeInterval start = CACurrentMediaTime();
    [view displayPosition:75 duration:300 rate:1.5];
    CABasicAnimation *sweep = playhead(view.layer);
    HARNESS_CHECK(sweep && sweep.duration == 150 && sweep.beginTime > 0 && sweep.repeatCount == 0);
    // A lyric boundary and a layout pass keep the original timing.
    double seconds = 75 + 1.5 * (CACurrentMediaTime() - start);
    [view displayPosition:seconds duration:300 rate:1.5];
    [view setNeedsLayout];
    [view layoutIfNeeded];
    HARNESS_CHECK(playhead(view.layer).beginTime == sweep.beginTime);
    [view displayPosition:90 duration:300 rate:2];
    HARNESS_CHECK(playhead(view.layer).duration == 105);
    [view displayPosition:150 duration:300 rate:2];
    HARNESS_CHECK(playhead(view.layer).duration == 75);
    [view displayPosition:75 duration:300];
    HARNESS_CHECK(!playhead(view.layer));
    [view displayPosition:75 duration:300 rate:1];
    view.paused = YES;
    HARNESS_CHECK(!playhead(view.layer));
    view.paused = NO;
    [view displayPosition:75 duration:300 rate:1];
    view.moving = NO;
    HARNESS_CHECK(!playhead(view.layer));
    [view displayPosition:75 duration:300 rate:1];
    HARNESS_CHECK(!playhead(view.layer));
}

static void checkArcDrag(SGRStyleSurface *view, BOOL vinyl) {
    UIControl *seek = view.seek;
    StyleTouch *finger = [StyleTouch new];
    if (vinyl) {
        CALayer *head = [view valueForKey:@"head"];
        CGPoint center = CGPointMake(CGRectGetMidX(head.bounds), CGRectGetMidY(head.bounds));
        finger.point = [head convertPoint:center toLayer:seek.layer];
        HARNESS_CHECK([seek pointInside:finger.point withEvent:nil]);
        HARNESS_CHECK([seek beginTrackingWithTouch:(id)finger withEvent:nil]);
        [seek endTrackingWithTouch:(id)finger withEvent:nil];
        HARNESS_CHECK(fabs(view.fraction - .25) < .001);
    } else {
        SGRPosterArc a = SGRPosterArcIn(view.bounds.size.width, CGRectGetMaxY(UIEdgeInsetsInsetRect(view.bounds, view.margins)) - 8, false);
        CGFloat t = a.start + .25 * (a.end - a.start);
        finger.point = [view convertPoint:CGPointMake(a.x + a.radius * sin(t), a.y + a.radius * cos(t)) toView:seek];
    }
    HARNESS_CHECK([seek beginTrackingWithTouch:(id)finger withEvent:nil]);
    finger.point = CGPointMake(vinyl ? -2000 : 2000, -600);
    HARNESS_CHECK([seek continueTrackingWithTouch:(id)finger withEvent:nil] && view.fraction > .999);
    finger.point = CGPointMake(vinyl ? 2000 : -2000, 600);
    [seek endTrackingWithTouch:(id)finger withEvent:nil];
    HARNESS_CHECK(view.fraction < .001);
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
    HARNESS_CHECK(view.heart.buttonType == UIButtonTypeCustom && [view.heart imageForState:UIControlStateSelected]);
    checkSeek(view);
    if (style == SGRStyleBedside) {
        SGRStyleBed *bed = (id)view;
        [bed setLyricRows:@[@"Previous", @"First line", @"Next line", @"After", @"Last"] current:1 animated:NO];
        [bed layoutIfNeeded];
        HARNESS_CHECK(CGRectGetMinY(bed.lyric.frame) > 0 && CGRectGetMinY(bed.nextLyric.frame) > CGRectGetMaxY(bed.lyric.frame));
        HARNESS_CHECK([bed.nextLyric.text isEqual:@"Next line"] && [bed.lyricsButton.accessibilityValue isEqual:@"First line"]);
        bed.lyric.text = @"Next line";
        [bed setLyricRows:@[@"First line", @"Next line", @"After", @"Last"] current:1 animated:YES];
        [bed layoutIfNeeded];
        HARNESS_CHECK([bed.lyric.superview.layer animationForKey:@"bedside"] && [bed.nextLyric.text isEqual:@"After"]);
        [bed setLyricRows:@[] current:0 animated:NO];
        HARNESS_CHECK(!bed.nextLyric.text.length && ![bed.lyric.superview.layer animationForKey:@"bedside"]);
    }
    if (style == SGRStyleClassic) {
        HARNESS_CHECK(view.lyricsButton.isAccessibilityElement);
        for (UIView *part in view.lyricsButton.subviews) HARNESS_CHECK(![part isKindOfClass:UIImageView.class]);
        HARNESS_CHECK(view.art.superview.layer.transform.m34 != 0 && view.art.frame.size.width > 0);
    }
    if (style == SGRStyleVinyl) {
        HARNESS_CHECK(view.art.bounds.size.width == view.art.bounds.size.height && view.art.bounds.size.width < phone.width * .5);
        CALayer *weight = [view valueForKey:@"weight"];
        CGRect counterweight = [weight convertRect:weight.bounds toLayer:view.layer];
        HARNESS_CHECK(!CGRectIntersectsRect(counterweight, view.styles.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(counterweight, view.close.frame));
        HARNESS_CHECK(CGRectGetMinY(view.total.frame) > CGRectGetMaxY(view.art.frame));
        HARNESS_CHECK(CGRectGetMinY(view.elapsed.frame) == CGRectGetMinY(view.total.frame));
        HARNESS_CHECK(!CGRectIntersectsRect(view.total.frame, view.elapsed.frame));
    }
    if (style == SGRStyleArc || style == SGRStyleVinyl) checkArcDrag(view, style == SGRStyleVinyl);
    checkSweep(view);
    view.moving = YES;
    if (style == SGRStyleVinyl) HARNESS_CHECK(repeating(view.art.layer));
    if (style == SGRStyleArc) {
        CFTimeInterval start = 0;
        NSUInteger count = 0;
        for (CALayer *bar in view.seek.layer.sublayers) {
            CAKeyframeAnimation *wave = (id)[bar animationForKey:@"wave"];
            if (!wave) continue;
            if (!count) start = wave.beginTime;
            HARNESS_CHECK(start > 0 && wave.beginTime == start && wave.repeatCount > 1);
            HARNESS_CHECK([wave.keyPath isEqual:@"bounds.size.height"] && bar.anchorPoint.y == 0);
            HARNESS_CHECK(wave.values.count > 8 && [wave.values.firstObject isEqual:wave.values.lastObject]);
            HARNESS_CHECK([NSSet setWithArray:wave.values].count > 5 && (wave.timeOffset > 0) == (count > 0));
            count++;
        }
        HARNESS_CHECK(count == 17 && !CGRectIntersectsRect(view.lyricsButton.frame, view.play.frame));
        view.lyric.text = @"A different line";
        [view updateContent];
        [view layoutIfNeeded];
        for (CALayer *bar in view.seek.layer.sublayers) {
            CAAnimation *wave = [bar animationForKey:@"wave"];
            if (wave) HARNESS_CHECK(wave.beginTime == start);
        }
        HARNESS_CHECK(repeating(view.seek.layer));
    }
    view.paused = YES;
    HARNESS_CHECK([view.play.accessibilityLabel isEqual:@"Play"] && !repeating(view.layer));
    if (style == SGRStyleArc) for (CALayer *bar in view.seek.layer.sublayers) HARNESS_CHECK(![bar animationForKey:@"wave"]);
    view.paused = NO;
    if (style == SGRStyleArc) HARNESS_CHECK(repeating(view.seek.layer));
    HARNESS_CHECK([view.play.accessibilityLabel isEqual:@"Pause"]);
    view.moving = NO;
    HARNESS_CHECK(!repeating(view.layer));
    view.moving = YES;
    [view displayPosition:75 duration:300 rate:1];
    [host removeFromSuperview];
    HARNESS_CHECK(!repeating(view.layer) && !playhead(view.layer));
}

// The timing model lives in Spotify's session. Supply just its word fields
// to exercise the actual text and glow ranges in the standalone harness.
@interface StyleWord : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger start, end;
@property (nonatomic) BOOL joined;
@end
@implementation StyleWord
@end

static void checkSungText(void) {
    NSMutableArray *words = [NSMutableArray new];
    for (NSString *piece in @[@"Sun", @"rise", @"today"]) {
        StyleWord *word = [StyleWord new];
        word.text = piece;
        word.joined = words.count == 1;
        word.start = words.count * 300;
        word.end = word.start + (word.joined ? 500 : 300);
        [words addObject:word];
    }
    HARNESS_CHECK(styleWordAt(words, -1) == -1 && styleWordAt(words, 299) == 0 && styleWordAt(words, 300) == 1);
    NSAttributedString *early = styleSungText(@"Sunrise today", words, 1, YES, 24, YES);
    NSAttributedString *later = styleSungText(@"Sunrise today", words, 2, YES, 24, YES);
    NSRange glow;
    HARNESS_CHECK([early attribute:NSShadowAttributeName atIndex:3 effectiveRange:&glow] && NSEqualRanges(glow, NSMakeRange(3, 4)));
    HARNESS_CHECK(![later attribute:NSShadowAttributeName atIndex:3 effectiveRange:NULL]);
    HARNESS_CHECK([later attribute:NSShadowAttributeName atIndex:8 effectiveRange:&glow] && NSEqualRanges(glow, NSMakeRange(8, 5)));
    for (NSAttributedString *line in @[early, later]) {
        UIFont *a = [line attribute:NSFontAttributeName atIndex:3 effectiveRange:NULL];
        UIFont *b = [line attribute:NSFontAttributeName atIndex:8 effectiveRange:NULL];
        HARNESS_CHECK(a.pointSize == 24 && b.pointSize == 36);
    }
    NSAttributedString *plain = styleSungText(@"Line timing", @[], -1, NO, 24, NO);
    HARNESS_CHECK(![plain attribute:NSShadowAttributeName atIndex:0 effectiveRange:NULL]);
    HARNESS_CHECK(![plain attribute:NSForegroundColorAttributeName atIndex:5 effectiveRange:NULL]);
}

static void checkSeekReports(void) {
    SGRStyleSeekRequest request = {120, 10};
    HARNESS_CHECK(fabs(styleSeekPosition(&request, 26, 1.5, 10.2) - 120.3) < .001);
    HARNESS_CHECK(styleSeekPosition(&request, 120.45, 1.5, 10.3) == 120.45 && !request.sent);
    request = (SGRStyleSeekRequest){15, 20};
    HARNESS_CHECK(styleSeekPosition(&request, 93, 0, 20.3) == 15);
    HARNESS_CHECK(styleSeekPosition(&request, 93, 0, 20.9) == 93 && !request.sent);
    request = (SGRStyleSeekRequest){170, 30};
    HARNESS_CHECK(styleSeekPosition(&request, 170, 0, 30.1) == 170 && !request.sent);
}

// Exercise the real reversible transition without waiting on wall-clock timing.
static void checkReadingMotion(UIWindow *window, NSInteger style) {
    CGSize phone = CGSizeMake(393, 852);
    UIView *host = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, phone}];
    [window addSubview:host];
    SGRStyleSurface *player = SGRMakeStyle(style, phone, NO);
    SGRStyleReading *page = [[SGRStyleReading alloc] initWithFrame:host.bounds];
    UIEdgeInsets safe = UIEdgeInsetsMake(59, 0, 34, 0);
    placeStyle(player, phone, safe);
    placeStyle(page, phone, safe);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32)];
    player.art.image = page.art.image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.systemTealColor setFill];
        UIRectFill(CGRectMake(0, 0, 32, 32));
    }];
    [host addSubview:player];
    [host addSubview:page];
    [host layoutIfNeeded];
    NSUInteger count = page.subviews.count;
    for (NSUInteger step = 0; step < 4; step++) {
        BOOL opening = step == 0 || step == 1 || step == 3;
        BOOL cancel = step == 0;
        BOOL travel = step != 3;
        __block BOOL finished = NO, expanded = NO;
        UIViewPropertyAnimator *motion = styleReadingTransition(player, page, opening, travel, .44, ^(BOOL reading) {
            finished = YES;
            expanded = reading;
        });
        [motion startAnimation];
        [motion pauseAnimation];
        motion.fractionComplete = .42;
        if (travel && style == SGRStyleArc) {
            HARNESS_CHECK(player.art.hidden && page.art.hidden && page.subviews.count == count + 1);
            HARNESS_CHECK(player.play.hidden && !page.play.hidden);
        }
        if (!travel) HARNESS_CHECK(!player.art.hidden && !player.play.hidden && page.subviews.count == count);
        [motion stopAnimation:NO];
        [motion finishAnimationAtPosition:cancel ? UIViewAnimatingPositionStart : UIViewAnimatingPositionEnd];
        HARNESS_CHECK(finished && expanded == (opening != cancel));
        HARNESS_CHECK(!player.art.hidden && !page.art.hidden && !player.play.hidden && page.subviews.count == count);
        if (expanded) HARNESS_CHECK(CGAffineTransformIsIdentity(page.play.transform) && page.stage.alpha == 1);
    }
    [host removeFromSuperview];
}

static void checkReading(UIWindow *window) {
    SGRStyleReading *page = [[SGRStyleReading alloc] initWithFrame:CGRectMake(0, 0, 320, 568)];
    page.margins = UIEdgeInsetsMake(20, 0, 0, 0);
    page.nextTitle.text = @"A song in the queue";
    page.nextCover.image = [UIImage systemImageNamed:@"music.note"];
    [window addSubview:page];
    [page displayPosition:75 duration:300];
    [page layoutIfNeeded];
    HARNESS_CHECK(page.styles.hidden && !page.close.hidden && CGRectContainsRect(page.bounds, page.upNext.frame));
    HARNESS_CHECK(CGRectGetMinY(page.stage.frame) > CGRectGetMaxY(page.art.frame));
    HARNESS_CHECK(CGRectGetMaxY(page.stage.frame) <= CGRectGetMinY(page.seek.frame));
    HARNESS_CHECK(CGRectGetMinY(page.upNext.frame) > CGRectGetMaxY(page.play.frame));
    HARNESS_CHECK(CGRectContainsRect(page.upNext.bounds, page.nextTitle.frame));
    HARNESS_CHECK(!CGRectIntersectsRect(page.nextCover.frame, page.nextTitle.frame));
    HARNESS_CHECK(!CGRectIntersectsRect(page.nextCaption.frame, page.nextTitle.frame));
    checkSeek(page);
    checkSweep(page);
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
    __block NSInteger set = -1, backs = 0, previews = 0, focuses = 0;
    gallery.onFocusChanged = ^{ focuses++; };
    gallery.onSet = ^(NSInteger index) { set = index; };
    gallery.onBack = ^{ backs++; };
    gallery.makePreview = ^SGRStyleSurface *(NSInteger index, CGSize size) {
        previews++;
        HARNESS_CHECK(size.width == 390 && size.height == 844);
        SGRStyleSurface *sample = SGRMakeStyle(index, size, YES);
        HARNESS_CHECK(sample.preview && !sample.userInteractionEnabled && !sample.moving);
        return sample;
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
    HARNESS_CHECK(previews == 3 && focuses == 1 && !repeating(pages.layer));
    HARNESS_CHECK([gallery.currentPreview isKindOfClass:SGRStylePoster.class]);
    HARNESS_CHECK(dots.transform.a > .5 && dots.transform.a < .6 && dots.frame.size.height >= 43.9);
    HARNESS_CHECK(edit.bounds.size.height >= 38 && edit.bounds.size.height <= 44);
    HARNESS_CHECK([edit pointInside:CGPointMake(12, (edit.bounds.size.height - 44) / 2 + .5) withEvent:nil]);
    CGFloat stride = pages.bounds.size.width;
    HARNESS_CHECK(stride > 0 && stride < gallery.bounds.size.width);
    HARNESS_CHECK(fabs(pages.contentOffset.x - stride * (rtl ? 1 : 5)) < 1);
    gallery.motionEnabled = YES;
    UIView *outgoing = gallery.currentCard;
    [gallery scrollViewWillBeginDragging:pages];
    pages.contentOffset = CGPointMake(stride * (rtl ? 1.65 : 4.35), 0);
    HARNESS_CHECK(previews == 3 && focuses == 1 && outgoing.transform.a < gallery.currentCard.transform.a);
    [gallery reloadPreviews];
    HARNESS_CHECK(previews == 3);
    CGPoint destination = CGPointMake(stride * (rtl ? 2 : 4), 0);
    [gallery scrollViewWillEndDragging:pages withVelocity:CGPointZero targetContentOffset:&destination];
    pages.contentOffset = destination;
    __block NSInteger refreshes = 0;
    gallery.refreshPreview = ^(SGRStyleSurface *sample, NSInteger index) {
        HARNESS_CHECK(sample.preview && !sample.moving);
        refreshes++;
    };
    [gallery scrollViewDidEndDragging:pages willDecelerate:NO];
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleBedside && dots.currentPage == SGRStyleBedside);
    HARNESS_CHECK(previews == 4 && refreshes == 3 && set == -1 && !backs);
    HARNESS_CHECK(focuses == 2 && [gallery.currentPreview isKindOfClass:SGRStyleBed.class]);
    HARNESS_CHECK(CGAffineTransformIsIdentity(gallery.currentCard.transform) &&
                  outgoing.transform.a > .99 && outgoing.transform.a < 1);
    gallery.motionEnabled = NO;
    HARNESS_CHECK(CGAffineTransformIsIdentity(outgoing.transform));
    dots.currentPage = SGRStyleVinyl;
    [dots sendActionsForControlEvents:UIControlEventValueChanged];
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleVinyl && [dots.accessibilityLabel isEqual:SGRStyleName(SGRStyleVinyl)]);
    NSInteger before = previews;
    UIView *vinyl = gallery.currentCard.subviews.firstObject;
    [gallery reloadPreviews];
    HARNESS_CHECK(previews == before && refreshes == 6 && gallery.currentCard.subviews.firstObject == vinyl);
    HARNESS_CHECK(focuses == 3 && [gallery.currentPreview isKindOfClass:SGRStyleTurntable.class]);
    HARNESS_CHECK(gallery.selectedIndex == SGRStyleVinyl && !repeating(pages.layer));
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
        SGRStyleSurface *face = (id)card.subviews.firstObject.subviews.firstObject;
        UIEdgeInsets expected = index == SGRStyleCinema ? UIEdgeInsetsMake(0, 47, 0, 34) : gallery.safeAreaInsets;
        HARNESS_CHECK(UIEdgeInsetsEqualToEdgeInsets(face.margins, expected));
        [gallery showCards:NO];
        CGRect full = [face convertRect:face.bounds toView:gallery];
        HARNESS_CHECK(fabs(full.origin.x) < .01 && fabs(full.origin.y) < .01);
        HARNESS_CHECK(fabs(full.size.width - 390) < .01 && fabs(full.size.height - 844) < .01);
        [gallery showCards:YES];
        CGRect compact = [face convertRect:face.bounds toView:gallery];
        HARNESS_CHECK(fabs(compact.size.width - 390 * .72) < .01 && fabs(compact.size.height - 844 * .72) < .01);
        HARNESS_CHECK(fabs(dots.center.y - CGRectGetMaxY(compact) - 14) < 1);
        HARNESS_CHECK(fabs(CGRectGetMinY(edit.frame) - CGRectGetMaxY(compact) - 36) < 1);
    }
    [[gallery valueForKey:@"back"] sendActionsForControlEvents:UIControlEventTouchUpInside];
    HARNESS_CHECK(backs == 1 && set == SGRStyleVinyl && [gallery accessibilityPerformEscape] && backs == 2);
    // Interrupt opening with a quick Set, then switch off motion mid-zoom.
    // The handoff must finish exactly once, including the no-animation path.
    __block NSInteger finishes = 0;
    gallery.motionEnabled = YES;
    [gallery presentCards];
    [gallery dismissToIndex:gallery.selectedIndex completion:^{ finishes++; }];
    gallery.motionEnabled = NO;
    HARNESS_CHECK(finishes == 1 && !gallery.superview && ![gallery valueForKey:@"zoom"]);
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
        checkSungText();
        checkSeekReports();
        for (NSInteger style = 0; style < SGRStyleCount(); style++) @autoreleasepool {
            checkReadingMotion(self.window, style);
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
