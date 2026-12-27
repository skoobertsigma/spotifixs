#import "../harness-wait.h"
#import <UIKit/UIKit.h>
@interface _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView : UIView @end
@implementation _TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView @end
@interface _TtC12Element_List18CollectionViewCell : UICollectionViewCell @end
@implementation _TtC12Element_List18CollectionViewCell @end
@interface _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton : UIView @end
@implementation _TtCOOOE16PodcastUI_ECMKitO19LegacyUI_ECMCoreKit10Components18TabsSectionHeading2UI7Private9TabButton @end
#import "Artist.m"

// Count only assignments on the dedicated overlay. Keep UIKit's real setter.
static NSUInteger heartImageWrites;
@implementation SGArtistHeart (FixtureWrites)
- (void)setImage:(UIImage *)image {
    heartImageWrites++;
    [super setImage:image];
}
@end

BOOL SGNativeUI(void) { return YES; }
static BOOL heartEnabled = YES, hideFollow, hideBadge;
BOOL SGFlag(NSString *key, BOOL fallback) {
    if ([key isEqual:SGKeyArtistFollowHeart]) return heartEnabled;
    return [key isEqual:SGKeyArtistPhotoFade] || fallback;
}
BOOL SGHidden(NSString *key) {
    return [key isEqual:SGHideArtistMore] || (hideFollow && [key isEqual:SGHideArtistFollow]) ||
           (hideBadge && [key isEqual:SGHideArtistVerified]);
}
static NSInteger artistAccent = 0xFF00FF;
NSInteger SGAccentRGB(void) { return artistAccent; }
UIColor *SGColorRGB(NSInteger rgb) {
    HARNESS_CHECK(rgb == 0xFF00FF || rgb == 0x00FFFF);
    return rgb == 0x00FFFF ? UIColor.cyanColor : UIColor.magentaColor;
}
void SGObserveNativePreferences(dispatch_block_t refresh) {}

@interface SPTCollectionPlatformState : NSObject
@end
@implementation SPTCollectionPlatformState
+ (instancetype)saved {
    static id saved;
    if (!saved) saved = [self new];
    return saved;
}
- (BOOL)contains:(id)value { return self == value; }
@end

@interface FixtureCollection : NSObject
@property (nonatomic, copy) void (^update)(id, NSError *);
@end
@implementation FixtureCollection
- (id)subscribeCollectionStateForURL:(NSURL *)url completion:(void (^)(id, NSError *))completion {
    HARNESS_CHECK([url.absoluteString isEqual:@"spotify:artist:0123456789abcdefghijkl"]);
    self.update = completion;
    return [NSObject new];
}
@end

@interface _TtC23Collection_PlatformImpl22CollectionPlatformImpl : NSObject
@property (nonatomic, strong) FixtureCollection *stateProvider;
@end
@implementation _TtC23Collection_PlatformImpl22CollectionPlatformImpl
@end

@interface FixtureOverflowStackView : UIStackView
@end
@implementation FixtureOverflowStackView
- (void)updateConstraints {
    for (UIView *action in self.arrangedSubviews) HARNESS_CHECK(!action.hidden);
    [super updateConstraints];
}
@end

// An arranged button and its overlay can trade subview order during layout.
static SGArtistHeart *followHeart(UIStackView *stack, UIButton *follow) {
    SGArtistHeart *icon = nil;
    for (UIView *view in stack.subviews) {
        if (![view isKindOfClass:SGArtistHeart.class]) continue;
        if (icon) HARNESS_FAIL(@"Duplicate Follow hearts in %@", stack.subviews);
        icon = (SGArtistHeart *)view;
    }
    if (!icon || icon.button != follow || [stack.arrangedSubviews containsObject:icon])
        HARNESS_FAIL(@"Follow %@ has the wrong overlay %@, owner %@, stack %@", follow, icon, icon.button, stack.subviews);
    return icon;
}

// Catalyst can return a configured symbol from UIImageView.image. Compare the
// centered glyphs at the view's actual size with a common tint and pixel scale.
static NSData *heartAlpha(UIImage *image, UIImageSymbolConfiguration *configuration, CGSize size, NSUInteger *ink) {
    *ink = 0;
    if (!image || !configuration || size.width <= 0 || size.height <= 0) return nil;
    UIImage *glyph = [image imageByApplyingSymbolConfiguration:configuration] ?: image;
    glyph = [glyph imageWithTintColor:UIColor.blackColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    size_t width = ceil(size.width * 2), height = ceil(size.height * 2);
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, width, height, 8, width * 4, space,
                                                kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    HARNESS_CHECK(context);
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, 2, -2);
    UIGraphicsPushContext(context);
    [glyph drawAtPoint:CGPointMake((size.width - glyph.size.width) / 2, (size.height - glyph.size.height) / 2)];
    UIGraphicsPopContext();
    CGContextRelease(context);
    // Pack the alpha bytes in place. RGB and encoder metadata are irrelevant.
    uint8_t *rgba = pixels.mutableBytes;
    for (size_t i = 0; i < width * height; i++) {
        rgba[i] = rgba[4 * i + 3];
        *ink += rgba[i];
    }
    pixels.length = width * height;
    return pixels;
}

static void expectFollowHeart(SGArtistHeart *icon, BOOL following) {
    NSString *symbol = following ? @"heart.fill" : @"heart";
    UIColor *tint = following ? UIColor.magentaColor : UIColor.secondaryLabelColor;
    if (!HarnessRunUntil(^BOOL {
        return [[icon.tintColor resolvedColorWithTraitCollection:icon.traitCollection]
            isEqual:[tint resolvedColorWithTraitCollection:icon.traitCollection]];
    })) HARNESS_FAIL(@"Expected %@ tint %@, got %@ on %@ with image %@", symbol, tint, icon.tintColor, icon, icon.image);
    [icon.superview layoutIfNeeded];
    HARNESS_CHECK(icon.superview && icon.button.layer.mask && !icon.hidden && icon.alpha == 1);
    HARNESS_CHECK(!icon.userInteractionEnabled && icon.accessibilityElementsHidden && icon.contentMode == UIViewContentModeCenter);
    CGSize size = icon.bounds.size;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightSemibold];
    NSUInteger outlineInk, filledInk, actualInk;
    NSData *outline = heartAlpha([[UIImage systemImageNamed:@"heart"] imageWithAlignmentRectInsets:UIEdgeInsetsZero], config, size, &outlineInk);
    NSData *filled = heartAlpha([[UIImage systemImageNamed:@"heart.fill"] imageWithAlignmentRectInsets:UIEdgeInsetsZero], config, size, &filledInk);
    NSData *actual = heartAlpha(icon.image, icon.preferredSymbolConfiguration, size, &actualInk);
    if (!outlineInk || filledInk <= outlineInk || ![actual isEqualToData:following ? filled : outline])
        HARNESS_FAIL(@"Expected %@ at %@, got %@ with %@. Alpha sums for actual, outline and filled are %lu, %lu and %lu",
                     symbol, NSStringFromCGSize(size), icon.image, icon.preferredSymbolConfiguration,
                     (unsigned long)actualInk, (unsigned long)outlineInk, (unsigned long)filledInk);
}

static void checkFollow(UIView *header) {
    _TtC23Collection_PlatformImpl22CollectionPlatformImpl *platform = [_TtC23Collection_PlatformImpl22CollectionPlatformImpl new];
    platform.stateProvider = [FixtureCollection new];
    FixtureCollection *collection = platform.stateProvider;
    FixtureOverflowStackView *stack = [[FixtureOverflowStackView alloc] initWithFrame:CGRectMake(0, 200, 96, 44)];
    [header addSubview:stack];
    UIButton *follow = [UIButton buttonWithType:UIButtonTypeCustom];
    follow.accessibilityIdentifier = @"Curation.FollowButtonElementKit.FollowButton";
    follow.accessibilityLabel = @"아티스트 팔로우";
    [follow setTitle:@"팔로우" forState:UIControlStateNormal];
    [follow addAction:[UIAction actionWithHandler:^(UIAction *action) {
        collection.update(SPTCollectionPlatformState.saved, nil);
    }] forControlEvents:UIControlEventTouchUpInside];
    heartEnabled = NO;
    [stack addArrangedSubview:follow];
    [stack layoutIfNeeded];
    HARNESS_CHECK(!follow.layer.mask && stack.subviews.count == 1 && !collection.update);
    CGRect original = follow.frame;
    heartEnabled = YES;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(collection.update && !follow.layer.mask);
    collection.update([SPTCollectionPlatformState new], nil);
    HARNESS_AWAIT(follow.layer.mask);
    [stack layoutIfNeeded];
    SGArtistHeart *icon = followHeart(stack, follow);
    expectFollowHeart(icon, NO);
    NSUInteger writes = heartImageWrites;
    for (int i = 0; i < 30; i++) applyHeader(header);
    HARNESS_CHECK(writes && heartImageWrites == writes && followHeart(stack, follow) == icon);
    if (!CGPointEqualToPoint(icon.center, follow.center))
        HARNESS_FAIL(@"heart %@ vs button %@", NSStringFromCGRect(icon.frame), NSStringFromCGRect(follow.frame));
    HARNESS_CHECK([stack hitTest:icon.center withEvent:nil] == follow);
    HARNESS_CHECK([follow.accessibilityLabel isEqual:@"아티스트 팔로우"]);
    [follow sendActionsForControlEvents:UIControlEventTouchUpInside];
    expectFollowHeart(icon, YES);
    HARNESS_CHECK(heartImageWrites > writes);
    writes = heartImageWrites;
    for (int i = 0; i < 30; i++) applyHeader(header);
    HARNESS_CHECK(heartImageWrites == writes);
    artistAccent = 0x00FFFF;
    applyHeader(header);
    HARNESS_CHECK([icon.tintColor isEqual:UIColor.cyanColor] && heartImageWrites == writes);
    artistAccent = 0xFF00FF;
    applyHeader(header);
    HARNESS_CHECK([icon.tintColor isEqual:UIColor.magentaColor] && heartImageWrites == writes);
    icon.image = nil;
    writes = heartImageWrites;
    applyHeader(header);
    HARNESS_CHECK(heartImageWrites > writes);
    expectFollowHeart(icon, YES);
    collection.update([SPTCollectionPlatformState new], nil);
    expectFollowHeart(icon, NO);
    HARNESS_CHECK(CGRectEqualToRect(original, follow.frame));
    heartEnabled = NO;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!follow.layer.mask && !icon.superview && [follow.currentTitle isEqual:@"팔로우"]);
    heartEnabled = YES;
    collection.update = nil;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(collection.update && !follow.layer.mask);
    collection.update(SPTCollectionPlatformState.saved, nil);
    HARNESS_AWAIT(follow.layer.mask);
    [stack layoutIfNeeded];
    SGArtistHeart *replacement = followHeart(stack, follow);
    HARNESS_CHECK(replacement != icon && !icon.superview);
    expectFollowHeart(replacement, YES);
    hideFollow = YES;
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(!replacement.superview && !follow.layer.mask);
    HARNESS_CHECK(!follow.hidden && !follow.alpha && !follow.userInteractionEnabled && stack.subviews.count == 1);
    [stack removeFromSuperview];
    hideFollow = NO;
    puts("PASS Native artist follow: Korean button, tap, glyphs, stable layout, accent, image recovery, reattach and hide");
}

@interface FixtureEncoreImageView : UIImageView
@end
@implementation FixtureEncoreImageView
@end

void checkPhotoHold(UIView *page, UIView *area, UIView *hit, UIScrollView *scroll);
void rejectPhotoHold(UIView *page, UIView *area, UIView *control);

@interface BadgeProbe : UIView
@property NSUInteger reads;
@end
@implementation BadgeProbe
- (NSString *)accessibilityIdentifier {
    self.reads++;
    return super.accessibilityIdentifier;
}
@end

static void checkBadges(void) {
    UIView *header = [_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView new];
    UIView *wrapper = [UIView new];
    BadgeProbe *nested = [BadgeProbe new];
    [wrapper addSubview:nested];
    [header addSubview:wrapper];
    nested.reads = 0;
    for (int i = 0; i < 10; ++i) closeUpTitle(header);
    HARNESS_CHECK(nested.reads == 0);
    nested.accessibilityIdentifier = @"ImageHeaderView.VerifiedBadge.nested";
    hideBadge = YES;
    applyHeader(header);
    HARNESS_CHECK(nested.hidden);
    [wrapper removeFromSuperview];
    UIView *title = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 20)];
    title.accessibilityIdentifier = @"Encore.AdaptiveTitle";
    UIView *metadata = [[UIView alloc] initWithFrame:CGRectMake(0, 80, 100, 20)];
    metadata.accessibilityIdentifier = @"Components.Header.UI.Metadata";
    UIStackView *stack = [UIStackView new];
    [header addSubview:title];
    [header addSubview:metadata];
    [header addSubview:stack];
    for (NSNumber *y in @[@30, @50]) {
        UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(0, y.doubleValue, 100, 20)];
        badge.accessibilityIdentifier = @"ImageHeaderView.VerifiedBadge.direct";
        [header addSubview:badge];
        [stack layoutSubviews];
        HARNESS_CHECK(badge.hidden && title.transform.ty == y.doubleValue);
        [badge removeFromSuperview];
    }
    hideBadge = NO;
}

void nativeProfile(UIView *parent, UIImage *photo) {
    checkBadges();
    parent.accessibilityIdentifier = @"creator-page";
    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:parent.bounds];
    [parent addSubview:scroll];
    UIView *header = [[_TtC35CreativeWorkPlatform_ImageHeaderKit15ImageHeaderView alloc] initWithFrame:parent.bounds];
    [scroll addSubview:header];
    UIView *clip = [[UIView alloc] initWithFrame:header.bounds];
    [header addSubview:clip];
    UIView *art = [[UIView alloc] initWithFrame:clip.bounds];
    art.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    [clip addSubview:art];
    UIView *holder = [[UIView alloc] initWithFrame:art.bounds];
    holder.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage.ImageView";
    [art addSubview:holder];
    UIImageView *source = [[FixtureEncoreImageView alloc] initWithFrame:holder.bounds];
    source.image = [UIImage systemImageNamed:@"star"];
    [holder addSubview:source];
    UIView *gradient = [[UIView alloc] initWithFrame:holder.bounds];
    [holder addSubview:gradient];
    UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(0, 300, 300, 50)];
    [header addSubview:row];
    [header setNeedsLayout];
    [header layoutIfNeeded];
    HARNESS_CHECK(holder.subviews.count == 2);
    UIView *more = [UIView new];
    more.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0123456789abcdefghijkl";
    [row addArrangedSubview:more];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(holder.subviews.count == 3 && holder.subviews.lastObject == gradient);
    UIView *overlay = holder.subviews[1];
    HARNESS_CHECK(!overlay.userInteractionEnabled && overlay.accessibilityElementsHidden && overlay.clipsToBounds);
    HARNESS_CHECK(artworkSourceIn(art).image == photo);
    UIImageView *backdrop = (UIImageView *)header.subviews.firstObject;
    HARNESS_AWAIT(backdrop.image);
    HARNESS_CHECK([UIImagePNGRepresentation(backdrop.image) isEqual:UIImagePNGRepresentation(blurredCGImage(photo.CGImage))]);
    UIView *conflict = [UIView new];
    conflict.accessibilityIdentifier = @"Components.UI.ContextMenuButton-0000000000000000000002";
    [row addArrangedSubview:conflict];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(!overlay.superview && artworkSourceIn(art) == source);
    [conflict removeFromSuperview];
    [row setNeedsLayout];
    [row layoutIfNeeded];
    HARNESS_CHECK(artworkSourceIn(art).image == photo);
    puts("PASS native late button activation, conflict removal and restoration on row-only layout");
    checkFollow(header);
    UIControl *follow = [[UIControl alloc] initWithFrame:CGRectMake(16, 245, 80, 44)];
    [header addSubview:follow];
    rejectPhotoHold(parent, art, follow);
    checkPhotoHold(parent, art, gradient, scroll);
    puts("PASS Native photo hits open edit sheet; controls and scroll pan preserved");
}
