// The creator line of the playlist header (creatorIn in Redesigned/Playlist/PlaylistHeader.x): the name beside
// the facepile, whose own initial is a label of its own. This file includes the generated header source to reach
// the static function. Exits nonzero on the first failed check.
#import <UIKit/UIKit.h>
#import "../harness-wait.h"
#include "gen/PlaylistHeader.m"

@interface SGRCreatorFacepileView : UIView @end
@implementation SGRCreatorFacepileView @end

@interface _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController : UIViewController @end
@implementation _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController @end

@interface _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView : UIView @end
@implementation _TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView @end

static UILabel *label(NSString *text, UIView *parent) {
    UILabel *l = [UILabel new];
    l.text = text;
    [parent addSubview:l];
    return l;
}

// block > row > [facepile > initial, name]; the title label sits above the row, outside it.
static NSString *creatorWith(NSString *initial, NSString *name) {
    UIView *block = [UIView new], *row = [UIView new], *face = [SGRCreatorFacepileView new];
    [block addSubview:row];
    label(@"Title of the playlist", block);
    [row addSubview:face];
    if (initial) label(initial, face);
    if (name) label(name, row);
    return creatorIn(block);
}

static void expect(NSString *what, NSString *got, NSString *want) {
    if (got != want && ![got isEqualToString:want]) HARNESS_FAIL(@"%@: the creator reads %@, expected %@", what, got ?: @"nil", want ?: @"nil");
    NSLog(@"[harness] %@: creator %@", what, got ?: @"nil");
}

__attribute__((constructor(101))) static void sgr_creatorDefaults(void) {
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.redesign"];
}

static UIImage *coverCopy(CGSize size) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 3;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.grayColor setFill];
        [context fillRect:(CGRect){CGPointZero, size}];
    }];
}

static void checkPlaylistEntry(void) {
    UIViewController *page = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    page.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    SGRPlaylistHero *hero = [[SGRPlaylistHero alloc] initWithFrame:CGRectMake(0, 0, 390, 362)];
    [page.view addSubview:hero];
    UIImageView *source = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 238, 238)];
    [hero followCover:source];
    // Even if the first several layouts have no cover, the field stays below the live
    // header and no opaque placeholder can be inserted over it.
    for (int pass = 0; pass < 2; ++pass) {
        [page viewDidLayoutSubviews];
        HARNESS_CHECK([page.view.subviews.firstObject isKindOfClass:SGRArtworkField.class]);
        HARNESS_CHECK(page.view.subviews.lastObject == hero && !hero.hidden && hero.alpha == 1);
        HARNESS_CHECK(!SGRPlaylistResolvedColor(hero));
    }
    source.image = coverCopy(source.bounds.size);
    HARNESS_CHECK(hero.picture.image == source.image);
    HARNESS_CHECK(![hero.picture.layer animationForKey:@"sgr.playlist.firstCover"]); // Still offscreen.
    [page viewDidLayoutSubviews];
    HARNESS_CHECK(page.view.subviews.lastObject == hero);
}

static void checkCollapsingCover(void) {
    SGRPlaylistHero *hero = [[SGRPlaylistHero alloc] initWithFrame:CGRectMake(0, 0, 390, 362)];
    CGRect rest = CGRectMake(0, 0, 238, 238);
    UIImageView *source = [[UIImageView alloc] initWithFrame:rest];
    [hero followCover:source];
    UIImage *original = coverCopy(rest.size);
    source.image = original;
    HARNESS_CHECK(hero.picture.image == original);
    UIViewController *page = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    page.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    [page.view addSubview:hero];
    [page viewDidLayoutSubviews];
    [hero followCover:source];
    HARNESS_AWAIT(SGRPlaylistResolvedColor(hero) != nil);
    source.bounds = CGRectMake(0, 0, 204, 204);
    source.image = coverCopy(source.bounds.size);
    HARNESS_CHECK(hero.picture.image == original);
    source.bounds = CGRectMake(0, 0, 198, 593.0 / 3);
    source.image = coverCopy(source.bounds.size);
    [hero followCover:source];
    HARNESS_CHECK(hero.picture.image == original);
    source.bounds = rest;
    UIImage *edited = coverCopy(rest.size);
    source.image = edited;
    HARNESS_CHECK(hero.picture.image == edited);
    page.view.frame = CGRectMake(0, 0, 844, 390);
    source.bounds = CGRectMake(0, 0, 182, 182);
    UIImage *resized = coverCopy(source.bounds.size);
    source.image = resized;
    HARNESS_CHECK(hero.picture.image == resized);
    // A Mix keeps its full-size source, including the printed title, for
    // the viewer. The bottom band stays out of the live title while pulling.
    hero.restHeight = 362;
    UIView *mix = [_TtC28EncoreConsumerMobile_BaseKit26HeaderFullbleedCentralView new];
    [hero bindContainer:mix requestedCard:NO playlistURI:nil];
    for (NSNumber *pull in @[@0, @56, @0]) {
        hero.frame = CGRectMake(0, 0, 390, hero.restHeight + pull.doubleValue);
        [hero layoutIfNeeded];
        HARNESS_CHECK(hero.picture.image == resized && hero.layer.mask &&
            CGRectGetMaxY(hero.layer.mask.frame) == CGRectGetMaxY(hero.bounds) - round(.22 * hero.restHeight));
    }
    [hero bindContainer:source requestedCard:NO playlistURI:nil];
    [hero layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(hero.layer.mask.frame, hero.bounds));
}

#ifdef SGR_PLAYLIST_DETAIL
#import "../album/detail-style-check.h"
#import "Redesigned/Kit/SGRPlaybackGlass.h"

@interface PlaylistLightPalette : NSObject @end
@implementation PlaylistLightPalette
- (UIUserInterfaceStyle)style { return UIUserInterfaceStyleLight; }
@end

static void checkLikedHeader(void) {
    UIView *page = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    UIView *layout = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 238)];
    [page addSubview:layout];
    SGRPlaylistHeaderInfo *info = [[SGRPlaylistHeaderInfo alloc] initWithFrame:layout.bounds];
    [layout addSubview:info];
    SGRPlayCapsule *play = [info valueForKey:@"play"];
    SGRLikedBackdrop *backdrop = likedBackdrop(page, YES);
    info.likedBackdrop = backdrop;
    if (!SGCurrentVisualMode()) HARNESS_CHECK(!play.glassFill && [play.fillColor isEqual:UIColor.whiteColor]);
    SGVisualMode mode = SGCurrentVisualMode() ?: SGModeAurora;
    UIColor *shade = SGRModePlaylistFillFor(mode);
    [info usePlaylistGlassWithTint:SGRModeTintFor(mode) accent:SGRModeAccentFor(mode) fill:shade];
    info.likedBackdrop = likedBackdrop(page, YES);
    UIButton *source = [UIButton new];
    source.accessibilityLabel = @"Play";
    [info showShuffle:nil play:source trailing:nil trailingFallback:nil playColor:nil];
    [info layoutIfNeeded];
    [play layoutIfNeeded];
    HARNESS_CHECK(play.source == source && [play.accessibilityLabel isEqual:source.accessibilityLabel] && !play.fillColor);
    UIColor *tint = play.glassFill;
    HARNESS_CHECK(tint && CGColorGetAlpha(tint.CGColor) > 0 && CGColorGetAlpha(tint.CGColor) < .25);
    HARNESS_CHECK([[tint colorWithAlphaComponent:1] isEqual:[shade colorWithAlphaComponent:1]]);
    BOOL opaque = SGRReduceTransparency() || SGRIncreaseContrast() ||
                  play.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh;
    UIView *pane = play.subviews.firstObject;
    UIColor *expected = opaque ? [shade colorWithAlphaComponent:1] : tint;
    HARNESS_CHECK(SGRIsGlassShape(pane) && [SGRPlaylistPlaySurface(pane).backgroundColor isEqual:expected]);
    play.traitOverrides.accessibilityContrast = UIAccessibilityContrastHigh;
    [play updateTraitsIfNeeded];
    [play setNeedsLayout];
    [play layoutIfNeeded];
    HARNESS_CHECK([SGRPlaylistPlaySurface(play.subviews.firstObject).backgroundColor isEqual:[shade colorWithAlphaComponent:1]]);
    [play.traitOverrides removeTrait:UITraitAccessibilityContrast.class];
    [play updateTraitsIfNeeded];
    [play setNeedsLayout];
    [play layoutIfNeeded];
    HARNESS_CHECK([SGRPlaylistPlaySurface(play.subviews.firstObject).backgroundColor isEqual:expected]);
    SGRSetTokenTheme(@{@"detail":(id)[PlaylistLightPalette new]});
    [info sgr_refreshTheme];
    HARNESS_CHECK([play.glassFill isEqual:shade]);
    SGRSetTokenTheme(nil);
    [info sgr_refreshTheme];
    HARNESS_CHECK([play.glassFill isEqual:tint]);

    CAGradientLayer *wash = (id)backdrop.layer, *fade = (id)wash.mask;
    HARNESS_CHECK(!backdrop.userInteractionEnabled && [fade isKindOfClass:CAGradientLayer.class]);
    HARNESS_CHECK(fade.startPoint.x == fade.endPoint.x && wash.startPoint.x != wash.endPoint.x);
    HARNESS_CHECK(CGColorGetAlpha((__bridge CGColorRef)fade.colors.firstObject) == 1 &&
                  CGColorGetAlpha((__bridge CGColorRef)fade.colors.lastObject) == 0);
    for (NSNumber *offset in @[@0, @78, @(-42), @300, @0]) {
        layout.frame = CGRectMake(0, -offset.doubleValue, 390, 238);
        [info clipUnderTopBar];
        HARNESS_CHECK(CGRectEqualToRect(fade.frame, CGRectMake(0, 0, 390, MAX(0, 238 - offset.doubleValue))));
    }
    page.frame = CGRectMake(0, 0, 844, 390);
    layout.frame = CGRectMake(0, 0, 844, 196);
    info.frame = layout.bounds;
    [info clipUnderTopBar];
    HARNESS_CHECK(CGRectEqualToRect(fade.frame, layout.frame));
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGRKeyLikedStyle];
    [defaults setInteger:0 forKey:SGRKeyLikedStyle];
    SGRFollowLikedStyle(wash);
    NSArray *original = wash.colors;
    [defaults setInteger:3 forKey:SGRKeyLikedStyle];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLikedStyleChanged object:nil];
    HARNESS_CHECK(![wash.colors isEqual:original] && wash.mask == fade);
    [defaults setObject:saved forKey:SGRKeyLikedStyle];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRLikedStyleChanged object:nil];
    info.likedBackdrop = likedBackdrop(page, NO);
    HARNESS_CHECK(!backdrop.superview && [play.glassFill isEqual:shade]);

    UINavigationItem *item = [UINavigationItem new];
    UIBarButtonItem *select = [UIBarButtonItem new], *native = [UIBarButtonItem new];
    objc_setAssociatedObject(item, SGLikedBarButtonsKey(), @[select], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // The below-26 fixture exercises the glass directly with the navigation hook off.
    NSArray *expectedItems = SGRedesignedUI() ? @[native, select] : @[native];
    [item setRightBarButtonItems:@[native] animated:YES];
    HARNESS_CHECK([item.rightBarButtonItems isEqual:expectedItems]);
    [item setRightBarButtonItems:nil animated:NO];
    HARNESS_CHECK(SGRedesignedUI() ? [item.rightBarButtonItems isEqual:@[select]] : !item.rightBarButtonItems.count);
    objc_setAssociatedObject(item, SGLikedBarButtonsKey(), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [item setRightBarButtonItems:nil animated:NO];
    HARNESS_CHECK(!item.rightBarButtonItems.count);
}

static void checkPlaylistActions(void) {
    setMaterial(NO);
    UIButton *play = [UIButton new], *shuffle = [UIButton new], *add = [UIButton new];
    for (int rtl = 0; rtl <= 1; ++rtl) {
        SGRPlaylistHeaderInfo *info = [[SGRPlaylistHeaderInfo alloc] initWithFrame:CGRectMake(0,0,390,230)];
        [info usePlaylistGlassWithTint:SGRModeTintFor(SGModeAurora) accent:SGRModeAccentFor(SGModeAurora)
                                  fill:SGRModePlaylistFillFor(SGModeAurora)];
        info.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
        UILabel *title = [info valueForKey:@"title"], *creator = [info valueForKey:@"creator"], *length = [info valueForKey:@"length"];
        SGRPlayCapsule *center = [info valueForKey:@"play"];
        SGRMirrorButton *first = [info valueForKey:@"shuffle"], *last = [info valueForKey:@"trailing"];
        UIImageView *glyph = [center valueForKey:@"glyph"];
        for (NSUInteger i = 0; i < 8; ++i) {
            NSUInteger mask = i % 4;
            CGFloat width = i < 4 ? 390 : 300;
            info.frame = CGRectMake(0,0,width,230);
            showDetails(info, @"Sade Mix", @"Made for you", @"3h 38m", @"Listening together", width - 40);
            play.accessibilityLabel = @"Play";
            [info showShuffle:(mask & 1) ? shuffle : nil play:play trailing:(mask & 2) ? add : nil
             trailingFallback:nil playColor:UIColor.blackColor];
            [info setNeedsLayout];
            [info layoutIfNeeded];
            [center layoutIfNeeded];
            HARNESS_CHECK(!center.hidden && center.systemGlyph && !center.fillColor && glyph.image.isSymbolImage);
            HARNESS_CHECK(!center.layer.borderWidth && fabs(center.center.x - width / 2) <= .5);
            HARNESS_CHECK(center.round == (mask && width == 300));
            HARNESS_CHECK(center.round ? center.bounds.size.width == 48 : center.bounds.size.width >= 148);
            HARNESS_CHECK(first.hidden == !(mask & 1) && last.hidden == !(mask & 2));
            HARNESS_CHECK(title.textAlignment == NSTextAlignmentCenter && info.descriptionLabel.textAlignment == NSTextAlignmentCenter);
            NSAttributedString *displayed = info.descriptionLabel.attributedText;
            showDetails(info, @"Sade Mix", @"Made for you", @"3h 38m", @"Listening together", width - 40);
            HARNESS_CHECK([displayed isEqual:info.descriptionLabel.attributedText] &&
                          info.descriptionLabel.textAlignment == NSTextAlignmentCenter);
            HARNESS_CHECK(creator.center.y == length.center.y && ((creator.center.x > length.center.x) == rtl));
            HARNESS_CHECK(fabs(CGRectGetMidX(CGRectUnion(creator.frame, length.frame)) - width / 2) <= .5);
            HARNESS_CHECK(CGRectGetMaxY(title.frame) < CGRectGetMinY(creator.frame) &&
                          CGRectGetMaxY(length.frame) < CGRectGetMinY(info.descriptionLabel.frame) &&
                          CGRectGetMaxY(info.descriptionLabel.frame) < CGRectGetMinY(center.frame));
            for (UIView *button in @[first, center, last]) {
                if (button.hidden) continue;
                [button layoutIfNeeded];
                UIView *glass = button.subviews.firstObject;
                HARNESS_CHECK(SGRIsGlassShape(glass) && CGRectEqualToRect(glass.frame, button.bounds));
                HARNESS_CHECK(CGRectGetMinX(button.frame) >= 20 && CGRectGetMaxX(button.frame) <= width - 20);
                if (button == first) HARNESS_CHECK(CGRectGetMinX(center.frame) - CGRectGetMaxX(first.frame) == 16);
                if (button == last) HARNESS_CHECK(CGRectGetMinX(last.frame) - CGRectGetMaxX(center.frame) == 16);
                for (CALayer *layer in button.layer.sublayers)
                    HARNESS_CHECK(![layer isKindOfClass:CAShapeLayer.class] && ![layer isKindOfClass:CAGradientLayer.class]);
            }
            CGRect before = center.frame;
            UIView *glass = center.subviews.firstObject;
            UIImage *playGlyph = glyph.image;
            play.accessibilityLabel = @"일시 정지";
            [center feedFrom:play];
            [info setNeedsLayout];
            [info layoutIfNeeded];
            [center layoutIfNeeded];
            HARNESS_CHECK(CGRectEqualToRect(center.frame, before) && center.subviews.firstObject == glass);
            HARNESS_CHECK(glyph.image.isSymbolImage && ![glyph.image isEqual:playGlyph] && [center.accessibilityLabel isEqual:play.accessibilityLabel]);
        }
        [info showTitle:@"Mix" creator:[@"Creator" stringByPaddingToLength:120 withString:@" playlist" startingAtIndex:0]
                 length:@"3h 38m" about:nil];
        [info layoutIfNeeded];
        HARNESS_CHECK(CGRectGetMaxY(creator.frame) < CGRectGetMinY(length.frame));
        HARNESS_CHECK(CGRectGetMaxY(length.frame) < CGRectGetMinY(center.frame));
    }
}
static void checkShuffle(SGRHeaderInfo *info, BOOL rtl) {
    info.semanticContentAttribute = rtl ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    UIButton *button = [UIButton new];
    button.accessibilityIdentifier = @"Components.UI.ShuffleButton";
    button.accessibilityLabel = @"트랙 셔플";
    UIImageView *live = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shuffle"]];
    [button addSubview:live];
    UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(22,38,4,4)];
    dot.backgroundColor = UIColor.greenColor;
    [button addSubview:dot];
    button.accessibilityValue = @"끔";
    dot.hidden = YES;
    [info showShuffle:button play:nil trailing:nil trailingFallback:nil playColor:nil];
    [info layoutIfNeeded];
    SGRMirrorButton *mirror = (id)SGFirstView(info, ^BOOL(UIView *v) {
        return [v isKindOfClass:SGRMirrorButton.class] && ((SGRMirrorButton *)v).source == button;
    });
    UIImageView *arrows = (id)SGFirstView(mirror, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIImageView.class] && [((UIImageView *)v).image isEqual:[UIImage systemImageNamed:@"shuffle"]];
    });
    HARNESS_CHECK(arrows && [arrows.tintColor isEqual:SGRPrimary()]);
    mirror.onGlyphColor = UIColor.systemPinkColor;
    for (NSString *state in @[@"켬", @"스마트 셔플 켬", @"켬", @"스마트 셔플 켬", @"끔"]) {
        dot.hidden = [state isEqual:@"끔"];
        button.accessibilityValue = state;
        live.image = [UIImage systemImageNamed:dot.hidden ? @"shuffle" : @"shuffle.circle"];
        HARNESS_CHECK([mirror.accessibilityValue isEqual:state]);
        HARNESS_CHECK([arrows.tintColor isEqual:dot.hidden ? SGRPrimary() : UIColor.systemPinkColor]);
        UIImageView *star = (id)SGFirstView(mirror, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIImageView.class] && !v.hidden &&
                [((UIImageView *)v).image isEqual:[UIImage systemImageNamed:@"sparkle"]];
        });
        HARNESS_CHECK((star != nil) == [state isEqual:@"스마트 셔플 켬"]);
        if (star) {
            CGRect mark = [star convertRect:star.bounds toView:mirror];
            HARNESS_CHECK(CGRectContainsRect(mirror.bounds, mark) && CGRectGetMaxX(mark) < 24 && CGRectGetMaxY(mark) < 24);
            HARNESS_CHECK([star.tintColor isEqual:UIColor.systemPinkColor]);
        }
    }
    button.accessibilityValue = nil;
    dot.hidden = NO;
    UIImage *regular = [UIImage systemImageNamed:@"shuffle"];
    UIImage *marked = [UIImage systemImageNamed:@"sparkles"];
    for (UIImage *source in @[regular, marked, regular]) {
        live.image = [source imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
        HARNESS_CHECK([arrows.image isEqual:[source imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]]);
        HARNESS_CHECK([arrows.tintColor isEqual:UIColor.systemPinkColor]);
    }
    live.image = marked;
    button.accessibilityValue = @"스마트 셔플 켬";
    HARNESS_AWAIT([mirror.accessibilityValue isEqual:@"스마트 셔플 켬"]);
    HARNESS_CHECK(!arrows.subviews.firstObject.hidden && arrows.subviews.firstObject != nil);
    live.image = regular;
    dot.hidden = YES;
    button.accessibilityValue = @"끔";
    HARNESS_AWAIT([mirror.accessibilityValue isEqual:@"끔"]);
    HARNESS_CHECK(arrows.subviews.firstObject.hidden && [arrows.tintColor isEqual:SGRPrimary()]);
    NSLog(@"[harness] PASS %@ shuffle: picker/player glyph changes with unchanged dot and late values", rtl ? @"RTL" : @"LTR");
}
@interface SGRGlassShape : UIVisualEffectView
- (UIView *)_flexInteractionGestureView;
@end

static void checkPillOwner(NSString *name, UIView *glass, UIView *expected, SGRGlassShape *probe) {
    UIView *host = glass.superview;
    BOOL find = [host isKindOfClass:UIControl.class];
    HARNESS_CHECK(host && !glass.hidden && !glass.userInteractionEnabled && glass.accessibilityElementsHidden);
    if (find) HARNESS_CHECK(host == expected && !host.userInteractionEnabled);
    else HARNESS_CHECK([host hitTest:CGPointMake(20,20) withEvent:nil] == expected);

    // The OS version alone doesn't tell us which material the factory made.
    // A solid UIView also responds to UIKit's private selector, returning itself.
    SGPaneKind kind = SGGlassPaneKind();
    if (kind == SGPaneLegacy) {
        HARNESS_CHECK([glass isKindOfClass:SGLegacyGlassView.class]);
        HARNESS_CHECK(SGGlassTouchEnabled(glass) == !SGRReduceTransparency());
        BOOL active = SGGlassTouchEnabled(glass) && (find || expected != host);
        HARNESS_CHECK(expected.gestureRecognizers.count == (active ? 1 : 0));
        if (active) HARNESS_CHECK(!expected.gestureRecognizers.firstObject.cancelsTouchesInView);
    } else if (kind == SGPaneBlur) {
        HARNESS_CHECK([glass isKindOfClass:UIVisualEffectView.class] && [glass conformsToProtocol:@protocol(SGAdaptiveGlass)]);
        HARNESS_CHECK(!expected.gestureRecognizers.count);
    } else if (SGRReduceTransparency()) {
        HARNESS_CHECK([glass isMemberOfClass:UIView.class] && [glass.backgroundColor isEqual:SGRSolidGlassFill()]);
        HARNESS_CHECK(!expected.gestureRecognizers.count);
    } else {
        HARNESS_CHECK([glass isKindOfClass:SGRGlassShape.class]);
    }

    // Even a Mac running with Reduce Transparency exercises the actual
    // native ownership code. Reuse the probe so stale bindings fail on removal.
    SGRGlassShape *shape = [glass isKindOfClass:SGRGlassShape.class] ? (id)glass : probe;
    if (shape == probe) {
        [host addSubview:probe];
        backToolbarGlass(probe, find ? (UIControl *)host : nil);
    }
    UIView *actual = [shape _flexInteractionGestureView];
    if (actual != expected)
        HARNESS_FAIL(@"%@ glass %@ backed by %@, expected %@", name, shape, actual, expected);
    if (shape == probe) [probe removeFromSuperview];
}

static void checkFindPills(void) {
    UIViewController *page = [_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController new];
    UIView *root = [[UIView alloc] initWithFrame:CGRectMake(0,-72,390,303)];
    root.accessibilityIdentifier = @"PL.Header";
    [page.view addSubview:root];
    UIView *container = [[UIView alloc] initWithFrame:root.frame];
    container.accessibilityIdentifier = @"_headerContentContainer";
    [root addSubview:container];
    UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0,72,390,231)];
    content.accessibilityIdentifier = @"_contentViewContainer";
    [container addSubview:content];
    UIScrollView *list = [[UIScrollView alloc] initWithFrame:CGRectMake(0,0,390,844)];
    list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [page.view addSubview:list];
    list.contentInset = UIEdgeInsetsMake(303,0,0,0);
    HARNESS_CHECK(SGRPlaylistRestingOffset(list) == -231);
    root.frame = container.frame = CGRectMake(0,-127,390,572);
    content.frame = CGRectMake(0,127,390,445);
    list.contentInset = UIEdgeInsetsMake(572,0,0,0);
    HARNESS_CHECK(SGRPlaylistRestingOffset(list) == -445);
    root.traitOverrides.displayScale = 3;
    UIView *toolbar = [[UIView alloc] initWithFrame:CGRectMake(0,0,320,44)];
    toolbar.accessibilityIdentifier = @"Components.Header.UI.Toolbar.Content";
    [root addSubview:toolbar];
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0,0,200,40)];
    field.accessibilityIdentifier = @"Components.Header.UI.Toolbar.SearchField";
    [toolbar addSubview:field];
    UIView *sortBox = [[UIView alloc] initWithFrame:CGRectMake(210,0,110,40)];
    sortBox.accessibilityIdentifier = @"Components.Header.UI.Toolbar.ButtonContainer";
    [toolbar addSubview:sortBox];
    UIControl *sort = [[UIControl alloc] initWithFrame:sortBox.bounds];
    sort.accessibilityIdentifier = @"Components.Header.UI.Toolbar.Button";
    [sortBox addSubview:sort];
    [field layoutIfNeeded];
    NSUInteger fieldChildren = field.subviews.count;
    NSArray *fieldGestures = field.gestureRecognizers ?: @[];
    BOOL legacy = [NSUserDefaults.standardUserDefaults boolForKey:@"harness.below26"];
    HARNESS_CHECK((SGGlassPaneKind() != SGPaneSystem) == legacy);
    SGRGlassShape *probe = [[SGRGlassShape alloc] initWithEffect:nil];
    probe.userInteractionEnabled = NO;
    for (UIControl *button in @[field, sort]) {
        __block NSUInteger fired = 0;
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) { fired++; }]
           forControlEvents:UIControlEventTouchUpInside];
        UIView *box = button == field ? field : sortBox;
        applyToolbar(root, nil);
        applyToolbar(root, nil);
        for (NSNumber *flat in @[@NO, @YES, @NO]) {
            setMaterial(flat.boolValue);
            HARNESS_CHECK(box.layer.cornerRadius == 20 && box.subviews.count == (button == sort ? 1 : fieldChildren) + !flat.boolValue);
            UIView *hit = [box hitTest:CGPointMake(20,20) withEvent:nil];
            HARNESS_CHECK(hit == button || (button == field && [hit isDescendantOfView:field]));
            HARNESS_CHECK([(field.gestureRecognizers ?: @[]) isEqual:fieldGestures]);
            if (flat.boolValue) {
                HARNESS_CHECK([box.backgroundColor isEqual:SGRFlatControlFill()] && !sort.gestureRecognizers.count);
            } else {
                UIView *host = button == field ? field.subviews.firstObject : sortBox;
                if (button == field) {
                    HARNESS_CHECK(!host.userInteractionEnabled && CGRectEqualToRect(host.frame, field.bounds));
                    HARNESS_CHECK(host.subviews.count == 1 && ![hit isDescendantOfView:host]);
                }
                UIView *glass = host.subviews.firstObject;
                HARNESS_CHECK(CGRectEqualToRect(glass.frame, box.bounds) && !glass.userInteractionEnabled);
                UIView *expectedOwner = button == field ? host : sort;
                checkPillOwner(button == field ? @"Find" : @"Sort", glass, expectedOwner, probe);
            }
            NSUInteger before = fired;
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
            HARNESS_CHECK(fired == before + 1);
        }
    }
    // The pane's private subtree and an unrelated control must not steal Sort's
    // touches, even while Spotify swaps a hidden button for a nested replacement.
    UIView *glass = sortBox.subviews.firstObject;
    UIView *paneContent = glass;
    if ([glass isKindOfClass:SGLegacyGlassView.class]) paneContent = ((SGLegacyGlassView *)glass).contentView;
    else if ([glass isKindOfClass:UIVisualEffectView.class]) paneContent = ((UIVisualEffectView *)glass).contentView;
    UIControl *decoy = [UIControl new], *other = [UIControl new];
    decoy.accessibilityIdentifier = sort.accessibilityIdentifier;
    [paneContent addSubview:decoy];
    other.accessibilityIdentifier = @"Components.Header.UI.Toolbar.Other";
    [sortBox insertSubview:other aboveSubview:glass];
    applyToolbar(root, nil);
    checkPillOwner(@"Sort with decorative controls", glass, sort, probe);
    UIView *wrapper = [[UIView alloc] initWithFrame:sortBox.bounds];
    UIControl *replacement = [[UIControl alloc] initWithFrame:wrapper.bounds];
    replacement.accessibilityIdentifier = sort.accessibilityIdentifier;
    [wrapper addSubview:replacement];
    [sortBox addSubview:wrapper];
    sort.hidden = YES;
    applyToolbar(root, nil);
    checkPillOwner(@"Rebuilt Sort", glass, replacement, probe);
    HARNESS_CHECK(!sort.gestureRecognizers.count && !decoy.gestureRecognizers.count && !other.gestureRecognizers.count);
    wrapper.hidden = YES;
    applyToolbar(root, nil);
    HARNESS_CHECK(!replacement.gestureRecognizers.count);
    checkPillOwner(@"Sort removed", glass, sortBox, probe);
    sort.hidden = NO;
    applyToolbar(root, nil);
    checkPillOwner(@"Restored Sort", glass, sort, probe);
    HARNESS_CHECK([(field.gestureRecognizers ?: @[]) isEqual:fieldGestures]);
    NSLog(@"[harness] PASS %@ Find and Sort glass touch owners, flat toggle and single actions", glass.class);
}

@interface MockHeaderForegroundView : UIView @end
@implementation MockHeaderForegroundView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

static void checkDescriptionHit(SGRPlaylistHeaderInfo *info, UIView *button) {
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 492.33)];
    [header addSubview:info];
    info.frame = CGRectMake(0, 440 - button.frame.origin.y, 390, info.bounds.size.height);
    UIView *foreground = [[MockHeaderForegroundView alloc] initWithFrame:header.bounds];
    [header addSubview:foreground];
    UIButton *navigation = [[UIButton alloc] initWithFrame:CGRectMake(326, 52, 48, 48)];
    [foreground addSubview:navigation];
    UIView *slot = [[UIView alloc] initWithFrame:CGRectMake(326, 444.33, 64, 48)];
    [foreground addSubview:slot];
    UIView *element = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    [slot addSubview:element];
    UIView *host = [[UIView alloc] initWithFrame:element.bounds];
    [element addSubview:host];
    UIView *play = [[UIView alloc] initWithFrame:host.bounds];
    [host addSubview:play];
    UIButton *primary = [[UIButton alloc] initWithFrame:host.bounds];
    primary.accessibilityIdentifier = @"Encore.Button.Primary";
    primary.hidden = YES;
    [host addSubview:primary];
    concealHeaderPlay(play);
    HARNESS_CHECK([header hitTest:CGPointMake(345, 470) withEvent:nil] == button);
    HARNESS_CHECK([header hitTest:CGPointMake(350, 76) withEvent:nil] == navigation);
}

@interface PhonePlaylistBlock : UIView @end
@implementation PhonePlaylistBlock
- (UITraitCollection *)traitCollection {
    return [UITraitCollection traitCollectionWithTraitsFromCollections:@[super.traitCollection,
        [UITraitCollection traitCollectionWithUserInterfaceIdiom:UIUserInterfaceIdiomPhone]]];
}
@end

@interface FreeTierPlaylistFixture : _TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController
@property(nonatomic, copy) NSString *playlistName;
@property(nonatomic, strong) NSString *playlistDescription;
@end
@implementation FreeTierPlaylistFixture
- (BOOL)isOwnedBySelf { return NO; }
- (id)headerController { return self; }
- (id)defaultHeaderViewModel { return self; }
@end

@interface FixtureGradientView : UIView
@property(nonatomic) NSUInteger visits;
@end
@implementation FixtureGradientView
- (NSArray<UIView *> *)subviews {
    _visits++;
    return super.subviews;
}
@end

@interface FixtureHeaderContentLayout : UIView
@property(nonatomic) NSUInteger passes;
- (void)settle;
@end
@implementation FixtureHeaderContentLayout
- (void)layoutSubviews {
    if (++_passes > 2) HARNESS_FAIL(@"HeaderContentLayout did not settle after native and follow-up passes");
    [super layoutSubviews];
    applyHeader(self);
}
- (void)settle {
    _passes = 0;
    [self setNeedsLayout];
    [self layoutIfNeeded];
    [self layoutIfNeeded];
    HARNESS_CHECK(_passes && !self.layer.needsLayout);
}
@end

static void checkPlaylistCard(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray<NSString *> *keys = @[SGRKeyPlaylistFullCover, SGRKeyAlbumFullCover, SGRKeyFullCoverMigrated];
    NSMutableDictionary *previous = [NSMutableDictionary dictionary];
    for (NSString *key in keys) previous[key] = [defaults objectForKey:key];
    BOOL creator = sg_creatorLine, description = sg_description;
    FreeTierPlaylistFixture *page = [FreeTierPlaylistFixture new];
    page.view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    page.view.traitOverrides.displayScale = 3;
    UIView *background = [[UIView alloc] initWithFrame:page.view.bounds];
    background.accessibilityIdentifier = @"_backgroundViewContainer";
    [page.view addSubview:background];
    UIView *plane = [[UIView alloc] initWithFrame:background.bounds];
    [background addSubview:plane];
    FixtureHeaderContentLayout *layout = [[FixtureHeaderContentLayout alloc] initWithFrame:page.view.bounds];
    [page.view addSubview:layout];
    CGRect native = CGRectMake(76, 188, 238, 238);
    UIView *cover = [[UIView alloc] initWithFrame:native];
    cover.accessibilityIdentifier = @"Components.Header.UI.ArtworkImage";
    [layout addSubview:cover];
    cover.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *side = [cover.widthAnchor constraintEqualToConstant:238];
    NSLayoutConstraint *top = [cover.topAnchor constraintEqualToAnchor:layout.topAnchor constant:188];
    [NSLayoutConstraint activateConstraints:@[side, top,
        [cover.heightAnchor constraintEqualToAnchor:cover.widthAnchor],
        [cover.centerXAnchor constraintEqualToAnchor:layout.centerXAnchor]]];
    UIImageView *image = [[UIImageView alloc] initWithImage:coverCopy(native.size)];
    image.frame = cover.bounds;
    image.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    image.layer.cornerRadius = 12;
    image.clipsToBounds = YES;
    [cover addSubview:image];
    UIBezierPath *shadow = [UIBezierPath bezierPathWithRoundedRect:cover.bounds cornerRadius:12];
    cover.layer.shadowOpacity = 0.3;
    cover.layer.shadowPath = shadow.CGPath;
    UIView *block = [[PhonePlaylistBlock alloc] initWithFrame:CGRectMake(0, 442, 374, 140)];
    [layout addSubview:block];
    UIView *row = [UIView new];
    [block addSubview:row];
    [row addSubview:[SGRCreatorFacepileView new]];
    label(@"Spotify", row);
    label(@"50 songs", block).accessibilityIdentifier = @"Components.Header.UI.Metadata";
    page.playlistName = @"Top 50 - 대한민국";
    NSString *original = @"Daily chart\nUpdated today";
    page.playlistDescription = original;
    sg_creatorLine = sg_description = YES;
    SGSetEnabled(SGRKeyPlaylistFullCover, YES);
    [layout settle];
    SGRPlaylistHeaderInfo *info = (id)block.subviews.lastObject;
    [info layoutIfNeeded];
    UILabel *title = [info valueForKey:@"title"];
    SGRPlaylistHero *hero = (id)plane.subviews.firstObject;
    CGFloat y = [title convertPoint:CGPointZero toView:layout].y;
    HARNESS_CHECK(!hero.squareOnly && y < 426 && cover.layer.hidden && CGRectGetMaxY(hero.frame) == y + 56);

    FixtureGradientView *sentinel = [FixtureGradientView new];
    [hero addSubview:sentinel];
    FixtureGradientView *gradient = [FixtureGradientView new];
    [plane addSubview:gradient];
    UIView *paint = [UIView new];
    [gradient addSubview:paint];
    paint.backgroundColor = background.backgroundColor = UIColor.blackColor;
    sentinel.visits = 0;
    HARNESS_CHECK(applyBackground(layout) == plane);
    HARNESS_CHECK(!sentinel.visits && !sentinel.layer.hidden);
    HARNESS_CHECK(gradient.layer.hidden && [paint.backgroundColor isEqual:UIColor.clearColor] &&
                  [background.backgroundColor isEqual:UIColor.clearColor]);
    gradient.layer.hidden = NO;
    paint.backgroundColor = UIColor.blackColor;
    UIButton *save = [UIButton new];
    save.accessibilityIdentifier = @"Components.UI.AddToButton";
    [block addSubview:save];
    [layout settle];
    HARNESS_CHECK(gradient.layer.hidden && [paint.backgroundColor isEqual:UIColor.clearColor]);
    HARNESS_CHECK(SGFirstView(info, ^BOOL(UIView *v) {
        return [v isKindOfClass:SGRMirrorButton.class] && ((SGRMirrorButton *)v).source == save && !v.hidden;
    }));
    [save removeFromSuperview];
    [sentinel removeFromSuperview];
    [gradient removeFromSuperview];

    HARNESS_CHECK([info.descriptionTarget.body isEqual:original]);
    NSMutableString *html = [@"<a>Today</a> &amp; &quot;tomorrow&quot;" mutableCopy];
    page.playlistDescription = html;
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:@"Today & \"tomorrow\""]);
    [html setString:@"<b>Rock</b>&nbsp;&#39;n&#x27; &lt;Roll&gt;"];
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:@"Rock 'n' <Roll>"]);
    page.playlistDescription = nil;
    [layout settle];
    HARNESS_CHECK(!info.descriptionTarget.body && info.descriptionTarget.hidden);
    page.playlistDescription = @" <b></b>&nbsp;\n";
    [layout settle];
    HARNESS_CHECK(!info.descriptionTarget.body && info.descriptionTarget.hidden);
    NSString *longBody = [@"Live " stringByPaddingToLength:300 withString:@"music " startingAtIndex:0];
    page.playlistDescription = longBody;
    [layout settle];
    NSString *wide = info.descriptionLabel.text;
    page.playlistDescription = [longBody mutableCopy];
    [layout settle];
    HARNESS_CHECK([info.descriptionLabel.text isEqual:wide] && [wide containsString:@"…"]);
    page.view.frame = CGRectMake(0, 0, 240, 844);
    [layout settle];
    HARNESS_CHECK(info.descriptionLabel.text.length < wide.length && [info.descriptionTarget.body isEqual:longBody]);
    page.view.frame = CGRectMake(0, 0, 390, 844);
    page.playlistDescription = original;
    [layout settle];
    HARNESS_CHECK([info.descriptionTarget.body isEqual:original]);

    SGSetEnabled(SGRKeyPlaylistFullCover, NO);
    [layout settle];
    CGRect fitted = [image.layer convertRect:image.bounds toLayer:layout.layer];
    HARNESS_CHECK(hero.squareOnly && !cover.layer.hidden && CGRectEqualToRect(cover.frame, native));
    HARNESS_CHECK(fabs(CGRectGetMaxY(fitted) - y + 8) < 0.01 && !cover.layer.shadowPath);
    SGRHeaderClip *clip = [[SGRHeaderClip alloc] initWithFile:nil appearance:^(BOOL shown, BOOL entrance) {
        [hero sgr_updatePresentation];
    }];
    [hero setValue:clip forKey:@"clip"];
    [clip showOpeningFrame:coverCopy(native.size)];
    HARNESS_CHECK(!hero.squareOnly && cover.layer.hidden && CGRectEqualToRect(cover.frame, native) && CGRectGetMaxY(hero.frame) == y + 56);
    HARNESS_CHECK(CGRectEqualToRect([image.layer convertRect:image.bounds toLayer:layout.layer], native));
    HARNESS_CHECK(CGPathEqualToPath(cover.layer.shadowPath, shadow.CGPath));
    [hero sgr_loadClip];
    HARNESS_CHECK(!cover.layer.hidden && CGRectEqualToRect([image.layer convertRect:image.bounds toLayer:layout.layer], fitted));

    for (NSNumber *offset in @[@0, @(-127)]) {
        layout.frame = CGRectOffset(page.view.bounds, 0, offset.doubleValue);
        for (unsigned flags = 0; flags < 4; flags++) {
            sg_creatorLine = flags & 1;
            sg_description = (flags & 2) != 0;
            page.playlistName = flags == 1 ? @"Top 50\n대한민국" : @"Top 50 - 대한민국";
            [layout settle];
            [info layoutIfNeeded];
            HARNESS_CHECK(CGRectEqualToRect(cover.frame, native) && CGRectEqualToRect(image.frame, cover.bounds));
            CGRect square = [image.layer convertRect:image.bounds toLayer:page.view.layer];
            CGFloat gap = [title convertPoint:CGPointZero toView:page.view].y - CGRectGetMaxY(square);
            HARNESS_CHECK(round(gap) >= 8 && fabs(square.size.width - square.size.height) < 0.01 && square.size.width > 0);
            HARNESS_CHECK(round(CGRectGetMidX(square)) == 195 && round(CGRectGetMinY(square)) == 188 + offset.doubleValue);
            HARNESS_CHECK(CGRectGetMaxY(info.frame) <= block.bounds.size.height);
            for (UIView *v in info.subviews) if (!v.hidden)
                HARNESS_CHECK(CGRectGetMaxY(v.frame) <= block.bounds.size.height);
            if (!flags && (!CGRectEqualToRect(cover.frame, native) || gap != 16))
                HARNESS_FAIL(@"Compact Card: square %@, gap %.2f, stack %@", NSStringFromCGRect(cover.frame),
                             gap, NSStringFromCGRect(info.frame));
        }
    }
    block.frame = CGRectMake(0, -26, 374, 136);
    side.constant = 104;
    top.constant = 68;
    [layout settle];
    [info layoutIfNeeded];
    HARNESS_CHECK(CGRectEqualToRect(cover.frame, CGRectMake(143, 68, 104, 104)));
    HARNESS_CHECK(CGRectIsEmpty([image.layer convertRect:image.bounds toLayer:layout.layer]) && CGRectGetMaxY(info.frame) <= 136);
    sg_creatorLine = creator;
    sg_description = description;
    for (NSString *key in keys) {
        if (previous[key]) [defaults setObject:previous[key] forKey:key];
        else [defaults removeObjectForKey:key];
    }
    SGPrefsChanged();
    NSLog(@"[harness] PASS playlist Card: static, motion, Full Cover, Find and collapse");
}

void checkPlaylistDetails(void) {
    checkPlaylistEntry();
    checkFindPills();
    checkPlaylistActions();
    checkLikedHeader();
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"harness.below26"]) return;
    checkPlaylistCard();
    SGRPlaylistHeaderInfo *info = [[SGRPlaylistHeaderInfo alloc] initWithFrame:CGRectZero];
    info.traitOverrides.displayScale = 3;
    NSString *body = [@"한글 👨‍👩‍👧‍👦 en español " stringByPaddingToLength:300 withString:@"editorial " startingAtIndex:0];
    showDetails(info, @"Playlist", nil, nil, body, 350);
    info.frame = CGRectMake(0, 0, 390, 177.33);
    [info layoutIfNeeded];
    UIView *button = SGFirstView(info, ^BOOL(UIView *view) {
        return [view isKindOfClass:UIControl.class] && [view.accessibilityLabel containsString:@"…"];
    });
    HARNESS_CHECK(button && button.isAccessibilityElement && (button.accessibilityTraits & UIAccessibilityTraitButton));
    UILabel *preview = (id)SGFirstView(info, ^BOOL(UIView *view) {
        return [view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqual:button.accessibilityLabel];
    });
    checkEditorial(preview);
    HARNESS_CHECK(button.superview == info && preview.superview == info && !preview.userInteractionEnabled);
    HARNESS_CHECK(button.frame.size.height >= 44 && CGRectContainsRect(button.frame, preview.frame) &&
                  CGRectContainsRect(info.bounds, button.frame));
    checkDescriptionHit(info, button);
    showDetails(info, @"Playlist", nil, nil, @"Short", 350);
    HARNESS_CHECK(button.hidden && preview.isAccessibilityElement && [preview.text isEqual:@"Short"]);
    checkActions(info);
    checkShuffle(info, NO);
    setMaterial(YES);
    checkShuffle(info, YES);
    setMaterial(NO);
}
#else
int main(int argc, char *argv[]) {
    @autoreleasepool {
        checkPlaylistEntry();
        checkCollapsingCover();
        expect(@"name with facepile initial", creatorWith(@"D", @"Darkk"), @"Darkk");
        expect(@"one letter name", creatorWith(@"X", @"X"), @"X");
        expect(@"one character name", creatorWith(@"林", @"林"), @"林");
        expect(@"facepile initial alone", creatorWith(@"D", nil), nil);
        expect(@"blank name", creatorWith(@"D", @"  "), nil);
        NSLog(@"[harness] PASS creator");
        fprintf(stderr, "[harness] PASS creator\n");
    }
    return 0;
}
#endif
