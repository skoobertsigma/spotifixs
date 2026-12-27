// The player's title and artist styling (PlayerTitle.x, compiled through Logos) on labels shaped as Spotify's: the title
// a marquee view drawing through a UILabel inside it (9.1.90's Encore marquee), the artist a label. Spotify's setters
// are called as Spotify calls them, with a stand-in for its family (Georgia), and the type is read off the labels.
// Then the title row as 9.2.0 builds it (runRow): the title reaching the ⋯ and one explicit mark after it, closed and
// slid beside the lyrics' thumbnail as PlayerLyrics.x moves it.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/Player.h"
#import "../harness-fail.h"
#import "mode-launch.h"

@implementation SPTPlayerTrack
@end
@implementation SPTPlayerState
@end

static SGAppFont drawn = SGAppFontSystem;
static BOOL lyricsOpen, starAdd;
static NSNumber *centerTitle, *addSide, *moreSide;
static int checked, failed;

SGAppFont SGAppFontDrawn(void) { return drawn; }
BOOL SGRStarAddOn(void) { return starAdd; }
BOOL SGRedesignedUI(void) { return YES; }
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqual:SGRKeyPlayerCenterTitle] && centerTitle) return centerTitle.boolValue;
    return fallback;
}
BOOL SGEnabled(NSString *key) { return SGFlag(key, YES); }
static NSInteger badgeStyle = -1;
static NSUInteger badgeReads;
NSInteger SGInt(NSString *key, NSInteger fallback) {
    if ([key isEqual:SGRKeyPlayerTitleAddSide] && addSide) return addSide.integerValue;
    if ([key isEqual:SGRKeyPlayerTitleMoreSide] && moreSide) return moreSide.integerValue;
    if (![key isEqual:SGRKeyExplicitBadgeStyle]) return fallback;
    badgeReads++;
    return badgeStyle;
}
static void selectBadge(SGRExplicitBadgeStyle style) {
    badgeStyle = style;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRExplicitBadgeDidChangeNotification object:nil];
}
void SGPresentDark(UIViewController *controller) {}
UIColor *SGRAccentColor(void) { return nil; }
SPTPlayerState *SGPlayerState(void) { return nil; }
BOOL SGRPlayerPageOpen(void) { return lyricsOpen; }
void SGRBackdropInkObserve(UIView *view, void (^changed)(void)) {}
UIColor *SGRInkFor(UIView *view, CGFloat alpha, CGFloat lightAlpha, BOOL *plusL) {
    if (plusL) *plusL = NO;
    return [UIColor colorWithWhite:1 alpha:alpha];
}
BOOL SGRPlayerTwoColumns(void) { return NO; }
NSString *SGLyricsTranslatedTitle(NSString *trackID, NSString *title, NSString *artist, NSString **artistOut) { return nil; }
NSString *SGLyricsSimplifiedTitle(NSString *title) { return title; }
NSNotificationName const SGTranslatedTitleDidChangeNotification = @"title-style.translated";
NSNotificationName const SGTitleTranslationSettingsDidChangeNotification = @"title-style.settings";
NSNotificationName const SGSimplifyTitlesDidChangeNotification = @"title-style.simplify";
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *child in root.subviews) {
        UIView *found = SGRFindByIdentifier(child, identifier, cacheKey);
        if (found) return found;
    }
    return nil;
}

static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}
static CGFloat weightOf(UIFont *font) {
    return [[font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute][UIFontWeightTrait] doubleValue];
}
// The height a fresh label gives the same text in `font`: what the row's layout must make room for.
static CGFloat heightFor(NSString *text, UIFont *font) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = font;
    return label.intrinsicContentSize.height;
}

// Spotify's Encore marquee as the trees show it: a clipping view drawing through a UILabel sized to its text, at the
// leading end while the text fits.
@interface HeaderCoverArtTiltView : UIView @end
@implementation HeaderCoverArtTiltView @end
@interface MarqueeMock : UIView
@property (nonatomic, strong) UILabel *label;
@end
@implementation MarqueeMock
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.label.intrinsicContentSize;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = rtl && size.width < self.bounds.size.width ? self.bounds.size.width - size.width : 0;
    self.label.frame = CGRectMake(x, (self.bounds.size.height - size.height) / 2, size.width, size.height);
}
@end

// The information unit's title row as Spotify 9.2.0 builds it (design/spotify-920/device/920-track-more-tree.txt:476-528)
// in the redesign's 32 pt margins: a row stack of the track info, Spotify's X (24 pt) and add button (48 pt) 12 pt
// apart, both put away by alpha with the ⋯ standing in the add button's slot (PlayerMenu.m), or with Star add button on
// the add button's kept for the star and the ⋯ standing in the row's end; in the track info the
// title marquee over a stack of badges leading the artist marquee 8 pt after it, the two explicit marks each in a
// 12 pt holder Spotify hides or shows.
typedef struct {
    UIView *unit, *thumb, *element, *container, *more, *ageHolder, *explicitHolder, *speed, *addSlot, *banSlot, *pill;
    UIStackView *row, *badges;
    MarqueeMock *title, *artist;
} Row;

static NSArray<UIView *> *allViews(UIView *root) {
    NSMutableArray *views = [NSMutableArray arrayWithObject:root];
    for (UIView *child in root.subviews) [views addObjectsFromArray:allViews(child)];
    return views;
}

static UIView *markHolder(NSString *identifier) {
    UIView *holder = [UIView new], *mark = [UIView new];
    UILabel *text = [UILabel new];
    mark.accessibilityIdentifier = identifier;
    mark.isAccessibilityElement = YES;
    mark.accessibilityLabel = @"19";
    text.text = @"19";
    text.font = [UIFont systemFontOfSize:8];
    mark.frame = text.frame = CGRectMake(0, 0, 12, 12);
    [mark addSubview:text];
    [holder addSubview:mark];
    [holder.widthAnchor constraintEqualToConstant:12].active = YES;
    holder.hidden = YES;
    return holder;
}

static MarqueeMock *marquee(NSString *identifier, NSString *text, UIFont *font) {
    MarqueeMock *view = [MarqueeMock new];
    view.accessibilityIdentifier = identifier;
    view.clipsToBounds = YES;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    view.label = [UILabel new];
    view.label.text = text;
    view.label.font = font;
    [view addSubview:view.label];
    return view;
}

// The trailing ends a title row is seen with: the ⋯ in Spotify's put away add button's slot; no add button, Spotify's
// slots hidden and the ⋯ standing in the row's end (PlayerMenu.m's fallback, as for a local file); the AI DJ's, no ⋯
// and a 48 pt button of Spotify's arranged after the title; nothing at all after the title; and an episode's with
// Spotify's skip ad pill up (SkipAdButtonProps, arranged between the title and the X's slot, 9.2.0 tree), the add
// button's slot after it holding the ⋯, or hidden with the ⋯ in the row's end (issue #28's iPad); and Star add
// button's, the add button's slot drawing the star with Spotify's X put away and the ⋯ in the row's end (issue #44).
typedef NS_ENUM(NSInteger, RowShape) { RowAddSlot, RowNoAddSlot, RowDJ, RowBare, RowPill, RowPillNoAdd, RowStar };
static NSString *const kShapeNames[] = {@"with the ⋯ in the add button's slot", @"without an add button", @"of the AI DJ",
                                        @"with nothing after the title", @"with the skip pill and the ⋯ in the add button's slot",
                                        @"with the skip pill and no add button", @"with the star and the ⋯ in the row's end"};
// The pill as 9.2.0 draws "건너뛰기": a 16 pt icon, the word and 13 pt insets (design/issue28/IMG_0116.png, 91 pt).
static const CGFloat kPillWidth = 91;

@interface PhoneTitleRow : UIStackView
@end
@implementation PhoneTitleRow
- (UITraitCollection *)traitCollection {
    return [[super traitCollection] traitCollectionByModifyingTraits:^(id<UIMutableTraits> traits) {
        traits.userInterfaceIdiom = UIUserInterfaceIdiomPhone;
    }];
}
@end

static Row buildRow(UIWindow *window, NSString *title, BOOL rtl, RowShape shape, NSString *artistText) {
    Row r = {0};
    r.unit = [[UIView alloc] initWithFrame:CGRectMake(0, 200, 402, 64)];
    r.row = [[PhoneTitleRow alloc] initWithFrame:CGRectMake(32, 8, 338, 48)];
    r.row.spacing = 12;
    r.element = [UIView new];
    [r.element setContentHuggingPriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    [r.element setContentCompressionResistancePriority:UILayoutPriorityDefaultLow - 1 forAxis:UILayoutConstraintAxisHorizontal];
    UIView *banSlot = r.banSlot = [UIView new];
    r.addSlot = [UIView new];
    [banSlot.widthAnchor constraintEqualToConstant:24].active = YES;
    [r.addSlot.widthAnchor constraintEqualToConstant:48].active = YES;
    banSlot.alpha = 0;
    r.addSlot.alpha = shape == RowDJ || shape == RowStar ? 1 : 0;
    banSlot.hidden = shape != RowAddSlot && shape != RowPill && shape != RowStar;
    r.addSlot.hidden = shape == RowNoAddSlot || shape == RowBare || shape == RowPillNoAdd;
    if (shape != RowDJ) {
        UIView *add = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
        add.accessibilityIdentifier = @"Components.UI.AddToButton";
        [r.addSlot addSubview:add];
    }
    // An episode's own 48 pt thumbnail, which Spotify shows before the title on its own (9.2.0, a video episode).
    r.thumb = [UIView new];
    [r.thumb.widthAnchor constraintEqualToConstant:48].active = YES;
    r.thumb.hidden = YES;
    r.pill = [UIView new];
    r.pill.backgroundColor = UIColor.darkGrayColor;
    [r.pill.widthAnchor constraintEqualToConstant:kPillWidth].active = YES;
    r.pill.hidden = shape != RowPill && shape != RowPillNoAdd;
    for (UIView *view in @[r.thumb, r.element, r.pill, banSlot, r.addSlot]) [r.row addArrangedSubview:view];
    r.container = [UIView new];
    r.container.translatesAutoresizingMaskIntoConstraints = NO;
    [r.element addSubview:r.container];
    UIFont *spotifyTitle = [UIFont fontWithName:@"Georgia-Bold" size:24], *spotifyArtist = [UIFont fontWithName:@"Georgia" size:16];
    r.title = marquee(@"now-playing-title-label", title, spotifyTitle);
    r.artist = marquee(@"now-playing-subtitle-label", artistText, spotifyArtist);
    r.badges = [UIStackView new];
    r.badges.spacing = 2;
    r.badges.translatesAutoresizingMaskIntoConstraints = NO;
    r.ageHolder = markHolder(@"Components.UI.19andOverIcon");
    r.explicitHolder = markHolder(@"Components.UI.ExplicitIcon");
    r.speed = [UIView new];
    [r.speed.widthAnchor constraintEqualToConstant:12].active = YES;
    r.speed.hidden = YES;
    for (UIView *view in @[r.explicitHolder, r.ageHolder, r.speed]) [r.badges addArrangedSubview:view];
    for (UIView *view in @[r.title, r.badges, r.artist]) [r.container addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [r.container.leadingAnchor constraintEqualToAnchor:r.element.leadingAnchor],
        [r.container.trailingAnchor constraintEqualToAnchor:r.element.trailingAnchor],
        [r.container.topAnchor constraintEqualToAnchor:r.element.topAnchor],
        [r.container.bottomAnchor constraintEqualToAnchor:r.element.bottomAnchor],
        [r.title.leadingAnchor constraintEqualToAnchor:r.container.leadingAnchor],
        [r.title.trailingAnchor constraintEqualToAnchor:r.container.trailingAnchor],
        [r.title.topAnchor constraintEqualToAnchor:r.container.topAnchor],
        [r.title.heightAnchor constraintEqualToConstant:28],
        [r.badges.leadingAnchor constraintEqualToAnchor:r.container.leadingAnchor],
        [r.badges.topAnchor constraintEqualToAnchor:r.title.bottomAnchor],
        [r.badges.heightAnchor constraintEqualToConstant:20],
        [r.artist.leadingAnchor constraintEqualToAnchor:r.badges.trailingAnchor constant:8],
        [r.artist.trailingAnchor constraintEqualToAnchor:r.container.trailingAnchor],
        [r.artist.topAnchor constraintEqualToAnchor:r.title.bottomAnchor],
        [r.artist.heightAnchor constraintEqualToConstant:20],
    ]];
    [r.unit addSubview:r.row];
    [window addSubview:r.unit];
    if (rtl) {
        for (UIView *view in allViews(r.unit)) view.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
    }
    [r.row layoutIfNeeded];
    if (shape == RowDJ || shape == RowBare) return r;
    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    CGRect bounds = r.row.bounds;
    more.frame = !r.addSlot.hidden && shape != RowStar ? r.addSlot.frame : CGRectMake(rtl ? 0 : CGRectGetMaxX(bounds) - 48, 0, 48, 48);
    [r.row addSubview:more];
    r.more = more;
    return r;
}

static UIView *drawnMark(Row r) {
    for (UIView *view in r.container.subviews) {
        if ([NSStringFromClass(view.class) isEqualToString:@"SGRTitleMark"]) return view;
    }
    return nil;
}

// Catalyst resolves a symbol's traits when it enters an image view. Compare
// the resolved outlines at the same size and tint, as in artist-profile/native.m.
static NSData *markAlpha(UIImageView *view) {
    if (!view.image.isSymbolImage || !view.preferredSymbolConfiguration) return nil;
    UIImage *glyph = [view.image imageByApplyingSymbolConfiguration:view.preferredSymbolConfiguration] ?: view.image;
    glyph = [glyph imageWithTintColor:UIColor.blackColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize box = view.bounds.size;
    if (box.width < 4 || box.height < 4 || glyph.size.width <= 0 || glyph.size.height <= 0) return nil;
    CGFloat fit = MIN(box.width / glyph.size.width, box.height / glyph.size.height);
    CGSize size = CGSizeMake(glyph.size.width * fit, glyph.size.height * fit);
    size_t width = ceil(box.width * 2), height = ceil(box.height * 2);
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, space,
                                                kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(context);
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, 2, -2);
    UIGraphicsPushContext(context);
    [glyph drawInRect:CGRectMake((box.width - size.width) / 2, (box.height - size.height) / 2, size.width, size.height)];
    UIGraphicsPopContext();
    CGContextRelease(context);
    uint8_t *rgba = pixels.mutableBytes;
    for (size_t i = 0; i < width * height; i++) rgba[i] = rgba[4 * i + 3];
    pixels.length = width * height;
    return pixels;
}

static BOOL markMatches(UIView *mark, NSString *symbol) {
    if (![mark isKindOfClass:UIImageView.class] || !mark.window) return NO;
    UIImageView *icon = (UIImageView *)mark;
    NSData *actual = markAlpha(icon);
    UIImageView *reference = [[UIImageView alloc] initWithFrame:icon.bounds];
    reference.contentMode = icon.contentMode;
    reference.preferredSymbolConfiguration = icon.preferredSymbolConfiguration;
    [icon addSubview:reference];
    reference.image = [UIImage systemImageNamed:symbol];
    NSData *expected = markAlpha(reference);
    reference.image = [UIImage systemImageNamed:[symbol isEqual:@"19.circle.fill"] ? @"e.square.fill" : @"19.circle.fill"];
    NSData *other = markAlpha(reference);
    [reference removeFromSuperview];
    if (!actual.length || actual.length != expected.length || actual.length != other.length) return NO;
    // Bound antialiasing differences by the separation of these two glyphs on this host.
    const uint8_t *a = actual.bytes, *b = expected.bytes, *c = other.bytes;
    double ink = 0, wanted = 0, alternate = 0, error = 0, separation = 0;
    for (NSUInteger i = 0; i < actual.length; i++) {
        ink += a[i];
        wanted += b[i];
        alternate += c[i];
        error += abs(a[i] - b[i]);
        separation += abs(b[i] - c[i]);
    }
    return ink > 0 && wanted > 0 && alternate > 0 && separation > 0 &&
           fabs(ink - wanted) <= separation / 10 && error <= separation / 3;
}

static NSUInteger marksSeen(Row r) {
    NSUInteger seen = 0;
    for (UIView *view in allViews(r.container)) {
        BOOL mark = [NSStringFromClass(view.class) isEqualToString:@"SGRTitleMark"]
            || [view.accessibilityIdentifier hasPrefix:@"Components.UI.19andOverIcon"] || [view.accessibilityIdentifier hasPrefix:@"Components.UI.ExplicitIcon"];
        BOOL shown = YES;
        for (UIView *v = view; v && v != r.unit; v = v.superview) shown &= !v.hidden && v.alpha > 0.01;
        if (mark && shown && view.bounds.size.width > 0 && view.window) seen++;
    }
    return seen;
}

static CGRect inRow(Row r, UIView *view) {
    return [view.superview convertRect:view.frame toView:r.row];
}

// The ink of the title's first letter, drawn by the label itself: its cap top and baseline in the container.
static void capOf(Row r, CGFloat *top, CGFloat *bottom) {
    UILabel *label = r.title.label;
    CGFloat scale = 3;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = scale;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:label.bounds.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [label.layer renderInContext:context.CGContext];
    }];
    CGImageRef cg = image.CGImage;
    size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    uint8_t *pixels = calloc(w * h, 4);
    CGContextRef context = CGBitmapContextCreate(pixels, w, h, 8, w * 4, CGColorSpaceCreateDeviceRGB(), (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0, 0, w, h), cg);
    long first = -1, last = -1;
    for (size_t y = 0; y < h; y++) {
        for (size_t x = 0; x < (size_t)(10 * scale) && x < w; x++) {
            if (pixels[(y * w + x) * 4 + 3] > 128) {
                if (first < 0) first = (long)y;
                last = (long)y;
                break;
            }
        }
    }
    CGContextRelease(context);
    free(pixels);
    CGFloat origin = [label.superview convertPoint:label.frame.origin toView:r.container].y;
    *top = origin + first / scale;
    *bottom = origin + (last + 1) / scale;
}

// Until the work queued on the main queue so far has run, however busy the Mac is.
static void settle(void) {
    __block BOOL reached = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ reached = YES; });
    while (!reached) [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
}

// The lyrics coming (`slide` > 0) or going as PlayerLyrics.x moves the row: the type for them, then the title's
// arranged view slid toward the ⋯ by the thumbnail's 72 pt and its 16 pt gap, mirrored right to left.
static const CGFloat kLyricsSlide = 72 + 16;
static void slideRow(Row r, CGFloat slide) {
    lyricsOpen = slide > 0;
    SGRShownTitleRestyle();
    SGRShownTitleSlide(slide);
    BOOL rtl = r.row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    r.element.transform = CGAffineTransformMakeTranslation(rtl ? -slide : slide, 0);
    settle();
}

static void checkTrailingFade(Row r, BOOL rtl) {
    CALayer *mask = r.title.layer.mask;
    HARNESS_CHECK(mask && CGRectEqualToRect(mask.frame, r.title.bounds));
    size_t width = lround(mask.bounds.size.width * 3);
    HARNESS_CHECK(width > 30);
    uint8_t *pixels = calloc(width, 4);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixels, width, 1, 8, width * 4, rgb,
                                            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    HARNESS_CHECK(ctx);
    CGContextScaleCTM(ctx, 3, 3);
    CGContextTranslateCTM(ctx, 0, -CGRectGetMidY(mask.bounds));
    [mask renderInContext:ctx];
    int start = pixels[(rtl ? width - 1 : 0) * 4 + 3];
    int edge = pixels[(rtl ? 0 : width - 1) * 4 + 3];
    int middle = pixels[(rtl ? 14 : width - 15) * 4 + 3];
    CGContextRelease(ctx);
    CGColorSpaceRelease(rgb);
    free(pixels);
    check(start == 255 && edge < 15 && middle > edge && middle < start,
          @"overflow fades only at the trailing edge before the controls");
}

// Whether all of `view` is drawn: no view or mask over it up to the window cuts any of it.
static BOOL shownWhole(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        CGRect in = [view convertRect:view.bounds toView:v];
        if ((v.clipsToBounds || !v.superview) && !CGRectContainsRect(CGRectInset(v.bounds, -0.5, -0.5), in)) return NO;
        if (v.layer.mask && !CGRectContainsRect(CGRectInset(v.layer.mask.frame, -0.5, -0.5), in)) return NO;
    }
    return YES;
}

static void checkQuietFade(UIView *view, NSArray<NSNumber *> *steps) {
    settle();
    NSUInteger before = badgeReads;
    for (NSNumber *step in steps) {
        view.alpha = step.doubleValue;
        settle();
        check(badgeReads == before, @"same-side opacity changes leave the title row alone");
    }
}

static void checkQuietSlide(CGFloat slide) {
    settle();
    NSUInteger before = badgeReads;
    SGRShownTitleSlide(slide);
    SGRShownTitleSlide(slide);
    settle();
    check(badgeReads == before, @"repeating the current slide leaves the title row alone");
}

static void runRow(UIWindow *window) {
    drawn = SGAppFontSystem;
    lyricsOpen = NO;
    Row cold = buildRow(window, @"Whiplash", NO, RowBare, @"Metallica");
    cold.row.frame = CGRectMake(32, 8, 288, 48);
    cold.thumb.hidden = NO;
    UIView *tilt = [[HeaderCoverArtTiltView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    tilt.hidden = YES;
    cold.thumb.alpha = 0;
    [cold.thumb addSubview:tilt];
    cold.ageHolder.hidden = NO;
    [cold.row layoutIfNeeded];
    SGRShownTitleWatch(cold.unit);
    CGRect first = [cold.title convertRect:cold.title.bounds toView:cold.unit];
    CGRect markFrame = inRow(cold, drawnMark(cold));
    check(first.origin.x == 32 && first.size.width == 288 && markFrame.size.width > 0 &&
          CGRectGetMinX(inRow(cold, cold.artist)) == 0, @"hidden header cover leaves the first title and artist flush");
    cold.thumb.hidden = YES;
    SGRShownTitleWatch(cold.unit);
    check(CGRectEqualToRect(first, [cold.title convertRect:cold.title.bounds toView:cold.unit]) &&
          CGRectEqualToRect(markFrame, inRow(cold, drawnMark(cold))), @"collapsing the header after a drag does not move the mark or title");
    cold.thumb.hidden = NO;
    tilt.hidden = NO;
    settle();
    checkQuietFade(cold.thumb, @[@0.003, @0.009]);
    cold.thumb.alpha = 0.011;
    settle();
    check(CGRectGetMinX(inRow(cold, cold.title)) == 60, @"visible episode cover takes its width and gap again");
    cold.thumb.alpha = 0.009;
    settle();
    check(CGRectGetMinX(inRow(cold, cold.title)) == 0, @"transparent episode cover releases its gap");
    [cold.unit removeFromSuperview];
    // A plain song with a short title: the title's view reaches the ⋯, over Spotify's X and the add button's gap.
    Row r = buildRow(window, @"Whiplash - Remastered", NO, RowAddSlot, @"Metallica");
    CGRect addSlot = inRow(r, r.addSlot);
    SGRShownTitleWatch(r.unit);
    settle();
    check(fabs(CGRectGetMaxX(inRow(r, r.element)) - CGRectGetMinX(r.more.frame)) < 0.5 && CGRectEqualToRect(inRow(r, r.addSlot), addSlot),
          [NSString stringWithFormat:@"the title's view ends at the ⋯ (%.1f, ⋯ at %.1f; Spotify's ended at 242)",
           CGRectGetMaxX(inRow(r, r.element)), CGRectGetMinX(r.more.frame)]);
    check(marksSeen(r) == 0, @"a song that is not explicit shows no mark");
    checkQuietSlide(0);
    CGFloat width = r.element.bounds.size.width;
    SGRShownTitleSlide(kLyricsSlide);
    check(r.element.bounds.size.width < width, @"changed slide narrows the title");
    checkQuietSlide(kLyricsSlide);
    SGRShownTitleSlide(0);
    check(r.element.bounds.size.width == width, @"returning to zero restores the title width");

    CGRect bounds = window.bounds;
    window.bounds = CGRectMake(0, 0, 402, 874);
    UIControl *control = [UIControl new];
    [window addSubview:control];
    check(SGRPlayerTitleSetVideoSwitch(control, NO, ^BOOL { return YES; }), @"title mounts the video switch");
    r.unit.alpha = 0.01;
    settle();
    check(!SGRFindByIdentifier(r.row, SGRTitleVideoSwitchIdentifier, NULL), @"transparent unit releases the auxiliary slot");
    r.unit.alpha = 1;
    settle();
    check(SGRFindByIdentifier(r.row, SGRTitleVideoSwitchIdentifier, NULL) != nil, @"visible unit restores the auxiliary slot");
    SGRPlayerTitleSetVideoSwitch(nil, NO, nil);
    [control removeFromSuperview];
    window.bounds = bounds;

    // Explicit: Spotify shows both of its marks, as in IMG_2565.
    r.ageHolder.hidden = NO;
    r.explicitHolder.hidden = NO;
    settle();
    UIView *mark = drawnMark(r);
    check(marksSeen(r) == 1 && mark && !mark.hidden, [NSString stringWithFormat:@"an explicit song shows one mark (%lu)", (unsigned long)marksSeen(r)]);
    check(r.ageHolder.hidden && r.explicitHolder.hidden, @"Spotify's two marks before the artist are gone");
    check([mark.accessibilityLabel isEqualToString:@"19"] && mark.isAccessibilityElement, @"VoiceOver reads the mark as Spotify's");
    check(markMatches(mark, @"19.circle.fill") && [mark.tintColor isEqual:SGRSecondary()],
          @"the mark is the circled 19 in the secondary color");
    UIImageView *picture = (UIImageView *)mark;
    selectBadge(SGRExplicitBadgeE);
    check(picture.image && picture.image.renderingMode == UIImageRenderingModeAlwaysTemplate, @"E overrides the age symbol in the open player");
    selectBadge(SGRExplicitBadge19);
    check(picture.image && picture.image.renderingMode == UIImageRenderingModeAlwaysOriginal, @"the 19 retains its red ink");
    UIView *age = r.ageHolder.subviews.firstObject, *e = r.explicitHolder.subviews.firstObject;
    e.accessibilityLabel = @"Explicit";
    ((UILabel *)e.subviews.firstObject).text = @"E";
    selectBadge(SGRExplicitBadgeSpotify);
    settle();
    checkQuietFade(age, @[@0.7, @0.2, @1]);
    checkQuietFade(r.ageHolder, @[@0.6, @0.011]);
    r.ageHolder.alpha = 0.01;
    settle();
    check(!mark.hidden && markMatches(picture, @"e.square.fill") &&
          mark.isAccessibilityElement && [mark.accessibilityLabel isEqual:@"Explicit"],
          @"changing only the age holder's opacity switches both the symbol and VoiceOver source to E");
    checkQuietFade(r.ageHolder, @[@0.005, @0]);
    r.ageHolder.alpha = 1;
    settle();
    check(markMatches(picture, @"19.circle.fill") && [mark.accessibilityLabel isEqual:@"19"],
          @"restoring the age holder's opacity restores its symbol and VoiceOver label");
    for (NSNumber *choice in @[@(SGRExplicitBadgeE), @(SGRExplicitBadge19)]) {
        age.hidden = YES;
        settle();
        check([mark.accessibilityLabel isEqual:@"Explicit"], @"hidden glyph yields its VoiceOver label");
        selectBadge((SGRExplicitBadgeStyle)choice.integerValue);
        check(!mark.hidden && [mark.accessibilityLabel isEqual:@"Explicit"], @"VoiceOver uses the visible source when the age icon is hidden");
        e.subviews.firstObject.alpha = 0;
        settle();
        check(mark.hidden, @"shown holders with hidden and transparent glyphs produce no mark");
        e.subviews.firstObject.alpha = 1;
        settle();
        check(!mark.hidden, @"restoring glyph opacity restores the mark");
        CGRect bounds = e.bounds;
        e.bounds = CGRectZero;
        settle();
        check(mark.hidden, @"an empty icon contributes no mark even when its holder is shown");
        e.bounds = bounds;
        settle();
        check(!mark.hidden, @"restoring icon bounds restores the mark");
        age.hidden = NO;
    }
    selectBadge(SGRExplicitBadgeHidden);
    check(!picture.image && mark.isAccessibilityElement && [mark.accessibilityLabel isEqual:@"19"], @"Hidden removes the drawing and keeps its VoiceOver label");
    selectBadge(SGRExplicitBadgeSpotify);
    check(markMatches(picture, @"19.circle.fill"), @"Spotify's symbol returns immediately");
    CGRect title = [r.title.superview convertRect:r.title.frame toView:r.container];
    CGFloat textEnd = CGRectGetMinX(title) + r.title.label.intrinsicContentSize.width;
    CGFloat side = mark.frame.size.width, gap = CGRectGetMinX(mark.frame) - textEnd;
    // Apple's at a 20 pt title: 15.7 pt wide, 7.7 pt after the title (IMG_2566).
    check(side > 15 && side < 16.5 && gap > 7 && gap < 8.5,
          [NSString stringWithFormat:@"the mark is as big and as far from the title as the Music app's (%.1f wide, %.1f after)", side, gap]);
    CGFloat capTop, baseline;
    capOf(r, &capTop, &baseline);
    check(fabs(CGRectGetMidY(mark.frame) - (capTop + baseline) / 2) < 0.75,
          [NSString stringWithFormat:@"the mark is centered on the title's letters (%.2f, letters %.2f-%.2f)", CGRectGetMidY(mark.frame), capTop, baseline]);
    CGRect artist = [r.container convertRect:r.artist.bounds fromView:r.artist];
    check(fabs(CGRectGetMinX(artist) - CGRectGetMinX(title)) < 0.5, [NSString stringWithFormat:@"the artist starts under the title (%.1f)", CGRectGetMinX(artist)]);
    r.ageHolder.hidden = NO;
    settle();
    check(r.ageHolder.hidden && marksSeen(r) == 1, @"Spotify showing its mark again leaves the one mark");

    // Another badge before the artist keeps the artist after it.
    r.speed.hidden = NO;
    SGRShownTitleWatch(r.unit);
    artist = [r.container convertRect:r.artist.bounds fromView:r.artist];
    check(CGRectGetMinX(artist) > CGRectGetMinX(title) + 12, @"the artist stays after another badge");
    r.speed.hidden = YES;
    SGRShownTitleWatch(r.unit);

    // The lyrics' smaller title takes a smaller mark, still right after a title that fits beside the thumbnail.
    slideRow(r, kLyricsSlide);
    CGFloat small = mark.frame.size.width;
    check(small < side && fabs(small / r.title.label.font.capHeight - side / [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold].capHeight) < 0.01,
          [NSString stringWithFormat:@"with the lyrics open the mark keeps to the 17 pt title (%.1f)", small]);
    r.title.label.text = @"Whiplash";
    settle();
    textEnd = CGRectGetMinX(title) + r.title.label.intrinsicContentSize.width;
    check(marksSeen(r) == 1 && shownWhole(mark) && fabs(CGRectGetMinX(mark.frame) - textEnd - small / 2) < 0.5
          && r.title.label.intrinsicContentSize.width <= r.title.bounds.size.width,
          [NSString stringWithFormat:@"with the lyrics open a short title keeps its whole text and the mark right after it (%.1f after)",
           CGRectGetMinX(mark.frame) - textEnd]);
    r.title.label.text = @"Whiplash - Remastered";
    slideRow(r, 0);

    // Not explicit again.
    r.ageHolder.hidden = YES;
    r.explicitHolder.hidden = YES;
    settle();
    check(marksSeen(r) == 0 && fabs(CGRectGetMaxX(inRow(r, r.element)) - CGRectGetMinX(r.more.frame)) < 0.5, @"the next song, not explicit, has no mark");
    [r.unit removeFromSuperview];

    // A long 19+ title, Spotify showing both of its marks: the marquee ends a mark's room before the ⋯ and the one
    // circled mark stays in that room.
    r = buildRow(window, @"Holy Wars... The Punishment Due (Remastered 2004)", NO, RowAddSlot, @"Metallica");
    r.explicitHolder.hidden = NO;
    r.ageHolder.hidden = NO;
    SGRShownTitleWatch(r.unit);
    settle();
    mark = drawnMark(r);
    CGRect markInRow = inRow(r, mark), marqueeInRow = inRow(r, r.title);
    check(marksSeen(r) == 1 && markMatches(mark, @"19.circle.fill") && shownWhole(mark)
          && CGRectGetMaxX(markInRow) <= CGRectGetMinX(r.more.frame) + 0.5 && CGRectGetMaxX(markInRow) > CGRectGetMinX(r.more.frame) - 1
          && fabs(CGRectGetMinX(markInRow) - CGRectGetMaxX(marqueeInRow) - mark.frame.size.width / 2) < 0.5,
          [NSString stringWithFormat:@"a long title with both of Spotify's marks ends before one circled mark, the mark before the ⋯ (marquee to %.1f, mark %.1f-%.1f, ⋯ at %.1f)",
           CGRectGetMaxX(marqueeInRow), CGRectGetMinX(markInRow), CGRectGetMaxX(markInRow), CGRectGetMinX(r.more.frame)]);
    CGRect closedMark = markInRow;
    // The lyrics open: the slid title is narrowed by as much, so the mark is whole and 12 pt short of the ⋯.
    slideRow(r, kLyricsSlide);
    markInRow = inRow(r, mark);
    marqueeInRow = inRow(r, r.title);
    CGFloat stop = CGRectGetMinX(r.more.frame) - 12;
    check(marksSeen(r) == 1 && markMatches(mark, @"19.circle.fill") && shownWhole(mark)
          && CGRectGetMaxX(markInRow) <= stop + 0.5 && CGRectGetMaxX(markInRow) > stop - 1
          && fabs(CGRectGetMinX(markInRow) - CGRectGetMaxX(marqueeInRow) - mark.frame.size.width / 2) < 0.5,
          [NSString stringWithFormat:@"with the lyrics open the long title ends before the one circled mark, whole and short of the ⋯ (marquee to %.1f, mark %.1f-%.1f, ⋯ at %.1f)",
           CGRectGetMaxX(marqueeInRow), CGRectGetMinX(markInRow), CGRectGetMaxX(markInRow), CGRectGetMinX(r.more.frame)]);
    slideRow(r, 0);
    markInRow = inRow(r, mark);
    check(fabs(CGRectGetMaxX(markInRow) - CGRectGetMaxX(closedMark)) < 0.5 && fabs(CGRectGetMinY(markInRow) - CGRectGetMinY(closedMark)) < 0.5,
          [NSString stringWithFormat:@"the lyrics closed, the mark is back where it was (%.1f, was %.1f)", CGRectGetMaxX(markInRow), CGRectGetMaxX(closedMark)]);
    // Spotify's own thumbnail coming in before the title narrows it in a layout of the row alone.
    r.thumb.hidden = NO;
    [r.row layoutIfNeeded];
    markInRow = inRow(r, mark);
    marqueeInRow = inRow(r, r.title);
    check(CGRectGetMinX(marqueeInRow) > 59 && CGRectGetMaxX(markInRow) <= CGRectGetMinX(r.more.frame) + 0.5
          && fabs(CGRectGetMinX(markInRow) - CGRectGetMaxX(marqueeInRow) - mark.frame.size.width / 2) < 0.5,
          [NSString stringWithFormat:@"an episode's thumbnail coming in keeps the mark after the title and before the ⋯ (marquee %.1f-%.1f, mark to %.1f, ⋯ at %.1f)",
           CGRectGetMinX(marqueeInRow), CGRectGetMaxX(marqueeInRow), CGRectGetMaxX(markInRow), CGRectGetMinX(r.more.frame)]);
    r.thumb.hidden = YES;
    [r.row layoutIfNeeded];
    r.explicitHolder.hidden = YES;
    r.ageHolder.hidden = YES;
    settle();
    check(fabs(CGRectGetMaxX(inRow(r, r.title)) - CGRectGetMinX(r.more.frame)) < 0.5, @"a long title with no mark reaches the ⋯");
    checkTrailingFade(r, NO);
    for (NSUInteger page = 0; page < 3; page++) {
        slideRow(r, kLyricsSlide);
        HARNESS_CHECK(fabs(CGRectGetMaxX(inRow(r, r.title)) - stop) < 0.5);
        checkTrailingFade(r, NO);
    }
    slideRow(r, 0);
    checkTrailingFade(r, NO);
    NSString *longText = r.title.label.text;
    r.title.label.text = @"Short";
    settle();
    HARNESS_CHECK(!r.title.layer.mask);
    r.title.label.text = longText;
    settle();

    // The row starting 24 pt in rather than 32 (after an episode or an ad turns into a song): the title still reaches
    // the ⋯ and the mark stays after it, short of the ⋯.
    r.explicitHolder.hidden = NO;
    settle();
    r.row.frame = CGRectMake(24, 8, 346, 48);
    [r.row layoutIfNeeded];
    r.more.frame = r.addSlot.frame;
    SGRShownTitleWatch(r.unit);
    settle();
    markInRow = inRow(r, mark);
    marqueeInRow = inRow(r, r.title);
    check(marksSeen(r) == 1 && CGRectGetMinX(inRow(r, r.element)) < 0.5
          && CGRectGetMaxX(markInRow) <= CGRectGetMinX(r.more.frame) + 0.5 && CGRectGetMaxX(markInRow) > CGRectGetMinX(r.more.frame) - 1
          && fabs(CGRectGetMinX(markInRow) - CGRectGetMaxX(marqueeInRow) - mark.frame.size.width / 2) < 0.5,
          [NSString stringWithFormat:@"a row starting at 24 pt keeps the mark after the title and before the ⋯ (marquee to %.1f, mark %.1f-%.1f, ⋯ at %.1f)",
           CGRectGetMaxX(marqueeInRow), CGRectGetMinX(markInRow), CGRectGetMaxX(markInRow), CGRectGetMinX(r.more.frame)]);
    [r.unit removeFromSuperview];

    // Right to left: all of it mirrored.
    r = buildRow(window, @"Whiplash - Remastered", YES, RowAddSlot, @"Metallica");
    r.explicitHolder.hidden = NO;
    SGRShownTitleWatch(r.unit);
    settle();
    mark = drawnMark(r);
    title = [r.title.superview convertRect:r.title.frame toView:r.container];
    CGFloat textStart = CGRectGetMaxX(title) - r.title.label.intrinsicContentSize.width;
    artist = [r.container convertRect:r.artist.bounds fromView:r.artist];
    check(fabs(CGRectGetMinX(inRow(r, r.element)) - CGRectGetMaxX(r.more.frame)) < 0.5
          && fabs(textStart - CGRectGetMaxX(mark.frame) - mark.frame.size.width / 2) < 0.5
          && fabs(CGRectGetMaxX(artist) - CGRectGetMaxX(title)) < 0.5,
          [NSString stringWithFormat:@"right to left the title reaches the ⋯ on the left, the mark is left of it and the artist under it (element from %.1f, ⋯ to %.1f)",
           CGRectGetMinX(inRow(r, r.element)), CGRectGetMaxX(r.more.frame)]);
    [r.unit removeFromSuperview];

    // Right to left, a long 19+ title with the lyrics open: slid left toward the ⋯, it ends right of the one mark.
    r = buildRow(window, @"Holy Wars... The Punishment Due (Remastered 2004)", YES, RowAddSlot, @"Metallica");
    r.explicitHolder.hidden = NO;
    r.ageHolder.hidden = NO;
    SGRShownTitleWatch(r.unit);
    settle();
    mark = drawnMark(r);
    slideRow(r, kLyricsSlide);
    checkTrailingFade(r, YES);
    markInRow = inRow(r, mark);
    marqueeInRow = inRow(r, r.title);
    stop = CGRectGetMaxX(r.more.frame) + 12;
    check(marksSeen(r) == 1 && shownWhole(mark) && CGRectGetMinX(markInRow) >= stop - 0.5 && CGRectGetMinX(markInRow) < stop + 1
          && fabs(CGRectGetMinX(marqueeInRow) - CGRectGetMaxX(markInRow) - mark.frame.size.width / 2) < 0.5,
          [NSString stringWithFormat:@"right to left with the lyrics open the long title ends right of the whole mark, short of the ⋯ (mark %.1f-%.1f, marquee from %.1f, ⋯ to %.1f)",
           CGRectGetMinX(markInRow), CGRectGetMaxX(markInRow), CGRectGetMinX(marqueeInRow), CGRectGetMaxX(r.more.frame)]);
    slideRow(r, 0);
    markInRow = inRow(r, mark);
    check(fabs(CGRectGetMinX(markInRow) - CGRectGetMaxX(r.more.frame)) < 1,
          [NSString stringWithFormat:@"right to left, the lyrics closed, the mark is back beside the ⋯ (%.1f)", CGRectGetMinX(markInRow)]);
    [r.unit removeFromSuperview];
}

// Every row shape in both directions, a long 19+ title over a long artist: with the lyrics open the title, its one mark
// and the artist all end 12 pt short of whatever is on the title's trailing side (the ⋯, Spotify's button) or of the
// row's end, the mark after the title; closed again, the row is as it was.
static void runShapes(UIWindow *window) {
    for (RowShape shape = RowAddSlot; shape <= RowBare; shape++) {
        for (int direction = 0; direction < 2; direction++) {
            BOOL rtl = direction == 1;
            Row r = buildRow(window, @"Holy Wars... The Punishment Due (Remastered 2004)", rtl, shape,
                             @"Megadeth, Dave Mustaine, David Ellefson, Marty Friedman, Nick Menza");
            r.explicitHolder.hidden = NO;
            r.ageHolder.hidden = NO;
            CGRect spotifys = inRow(r, r.element);
            SGRShownTitleWatch(r.unit);
            settle();
            CGRect closed = inRow(r, r.element);
            // Where the title must stop: the ⋯, Spotify's button after it, or the row's end.
            UIView *after = r.more ?: (shape == RowDJ ? r.addSlot : nil);
            CGRect afterFrame = after ? inRow(r, after) : CGRectNull;
            CGFloat stop = after ? (rtl ? CGRectGetMaxX(afterFrame) : CGRectGetMinX(afterFrame))
                                 : (rtl ? CGRectGetMinX(r.row.bounds) : CGRectGetMaxX(r.row.bounds));
            NSString *name = [NSString stringWithFormat:@"%@ %@", kShapeNames[shape], rtl ? @"right to left" : @"left to right"];
            if (shape != RowAddSlot) {
                // Closed, the long title and its mark end at the ⋯, Spotify's 12 pt short of its button, or at the row's end.
                CGFloat closedStop = shape == RowDJ ? (rtl ? stop + 12 : stop - 12) : stop;
                CGRect title = inRow(r, r.title), markFrame = inRow(r, drawnMark(r)), artist = inRow(r, r.artist);
                BOOL clear = YES;
                for (NSValue *frame in @[[NSValue valueWithCGRect:title], [NSValue valueWithCGRect:markFrame], [NSValue valueWithCGRect:artist]]) {
                    clear &= rtl ? CGRectGetMinX(frame.CGRectValue) >= closedStop - 0.5 : CGRectGetMaxX(frame.CGRectValue) <= closedStop + 0.5;
                }
                check(clear && shownWhole(drawnMark(r)) && (rtl ? CGRectGetMinX(closed) >= CGRectGetMinX(spotifys) - 0.5 : CGRectGetMaxX(closed) <= CGRectGetMaxX(spotifys) + 0.5),
                      [NSString stringWithFormat:@"the closed row %@ ends its title, mark and artist by %.1f "
                       "(title %.1f-%.1f, mark %.1f-%.1f, artist %.1f-%.1f)", name, closedStop, CGRectGetMinX(title), CGRectGetMaxX(title),
                       CGRectGetMinX(markFrame), CGRectGetMaxX(markFrame), CGRectGetMinX(artist), CGRectGetMaxX(artist)]);
            }
            slideRow(r, kLyricsSlide);
            UIView *mark = drawnMark(r);
            CGRect title = inRow(r, r.title), markFrame = inRow(r, mark), artist = inRow(r, r.artist);
            CGFloat limit = rtl ? stop + 12 : stop - 12;
            BOOL inside = YES;
            for (NSValue *frame in @[[NSValue valueWithCGRect:title], [NSValue valueWithCGRect:markFrame], [NSValue valueWithCGRect:artist]]) {
                inside &= rtl ? CGRectGetMinX(frame.CGRectValue) >= limit - 0.5 : CGRectGetMaxX(frame.CGRectValue) <= limit + 0.5;
            }
            CGFloat after_ = rtl ? CGRectGetMinX(title) - CGRectGetMaxX(markFrame) : CGRectGetMinX(markFrame) - CGRectGetMaxX(title);
            check(marksSeen(r) == 1 && shownWhole(mark) && inside && fabs(after_ - markFrame.size.width / 2) < 0.5,
                  [NSString stringWithFormat:@"with the lyrics open the row %@ ends its title, mark and artist 12 pt short of %.1f "
                   "(title %.1f-%.1f, mark %.1f-%.1f, artist %.1f-%.1f)", name, stop, CGRectGetMinX(title), CGRectGetMaxX(title),
                   CGRectGetMinX(markFrame), CGRectGetMaxX(markFrame), CGRectGetMinX(artist), CGRectGetMaxX(artist)]);
            slideRow(r, 0);
            check(CGRectEqualToRect(inRow(r, r.element), closed),
                  [NSString stringWithFormat:@"the lyrics closed, the row %@ is as it was (%@)", name, NSStringFromCGRect(inRow(r, r.element))]);
            [r.unit removeFromSuperview];
        }
    }
}

// PlayerMenu.m's SGRPlayerMenuInTitleRow, run after the title's layout: the row laid out, then the ⋯ in the add
// button's slot while Spotify shows it, else in the row's 48 pt end.
static void placeMore(Row r) {
    [r.row layoutIfNeeded];
    BOOL rtl = r.row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGRect bounds = r.row.bounds;
    r.more.frame = !r.addSlot.hidden && r.addSlot.bounds.size.width >= 1 ? r.addSlot.frame
        : CGRectMake(rtl ? CGRectGetMinX(bounds) : CGRectGetMaxX(bounds) - 48, CGRectGetMidY(bounds) - 24, 48, 48);
}

// The edges of `frame` in the row's trailing direction: where it starts and where it ends.
static CGFloat leadOf(CGRect frame, BOOL rtl) { return rtl ? -CGRectGetMaxX(frame) : CGRectGetMinX(frame); }
static CGFloat trailOf(CGRect frame, BOOL rtl) { return rtl ? -CGRectGetMinX(frame) : CGRectGetMaxX(frame); }

static void runBadgeCollapse(UIWindow *window) {
    for (int direction = 0; direction < 2; direction++) {
        BOOL rtl = direction == 1;
        NSString *name = rtl ? @"RTL" : @"LTR";
        Row r = buildRow(window, @"Love", rtl, RowAddSlot, @"Lana Del Rey");
        r.explicitHolder.hidden = NO;
        [r.row layoutIfNeeded];
        CGFloat before = leadOf(inRow(r, r.artist), rtl) - leadOf(inRow(r, r.title), rtl);
        // Check the first placement before queued title changes can mask a stale translation.
        SGRShownTitleWatch(r.unit);
        CGFloat after = leadOf(inRow(r, r.artist), rtl) - leadOf(inRow(r, r.title), rtl);
        CGFloat badgeWidth = CGRectGetWidth(inRow(r, r.badges));
        check(fabs(before - 20) < 0.5 && badgeWidth == 0 && fabs(after) < 0.5,
              [NSString stringWithFormat:@"%@ artist inset after moving the explicit badge: %.1f → %.1f (badges %.1f)",
               name, before, after, badgeWidth]);
        r.speed.hidden = NO;
        SGRShownTitleRestyle();
        CGFloat gap = leadOf(inRow(r, r.artist), rtl) - trailOf(inRow(r, r.speed), rtl);
        check(shownWhole(r.speed) && fabs(gap - 8) < 0.5,
              [NSString stringWithFormat:@"%@ artist clears the remaining badge by %.1f", name, gap]);
        [r.unit removeFromSuperview];
    }
}

// An episode's row with Spotify's skip ad pill up, in both directions, a long 19+ title and both of Spotify's marks:
// the title, its mark and the artist end Spotify's 12 pt spacing short of the pill, the pill ends where the ⋯ starts
// and the ⋯ in the row; each stays to be seen. The pill gone, the row is the one without it, and the pill stays hidden.
static void runPill(UIWindow *window) {
    for (RowShape shape = RowPill; shape <= RowPillNoAdd; shape++) {
        for (int direction = 0; direction < 2; direction++) {
            BOOL rtl = direction == 1;
            NSString *titleText = @"Second Date Update: Haunted House Hero (Halloween Special)";
            NSString *artistText = @"Brooke and Jeffrey: Second Date Update";
            Row plain = buildRow(window, titleText, rtl, shape == RowPill ? RowAddSlot : RowNoAddSlot, artistText);
            plain.explicitHolder.hidden = plain.ageHolder.hidden = NO;
            SGRShownTitleWatch(plain.unit);
            settle();
            CGRect plainElement = inRow(plain, plain.element);
            [plain.unit removeFromSuperview];

            Row r = buildRow(window, titleText, rtl, shape, artistText);
            r.explicitHolder.hidden = r.ageHolder.hidden = NO;
            SGRShownTitleWatch(r.unit);
            settle();
            NSString *name = [NSString stringWithFormat:@"%@ %@", kShapeNames[shape], rtl ? @"right to left" : @"left to right"];
            UIView *mark = drawnMark(r);
            CGRect title = inRow(r, r.title), markFrame = inRow(r, mark), artist = inRow(r, r.artist);
            CGRect pill = inRow(r, r.pill), more = inRow(r, r.more), bounds = r.row.bounds;
            CGFloat pillStart = leadOf(pill, rtl);
            BOOL beforePill = YES;
            for (NSValue *frame in @[[NSValue valueWithCGRect:title], [NSValue valueWithCGRect:markFrame], [NSValue valueWithCGRect:artist]]) {
                beforePill &= trailOf(frame.CGRectValue, rtl) <= pillStart - 12 + 0.5;
            }
            check(marksSeen(r) == 1 && shownWhole(mark) && beforePill && trailOf(title, rtl) < leadOf(markFrame, rtl),
                  [NSString stringWithFormat:@"the row %@ ends its title, then its one mark, and the artist 12 pt before the pill at %.1f "
                   "(title %.1f-%.1f, mark %.1f-%.1f, artist %.1f-%.1f)", name, CGRectGetMinX(pill), CGRectGetMinX(title), CGRectGetMaxX(title),
                   CGRectGetMinX(markFrame), CGRectGetMaxX(markFrame), CGRectGetMinX(artist), CGRectGetMaxX(artist)]);
            check(pill.size.width == kPillWidth && trailOf(pill, rtl) <= leadOf(more, rtl) + 0.5
                  && CGRectContainsRect(CGRectInset(bounds, -0.5, -0.5), more) && CGRectContainsRect(bounds, pill),
                  [NSString stringWithFormat:@"the row %@ has the whole pill end where the ⋯ starts, both in the row (pill %@, ⋯ %@)", name,
                   NSStringFromCGRect(pill), NSStringFromCGRect(more)]);
            r.pill.hidden = YES;
            [r.row layoutIfNeeded];
            settle();
            SGRShownTitleRestyle();
            settle();
            check(r.pill.hidden && CGRectEqualToRect(inRow(r, r.element), plainElement),
                  [NSString stringWithFormat:@"the pill gone, the row %@ is the one without it and the pill stays hidden (%@, without it %@)", name,
                   NSStringFromCGRect(inRow(r, r.element)), NSStringFromCGRect(plainElement)]);
            [r.unit removeFromSuperview];
            if (shape != RowPillNoAdd) continue;

            // Spotify takes the pill away and brings the add button's slot back in one pass: the title's layout, which
            // runs before the ⋯ moves into the slot, already ends the title, its mark and the artist before the slot.
            r = buildRow(window, titleText, rtl, shape, artistText);
            r.explicitHolder.hidden = r.ageHolder.hidden = NO;
            SGRShownTitleWatch(r.unit);
            settle();
            r.pill.hidden = YES;
            r.addSlot.hidden = NO;
            [r.unit layoutIfNeeded];
            placeMore(r);
            mark = drawnMark(r);
            title = inRow(r, r.title), markFrame = inRow(r, mark), artist = inRow(r, r.artist), more = inRow(r, r.more);
            BOOL beforeMore = YES;
            for (NSValue *frame in @[[NSValue valueWithCGRect:title], [NSValue valueWithCGRect:markFrame], [NSValue valueWithCGRect:artist]]) {
                beforeMore &= trailOf(frame.CGRectValue, rtl) <= leadOf(more, rtl) + 0.5;
            }
            check(marksSeen(r) == 1 && shownWhole(mark) && beforeMore && CGRectEqualToRect(more, inRow(r, r.addSlot)),
                  [NSString stringWithFormat:@"the pill going as the add button's slot comes back in the same pass %@, the title, mark and "
                   "artist end before the ⋯ moved into the slot (title %.1f-%.1f, mark %.1f-%.1f, artist %.1f-%.1f, ⋯ %@)",
                   rtl ? @"right to left" : @"left to right", CGRectGetMinX(title), CGRectGetMaxX(title), CGRectGetMinX(markFrame),
                   CGRectGetMaxX(markFrame), CGRectGetMinX(artist), CGRectGetMaxX(artist), NSStringFromCGRect(more)]);
            [r.unit removeFromSuperview];
        }
    }
}

// Star add button on (issue #44), in both directions: Spotify's add button stays in its slot, drawing the star, and the
// ⋯ stands in the row's end, the row's arranged views ending before it, so the star and the ⋯ sit side by side in the
// row; a short title's view reaches the star; a long 19+ title, its one mark and the artist end at the star, and 12 pt
// short of it with the lyrics open; closed again, the row is as it was.
static void runStar(UIWindow *window) {
    starAdd = YES;
    for (int direction = 0; direction < 2; direction++) {
        BOOL rtl = direction == 1;
        NSString *name = rtl ? @"right to left" : @"left to right";
        Row r = buildRow(window, @"Whiplash - Remastered", rtl, RowStar, @"Metallica");
        SGRShownTitleWatch(r.unit);
        settle();
        CGRect star = inRow(r, r.addSlot), more = inRow(r, r.more), bounds = r.row.bounds;
        CGRect inBounds = CGRectInset(bounds, -0.5, -0.5);
        check(r.addSlot.alpha == 1 && star.size.width == 48 && trailOf(star, rtl) <= leadOf(more, rtl) + 0.5
              && fabs(trailOf(more, rtl) - trailOf(bounds, rtl)) < 0.5 && CGRectContainsRect(inBounds, star) && CGRectContainsRect(inBounds, more),
              [NSString stringWithFormat:@"with Star add button %@ the star's slot ends where the ⋯ in the row's end starts (star %@, ⋯ %@)",
               name, NSStringFromCGRect(star), NSStringFromCGRect(more)]);
        CGRect element = inRow(r, r.element);
        check(fabs(trailOf(element, rtl) - leadOf(star, rtl)) < 0.5,
              [NSString stringWithFormat:@"with Star add button %@ a short title's view reaches the star (%@, star %@)", name,
               NSStringFromCGRect(element), NSStringFromCGRect(star)]);
        [r.unit removeFromSuperview];

        r = buildRow(window, @"Holy Wars... The Punishment Due (Remastered 2004)", rtl, RowStar,
                     @"Megadeth, Dave Mustaine, David Ellefson, Marty Friedman, Nick Menza");
        r.explicitHolder.hidden = r.ageHolder.hidden = NO;
        SGRShownTitleWatch(r.unit);
        settle();
        CGRect closed = inRow(r, r.element);
        UIView *mark = drawnMark(r);
        star = inRow(r, r.addSlot);
        for (int open = 0; open < 2; open++) {
            if (open) slideRow(r, kLyricsSlide);
            CGFloat limit = leadOf(star, rtl) - (open ? 12 : 0);
            CGRect title = inRow(r, r.title), markFrame = inRow(r, mark), artist = inRow(r, r.artist);
            BOOL before = YES;
            for (NSValue *frame in @[[NSValue valueWithCGRect:title], [NSValue valueWithCGRect:markFrame], [NSValue valueWithCGRect:artist]]) {
                before &= trailOf(frame.CGRectValue, rtl) <= limit + 0.5;
            }
            check(marksSeen(r) == 1 && shownWhole(mark) && before && trailOf(markFrame, rtl) > limit - 1
                  && fabs(leadOf(markFrame, rtl) - trailOf(title, rtl) - markFrame.size.width / 2) < 0.5,
                  [NSString stringWithFormat:@"with Star add button %@%@ the long title, then its one mark, and the artist end %@the star "
                   "(title %.1f-%.1f, mark %.1f-%.1f, artist %.1f-%.1f, star %@)", name, open ? @" and the lyrics open" : @"",
                   open ? @"12 pt short of " : @"at ", CGRectGetMinX(title), CGRectGetMaxX(title), CGRectGetMinX(markFrame),
                   CGRectGetMaxX(markFrame), CGRectGetMinX(artist), CGRectGetMaxX(artist), NSStringFromCGRect(star)]);
        }
        slideRow(r, 0);
        check(CGRectEqualToRect(inRow(r, r.element), closed) && CGRectEqualToRect(inRow(r, r.addSlot), star),
              [NSString stringWithFormat:@"with Star add button %@, the lyrics closed, the row is as it was (%@)", name, NSStringFromCGRect(inRow(r, r.element))]);
        [r.unit removeFromSuperview];
    }
    starAdd = NO;
}

// Include the offset inside the native marquee in the measured ink centre.
static CGFloat textCenter(Row r, MarqueeMock *line) {
    CGPoint center = line.label.center;
    center.x += line.layer.sublayerTransform.m41;
    return [line convertPoint:center toView:r.row].x;
}

static BOOL hitAction(Row r, UIView *button) {
    CGRect frame = inRow(r, button);
    UIView *hit = [r.row hitTest:CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)) withEvent:nil];
    return hit == button || [hit isDescendantOfView:button];
}

// Measure the actual controls after transforms, including the native arranged
// Add slot. More stays on the outside when both buttons share an edge.
static BOOL actionsAt(Row r, UIView *add, BOOL rtl, BOOL addTrailing, BOOL moreTrailing) {
    CGFloat width = r.row.bounds.size.width;
    CGRect more = inRow(r, r.more);
    if (fabs(CGRectGetMidX(more) - (moreTrailing != rtl ? width - 24 : 24)) > 0.5 ||
        !hitAction(r, r.more) || CGRectIntersectsRect(inRow(r, r.element), more)) return NO;
    if (!add) return YES;
    CGFloat inset = addTrailing == moreTrailing ? 72 : 24;
    CGRect frame = inRow(r, add);
    return fabs(CGRectGetMidX(frame) - (addTrailing != rtl ? width - inset : inset)) <= 0.5 &&
        hitAction(r, add) && !CGRectIntersectsRect(frame, more) && !CGRectIntersectsRect(inRow(r, r.element), frame);
}

static void updateTitleChoices(Row r) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerTitleMenuDidUpdateNotification object:r.row];
    settle();
}

static void checkTitleChoices(UIWindow *window, BOOL rtl, BOOL heart) {
    centerTitle = addSide = moreSide = nil;
    starAdd = YES;
    Row r = buildRow(window, @"U Fancy ?", rtl, heart ? RowAddSlot : RowStar, @"Nine Vicious");
    r.unit.frame = CGRectMake(0, 200, 393, 64);
    r.row.frame = CGRectMake(20, 8, 353, 48);
    r.row.insetsLayoutMarginsFromSafeArea = NO;
    r.row.layoutMarginsRelativeArrangement = YES;
    r.row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 12, 0, 0);
    r.more.frame = CGRectMake(rtl ? 0 : 305, 0, 48, 48);
    UIView *add = r.addSlot;
    if (heart) {
        add = [UIButton buttonWithType:UIButtonTypeCustom];
        add.accessibilityIdentifier = SGRPlayerHeartIdentifier;
        add.frame = CGRectOffset(r.more.frame, rtl ? 48 : -48, 0);
        [r.row addSubview:add];
    }
    [r.row layoutIfNeeded];
    SGRShownTitleWatch(r.unit);
    settle();
    CGFloat edge = leadOf(r.row.bounds, rtl) + 12;
    CGRect original = inRow(r, r.element);
    check(!SGRShownTitleInset(r.row) && fabs(leadOf(inRow(r, r.title), rtl) - edge) < 0.5 &&
          fabs(leadOf(inRow(r, r.artist), rtl) - edge) < 0.5 &&
          CATransform3DIsIdentity(r.title.layer.sublayerTransform) && CATransform3DIsIdentity(r.artist.layer.sublayerTransform) &&
          actionsAt(r, add, rtl, YES, YES), @"without a preference both lines start at the native inset and both buttons trail");

    centerTitle = @YES;
    for (int pair = 0; pair < 4; ++pair) {
        // Start with no side preferences. Then change one or both choices
        // while the same player is visible, without remounting its views.
        BOOL addTrailing = pair & 1, moreTrailing = pair < 2;
        if (pair) {
            addSide = @(addTrailing);
            moreSide = @(moreTrailing);
        }
        updateTitleChoices(r);
        CGFloat middle = CGRectGetMidX(r.row.bounds);
        CGFloat gutter = addTrailing == moreTrailing ? 96 : 48;
        CGRect slot = inRow(r, r.element);
        NSString *configuration = [NSString stringWithFormat:@"%@ %@, Add %d, More %d",
            rtl ? @"RTL" : @"LTR", heart ? @"Like" : @"Star", addTrailing, moreTrailing];
        check(fabs(CGRectGetMidX(slot) - middle) < 0.5 && fabs(slot.size.width - (353 - 2 * gutter)) < 0.5 &&
              fabs(textCenter(r, r.title) - middle) < 0.5 && fabs(textCenter(r, r.artist) - middle) < 0.5 &&
              !r.title.layer.mask && actionsAt(r, add, rtl, addTrailing, moreTrailing),
              [NSString stringWithFormat:@"%@ centers both lines and keeps both actions tappable, title %@, Add %@, More %@",
               configuration, NSStringFromCGRect(slot), NSStringFromCGRect(inRow(r, add)), NSStringFromCGRect(inRow(r, r.more))]);
        slideRow(r, kLyricsSlide);
        check(!SGRShownTitleInset(r.row) && actionsAt(r, add, rtl, YES, YES),
              [configuration stringByAppendingString:@" returns both actions to the end for lyrics"]);
        slideRow(r, 0);
        check(CGRectEqualToRect(slot, inRow(r, r.element)) && actionsAt(r, add, rtl, addTrailing, moreTrailing),
              [configuration stringByAppendingString:@" restores the chosen sides after lyrics"]);
    }
    centerTitle = @NO;
    updateTitleChoices(r);
    check(CGRectEqualToRect(original, inRow(r, r.element)) && !SGRShownTitleInset(r.row) &&
          CATransform3DIsIdentity(r.title.layer.sublayerTransform) && CATransform3DIsIdentity(r.artist.layer.sublayerTransform) &&
          actionsAt(r, add, rtl, YES, YES), @"turning centering off restores the same row with both actions trailing");
    [r.unit removeFromSuperview];
    starAdd = NO;
    centerTitle = addSide = moreSide = nil;
}

static void checkMoreWithoutAdd(UIWindow *window, BOOL rtl) {
    centerTitle = @YES;
    Row r = buildRow(window, @"One Weak", rtl, RowNoAddSlot, @"Deftones");
    SGRShownTitleWatch(r.unit);
    settle();
    for (int trailing = 0; trailing <= 1; ++trailing) {
        moreSide = @(trailing);
        updateTitleChoices(r);
        CGFloat middle = CGRectGetMidX(r.row.bounds);
        check(actionsAt(r, nil, rtl, NO, trailing) && fabs(textCenter(r, r.title) - middle) < 0.5 &&
              fabs(textCenter(r, r.artist) - middle) < 0.5 && fabs(r.element.bounds.size.width - (338 - 96)) < 0.5,
              @"a missing Add button leaves one tappable More button on the requested side");
    }
    [r.unit removeFromSuperview];
    centerTitle = moreSide = nil;
}

// Draw the composed stack, including the marquee's clipping, mask and content
// offset. Read only this line between the two 96 pt gutters, never the buttons.
static CGFloat visibleTextWidth(Row r, MarqueeMock *line) {
    CGRect strip = CGRectIntersection(inRow(r, line), CGRectInset(r.row.bounds, 96, 0));
    if (line.layer.mask) strip = CGRectIntersection(strip, [line convertRect:line.layer.mask.frame toView:r.row]);
    if (CGRectIsEmpty(strip)) return 0;
    size_t width = ceil(strip.size.width * 2), height = ceil(strip.size.height * 2);
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, space,
                                                kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(context);
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, 2, -2);
    CGContextTranslateCTM(context, -strip.origin.x, -strip.origin.y);
    [r.row.layer renderInContext:context];
    CGContextRelease(context);
    const uint8_t *rgba = pixels.bytes;
    size_t first = width, end = 0;
    for (size_t y = 0; y < height; y++) for (size_t x = 0; x < width; x++) {
        if (rgba[4 * (y * width + x) + 3] < 24) continue;
        first = MIN(first, x);
        end = MAX(end, x + 1);
    }
    return end > first ? (end - first) / 2.0 : 0;
}

// A phone row with both actions trailing. The 24 pt X is transparent but
// remains arranged. Its frame can be in transit while its layout width and
// both actions are already correct. Feeding that x back into the title gap
// used to collapse a 161 pt viewport to 40 pt on the next pass.
static void checkModeRelayout(UIWindow *window, BOOL rtl) {
    starAdd = YES;
    Row r = buildRow(window, @"Is It a Crime", rtl, RowStar, @"Sade");
    r.unit.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    r.unit.frame = CGRectMake(0, 200, 393, 64);
    r.row.frame = CGRectMake(20, 8, 353, 48);
    r.row.insetsLayoutMarginsFromSafeArea = NO;
    r.row.layoutMarginsRelativeArrangement = YES;
    r.row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, 12, 0, 0);
    r.more.frame = CGRectMake(rtl ? 0 : 305, 0, 48, 48);
    [r.more removeFromSuperview];
    r.banSlot.alpha = 1;
    [r.row layoutIfNeeded];
    SGRShownTitleWatch(r.unit);
    settle();
    CGFloat pending = SGRShownTitleInset(r.row);
    CGPoint initial = r.element.center;
    r.element.center = CGPointMake(initial.x + (rtl ? pending : -pending), initial.y);
    check(pending > 0 && SGRShownTitleContentInset(r.row, r.element, rtl) == 12,
          @"the native inset is known before More replaces the X");
    r.element.center = initial;
    r.banSlot.alpha = 0;
    r.banSlot.transform = CGAffineTransformMakeTranslation(rtl ? -121 : 121, 0);
    [r.row addSubview:r.more];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerTitleMenuDidUpdateNotification object:r.row];
    settle();
    CGFloat middle = CGRectGetMidX(r.row.bounds);
    CGRect slot = inRow(r, r.element);
    check(fabs(slot.size.width - 161) < 0.5 && fabs(CGRectGetMidX(slot) - middle) < 0.5 &&
          fabs(textCenter(r, r.title) - middle) < 0.5 && fabs(textCenter(r, r.artist) - middle) < 0.5 &&
          !r.title.layer.mask && !CGRectIntersectsRect(slot, r.addSlot.frame),
          @"the first presentation keeps the full title and artist beside two trailing actions");
    CGPoint center = r.element.center;
    r.element.center = CGPointMake(center.x + (rtl ? 84 : -84), center.y);
    check(SGRShownTitleInset(r.row) == 84 && SGRShownTitleContentInset(r.row, r.element, rtl) == 12 &&
          SGRShownTitleContentInset(r.unit, r.element, rtl) == 32,
          @"a pending 84 pt margin never turns the native 12 pt inset into a negative outer margin");
    SGRShownTitleRestyle();
    check(SGRShownTitleInset(r.row) == 84 && [r.row customSpacingAfterView:r.element] == -36,
          @"the pending element frame cannot feed back into the stack margins or spacing");
    r.element.center = center;

    UILabel *lyrics = [[UILabel alloc] initWithFrame:CGRectMake(20, 0, 353, 48)];
    lyrics.numberOfLines = 2;
    lyrics.text = @"First line\nSecond line";
    [r.unit addSubview:lyrics];
    r.unit.frame = CGRectMake(0, 152, 393, 112);
    r.row.frame = CGRectOffset(r.row.frame, 0, 48);
    for (int pass = 0; pass < 6; pass++) {
        r.banSlot.transform = pass % 2 ? CGAffineTransformMakeTranslation(rtl ? -121 : 121, 0) : CGAffineTransformIdentity;
        SGRShownTitleRestyle();
    }
    settle();
    check(CGRectEqualToRect(slot, inRow(r, r.element)) && fabs(textCenter(r, r.title) - middle) < 0.5 &&
          fabs(textCenter(r, r.artist) - middle) < 0.5, @"two-line lyrics and repeated layout preserve the centered metadata");
    slideRow(r, kLyricsSlide);
    check(!SGRShownTitleInset(r.row) && fabs(r.title.bounds.size.width - 145) < 0.5 &&
          !CGRectIntersectsRect(inRow(r, r.element), r.addSlot.frame), @"the open lyrics page reserves only the thumbnail and gap");
    slideRow(r, 0);
    check(CGRectEqualToRect(slot, inRow(r, r.element)), @"closing the page restores the full title on the first pass");
    check(fabs(CGRectGetMinX(inRow(r, r.addSlot)) - (rtl ? 48 : 257)) < 0.5 &&
          fabs(CGRectGetMinX(inRow(r, r.more)) - (rtl ? 0 : 305)) < 0.5 &&
          hitAction(r, r.addSlot) && hitAction(r, r.more), @"Star and More keep both trailing hit targets through relayout");

    r.explicitHolder.hidden = NO;
    r.title.label.text = @"One Weak";
    r.artist.label.text = @"Deftones";
    [r.title setNeedsLayout];
    [r.artist setNeedsLayout];
    settle();
    UIView *mark = drawnMark(r);
    check(marksSeen(r) == 1 && mark && shownWhole(mark) && !r.title.layer.mask && r.title.bounds.size.width > 120 &&
          fabs(textCenter(r, r.artist) - middle) < 0.5 && !CGRectIntersectsRect(inRow(r, mark), r.addSlot.frame),
          @"an explicit track reserves the glyph once and keeps the artist centered");
    CGFloat width = r.title.bounds.size.width;
    r.title.label.text = @"RELATIONSHIP (Extended Version)";
    [r.title setNeedsLayout];
    settle();
    checkTrailingFade(r, rtl);
    check(fabs(r.title.bounds.size.width - width) < 0.5 && marksSeen(r) == 1 && shownWhole(mark),
          @"only genuinely long titles scroll in the full remaining viewport");

    // Both players can be alive together. The second player's marquee
    // wrappers mount before their drawing labels, without a second watch.
    starAdd = NO;
    Row incoming = buildRow(window, @"Swerve City", rtl, RowAddSlot, @"Deftones");
    [incoming.title.label removeFromSuperview];
    [incoming.artist.label removeFromSuperview];
    SGRShownTitleWatch(incoming.unit);
    settle();
    check(!incoming.title.layer.mask && r.title.layer.mask, @"an empty incoming marquee never measures the outgoing label");
    [incoming.title addSubview:incoming.title.label];
    [incoming.title setNeedsLayout];
    settle();
    middle = CGRectGetMidX(incoming.row.bounds);
    check(!incoming.title.layer.mask && fabs(textCenter(incoming, incoming.title) - middle) < 0.5,
          @"a late title centers without another information unit layout");
    [incoming.artist addSubview:incoming.artist.label];
    [incoming.artist setNeedsLayout];
    settle();
    check(fabs(textCenter(incoming, incoming.artist) - middle) < 0.5,
          @"a separately arriving artist centers in the same row");
    [incoming.title.label removeFromSuperview];
    settle();
    check(CATransform3DIsIdentity(incoming.title.layer.sublayerTransform), @"removing the centered label clears its marquee offset");
    incoming.title.label.text = r.title.label.text;
    [incoming.title addSubview:incoming.title.label];
    [incoming.title setNeedsLayout];
    settle();
    checkTrailingFade(incoming, rtl);
    incoming.title.label.text = @"Swerve City";
    [incoming.title setNeedsLayout];
    settle();
    check(!incoming.title.layer.mask && fabs(textCenter(incoming, incoming.title) - middle) < 0.5,
          @"a reused marquee tracks its own text and removes the overflow fade");
    [incoming.unit removeFromSuperview];

    // Return to the first player at 390 pt. Its 158 pt title used to shrink
    // to 40 pt whenever the invisible X still carried its transition offset.
    starAdd = YES;
    lyrics.numberOfLines = 1;
    lyrics.text = @"Single line";
    r.unit.frame = CGRectMake(0, 152, 390, 112);
    r.row.frame = CGRectMake(20, 56, 350, 48);
    r.more.frame = CGRectMake(rtl ? 0 : 302, 0, 48, 48);
    r.explicitHolder.hidden = YES;
    [r.row layoutIfNeeded];
    SGRShownTitleWatch(r.unit);
    for (int pass = 0; pass < 5; pass++) {
        BOOL longTitle = pass % 2 == 0;
        r.banSlot.transform = longTitle ? CGAffineTransformMakeTranslation(rtl ? -118 : 118, 0) : CGAffineTransformIdentity;
        r.title.label.text = longTitle ? @"This Place Is Death" : @"One Weak";
        r.artist.label.text = @"Deftones";
        [r.title setNeedsLayout];
        [r.artist setNeedsLayout];
        SGRShownTitleRestyle();
        settle();
        CGFloat titleInk = visibleTextWidth(r, r.title), artistInk = visibleTextWidth(r, r.artist);
        check(titleInk > (longTitle ? 115 : 75) && artistInk > 48,
              [NSString stringWithFormat:@"390 pt %@ pass %d draws %@ and Deftones (%.1f and %.1f pt of ink)",
               rtl ? @"RTL" : @"LTR", pass, r.title.label.text, titleInk, artistInk]);
    }
    CALayer *fade = r.title.layer.mask, *clip = [CALayer layer];
    clip.backgroundColor = UIColor.blackColor.CGColor;
    clip.frame = CGRectMake(0, 0, 40, r.title.bounds.size.height);
    r.title.layer.mask = clip;
    CGFloat fragment = visibleTextWidth(r, r.title);
    r.title.layer.mask = fade;
    r.title.label.hidden = YES;
    CGFloat blank = visibleTextWidth(r, r.title);
    r.title.label.hidden = NO;
    check(blank == 0 && fragment > 0 && fragment <= 40 && visibleTextWidth(r, r.title) > 115,
          @"the same full-width marquee distinguishes hidden, 40 pt clipped and visible title ink");
    [r.unit removeFromSuperview];
}

static void runModeRows(UIWindow *window) {
    HARNESS_CHECK(SGCurrentVisualMode() == SGModeAurora);
    for (int rtl = 0; rtl <= 1; ++rtl) {
        checkTitleChoices(window, rtl, NO);
        checkTitleChoices(window, rtl, YES);
        checkMoreWithoutAdd(window, rtl);
        centerTitle = @YES;
        addSide = moreSide = @1;
        checkModeRelayout(window, rtl);
        addSide = moreSide = nil;
        for (int style = 0; style < 3; ++style) {
            starAdd = style != 0;
            Row r = buildRow(window, @"Is It a Crime", rtl, style == 1 ? RowStar : RowAddSlot, @"Sade");
            UIView *action = style == 1 ? r.addSlot : nil;
            if (style == 2) {
                action = [UIButton buttonWithType:UIButtonTypeCustom];
                action.accessibilityIdentifier = SGRPlayerHeartIdentifier;
                action.frame = CGRectOffset(r.more.frame, rtl ? 48 : -48, 0);
                [r.row addSubview:action];
            }
            SGRShownTitleWatch(r.unit);
            settle();
            CGFloat middle = CGRectGetMidX(r.row.bounds);
            CGRect slot = inRow(r, r.element);
            check(fabs(CGRectGetMidX(slot) - middle) < 0.5 && fabs(textCenter(r, r.title) - middle) < 0.5 &&
                  fabs(textCenter(r, r.artist) - middle) < 0.5, @"mode title and artist share the centre of the row");
            check(SGRShownTitleInset(r.row) == 48 && !CGRectIntersectsRect(slot, r.more.frame),
                  @"the mode holds the trailing control's width at the leading side");
            if (action) {
                check(fabs(action.center.y - r.more.center.y) < 0.5 &&
                      fabs(CGRectGetMidX(action.frame) + CGRectGetMidX(r.more.frame) - 2 * middle) < 0.5 &&
                      !CGRectIntersectsRect(slot, action.frame), @"Like or native Add balances More");
                CGPoint point = CGPointMake(CGRectGetMidX(action.frame), CGRectGetMidY(action.frame));
                UIView *hit = [r.row hitTest:point withEvent:nil];
                check(hit == action || [hit isDescendantOfView:action], @"the moved action keeps its hit target");
            }
            for (int pass = 0; pass < 12; ++pass) SGRShownTitleRestyle();
            check(CGRectEqualToRect(slot, inRow(r, r.element)), @"mode layout is stable through repeated passes");
            slideRow(r, kLyricsSlide);
            check(!SGRShownTitleInset(r.row) && CATransform3DIsIdentity(r.title.layer.sublayerTransform),
                  @"the lyrics thumbnail reclaims the leading slot");
            if (action) check(!CGRectIntersectsRect(inRow(r, r.element), action.frame),
                              @"sliding the title keeps the action clear");
            slideRow(r, 0);
            check(CGRectEqualToRect(slot, inRow(r, r.element)), @"closing lyrics restores the centered row");
            r.explicitHolder.hidden = NO;
            r.title.label.text = @"A long song title with several extra words that needs the native scrolling viewport";
            r.artist.label.text = @"A long list of artists sharing the recording and playing on the same session";
            [r.title setNeedsLayout];
            [r.artist setNeedsLayout];
            settle();
            checkTrailingFade(r, rtl);
            UIView *mark = drawnMark(r);
            check(CATransform3DIsIdentity(r.title.layer.sublayerTransform) &&
                  CATransform3DIsIdentity(r.artist.layer.sublayerTransform) && mark && !mark.hidden,
                  @"overflow leaves both marquee layers free and keeps the explicit mark");
            check(!CGRectIntersectsRect(inRow(r, mark), r.more.frame) &&
                  (!action || !CGRectIntersectsRect(inRow(r, r.artist), action.frame)),
                  @"long mode metadata stays clear of both actions");
            r.row.frame = CGRectMake(32, 8, 208, 48);
            r.more.frame = CGRectMake(rtl ? 0 : 160, 0, 48, 48);
            [r.row layoutIfNeeded];
            SGRShownTitleRestyle();
            settle();
            check(r.title.bounds.size.width >= 40 && !CGRectIntersectsRect(inRow(r, r.title), r.more.frame),
                  @"a narrow row preserves a usable marquee");
            [r.unit removeFromSuperview];
        }
    }
    starAdd = NO;
}

static void run(UIWindow *window) {
    window.traitOverrides.displayScale = 3;
    if (getenv("PLAYER_TEST_MODE")) {
        runModeRows(window);
        printf("mode title rows: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        exit(failed ? 1 : 0);
    }
    NSString *titleText = @"밤양갱", *artistText = @"비비 (BIBI)";
    UIFont *spotifyTitle = [UIFont fontWithName:@"Georgia-Bold" size:24], *spotifyArtist = [UIFont fontWithName:@"Georgia" size:16];
    UIView *unit = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 402, 120)];
    UIView *marquee = [[UIView alloc] initWithFrame:CGRectMake(32, 0, 338, 40)];
    marquee.accessibilityIdentifier = @"now-playing-title-label";
    UILabel *title = [UILabel new], *artist = [UILabel new];
    artist.accessibilityIdentifier = @"now-playing-subtitle-label";
    [marquee addSubview:title];
    [unit addSubview:marquee];
    [unit addSubview:artist];
    [window addSubview:unit];
    title.text = titleText;
    title.font = spotifyTitle;
    artist.text = artistText;
    artist.font = spotifyArtist;
    artist.textColor = UIColor.whiteColor;

    SGRShownTitleWatch(unit);
    UIFont *sfTitle = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold], *sfArtist = [UIFont systemFontOfSize:20];
    check(title.font.pointSize == 20 && fabs(weightOf(title.font) - UIFontWeightSemibold) < 0.01
          && [title.font.familyName isEqualToString:sfTitle.familyName],
          [NSString stringWithFormat:@"the marquee's title label takes 20 pt semibold in the system family (%@ %.1f)", title.font.fontName, title.font.pointSize]);
    UIColor *artistInk = UIAccessibilityDarkerSystemColorsEnabled() ? SGRSecondary() : [UIColor colorWithWhite:1 alpha:0.48];
    check(artist.font.pointSize == 20 && fabs(weightOf(artist.font) - UIFontWeightRegular) < 0.01 && [artist.textColor isEqual:artistInk],
          [NSString stringWithFormat:@"the artist takes 20 pt regular in the secondary color (%@ %.1f)", artist.font.fontName, artist.font.pointSize]);
    title.font = spotifyTitle;
    artist.textColor = UIColor.whiteColor;
    check(title.font.pointSize == 20 && [artist.textColor isEqual:artistInk], @"Spotify's own font and color set again leave the Music app's type");
    title.attributedText = [[NSAttributedString alloc] initWithString:titleText attributes:@{NSFontAttributeName: spotifyTitle}];
    check([title.text isEqualToString:titleText] && title.font.pointSize == 20 && fabs(weightOf(title.font) - UIFontWeightSemibold) < 0.01,
          @"Korean text set with Spotify's attributes keeps its words and takes the Music app's type");
    CGFloat height = title.intrinsicContentSize.height;
    check(fabs(height - heightFor(titleText, sfTitle)) < 0.5 && height < heightFor(titleText, spotifyTitle),
          [NSString stringWithFormat:@"the title's intrinsic height is the 20 pt line's (%.1f, Spotify's %.1f)", height, heightFor(titleText, spotifyTitle)]);
    check(fabs(artist.intrinsicContentSize.height - heightFor(artistText, sfArtist)) < 0.5, @"the artist's intrinsic height is the 20 pt line's");

    lyricsOpen = YES;
    SGRShownTitleRestyle();
    check(title.font.pointSize == 17 && artist.font.pointSize == 15 && fabs(weightOf(title.font) - UIFontWeightSemibold) < 0.01,
          @"with the lyrics open the title and artist are 17 over 15");
    lyricsOpen = NO;
    SGRShownTitleRestyle();
    check(title.font.pointSize == 20 && artist.font.pointSize == 20, @"with the lyrics closed they are 20 again");

    // Spotify's font drawn: the labels keep the family Spotify gives them.
    drawn = SGAppFontSpotify;
    title.font = spotifyTitle;
    artist.font = spotifyArtist;
    check([title.font.familyName isEqualToString:@"Georgia"] && [artist.font.familyName isEqualToString:@"Georgia"]
          && title.font.pointSize == 20 && artist.font.pointSize == 20,
          [NSString stringWithFormat:@"with Spotify's font chosen the labels keep Spotify's family at 20 pt (%@, %@)", title.font.fontName, artist.font.fontName]);
    [unit removeFromSuperview];
    runRow(window);
    runBadgeCollapse(window);
    runShapes(window);
    runPill(window);
    runStar(window);
    for (int rtl = 0; rtl <= 1; ++rtl) checkTitleChoices(window, rtl, NO);
    printf("title style checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
    fflush(stdout);
    exit(failed ? 1 : 0);
}

@interface TitleStyleApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation TitleStyleApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    // From a timer, not the main queue: the checks turn the run loop for the row's work queued on the main queue.
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) { run(self.window); }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        HARNESS_FAIL(@"title style checks did not finish");
    });
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(TitleStyleApp.class)); }
}
