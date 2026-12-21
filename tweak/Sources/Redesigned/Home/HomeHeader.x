// Home redesign: the header the way the Music app has it. The filter pills (All, Music, Podcasts) go and
// a large title takes their place at the leading edge; the avatar that opens the side drawer moves to the
// trailing edge; the scrim Spotify lays behind the header goes too, the soft scroll edge (Kit/SGREdgeEffect.x)
// being what keeps the page scrolling under it soft; the title itself scrolls away (followScroll), or stays
// with the feed's hard edge under it (keepTitle).
//
// Tree (trees/clean/home/10.txt:3018-3051): FunkisViewController's view holds a 402x112 UIView around
// Reprise_LiquidGlassKit LiquidGlass.GradientView (the scrim) and, at {0, 62}, an
// ElementView<HomeHeaderElement> 402x50 holding HomeHeaderView > UIStackView {0, 8} 402x34 of two arranged
// views: ListeningActivity_ElementsKit.AdaptiveFaceContainer {16, 0} 32x34 (the avatar, an EncoreButton in 9.1.90,
// id=Components.UI.SideDrawerButton) and LiquidGlass.LeadingFadeMaskView {48, 1} 354x32 around
// Home_PillUIKit.PillScrollView.
//
// The avatar moves by the stack's layout direction rather than by a frame of ours. Opposite the header, the stack
// lays its first view out at the trailing edge itself on every pass, whatever width the face container
// takes when friends listening show beside the avatar; its leading margin, 16pt, is the one Spotify gives
// the header in a right to left language. The pills stay in the stack with no alpha rather than hidden,
// the way the redesign takes any view out of a stack Spotify arranges (Kit/SGRRestyle.h).
//
// The title is Spotify's own name for the tab, read off its tab bar item (id=TabBar.Item.Home, 10.txt:3100),
// so it follows the app's language.
#import "Core/SGCore.h"
#import "Core/SGPageWash.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRHeaderLayout.h"
#import "Redesigned/Kit/SGRHeroVeil.h"
#import "Redesigned/Kit/SGRStretchHero.h"
#import "Redesigned/Kit/SGRMotionBudget.h"
#import "Redesigned/Kit/SGRPlayingColour.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Player/Player.h"
#import "Home.h"
#import "Redesigned/Kit/SGRFocus.h"
#import "SGRPageAmbient.h"
#import "Redesigned/ContextMenu/SGRDropdownController.h"

// Tries at finding the tab's name before settling for the English one: a miss walks the window.
static const NSUInteger kTitleTries = 8;

static char kTitleKey, kCompactTitleKey, kFocusFiltersKey, kTabKey, kPillGlassKey, kGlassKey, kButtonsKey, kConnectKey, kTintKey, kWatchKey;
// The title row's pill: a glass capsule around the filter button and the avatar, 44pt tall, as the reference has
// it; the menu drives Spotify's own filter chips, hidden in the stack, and offers the device picker when Spotify
// has one (a now playing bar) and the large shelf's Show all while its heading is gone (HomeTopPicks.x).
static const CGFloat kPillHeight = 44, kPillButton = 44, kPillPad = 6;
// The page's color behind the title, fading to black over this height.
static const CGFloat kTintHeight = 480;

// The Filter button, whose menu takes the pill's glass and the avatar beside it away while it is up, as an iOS 26
// bar's group goes as one of its buttons' menus comes out of it (SGRGlassGroupMenuOpened).
@interface SGRHomeFilterButton : UIButton
@end

@implementation SGRHomeFilterButton
- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willDisplayMenuForConfiguration:(UIContextMenuConfiguration *)configuration
                      animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willDisplayMenuForConfiguration:configuration animator:animator];
    SGRGlassGroupMenuOpened(self, animator);
}

- (void)contextMenuInteraction:(UIContextMenuInteraction *)interaction willEndForConfiguration:(UIContextMenuConfiguration *)configuration
                      animator:(id<UIContextMenuInteractionAnimating>)animator {
    [super contextMenuInteraction:interaction willEndForConfiguration:configuration animator:animator];
    SGRGlassGroupMenuClosed(self);
}
@end

// The pill's buttons sit above Spotify's stack, which would take every touch in the header otherwise; a touch
// outside a button goes through to the avatar under them.
@interface SGRHomePillButtons : UIView
@property (nonatomic, strong) SGRHomeFilterButton *filter;
@end
@implementation SGRHomePillButtons
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

@interface SGRHomeTintView : UIView
@end
@implementation SGRHomeTintView
+ (Class)layerClass {
    return CAGradientLayer.class;
}
@end
static NSString *sg_tabName;

static NSString *tabName(UIWindow *window) {
    NSString *fallback = SGL(@"settings.tabbar.tab.home", @"Home");
    if (sg_tabName || !window) return sg_tabName ?: fallback;
    static NSUInteger tries;
    if (tries >= kTitleTries) return fallback;
    tries++;
    UIView *item = SGRFindByIdentifier(window, @"TabBar.Item.Home", &kTabKey);
    __block NSString *name = nil;
    if (item) SGFirstView(item, ^BOOL(UIView *v) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) name = ((UILabel *)v).text;
        return name != nil;
    });
    if (!name) {
        if (tries == kTitleTries) SGLog(@"%@", @"redesign home: the Home tab's name not found, the title stays English");
        return fallback;
    }
    sg_tabName = [name copy];
    SGLog(@"redesign home: title \"%@\" from the tab bar", sg_tabName);
    return sg_tabName;
}

// The header's views, found once: the page lays out again as it appears, and the walk names classes.
static __weak UIView *sg_header;
static __weak UIScrollView *sg_feed;
static __weak UIStackView *sg_stack;
static __weak UIView *sg_scrim;
static UIControl *connectButton(UIView *window);
static UIView *homeRoot(UIView *view);

UIView *SGRHomePreviewFeed(void) { return sg_feed; }

#pragma mark - the pill

// Spotify's filter chips (All, Music, Podcasts, Audiobooks), controls in the stack's hidden pill scroller, in
// their order there.
static NSArray<UIControl *> *chips(UIStackView *stack) {
    NSMutableArray<UIControl *> *found = [NSMutableArray array];
    SGForEachView(stack, ^(UIView *v) {
        if ([v.accessibilityIdentifier hasPrefix:@"home-feed-"] && [v isKindOfClass:UIControl.class]) [found addObject:(UIControl *)v];
    });
    return [found sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat xa = [a convertRect:a.bounds toView:stack].origin.x, xb = [b convertRect:b.bounds toView:stack].origin.x;
        return xa < xb ? NSOrderedAscending : xa > xb ? NSOrderedDescending : NSOrderedSame;
    }];
}

// The chip in effect: selected, or drawn solid with its glass hidden (home-feed-default, trees 2026-10-11).
static BOOL chosen(UIControl *chip) {
    if (chip.selected) return YES;
    Class glass = NSClassFromString(@"_TtCO22Reprise_LiquidGlassKit11LiquidGlass13ChipGlassView");
    return SGFirstView(chip, ^BOOL(UIView *v) { return v.hidden && [v isKindOfClass:glass]; }) != nil;
}

static UIColor *chipAccent(UIView *v) {
    UIColor *color = v.backgroundColor;
    if (!color && v.layer.backgroundColor) color = [UIColor colorWithCGColor:v.layer.backgroundColor];
    CGFloat saturation, brightness, alpha;
    return [color getHue:NULL saturation:&saturation brightness:&brightness alpha:&alpha] &&
        saturation > 0.16 && brightness > 0.32 && alpha > 0.4 ? color : nil;
}

static UIColor *paintedPill(UIView *view) {
    return [view isKindOfClass:NSClassFromString(@"_TtC14Home_PillUIKit8PillView")] ? chipAccent(view) : nil;
}

static BOOL followingChosen(UIStackView *stack) {
    __block BOOL music = NO, following = NO;
    BOOL legacy = SGBelowiOS26();
    SGForEachView(stack, ^(UIView *v) {
        BOOL parent = [v.accessibilityIdentifier isEqual:@"home-feed-music-chip"];
        if (!parent && ![v.accessibilityIdentifier isEqual:@"home-feed-music-following-chip"]) return;
        if (!(legacy && paintedPill(v)) && !([v isKindOfClass:UIControl.class] && chosen((UIControl *)v))) return;
        if (parent) music = YES;
        else following = YES;
    });
    return music && following;
}

static UIControl *selectedChip(UIStackView *stack, NSArray<UIControl *> *available, UIColor **accent) {
    if (SGBelowiOS26() && SGUseLegacyGlass()) {
        __block NSString *identifier = nil;
        __block UIColor *painted = nil;
        __block BOOL ambiguous = NO;
        SGForEachView(stack, ^(UIView *v) {
            if (![v.accessibilityIdentifier hasPrefix:@"home-feed-"]) return;
            UIColor *color = paintedPill(v);
            if (!color) return;
            if (identifier && ![identifier isEqual:v.accessibilityIdentifier]) ambiguous = YES;
            identifier = v.accessibilityIdentifier;
            painted = color;
        });
        if (!ambiguous && identifier) for (UIControl *chip in available) {
            if (![chip.accessibilityIdentifier isEqual:identifier]) continue;
            if (accent) *accent = painted;
            return chip;
        }
    }
    for (UIControl *chip in available) if (chosen(chip)) {
        if (accent) *accent = chipAccent(chip);
        return chip;
    }
    return nil;
}

#pragma mark - podcasts and audiobooks

static NSString *const kDefaultChip = @"home-feed-default";
static NSString *const kPodcastsChip = @"home-feed-podcasts-chip";

static BOOL isPodcastChip(UIView *chip) {
    NSString *identifier = chip.accessibilityIdentifier;
    return [identifier isEqualToString:kPodcastsChip] || [identifier.lowercaseString containsString:@"audiobook"];
}

// Spotify briefly keeps both sets of chips in the stack as a page is replaced.
// Their x coordinates can cross, and Music and Podcasts each have a Following
// child with the same label. Use category identities for both the row and menu.
static NSString *const kMusicChip = @"home-feed-music-chip";

static BOOL explicitlyChosen(UIControl *chip) {
    return chip.selected || (chip.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
}

static NSArray<UIControl *> *focusChips(UIStackView *stack, UIControl **selection) {
    NSMutableDictionary<NSString *, UIControl *> *unique = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *others = [NSMutableArray array];
    BOOL hidePodcasts = SGHidden(SGRKeyHomeHidePodcasts);
    for (UIControl *chip in chips(stack)) {
        NSString *key = chip.accessibilityIdentifier;
        if (!chip.accessibilityLabel.length || (hidePodcasts && isPodcastChip(chip))) continue;
        UIControl *old = unique[key];
        if (old && !explicitlyChosen(chip) && (explicitlyChosen(old) || SGRSourceEnabled(old))) continue;
        unique[key] = chip;
        if (old || [key hasSuffix:@"-following-chip"] || [key isEqual:kDefaultChip] ||
            [key isEqual:kMusicChip] || [key isEqual:kPodcastsChip]) continue;
        [others addObject:key];
    }

    NSMutableArray<UIControl *> *row = [NSMutableArray array];
    for (NSString *key in @[kDefaultChip, kMusicChip, kPodcastsChip])
        if (unique[key]) [row addObject:unique[key]];
    NSUInteger afterPrimary = row.count;
    for (NSString *key in others) [row addObject:unique[key]];

    UIControl *parent = nil;
    for (UIControl *chip in row) {
        if (explicitlyChosen(chip)) { parent = chip; break; }
    }
    if (!parent) parent = selectedChip(stack, row, NULL);
    UIControl *active = parent ?: unique[kDefaultChip] ?: row.firstObject;
    NSString *key = parent.accessibilityIdentifier;
    if ([key hasSuffix:@"-chip"]) {
        NSString *prefix = [key substringToIndex:key.length - @"-chip".length];
        UIControl *child = unique[[prefix stringByAppendingString:@"-following-chip"]];
        if (child) {
            [row insertObject:child atIndex:afterPrimary];
            if (explicitlyChosen(child) || chosen(child) ||
                ([key isEqual:kMusicChip] && followingChosen(stack))) active = child;
        }
    }
    if (selection) *selection = active;
    return row;
}

// The hidden chip Home was left on: not asked again for it until it is no longer chosen.
static __weak UIControl *sg_leaving;

// While the podcasts and audiobooks chips are hidden, takes Home off one that is chosen, back to the default chip through
// Spotify's own action, on the next turn of the run loop.
static void syncPodcastChips(UIStackView *stack) {
    if (!stack) return;
    BOOL hidden = SGHidden(SGRKeyHomeHidePodcasts);
    NSArray<UIControl *> *all = chips(stack);
    UIControl *fallback = nil;
    for (UIControl *chip in all) {
        if ([chip.accessibilityIdentifier isEqualToString:kDefaultChip]) fallback = chip;
    }
    for (UIControl *chip in all) {
        if (!isPodcastChip(chip)) continue;
        if (!hidden || !chosen(chip)) {
            if (sg_leaving == chip) sg_leaving = nil;
            continue;
        }
        if (sg_leaving == chip) continue;
        sg_leaving = chip;
        __weak UIControl *weakChip = chip, *weakFallback = fallback;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIControl *strongChip = weakChip, *strongFallback = weakFallback;
            if (!SGHidden(SGRKeyHomeHidePodcasts) || !strongChip || !chosen(strongChip)) return;
            if (!strongFallback) {
                SGLog(@"%@", @"redesign home: the default chip not found, Home stays on a hidden filter");
                return;
            }
            SGRActivate(strongFallback);
        });
    }
}

static BOOL filterIsInline(UIView *header, UIControl *chip);
static void riseFilters(UIView *header, CGAffineTransform transform, CGFloat alpha);

static void previewFilter(UIView *header, UIControl *chip);
static UIView *outgoingFeed(UIView *root);
static void beginFeedChange(UIView *root, UIView *snapshot);

// Spotify can recycle a chip while a finger is down or a menu is open. A shared
// label alone can't distinguish the two Following actions.
static void activateFilter(UIControl *chip, NSString *label, NSString *key) {
    if (!chip || !sg_stack || ![chip isDescendantOfView:sg_stack] || ![chip.accessibilityLabel isEqualToString:label] ||
        ![chip.accessibilityIdentifier isEqualToString:key] || !SGRSourceEnabled(chip)) return;
    if (SGHidden(SGRKeyHomeHidePodcasts) && isPodcastChip(chip)) return;
    BOOL focus = SGRFocus();
    UIControl *current = nil;
    if (focus && ![focusChips(sg_stack, &current) containsObject:chip]) return;
    UIView *root = homeRoot(chip);
    UIView *header = sg_header;
    BOOL changing = focus && current != chip && root.window;
    UIView *snapshot = changing ? outgoingFeed(root) : nil;
    if (!SGRActivate(chip)) return;
    if (focus && header == sg_header) {
        previewFilter(header, chip);
        if (changing) beginFeedChange(root, snapshot);
    }
    [root setNeedsLayout];
    [header setNeedsLayout];
}

static NSArray<UIMenuElement *> *menuElements(void) {
    NSMutableArray<UIMenuElement *> *elements = [NSMutableArray array];
    NSMutableArray<UIMenuElement *> *filters = [NSMutableArray array];
    BOOL hidePodcasts = SGHidden(SGRKeyHomeHidePodcasts);
    UIControl *selected = nil;
    NSArray *available = SGRFocus() ? focusChips(sg_stack, &selected) : chips(sg_stack);
    if (!SGRFocus() && SGBelowiOS26()) selected = selectedChip(sg_stack, available, NULL);
    for (UIControl *chip in available) {
        if (!chip.accessibilityLabel.length || (hidePodcasts && isPodcastChip(chip))) continue;
        if (SGRFocus() && filterIsInline(sg_header, chip)) continue;
        __weak UIControl *weakChip = chip;
        NSString *key = [chip.accessibilityIdentifier copy];
        UIAction *action = [UIAction actionWithTitle:chip.accessibilityLabel image:nil identifier:nil handler:^(UIAction *a) {
            activateFilter(weakChip, a.title, key);
        }];
        if (!SGRSourceEnabled(chip)) action.attributes = UIMenuElementAttributesDisabled;
        action.state = (SGRFocus() || SGBelowiOS26() ? chip == selected : chosen(chip)) ? UIMenuElementStateOn : UIMenuElementStateOff;
        [filters addObject:action];
    }
    if (filters.count) [elements addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:filters]];
    NSMutableArray<UIMenuElement *> *more = [NSMutableArray array];
    UIControl *connect = connectButton(sg_header.window);
    if (connect) {
        __weak UIControl *weakConnect = connect;
        [more addObject:[UIAction actionWithTitle:SGL(@"settings.home.pill.devices", @"Devices") image:[UIImage systemImageNamed:@"hifispeaker"] identifier:nil handler:^(UIAction *a) {
            if (weakConnect) SGRActivate(weakConnect);
        }]];
    }
    NSString *title = nil;
    UIControl *showAll = SGRHomeTopPicksShowAll(&title);
    if (showAll) {
        __weak UIControl *weakShowAll = showAll;
        [more addObject:[UIAction actionWithTitle:title.length ? [NSString stringWithFormat:SGL(@"settings.home.show_all.titled", @"Show all · %@"), title] : SGL(@"settings.home.show_all", @"Show all")
                                            image:[UIImage systemImageNamed:@"rectangle.stack"] identifier:nil handler:^(UIAction *a) {
            if (weakShowAll) SGRActivate(weakShowAll);
        }]];
    }
    if (more.count) [elements addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:more]];
    if (SGRFocus()) {
        UICollectionView *list = [sg_feed isKindOfClass:UICollectionView.class] ? (UICollectionView *)sg_feed : nil;
        UIMenu *options = SGRHomeOptionsMenu(list);
        if (options) [elements addObject:options];
    }
    return elements;
}

// Spotify's device picker button, in the now playing bar (Components.ConnectButtonOutputSwitcher > UIButton,
// trees 2026-10-11); nil without a bar.
static UIControl *connectButton(UIView *window) {
    UIView *holder = window ? SGRFindByIdentifier(window, @"Components.ConnectButtonOutputSwitcher", &kConnectKey) : nil;
    __block UIControl *button = [holder isKindOfClass:UIControl.class] ? (UIControl *)holder : nil;
    if (!button) button = (UIControl *)SGFirstView(holder, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIControl.class];
    });
    return button;
}

static SGRHomeFilterButton *pillButton(NSString *symbol, NSString *label) {
    SGRHomeFilterButton *button = [SGRHomeFilterButton buttonWithType:UIButtonTypeSystem];
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium];
    [button setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
    button.tintColor = SGRPrimary();
    button.accessibilityLabel = label;
    // The menu takes the appearance of its button; outside Spotify's navigation stacks that is the system's.
    button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    return button;
}

static SGRHomePillButtons *buttonsIn(UIView *header) {
    SGRHomePillButtons *buttons = objc_getAssociatedObject(header, &kButtonsKey);
    if (!buttons) {
        buttons = [SGRHomePillButtons new];
        buttons.filter = pillButton(@"slider.horizontal.3", SGL(@"settings.home.filter", @"Filter Home"));
        buttons.filter.accessibilityIdentifier = SGRHomeFilterAnchorID;
        buttons.filter.menu = [UIMenu menuWithChildren:@[[UIDeferredMenuElement elementWithUncachedProvider:^(void (^completion)(NSArray<UIMenuElement *> *)) {
            completion(menuElements());
        }]]];
        buttons.filter.showsMenuAsPrimaryAction = YES;
        [buttons addSubview:buttons.filter];
        objc_setAssociatedObject(header, &kButtonsKey, buttons, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (buttons.superview != header) [header addSubview:buttons];
    else if (header.subviews.lastObject != buttons) [header bringSubviewToFront:buttons];
    return buttons;
}

@interface SGRHomeGlassHolder : UIView
@property BOOL resigning;
// The feed's page its own Home shows, whose colors its Friday ring wears (pairFriday).
@property (nonatomic, weak) UIView *page;
// The Home's content while it shows no page, watched for coming back (watchUnshown).
@property (nonatomic, weak) UIView *unshown;
- (void)ringPolicyChanged:(NSNotification *)note;
@end

static UIView *glassIn(UIView *header) {
    UIView *glass = objc_getAssociatedObject(header, &kGlassKey);
    if (!glass) {
        glass = [SGRHomeGlassHolder new];
        glass.userInteractionEnabled = NO;
        objc_setAssociatedObject(header, &kGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glass.superview != header) [header insertSubview:glass atIndex:0];
    else if (header.subviews.firstObject != glass) [header sendSubviewToBack:glass];
    return glass;
}

// Lays the pill out around the avatar, which stays Spotify's in its stack; the pill's leading edge.
// The stack's place in the header with no transform on it (its center and bounds, which a transform leaves
// alone): Spotify animates the stack in with a transform, and the one pass this ran in on a 440pt phone saw the
// stack's frame half a width to the left, with no pass after to put the pill right.
static CGRect untransformed(UIView *view) {
    CGSize size = view.bounds.size;
    return CGRectMake(view.center.x - size.width / 2, view.center.y - size.height / 2, size.width, size.height);
}

// The avatar's place, by its center and bounds too: it carries the scroll's transform (followScroll), unless kept.
static CGRect facePlace(UIStackView *stack, UIView *face) {
    CGRect place = untransformed(stack);
    return CGRectOffset(untransformed(face), place.origin.x - stack.bounds.origin.x, place.origin.y - stack.bounds.origin.y);
}

// A view placed by bounds and center, which the scroll's transform leaves alone.
static void place(UIView *view, CGRect frame) {
    CGRect bounds = (CGRect){CGPointZero, frame.size};
    CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if (!CGRectEqualToRect(view.bounds, bounds)) view.bounds = bounds;
    if (!CGPointEqualToPoint(view.center, center)) view.center = center;
}

// New Music Friday: on a Friday the pill wears a thin ring, turning slowly round it, as a nod to the week's new
// releases, in the colors of that week's New Music Friday artwork on the page the pill's own Home shows (reconcileHome):
// the picture Spotify labels "New Music Friday" in its full-bleed banner (FullBleedBannerElementView), else the cover of
// the playlist's card under a shelf heading naming New Music Friday, else pinks and purples. The card alone is not taken: it
// stands in ordinary shelves on other days too (a Wednesday's, "New Music Friday Korea. ..." on a Korean account,
// design/home-shelves/reach-9.2.0-baseline-visible-appearance-only-tree.txt:1446). All three are matched on the brand
// in Spotify's own text, which a Korean account keeps in Latin letters as that card shows; a heading that drops it
// leaves the pinks and purples. HomeSections.x drops the banner's section (no kind it keeps), so on Home as it stands
// the color is the card's. The ring fades with the title as the row scrolls away (followScroll); the next layout after
// midnight hides it. A layer of the pill's glass holder, cut to a capsule's outline; Reduce Motion stops its turn as
// soon as it goes on. A turn of 6 s needs no more than 30 frames a second.
static char kFridayKey, kFridayPageKey, kFridayGoneKey, kHomeRootKey;
static const CGFloat kFridayRing = 1.5;
static const CFTimeInterval kFridayTurn = 6;
static const float kFridayMinFPS = 10, kFridayMaxFPS = 30;
static const NSInteger kFriday = 6;   // NSCalendarUnitWeekday counts Sunday as 1
// Below this opacity (the title's, as it fades) the ring counts as gone and stops turning.
static const float kFridaySeenOpacity = 0.01f;
static NSString *const kFridayBrand = @"New Music Friday";
static NSString *const kFridayBannerClass = @"_TtC19Discovery_BannerKit26FullBleedBannerElementView";
static NSString *const kFeedControllerClass = @"_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController";
static NSString *const kShelfHeadingID = @"Components.UI.SectionHeadingHome", *const kHomeCardID = @"Components.UI.HomeCard";
// A card's picture holder (10.txt:2280-2286), whose image view is Spotify's cover even where Top picks has made the
// holder transparent and draws a copy of its own.
static NSString *const kCoverHolderID = @"Encore.ImageView";
// FunkisViewController's one shown page, its content controller (Home_FunkisPageImpl's FunkisViewController.swift:
// the setter takes the old one out, view and controller, before it puts the new one in, in 9.1.90, 9.2.0 and 9.2.2).
static const char *const kHomeContentIvar = "contentViewController";
// A card's cover, not one of its glyphs.
static const CGFloat kFridayCoverMinSide = 72;
// The ring's sweep from the artwork's color, one hue in light and shade: the color at full opacity, lifted to at least
// this brightness, and, unless gray, this saturation; its light stop with this share of the saturation and this much
// more brightness, its deep stop this much of the brightness, never below the floor.
static const CGFloat kFridayMinBrightness = 0.66, kFridayMinSaturation = 0.42, kFridayGraySaturation = 0.08;
static const CGFloat kFridayLightSaturationShare = 0.55, kFridayLightBrightnessLift = 1.16;
static const CGFloat kFridayDeepBrightnessShare = 0.74, kFridayDeepMinBrightness = 0.42;

// One place the ring's color can come from, the banner's picture or the card's cover: the view as last seen, the
// picture in it the color is read off, and that picture's color (nil while it is read, or for a picture with none).
@interface SGRHomeFridayPicture : NSObject
@property (nonatomic, weak) UIImageView *view;
@property (nonatomic, weak) UIImage *image;
@property (nonatomic, weak) UIImage *sampling;
@property (nonatomic, strong) id request;
@property (nonatomic, strong) UIColor *color;
@end
@implementation SGRHomeFridayPicture
- (void)dealloc {
    if (_view) SGRObserveImageForKey(_view, (__bridge const void *)self, nil);
}
@end

@interface SGRBannerBacking : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, strong) UIColor *color;
@property BOOL opaque;
- (void)restore;
@end
@implementation SGRBannerBacking
- (void)restore {
    if (_color && !_view.layer.backgroundColor) _view.backgroundColor = _color;
    if (_opaque && !_view.opaque) _view.opaque = YES;
    _view = nil;
}
- (void)dealloc { [self restore]; }
@end

// A page's New Music Friday artwork on the Friday it was read, and the card its cover is in.
@interface SGRHomeFridayArt : NSObject
@property (nonatomic, strong) NSDate *day;
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, strong) SGRHomeFridayPicture *banner, *cover, *music;
@property (nonatomic, weak) UIView *card;
@property (nonatomic, strong) id generation;
@property (nonatomic, strong) NSMutableArray<SGRBannerBacking *> *backings;
@end
@implementation SGRHomeFridayArt
@end

// What a feed's page (the view of EvoLoadableResourceViewController, which holds the list) keeps for the ring: its
// artwork, and the glass holder whose ring it colors (pairFriday). Kept with the page, so a page shown again needs no
// new reading and a new one starts with none.
@interface SGRHomeFridayPage : NSObject
@property (nonatomic, weak) SGRHomeGlassHolder *holder;
@property (nonatomic, strong) SGRHomeFridayArt *art;
@end
@implementation SGRHomeFridayPage
@end

// Whether the pill's glass material is shown (riseGlass).
static BOOL sg_glassShown = YES;

static BOOL isFriday(void) {
    return [NSCalendar.currentCalendar component:NSCalendarUnitWeekday fromDate:NSDate.date] == kFriday;
}

static BOOL legacyFeed(void) {
    return SGBelowiOS26() && SGUseLegacyGlass();
}

UIImageView *SGRHomeFridayBannerImage(UIView *root) {
    if (!legacyFeed() || ![root isKindOfClass:NSClassFromString(kFridayBannerClass)]) return nil;
    UIView *cell = root.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    UIView *list = cell.superview;
    while (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;
    NSIndexPath *path = [(UICollectionView *)list indexPathForCell:(UICollectionViewCell *)cell];
    NSIndexPath *confirmed = nil;
    if (!path || !SGRHomeArtworkSlots((id)list, &confirmed, NULL, NULL) || ![confirmed isEqual:path] ||
        ![((UICollectionView *)list).indexPathsForVisibleItems containsObject:path]) return nil;
    return (UIImageView *)SGFirstView(root, ^BOOL(UIView *part) {
        return [part isKindOfClass:UIImageView.class];
    });
}

static SGRHomeFridayPage *fridayPage(UIView *page, BOOL make) {
    SGRHomeFridayPage *record = page ? objc_getAssociatedObject(page, &kFridayPageKey) : nil;
    if (!record && make && page) {
        record = [SGRHomeFridayPage new];
        objc_setAssociatedObject(page, &kFridayPageKey, record, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return record;
}

// The page's artwork of today, nil on another day; a reading of an earlier Friday is dropped.
static SGRHomeFridayArt *fridayArt(UIView *page) {
    if (!page || (!isFriday() && !legacyFeed())) return nil;
    NSDate *day = [NSCalendar.currentCalendar startOfDayForDate:NSDate.date];
    SGRHomeFridayPage *record = fridayPage(page, YES);
    if (![record.art.day isEqualToDate:day]) {
        SGRHomeFridayArt *art = [SGRHomeFridayArt new];
        art.day = day;
        art.banner = [SGRHomeFridayPicture new];
        art.cover = [SGRHomeFridayPicture new];
        if (legacyFeed()) art.music = [SGRHomeFridayPicture new];
        record.art = art;
    }
    return record.art;
}

// The page's color: its banner's picture's, else its card's cover's; nil for pinks and purples.
static UIColor *fridayAccent(UIView *page) {
    SGRHomeFridayArt *art = fridayPage(page, NO) ? fridayArt(page) : nil;
    return art.banner.color ?: art.cover.color;
}

// The ring's turn, on only while it can be seen: on a Friday, laid out (not hidden) and not faded out with the title,
// so a ring gone with the row keeps no endless animation going under a page scrolled down; never under Reduce Motion.
static BOOL fridayForTurn(BOOL scrolling) {
    static CFTimeInterval next;
    static BOOL friday;
    CFTimeInterval now = CACurrentMediaTime();
    if (!scrolling || now >= next) {
        friday = isFriday();
        next = now + 1;
    }
    return friday;
}

static void turnRing(CALayer *ring, BOOL scrolling) {
    CALayer *colors = ring.sublayers.firstObject;
    if (!colors) return;
    SGRHomeGlassHolder *holder = (id)ring.superlayer.delegate;
    UIWindow *window = holder.window;
    if (!window || holder.resigning || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        CGRectContainsRect(SGRSettledPlayerRect(window), [holder convertRect:holder.bounds toView:window]) ||
        ring.hidden || ring.opacity < kFridaySeenOpacity || !fridayForTurn(scrolling) || SGRReduceMotion() || SGRMotionHeldForPowerOrHeat()) {
        [colors removeAnimationForKey:@"turn"];
        return;
    }
    if ([colors animationForKey:@"turn"]) return;
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.fromValue = @0;
    turn.toValue = @(2 * M_PI);
    turn.duration = kFridayTurn;
    turn.repeatCount = HUGE_VALF;
    turn.removedOnCompletion = NO;
    turn.preferredFrameRateRange = CAFrameRateRangeMake(kFridayMinFPS, kFridayMaxFPS, kFridayMaxFPS);
    [colors addAnimation:turn forKey:@"turn"];
}

@implementation SGRHomeGlassHolder
- (void)didMoveToWindow {
    [super didMoveToWindow];
    turnRing(objc_getAssociatedObject(self, &kFridayKey), NO);
}
- (void)ringPolicyChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self ringPolicyChanged:note]; });
        return;
    }
    if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) self.resigning = NO;
    else if ([note.name isEqual:UIApplicationWillResignActiveNotification] ||
             [note.name isEqual:UIApplicationDidEnterBackgroundNotification]) self.resigning = YES;
    turnRing(objc_getAssociatedObject(self, &kFridayKey), NO);
}
@end

// The ring's colors: a sweep of the artwork's hue, or, with no artwork read, pinks and purples.
static NSArray *fridayColors(UIColor *accent) {
    if (!accent) {
        UIColor *pink = [UIColor colorWithRed:1 green:0.36 blue:0.72 alpha:1], *violet = [UIColor colorWithRed:0.62 green:0.36 blue:1 alpha:1];
        UIColor *magenta = [UIColor colorWithRed:0.92 green:0.3 blue:1 alpha:1], *rose = [UIColor colorWithRed:1 green:0.55 blue:0.8 alpha:1];
        return @[(id)pink.CGColor, (id)violet.CGColor, (id)magenta.CGColor, (id)rose.CGColor, (id)pink.CGColor];
    }
    CGFloat hue = 0, saturation = 0, brightness = 0, alpha = 0;
    [accent getHue:&hue saturation:&saturation brightness:&brightness alpha:&alpha];
    CGFloat bright = MAX(kFridayMinBrightness, brightness);
    CGFloat vivid = saturation > kFridayGraySaturation ? MAX(kFridayMinSaturation, saturation) : 0;
    UIColor *primary = [UIColor colorWithHue:hue saturation:vivid brightness:bright alpha:1];
    UIColor *light = [UIColor colorWithHue:hue saturation:vivid * kFridayLightSaturationShare
                                brightness:MIN(1, bright * kFridayLightBrightnessLift) alpha:1];
    UIColor *deep = [UIColor colorWithHue:hue saturation:vivid
                               brightness:MAX(kFridayDeepMinBrightness, bright * kFridayDeepBrightnessShare) alpha:1];
    return @[(id)primary.CGColor, (id)light.CGColor, (id)primary.CGColor, (id)deep.CGColor, (id)primary.CGColor];
}

// The ring's colors, its page's (nil for none): a ring already shown crosses over to them; one appearing comes in with them.
static void paintRing(CALayer *ring, UIView *page) {
    CAGradientLayer *colors = (CAGradientLayer *)ring.sublayers.firstObject;
    NSArray *sweep = fridayColors(fridayAccent(page));
    if ([colors.colors isEqualToArray:sweep]) return;
    [CATransaction begin];
    [CATransaction setDisableActions:ring.hidden];
    colors.colors = sweep;
    [CATransaction commit];
}

static void layoutFriday(UIView *holder, CGSize size) {
    CALayer *ring = objc_getAssociatedObject(holder, &kFridayKey);
    if ((!isFriday() && !(legacyFeed() && fridayAccent(((SGRHomeGlassHolder *)holder).page))) || size.width <= 1) {
        if (!ring) return;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        ring.hidden = YES;
        [CATransaction commit];
        turnRing(ring, NO);
        return;
    }
    CAGradientLayer *colors;
    if (!ring) {
        ring = [CALayer layer];
        colors = [CAGradientLayer layer];
        colors.type = kCAGradientLayerConic;
        colors.startPoint = CGPointMake(0.5, 0.5);
        colors.endPoint = CGPointMake(0.5, 0);
        [ring addSublayer:colors];
        CAShapeLayer *outline = [CAShapeLayer layer];
        outline.fillColor = nil;
        outline.strokeColor = UIColor.whiteColor.CGColor;
        outline.lineWidth = kFridayRing;
        ring.mask = outline;
        // Over the glass's material, which the holder's shape draws.
        ring.zPosition = 101;
        // Shown below, at the title's opacity of the moment.
        ring.hidden = YES;
        objc_setAssociatedObject(holder, &kFridayKey, ring, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (NSNotificationName name in @[UIAccessibilityReduceMotionStatusDidChangeNotification,
                 NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
                 UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                 UIApplicationDidBecomeActiveNotification, SGRPlayerVisibilityDidChangeNotification])
            [NSNotificationCenter.defaultCenter addObserver:holder selector:@selector(ringPolicyChanged:) name:name object:nil];
    }
    colors = (CAGradientLayer *)ring.sublayers.firstObject;
    if (ring.superlayer != holder.layer) [holder.layer addSublayer:ring];
    BOOL appearing = ring.hidden;
    paintRing(ring, ((SGRHomeGlassHolder *)holder).page);
    if (appearing) {
        UILabel *title = objc_getAssociatedObject(holder.superview, &kTitleKey);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        ring.opacity = title ? title.alpha : 1;
        ring.hidden = NO;
        [CATransaction commit];
    }
    CGRect bounds = (CGRect){CGPointZero, size};
    if (!CGRectEqualToRect(ring.frame, bounds)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        ring.frame = bounds;
        // Square and wider than the pill, so it covers the outline whichever way it has turned.
        CGFloat side = hypot(size.width, size.height);
        colors.bounds = CGRectMake(0, 0, side, side);
        colors.position = CGPointMake(size.width / 2, size.height / 2);
        CAShapeLayer *outline = (CAShapeLayer *)ring.mask;
        outline.frame = bounds;
        CGRect line = CGRectInset(bounds, kFridayRing / 2, kFridayRing / 2);
        outline.path = [UIBezierPath bezierPathWithRoundedRect:line cornerRadius:line.size.height / 2].CGPath;
        [CATransaction commit];
    }
    turnRing(ring, NO);
}

static void repaintHolder(SGRHomeGlassHolder *holder) {
    CALayer *ring = objc_getAssociatedObject(holder, &kFridayKey);
    if (ring) paintRing(ring, holder.page);
}

// The Home a view is in: the FunkisViewController's view layoutHeader found the header in, which it marks with it.
static UIView *homeRoot(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if (objc_getAssociatedObject(v, &kHomeRootKey)) return v;
    }
    return nil;
}

static SGRHomeGlassHolder *holderIn(UIView *root) {
    UIView *header = root ? objc_getAssociatedObject(root, &kHomeRootKey) : nil;
    SGRHomeGlassHolder *holder = header ? objc_getAssociatedObject(header, &kGlassKey) : nil;
    return holder.superview == header && [header isDescendantOfView:root] ? holder : nil;
}

// The list a feed's page holds.
static UICollectionView *feedListIn(UIView *page) {
    for (UIView *sub in page.subviews) {
        if ([sub isKindOfClass:UICollectionView.class]) return (UICollectionView *)sub;
    }
    return nil;
}

static BOOL isFeedPage(UIView *view) {
    static Class feedController;
    if (!feedController) feedController = NSClassFromString(kFeedControllerClass);
    return feedController && [view.nextResponder isKindOfClass:feedController];
}

// The feed's page in front within `view`, shown in a window: later subviews and their own are drawn over earlier ones,
// and a branch hidden or fully transparent shows nothing.
static UIView *frontPageIn(UIView *view) {
    if (view.hidden || view.alpha <= 0) return nil;
    if (isFeedPage(view)) return view.window ? view : nil;
    for (UIView *sub in view.subviews.reverseObjectEnumerator) {
        UIView *page = frontPageIn(sub);
        if (page) return page;
    }
    return nil;
}

// Whether `view` and every view up to `root` show: none hidden or fully transparent, `root` within it.
static BOOL showsUpTo(UIView *view, UIView *root) {
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= 0) return NO;
        if (v == root) return YES;
    }
    return NO;
}

// The page the Home shows: in the content its controller holds now, which a filter replaces whole (kHomeContentIvar),
// else, with no such content, none set, or none shown in the Home's view, in front within the Home's view. The content's
// view, while it is set and shows no page, is handed back in `unshown`.
static UIView *shownPage(UIView *root, UIView **unshown) {
    UIViewController *home = (UIViewController *)root.nextResponder;
    Ivar content = [home isKindOfClass:UIViewController.class] ? class_getInstanceVariable(object_getClass(home), kHomeContentIvar) : NULL;
    id controller = content && ivar_getTypeEncoding(content)[0] == '@' ? object_getIvar(home, content) : nil;
    UIView *view = [controller isKindOfClass:UIViewController.class] ? ((UIViewController *)controller).viewIfLoaded : nil;
    UIView *page = showsUpTo(view, root) ? frontPageIn(view) : nil;
    *unshown = page ? nil : view;
    return page ?: frontPageIn(root);
}

// Only the old list fades out. The controls, glass and player stay live, and
// no list, scroll offset or Spotify-owned alpha is changed by the transition.
static char kOutgoingKey, kLoadingKey;

static UIView *outgoingFeed(UIView *root) {
    UIScrollView *feed = sg_feed;
    if (!root.window || ![feed isDescendantOfView:root] || SGRReduceMotion() ||
        ![UIView areAnimationsEnabled] || !showsUpTo(feed, root)) return nil;
    CGFloat top = CGRectGetMaxY([sg_header convertRect:sg_header.bounds toView:root]);
    CGRect visible = CGRectIntersection([feed convertRect:feed.bounds toView:root], root.bounds);
    visible = CGRectIntersection(visible, CGRectMake(0, top, root.bounds.size.width, root.bounds.size.height));
    if (CGRectIsEmpty(visible)) return nil;
    CGRect crop = [feed convertRect:visible fromView:root];
    UIView *snapshot = [feed resizableSnapshotViewFromRect:crop afterScreenUpdates:NO withCapInsets:UIEdgeInsetsZero];
    snapshot.frame = visible;
    snapshot.userInteractionEnabled = NO;
    snapshot.accessibilityElementsHidden = YES;
    return snapshot;
}

static BOOL feedHasContent(UIView *root) {
    UIView *unshown = nil;
    UICollectionView *list = feedListIn(shownPage(root, &unshown));
    if (!showsUpTo(list, root)) return NO;
    for (UICollectionViewCell *cell in list.visibleCells) {
        if (cell.hidden || cell.alpha <= 0 || cell.contentView.hidden || cell.bounds.size.height < 2) continue;
        if (CGRectIntersectsRect(list.bounds, cell.frame)) return YES;
    }
    return NO;
}

static void endLoading(UIView *root) {
    UIActivityIndicatorView *loading = objc_getAssociatedObject(root, &kLoadingKey);
    [loading removeFromSuperview];
    objc_setAssociatedObject(root, &kLoadingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void beginFeedChange(UIView *root, UIView *snapshot) {
    if (!root.window) return;
    [objc_getAssociatedObject(root, &kOutgoingKey) removeFromSuperview];
    objc_setAssociatedObject(root, &kOutgoingKey, snapshot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakRoot = root;
    if (snapshot) {
        [root addSubview:snapshot];
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ snapshot.alpha = 0; } completion:^(BOOL finished) {
            [snapshot removeFromSuperview];
            UIView *current = weakRoot;
            if (current && objc_getAssociatedObject(current, &kOutgoingKey) == snapshot)
                objc_setAssociatedObject(current, &kOutgoingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }];
    }

    // Skip the spinner entirely on warm switches. Cold feeds can take a
    // second or more. Retire it as soon as cells arrive, even without a new
    // controller layout, and give Spotify's own empty/error screens priority.
    endLoading(root);
    UIActivityIndicatorView *loading = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    loading.userInteractionEnabled = NO;
    loading.accessibilityElementsHidden = YES;
    objc_setAssociatedObject(root, &kLoadingKey, loading, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 240 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        UIView *current = weakRoot;
        if (!current || objc_getAssociatedObject(current, &kLoadingKey) != loading) return;
        if (!current.window || ![sg_header isDescendantOfView:current] || feedHasContent(current)) {
            endLoading(current);
            return;
        }
        loading.center = CGPointMake(CGRectGetMidX(current.bounds), CGRectGetMidY(current.bounds));
        loading.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        [current addSubview:loading];
        [loading startAnimating];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            UIView *owner = weakRoot;
            if (owner && objc_getAssociatedObject(owner, &kLoadingKey) == loading) endLoading(owner);
        });
    });
}

static void reconcileHome(UIView *root);

// The Home's content while it shows no page: it and its ancestors coming back (shown, opaque again, put in) ask the
// holder's Home again which page it shows, with no pass of any view. Watched under the holder's own key until the
// content shows a page again or another content is the Home's.
static void watchUnshown(SGRHomeGlassHolder *holder, UIView *content) {
    if (holder.unshown == content) return;
    const void *key = (__bridge const void *)holder;
    SGRObserveVisibilityForKey(holder.unshown, key, nil);
    holder.unshown = content;
    if (!content) return;
    __weak SGRHomeGlassHolder *weakHolder = holder;
    SGRObserveVisibilityForKey(content, key, ^{ reconcileHome(homeRoot(weakHolder)); });
}

// Pairs the holder with a feed's page, unpairing each from the one it was paired with, and gives both rings their pages'
// colors at once. The paired page leaving or moving asks its holder's Home again which page it shows.
static void pairFriday(SGRHomeGlassHolder *holder, UIView *page) {
    SGRHomeFridayPage *record = fridayPage(page, page != nil);
    if (holder.page == page && (!page || record.holder == holder)) return;
    SGRHomeFridayPage *was = fridayPage(holder.page, NO);
    if (was.holder == holder) {
        was.holder = nil;
        SGRObserveVisibilityForKey(holder.page, &kFridayGoneKey, nil);
    }
    SGRHomeGlassHolder *other = record.holder;
    if (other && other != holder && other.page == page) {
        other.page = nil;
        repaintHolder(other);
    }
    holder.page = page;
    record.holder = holder;
    if (page) {
        __weak SGRHomeGlassHolder *weakHolder = holder;
        SGRObserveVisibilityForKey(page, &kFridayGoneKey, ^{ reconcileHome(homeRoot(weakHolder)); });
    }
    repaintHolder(holder);
}

// A page's color changed: the ring it is paired with takes it.
static void paintTint(SGRHomeTintView *tint, BOOL animated);
static void publishFriday(UIView *page) {
    SGRHomeGlassHolder *holder = fridayPage(page, NO).holder;
    if (holder && holder.page == page) {
        repaintHolder(holder);
        if (legacyFeed()) {
            SGRHomeTintView *tint = objc_getAssociatedObject(page, &kTintKey);
            if (tint) paintTint(tint, YES);
            if (!CGRectIsEmpty(holder.bounds)) layoutFriday(holder, holder.bounds.size);
        }
    }
}

// The picture now in one of the page's places, read for its color unless it is the one read there already: a new
// picture puts the place's old color aside at once, and its own takes over as it comes, or, with no color in it, the
// other place's or the pinks. A place with no picture (still loading, or a cell taken for other content) keeps its color.
// A color comes in only while its picture is still the place's: a place is one page's on one day (fridayArt), and the
// color is the picture's whichever view shows it.
static void takeFridayPicture(UIView *page, SGRHomeFridayPicture *place, UIImage *image) {
    if (!image || image == place.image) return;
    place.image = image;
    place.color = nil;
    publishFriday(page);
    __weak UIView *weakPage = page;
    __weak SGRHomeFridayPicture *weakPlace = place;
    // The Home look's strong tint keeps the cover's hue (Kit/SGRPalette.h); the ring lifts it to its own brightness.
    SGRHomeTintForCover(image, YES, ^(UIColor *color) {
        SGRHomeFridayPicture *strongPlace = weakPlace;
        if (!strongPlace || strongPlace.image != image) return;
        strongPlace.color = color;
        publishFriday(weakPage);
    });
}

// The banner's picture and the card's cover, while the views last seen holding them still show the Friday artwork.
static UIImage *bannerPicture(SGRHomeFridayArt *art) {
    UIImageView *banner = art.banner.view;
    return [banner.accessibilityLabel hasPrefix:kFridayBrand] ? banner.image : nil;
}

static BOOL fridayCardStands(UICollectionView *list, UIView *card);
static UIStackView *stackIn(UIView *header);

// The card's cover while the card still stands under the Friday heading in the page's list: a card Spotify reuses for an
// ordinary shelf keeps the playlist's name and takes other pictures.
static UIImage *coverPicture(UIView *page, SGRHomeFridayArt *art) {
    UIImageView *cover = art.cover.view;
    UIView *card = art.card;
    return [cover isDescendantOfView:card] && fridayCardStands(feedListIn(page), card) ? cover.image : nil;
}

static void takeFridayArtwork(UIView *page, SGRHomeFridayArt *art) {
    takeFridayPicture(page, art.banner, bannerPicture(art));
    takeFridayPicture(page, art.cover, coverPicture(page, art));
}

// The place's view becomes `view`, whose pictures are read as they land, after its cell's last pass, under the place's
// own key beside any other watcher of the view (SGRObserveImageForKey), another page's place included: Spotify moves an
// image view between pages. The view it had is no longer watched for this place.
static void watchFridayPicture(UIView *page, SGRHomeFridayPicture *place, UIImageView *view) {
    if (view == place.view) return;
    const void *key = (__bridge const void *)place;
    SGRObserveImageForKey(place.view, key, nil);
    place.view = view;
    __weak UIView *weakPage = page;
    SGRObserveImageForKey(view, key, ^(UIImageView *changed) {
        UIView *strongPage = weakPage;
        SGRHomeFridayArt *art = fridayArt(strongPage);
        if (art) takeFridayArtwork(strongPage, art);
    });
}

// Whether the cell has a shelf heading (`any`), and one whose text names New Music Friday.
static BOOL fridayHeadingIn(UIView *content, BOOL *any) {
    *any = NO;
    return SGFirstView(content, ^BOOL(UIView *part) {
        if (part.hidden || ![part.accessibilityIdentifier isEqualToString:kShelfHeadingID]) return NO;
        *any = YES;
        return SGFirstView(part, ^BOOL(UIView *node) {
            return [node.accessibilityLabel containsString:kFridayBrand] ||
                   ([node isKindOfClass:UILabel.class] && [((UILabel *)node).text containsString:kFridayBrand]);
        }) != nil;
    }) != nil;
}

// The New Music Friday playlist's card in the cell, and its cover: Spotify's image view in the card's picture holder,
// transparent or not, never a copy drawn over it (Top picks').
static UIView *fridayCardIn(UIView *content, UIImageView **cover) {
    UIView *card = SGFirstView(content, ^BOOL(UIView *part) {
        return !part.hidden && [part.accessibilityIdentifier isEqualToString:kHomeCardID] &&
               [part.accessibilityLabel hasPrefix:kFridayBrand];
    });
    *cover = (UIImageView *)SGFirstView(card, ^BOOL(UIView *part) {
        return [part isKindOfClass:UIImageView.class] && [part.superview.accessibilityIdentifier isEqualToString:kCoverHolderID] &&
               part.superview.bounds.size.width >= kFridayCoverMinSide;
    });
    return card;
}

// The Friday banner's picture in the cell.
static UIImageView *fridayBannerIn(UIView *content) {
    static Class banner;
    if (!banner) banner = NSClassFromString(kFridayBannerClass);
    __block UIImageView *picture = nil;
    if (banner) SGFirstView(content, ^BOOL(UIView *part) {
        if (![part isKindOfClass:banner]) return NO;
        picture = (UIImageView *)SGFirstView(part, ^BOOL(UIView *node) {
            return [node isKindOfClass:UIImageView.class] && [node.accessibilityLabel hasPrefix:kFridayBrand];
        });
        return picture != nil;
    });
    return picture;
}

// Whether a shown cell of the list holds a shelf under a heading naming New Music Friday: a heading's shelf is its own
// cell or, in a cell with no heading of its own, the next one.
static BOOL underFridayHeading(UICollectionView *list, UICollectionViewCell *cell) {
    NSIndexPath *path = cell ? [list indexPathForCell:cell] : nil;
    if (!path || cell.hidden || cell.contentView.hidden) return NO;
    BOOL anyHeading = NO;
    if (fridayHeadingIn(cell.contentView, &anyHeading)) return YES;
    if (anyHeading || path.item == 0) return NO;
    UICollectionViewCell *before = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:path.item - 1 inSection:path.section]];
    return before && !before.hidden && !before.contentView.hidden && fridayHeadingIn(before.contentView, &anyHeading);
}

// Whether the card still names New Music Friday under the Friday heading, in a cell of the list shown now.
static BOOL fridayCardStands(UICollectionView *list, UIView *card) {
    if (!list || !card || ![card.accessibilityLabel hasPrefix:kFridayBrand]) return NO;
    UIView *cell = card;
    while (cell && cell.superview != list) cell = cell.superview;
    return [cell isKindOfClass:UICollectionViewCell.class] && underFridayHeading(list, (UICollectionViewCell *)cell);
}

static void revealBanner(SGRHomeFridayArt *art, UIImageView *image) {
    for (SGRBannerBacking *saved in art.backings.copy) {
        if (saved.view && [image isDescendantOfView:saved.view]) continue;
        [saved restore];
        [art.backings removeObjectIdenticalTo:saved];
    }
    for (UIView *v = image.superview; v && v != art.list; v = v.superview) {
        CGColorRef fill = v.layer.backgroundColor;
        if ((fill && !SGIsBaseSurface(fill)) || (!fill && !v.opaque)) continue;
        SGRBannerBacking *saved = nil;
        for (SGRBannerBacking *existing in art.backings) if (existing.view == v) { saved = existing; break; }
        if (!saved) {
            if (!art.backings) art.backings = [NSMutableArray array];
            saved = [SGRBannerBacking new];
            saved.view = v;
            saved.opaque = v.opaque;
            [art.backings addObject:saved];
        }
        if (fill) {
            saved.color = [UIColor colorWithCGColor:fill];
            v.backgroundColor = nil;
        }
        v.opaque = NO;
    }
}

static UICollectionViewCell *visibleAt(UICollectionView *list, NSIndexPath *path) {
    if (!path || !list.window || ![list.indexPathsForVisibleItems containsObject:path]) return nil;
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    return cell.hidden || cell.contentView.hidden ? nil : cell;
}

static void cardBranch(UIView *view, UIView **branch, BOOL *ambiguous) {
    if (*ambiguous || view.hidden) return;
    if ([view isKindOfClass:UICollectionView.class] || [view.accessibilityIdentifier isEqual:kHomeCardID]) {
        if (*branch) *ambiguous = YES;
        else *branch = view;
        return;
    }
    for (UIView *child in view.subviews) cardBranch(child, branch, ambiguous);
}

static UIImageView *slotImage(UIView *page, SGRHomeFridayArt *art, SGRHomeFridayPicture *slot) {
    UICollectionView *list = feedListIn(page);
    if (!list || list != art.list || fridayPage(page, NO).holder.page != page) return nil;
    NSIndexPath *banner = nil, *outer = nil, *inner = nil;
    id epoch = SGRHomeArtworkSlots(list, &banner, &outer, &inner);
    if (!epoch || epoch != art.generation) return nil;
    if (slot == art.banner) {
        UIView *content = visibleAt(list, banner).contentView;
        __block UIImageView *image = nil;
        SGFirstView(content, ^BOOL(UIView *v) {
            if ([v isKindOfClass:NSClassFromString(kFridayBannerClass)]) image = SGRHomeFridayBannerImage(v);
            return image != nil;
        });
        return image;
    }
    if (slot == art.music) {
        UIStackView *stack = stackIn(fridayPage(page, NO).holder.superview);
        if (![selectedChip(stack, chips(stack), NULL).accessibilityIdentifier isEqual:@"home-feed-music-chip"]) return nil;
        outer = inner = [NSIndexPath indexPathForItem:0 inSection:0];
    } else if (slot != art.cover || !outer || !inner) return nil;
    UIView *content = visibleAt(list, outer).contentView;
    if (!content) return nil;
    UIView *card = nil;
    BOOL ambiguous = NO;
    cardBranch(content, &card, &ambiguous);
    if (ambiguous) return nil;
    if ([card isKindOfClass:UICollectionView.class]) {
        content = visibleAt((id)card, inner).contentView;
        card = nil;
        cardBranch(content, &card, &ambiguous);
    } else if (slot == art.cover) return nil;
    if (ambiguous || ![card.accessibilityIdentifier isEqual:kHomeCardID]) return nil;
    UIView *holder = SGRFindByIdentifier(card, kCoverHolderID, NULL);
    return (UIImageView *)SGFirstView(holder, ^BOOL(UIView *v) { return [v isKindOfClass:UIImageView.class]; });
}

static void bindSlot(UIView *page, SGRHomeFridayArt *art, SGRHomeFridayPicture *slot, UIImageView *view) {
    __weak UIView *weakPage = page;
    __weak SGRHomeFridayArt *weakArt = art;
    __weak SGRHomeFridayPicture *weakSlot = slot;
    if (slot.view != view) {
        const void *key = (__bridge const void *)slot;
        SGRObserveImageForKey(slot.view, key, nil);
        slot.request = nil;
        slot.sampling = nil;
        slot.view = view;
        if (view) SGRObserveImageForKey(view, key, ^(UIImageView *changed) {
            UIView *owner = weakPage;
            SGRHomeFridayArt *record = weakArt;
            SGRHomeFridayPicture *place = weakSlot;
            if (owner && record && place && fridayArt(owner) == record)
                bindSlot(owner, record, place, slotImage(owner, record, place));
        });
    }
    UIImage *image = view.image;
    if (!image || image == slot.image) {
        slot.request = nil;
        slot.sampling = nil;
        return;
    }
    if (slot.request && slot.sampling == image) return;
    id request = [NSObject new], epoch = art.generation;
    slot.request = request;
    slot.sampling = image;
    __weak UIImageView *weakView = view;
    SGRHomeTintForCover(image, YES, ^(UIColor *color) {
        SGRHomeFridayPicture *place = weakSlot;
        if (place.request != request) return;
        place.request = nil;
        place.sampling = nil;
        UIView *owner = weakPage;
        SGRHomeFridayArt *record = weakArt;
        UIImageView *binding = weakView;
        if (!owner || !record || !binding || fridayArt(owner) != record || record.generation != epoch ||
            slotImage(owner, record, place) != binding || binding.image != image) return;
        place.image = image;
        if (color) {
            place.color = color;
            publishFriday(owner);
        }
    });
}

static void probeLegacy(UIView *page, UICollectionView *list, SGRHomeFridayArt *art) {
    NSIndexPath *banner = nil, *outer = nil, *inner = nil;
    id epoch = SGRHomeArtworkSlots(list, &banner, &outer, &inner);
    if (art.list != list || (epoch && art.generation != epoch)) {
        art.banner = [SGRHomeFridayPicture new];
        art.cover = [SGRHomeFridayPicture new];
        art.music = [SGRHomeFridayPicture new];
        revealBanner(art, nil);
        art.generation = epoch;
        art.list = list;
        publishFriday(page);
    }
    if (epoch) {
        if (!banner && art.banner.color) { art.banner = [SGRHomeFridayPicture new]; publishFriday(page); }
        if ((!outer || !inner) && art.cover.color) { art.cover = [SGRHomeFridayPicture new]; publishFriday(page); }
    }
    for (SGRHomeFridayPicture *slot in @[art.banner, art.cover, art.music])
        bindSlot(page, art, slot, epoch ? slotImage(page, art, slot) : nil);
    revealBanner(art, art.banner.view);
}

// The page's Friday artwork, from the list's visible cells in order (none of a section HomeSections.x has collapsed).
// Views found are kept, and watched for their picture. A card kept that a shown cell no longer holds under the Friday
// heading is let go, its color kept; one merely scrolled away stays.
static void probeFriday(UIView *page, UICollectionView *list) {
    SGRHomeFridayArt *art = fridayArt(page);
    if (!art) return;
    if (legacyFeed()) {
        if (fridayPage(page, NO).holder.page == page) probeLegacy(page, list, art);
        return;
    }
    NSArray<UICollectionViewCell *> *cells = [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UICollectionViewCell *a, UICollectionViewCell *b) {
        NSIndexPath *left = [list indexPathForCell:a], *right = [list indexPathForCell:b];
        return left && right ? [left compare:right] : NSOrderedSame;
    }];
    UIImageView *banner = nil, *cover = nil;
    UIView *card = nil;
    for (UICollectionViewCell *cell in cells) {
        if (![list indexPathForCell:cell] || cell.hidden || cell.contentView.hidden) continue;
        if (!banner) banner = fridayBannerIn(cell.contentView);
        if (!card && underFridayHeading(list, cell)) card = fridayCardIn(cell.contentView, &cover);
    }
    if (banner) watchFridayPicture(page, art.banner, banner);
    UIView *kept = art.card;
    if (card) {
        art.card = card;
        watchFridayPicture(page, art.cover, cover);
    } else if ([list.visibleCells indexOfObjectPassingTest:^BOOL(UICollectionViewCell *cell, NSUInteger index, BOOL *stop) {
                   return [kept isDescendantOfView:cell];
               }] != NSNotFound && !fridayCardStands(list, kept)) {
        art.card = nil;
        watchFridayPicture(page, art.cover, nil);
    }
    takeFridayArtwork(page, art);
}

static CGRect layoutPill(UIView *header, UIStackView *stack, UIView *face, CGRect faceFrame, CGRect safe, BOOL rtl) {
    SGRHomePillButtons *buttons = buttonsIn(header);
    UIView *glass = glassIn(header);
    CGFloat width = kPillPad + kPillButton + (face ? faceFrame.size.width + kPillPad * 2 : kPillPad);
    CGFloat x = face ? (rtl ? CGRectGetMinX(faceFrame) - kPillPad : CGRectGetMaxX(faceFrame) + kPillPad - width)
                     : SGRHeaderX(safe, !rtl, SGRSideMargin, width);
    CGFloat midY = face ? CGRectGetMidY(faceFrame) : CGRectGetMidY(untransformed(stack));
    CGRect pill = CGRectMake(round(x), round(midY - kPillHeight / 2), width, kPillHeight);
    place(glass, pill);
    place(buttons, pill);
    CGRect filter = CGRectMake(rtl ? width - kPillPad - kPillButton : kPillPad, 0, kPillButton, kPillHeight);
    if (!CGRectEqualToRect(buttons.filter.frame, filter)) buttons.filter.frame = filter;
    // The glass sits in its holder beside the buttons, so it is told the Filter button it backs (touch response). The
    // button and the avatar are one group, which the Filter menu takes away while it is up.
    UIView *shape = SGRGlassGroupPillInside(glass, face ? @[buttons.filter, face] : @[buttons.filter], &kPillGlassKey, pill.size);
    SGRGlassBacks(shape, buttons.filter);
    layoutFriday(glass, pill.size);
    return pill;
}

#pragma mark - the page's color

static char kListTintKey;
static BOOL sg_followsPlayer;
static __weak SGRHomeTintView *sg_tintView;

@interface SGRHomePageTint ()
@property (nonatomic, copy) NSString *filter;
@end
@implementation SGRHomePageTint
- (void)setColor:(UIColor *)color {
    if (color == _color || [color isEqual:_color]) return;
    _color = color;
    if (objc_getAssociatedObject(feedListIn(sg_tintView.superview), &kListTintKey) == self) paintTint(sg_tintView, YES);
}
@end

SGRHomePageTint *SGRHomeTintForList(UICollectionView *list) {
    if (!list) return nil;
    SGRHomePageTint *binding = objc_getAssociatedObject(list, &kListTintKey);
    if (!binding) {
        binding = [SGRHomePageTint new];
        objc_setAssociatedObject(list, &kListTintKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return binding;
}

static void paintTint(SGRHomeTintView *tint, BOOL animated) {
    CAGradientLayer *layer = (CAGradientLayer *)tint.layer;
    UICollectionView *list = feedListIn(tint.superview);
    UIColor *top = SGRHomeTintForList(list).color ?: UIColor.blackColor;
    UIColor *playing = sg_followsPlayer ? [SGRPalette playingColour] : nil;
    if (playing) top = playing;
    else if (legacyFeed() && tint.superview) {
        SGRHomeFridayPage *record = fridayPage(tint.superview, NO);
        SGRHomeFridayArt *art = record.art.list == list ? record.art : nil;
        UIStackView *stack = stackIn(record.holder.superview);
        UIColor *accent = nil;
        BOOL music = [selectedChip(stack, chips(stack), &accent).accessibilityIdentifier isEqual:@"home-feed-music-chip"];
        if (music && art.banner.color)
            top = SGRFieldColorFor(accent ?: art.banner.color);
        else top = art.banner.color ?: (music ? art.music.color ?: UIColor.blackColor : top);
    }
    // Hold the cover color behind the title and taper it to black across the first shelf.
    NSArray *colors = @[(id)top.CGColor, (id)[top colorWithAlphaComponent:0.73].CGColor,
                        (id)[top colorWithAlphaComponent:0.2].CGColor, (id)[top colorWithAlphaComponent:0].CGColor];
    if (!animated || !tint.window) [layer removeAnimationForKey:@"colors"];
    if ([layer.colors isEqualToArray:colors]) return;
    NSArray *visible = ((CAGradientLayer *)layer.presentationLayer).colors ?: layer.colors;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.colors = colors;
    if (animated && tint.window && visible.count == colors.count) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
        fade.fromValue = visible;
        fade.toValue = colors;
        fade.duration = SGRCrossfade;
        [layer addAnimation:fade forKey:@"colors"];
    }
    [CATransaction commit];
}

// The gradient at the back of the page's view (HomePageView, which holds the feed), the feed's own black cleared so
// it shows through behind the title and the first shelf; the shelves clear theirs (HomeSections.x). Spotify can
// retain several feed pages. Each keeps its own gradient, but only the shown page follows tint changes.
static void layoutTint(UIView *page) {
    SGRHomeTintView *tint = objc_getAssociatedObject(page, &kTintKey);
    if (!tint) {
        tint = [SGRHomeTintView new];
        tint.userInteractionEnabled = NO;
        if (SGRFocus()) tint.alpha = 0.50;
        CAGradientLayer *wash = (CAGradientLayer *)tint.layer;
        wash.type = kCAGradientLayerRadial;
        wash.startPoint = CGPointMake(0.12, 0.08);
        wash.endPoint = CGPointMake(1.31, 0.97);
        wash.locations = @[@0, @0.38, @0.78, @1];
        objc_setAssociatedObject(page, &kTintKey, tint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (tint.superview != page) [page insertSubview:tint atIndex:0];
    BOOL retained = sg_tintView == tint;
    sg_tintView = tint;
    paintTint(tint, retained);
    CGRect frame = CGRectMake(0, 0, page.bounds.size.width, kTintHeight);
    if (!CGRectEqualToRect(tint.frame, frame)) tint.frame = frame;
    for (UIView *sub in page.subviews) {
        if ([sub isKindOfClass:UICollectionView.class] && ![sub.backgroundColor isEqual:UIColor.clearColor]) sub.backgroundColor = UIColor.clearColor;
    }
}

static UIStackView *stackIn(UIView *header) {
    UIStackView *stack = nil;
    for (UIView *sub in header.subviews) {
        if ([sub isKindOfClass:UIStackView.class]) stack = (UIStackView *)sub;
    }
    return stack;
}

static Class sg_headerClass;
static void observeHeaderLayout(Class cls);

// The page's header, its stack and scrim are published together, only once the header has a stack: the globals never pair
// one page's header with another page's stack.
static BOOL findHeader(UIView *view) {
    if (sg_stack && sg_stack.superview == sg_header && [sg_stack isDescendantOfView:view]) return YES;
    UIView *scrim = nil, *header = nil;
    UIStackView *stack = nil;
    for (UIView *wrapper in view.subviews) {
        for (UIView *sub in wrapper.subviews) {
            if ([sub isKindOfClass:NSClassFromString(@"_TtCO22Reprise_LiquidGlassKit11LiquidGlass12GradientView")]) scrim = sub;
            UIStackView *candidate = stackIn(sub);
            for (UIView *part in candidate.arrangedSubviews) {
                if (!SGRIsAvatar(part) && ![part.accessibilityIdentifier hasPrefix:@"home-feed-"]) continue;
                stack = candidate;
                header = sub;
                break;
            }
        }
    }
    if (stack) {
        sg_header = header;
        sg_stack = stack;
        sg_scrim = scrim;
        if (sg_headerClass != header.class) {
            sg_headerClass = header.class;
            observeHeaderLayout(sg_headerClass);
        }
        return YES;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"%@", @"redesign home: header stack not found, header left as Spotify's"); });
    return NO;
}

// The title row scrolls away with the page, as the Music app's large title and avatar do: the title, the glass pill
// and Spotify's avatar rise with what is under them and fade over the title's height, so the page never passes
// under them. Kept in place instead (keepTitle), the page passes under them over a hard edge.
static __weak UIView *sg_face;
static void rise(UIView *part, CGAffineTransform transform, CGFloat alpha) {
    if (!CGAffineTransformEqualToTransform(part.transform, transform)) part.transform = transform;
    if (part.alpha != alpha) part.alpha = alpha;
}

// The pill's glass takes no alpha (SGRGlass.h): it rises with the row, and its material goes off once the row is
// half faded and comes back with it.
static const NSTimeInterval kGlassFade = 0.15;
// When the material's last change ends: until then the glass keeps rising after the row has faded.
static CFTimeInterval sg_glassFadeEnds;
static void riseGlass(UIView *glass, CGAffineTransform transform, CGFloat alpha) {
    if (!glass) return;
    if (!CGAffineTransformEqualToTransform(glass.transform, transform)) glass.transform = transform;
    BOOL shown = alpha > 0.5;
    UIView *shape = objc_getAssociatedObject(glass, &kPillGlassKey);
    if (!shape || shown == sg_glassShown) return;
    sg_glassShown = shown;
    sg_glassFadeEnds = CACurrentMediaTime() + kGlassFade;
    [UIView animateWithDuration:kGlassFade animations:^{ SGRShowGlass(shape, shown); }];
}

// The Friday ring fades with the title, frame by frame as the page scrolls, with no animation of its own to lag behind.
static void fadeRing(UIView *glass, CGFloat alpha) {
    CALayer *ring = objc_getAssociatedObject(glass, &kFridayKey);
    if (!ring || ring.hidden || ring.opacity == (float)alpha) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    ring.opacity = alpha;
    [CATransaction commit];
    turnRing(ring, YES);
}

static char kFirstTop, kWrittenInset, kExtraInset, kWritingInset, kLift;
static const CGFloat kLegacyFeedGap = 12;

static CGFloat feedAutoTopInset(UIScrollView *feed) {
    return MAX(0, feed.adjustedContentInset.top - feed.contentInset.top);
}

static void insetFeed(UIScrollView *feed) {
    if (objc_getAssociatedObject(feed, &kWritingInset)) return;
    CGFloat extra = SGRGrid;
    if (SGBelowiOS26()) {
        NSNumber *first = objc_getAssociatedObject(feed, &kFirstTop);
        if (!first) return;
        extra = MAX(0, first.doubleValue - feedAutoTopInset(feed)) + kLegacyFeedGap;
    }
    UIEdgeInsets inset = feed.contentInset;
    NSNumber *written = objc_getAssociatedObject(feed, &kWrittenInset);
    CGFloat prior = written && fabs(written.doubleValue - inset.top) < 0.5 ?
        [objc_getAssociatedObject(feed, &kExtraInset) doubleValue] : 0;
    if (fabs(extra - prior) < 0.5) return;
    BOOL rest = !feed.dragging && !feed.decelerating && feed.contentOffset.y <= -feed.adjustedContentInset.top + 1;
    inset.top += extra - prior;
    objc_setAssociatedObject(feed, &kWritingInset, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(feed, &kWrittenInset, @(inset.top), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(feed, &kExtraInset, @(extra), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    feed.contentInset = inset;
    if (rest) feed.contentOffset = CGPointMake(feed.contentOffset.x, -feed.adjustedContentInset.top);
    objc_setAssociatedObject(feed, &kWritingInset, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void liftFeed(UIView *page, UIView *element, UIScrollView *feed) {
    if (!feed || element.superview != page) return;
    UIView *container = feed;
    while (container && container.superview != page) container = container.superview;
    if (!container || container == element) return;
    NSNumber *first = objc_getAssociatedObject(container, &kFirstTop);
    for (NSLayoutConstraint *c in page.constraints) {
        BOOL forward = c.firstItem == container && c.firstAttribute == NSLayoutAttributeTop && c.secondItem == element && c.secondAttribute == NSLayoutAttributeBottom;
        BOOL reverse = c.secondItem == container && c.secondAttribute == NSLayoutAttributeTop && c.firstItem == element && c.firstAttribute == NSLayoutAttributeBottom;
        if (!c.active || c.relation != NSLayoutRelationEqual || !(forward || reverse)) continue;
        if (!first) {
            if (container.frame.origin.y <= 0) return;
            first = @(container.frame.origin.y + feedAutoTopInset(feed));
            objc_setAssociatedObject(container, &kFirstTop, first, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        c.active = NO;
        NSLayoutConstraint *lift = objc_getAssociatedObject(container, &kLift);
        if (!lift || lift.secondItem != page) {
            lift.active = NO;
            lift = [container.topAnchor constraintEqualToAnchor:page.topAnchor];
            objc_setAssociatedObject(container, &kLift, lift, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        lift.active = YES;
        break;
    }
    if (!first) return;
    SGRHoldClear(element);
    objc_setAssociatedObject(feed, &kFirstTop, first, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    insetFeed(feed);
}

static __weak UIScrollView *sg_feed;
static void shapeEdge(UIScrollView *feed);

static void revealCompactTitle(UILabel *title) {
    UILabel *compact = objc_getAssociatedObject(title.superview, &kCompactTitleKey);
    if (!compact) return;
    CGFloat alpha = SGEnabled(SGRKeyPageTitleWhenScrolled) ? SGRHeroVeilRamp(1 - title.alpha) : 0;
    shapeEdge(alpha > 0 ? sg_feed : nil);
    if (compact.alpha != alpha) [UIView performWithoutAnimation:^{ compact.alpha = alpha; }];
    BOOL spoken = alpha >= 0.5;
    if (compact.isAccessibilityElement != spoken) {
        compact.isAccessibilityElement = spoken;
        compact.accessibilityElementsHidden = !spoken;
        title.isAccessibilityElement = !spoken;
    }
}

static void followScroll(UIScrollView *scroll) {
    if (SGBelowiOS26()) insetFeed(scroll);
    UILabel *title = sg_header ? objc_getAssociatedObject(sg_header, &kTitleKey) : nil;
    if (!title || !scroll) return;
    CGFloat scrolled = MAX(0, scroll.contentOffset.y + scroll.adjustedContentInset.top), faded = MAX(1, title.bounds.size.height);
    CGFloat alpha = 1 - MIN(1, scrolled / faded);
    // Past the title's height the row has faded out, so it stops rising there and nothing is written again until it
    // comes back; the glass keeps rising while its material is still going off.
    CGAffineTransform up = CGAffineTransformMakeTranslation(0, -MIN(scrolled, faded));
    BOOL glassFading = CACurrentMediaTime() < sg_glassFadeEnds || (alpha > 0.5) != sg_glassShown;
    rise(title, up, alpha);
    if (SGRFocus()) riseFilters(sg_header, up, alpha);
    revealCompactTitle(title);
    UIView *glass = objc_getAssociatedObject(sg_header, &kGlassKey);
    riseGlass(glass, glassFading ? CGAffineTransformMakeTranslation(0, -scrolled) : up, alpha);
    fadeRing(glass, alpha);
    rise(objc_getAssociatedObject(sg_header, &kButtonsKey), up, alpha);
    UIView *face = sg_face;
    if ([face isDescendantOfView:sg_header]) {
        up.tx = face.transform.tx;
        if (!CGAffineTransformEqualToTransform(face.transform, up)) face.transform = up;
        // While the Filter menu holds the avatar out, the alpha it comes back at.
        SGRGlassGroupSetAlpha(face, alpha);
    }
}

@interface SGRHomeTitleFollower : NSObject
@property (nonatomic, weak) UIScrollView *scroll;
@property (nonatomic) BOOL observing;
@end

static char kFollowerKey, kEdgeKey;
static __weak UIView *sg_pageView;

// A list followed before keeps its observer; only the list followed now moves the title.
@implementation SGRHomeTitleFollower
- (void)setObserving:(BOOL)observing {
    if (_observing == observing) return;
    _observing = observing;
    if (observing) [self.scroll addObserver:self forKeyPath:@"contentOffset" options:0 context:&kFollowerKey];
    else [self.scroll removeObserver:self forKeyPath:@"contentOffset" context:&kFollowerKey];
}
- (void)dealloc {
    if (_observing) [_scroll removeObserver:self forKeyPath:@"contentOffset" context:&kFollowerKey];
}
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (self.scroll == sg_feed && self.scroll.window && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground)
        followScroll(self.scroll);
}
@end

// Kept in place (SGRKeyHomeKeepTitle), the row stays and no observer is added: the header instead shapes the feed's
// top edge effect, hard rather than the redesign's soft one (too faint under a large title, as Apple's guidelines
// say of text outside glass), which then darkens the page under the title and the pill as under a navigation bar.
static BOOL keepTitle(void) {
    static int state = -1;
    // Below iOS 26 there is no edge effect to put under it, and the scrim is gone: the title scrolls away there.
    if (state < 0) state = SGRedesignAvailable() && SGHidden(SGRKeyHomeKeepTitle) ? 1 : 0;
    return state == 1;
}

static void shapeEdge(UIScrollView *feed) {
    if (@available(iOS 26.0, *)) {
        UIView *header = sg_header;
        if (!header) return;
        UIScrollEdgeElementContainerInteraction *edge = objc_getAssociatedObject(header, &kEdgeKey);
        if (!feed) {
            if (edge) {
                [header removeInteraction:edge];
                objc_setAssociatedObject(header, &kEdgeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return;
        }
        if (!edge) {
            edge = [UIScrollEdgeElementContainerInteraction new];
            edge.edge = UIRectEdgeTop;
            [header addInteraction:edge];
            objc_setAssociatedObject(header, &kEdgeKey, edge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (edge.scrollView != feed) edge.scrollView = feed;
    }
}

// The feed: the list of the page the titled Home shows (reconcileHome), followed by an observer that lives as long as it
// does.
static void followFeed(UIScrollView *feed) {
    SGRHomeTitleFollower *old = objc_getAssociatedObject(sg_feed, &kFollowerKey);
    if (sg_feed != feed && old) {
        old.observing = NO;
        objc_setAssociatedObject(sg_feed, &kFollowerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    sg_feed = feed;
    if (!feed || keepTitle()) {
        if (feed) SGRHardTopEdge(feed);
        shapeEdge(feed);
        return;
    }
    if (!objc_getAssociatedObject(feed, &kFollowerKey)) {
        SGRHomeTitleFollower *follower = [SGRHomeTitleFollower new];
        follower.scroll = feed;
        objc_setAssociatedObject(feed, &kFollowerKey, follower, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // A new list can report zero offset with the old inset for one layout.
        // Let the two settle together before moving the controls out of reach.
        if (objc_getAssociatedObject(sg_pageView, &kLoadingKey) && !feed.dragging && !SGBelowiOS26()) {
            __weak UIView *header = sg_header;
            dispatch_async(dispatch_get_main_queue(), ^{
                UIScrollView *live = follower.scroll;
                if (!live || live != sg_feed || header != sg_header || objc_getAssociatedObject(live, &kFollowerKey) != follower) return;
                follower.observing = live.window && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
                if (follower.observing) followScroll(live);
            });
            return;
        }
        follower.observing = feed.window && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
    }
    followScroll(feed);
}

%hook UICollectionView
- (void)didMoveToWindow {
    %orig;
    if ((UIScrollView *)self == sg_feed)
        ((SGRHomeTitleFollower *)objc_getAssociatedObject(self, &kFollowerKey)).observing =
            sg_feed.window && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
}
%end

static void sendFilter(UIView *root, UIStackView *stack, UICollectionView *list) {
    NSDictionary *selection = list && followingChosen(stack) ? @{SGRHomeFollowingListKey: list} : nil;
    if (list && stack) {
        NSString *filter = selection ? @"home-feed-music-following-chip" : selectedChip(stack, chips(stack), NULL).accessibilityIdentifier ?: kDefaultChip;
        SGRHomePageTint *binding = SGRHomeTintForList(list);
        if (binding.filter && ![binding.filter isEqual:filter]) {
            objc_setAssociatedObject(list, &kListTintKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            binding = SGRHomeTintForList(list);
            if (legacyFeed()) {
                fridayPage(list.superview, NO).art = nil;
                SGRHomeContentChanged(list);
            }
            if (list == feedListIn(sg_tintView.superview)) paintTint(sg_tintView, YES);
        }
        binding.filter = filter;
    }
    [NSNotificationCenter.defaultCenter postNotificationName:SGRHomeFilterResolved object:root userInfo:selection];
}

// Stack and page layout can run in either order on a filter switch. Resolve
// once after both so the outgoing list isn't refitted for the incoming filter.
static void publishFilter(UIView *root, UIStackView *stack, UICollectionView *list) {
    if (!SGRHomeLook()) return;
    if (!SGRFocus() || !stack) {
        sendFilter(root, stack, list);
        return;
    }
    static char updating;
    if (objc_getAssociatedObject(root, &updating)) return;
    objc_setAssociatedObject(root, &updating, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakRoot = root;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *home = weakRoot;
        if (!home) return;
        objc_setAssociatedObject(home, &updating, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *header = objc_getAssociatedObject(home, &kHomeRootKey);
        if (![header isDescendantOfView:home]) return;
        UIView *unshown = nil;
        UIView *page = shownPage(home, &unshown);
        if (!unshown) sendFilter(home, stackIn(header), feedListIn(page));
    });
}

// The one place a Home's page is chosen: the page the Home shows (shownPage) is its pill's to color, and its list the
// title's to follow in the Home the title is in. Asked again by the header's pass, a page's controller's pass, and the
// paired page leaving or moving; none of them names a page.
static void reconcileHome(UIView *root) {
    if (!root) return;
    UIView *unshown = nil;
    UIView *page = shownPage(root, &unshown);
    UICollectionView *list = feedListIn(page);
    UIActivityIndicatorView *loading = objc_getAssociatedObject(root, &kLoadingKey);
    if (loading.superview && feedHasContent(root)) endLoading(root);
    UIView *header = objc_getAssociatedObject(root, &kHomeRootKey);
    if (![header isDescendantOfView:root]) header = nil;
    SGApplyPageWash(list, header);
    publishFilter(root, header ? stackIn(header) : nil, list);
    // A page with no list yet leaves the title to no list: the one before it no longer moves it.
    if (root == sg_pageView && list != sg_feed) {
        followFeed(list);
    }
    if (root == sg_pageView && list) {
        if (SGBelowiOS26()) liftFeed(root, sg_header.superview, list);
        else if (SGRHomeLook()) insetFeed(list);
        if (SGRHomeLook()) SGRLayoutFeedIndicator(list);
    }
    SGRHomeGlassHolder *holder = holderIn(root);
    if (holder) {
        watchUnshown(holder, unshown);
        pairFriday(holder, page);
    }
    if (root == sg_pageView && SGRHomeLook() && [page.accessibilityIdentifier hasPrefix:@"HomePageView"] &&
        (!legacyFeed() || holder.page == page)) layoutTint(page);
    if (root == sg_pageView) SGRLayoutPageAmbient(root, page, list);
}

static void layoutHeader(UIViewController *page);

// Focus keeps Spotify's chips in charge of filtering. Only the lightweight
// selection highlight moves, inside the same glass as the resting labels.
@interface SGRFocusFilter : UIButton
@property (nonatomic, weak) UIControl *source;
@property (nonatomic, copy) NSString *filterKey;
@property (nonatomic) CGFloat minimumWidth;
@end

@implementation SGRFocusFilter
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    [self setTitleColor:[UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 1 : 0.81] forState:UIControlStateNormal];
    [self setTitleColor:UIColor.whiteColor forState:UIControlStateSelected];
    [self setTitleColor:UIColor.whiteColor forState:UIControlStateHighlighted];
    [self setTitleColor:SGRSecondary() forState:UIControlStateDisabled];
    [self setTitleColor:SGRSecondary() forState:UIControlStateDisabled | UIControlStateSelected];
    self.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.titleLabel.minimumScaleFactor = 0.82;
    self.titleLabel.numberOfLines = 1;
    [self addTarget:self action:@selector(chooseFilter) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)chooseFilter {
    if (self.enabled && !self.hidden && self.superview)
        activateFilter(self.source, self.currentTitle, self.filterKey);
}
@end

@interface SGRFocusFilters : UIView
@property (nonatomic, strong) UIView *labels;
@property (nonatomic, strong) UIView *indicator;
@property (nonatomic, copy) NSArray<SGRFocusFilter *> *choices;
@property (nonatomic, weak) UIControl *active;
@property (nonatomic, weak) SGRFocusFilter *pending;
@property (nonatomic) NSUInteger request;
@property (nonatomic) BOOL materialHidden;
@end

@implementation SGRFocusFilters
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _labels = [UIView new];
    [self addSubview:_labels];
    // An image view keeps its fill when the page clears background views.
    _indicator = [UIImageView new];
    _indicator.userInteractionEnabled = NO;
    _indicator.isAccessibilityElement = NO;
    _indicator.layer.cornerCurve = kCACornerCurveContinuous;
    _indicator.layer.cornerRadius = (kPillHeight - 10) / 2;
    [_labels addSubview:_indicator];
    return self;
}

// Keep surviving controls (and VoiceOver focus) when Spotify swaps out the
// native stack, inserts Following, or replaces a seasonal category.
- (void)bindChips:(NSArray<UIControl *> *)chips {
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:chips.count];
    for (UIControl *chip in chips) {
        SGRFocusFilter *button = nil;
        for (SGRFocusFilter *old in self.choices) {
            if ([old.filterKey isEqual:chip.accessibilityIdentifier]) { button = old; break; }
        }
        if (!button) {
            button = [[SGRFocusFilter alloc] initWithFrame:CGRectZero];
            button.filterKey = chip.accessibilityIdentifier;
            [self.labels addSubview:button];
        }
        button.source = chip;
        [ordered addObject:button];
    }
    if ([self.choices isEqualToArray:ordered]) return;
    for (SGRFocusFilter *old in self.choices)
        if (![ordered containsObject:old]) [old removeFromSuperview];
    self.choices = ordered;
}

- (void)positionIndicator:(BOOL)animated {
    SGRFocusFilter *target = self.pending;
    if (!target || target.hidden || !target.enabled || !target.superview || target.selected) {
        self.pending = nil;
        target = nil;
        for (SGRFocusFilter *button in self.choices)
            if (button.selected) { target = button; break; }
    }
    if (!target || target.hidden) return;
    UIView *indicator = self.indicator;
    CGRect rect = CGRectInset(target.frame, 0, 5);
    if (CGRectEqualToRect(indicator.frame, rect)) return;
    void (^move)(void) = ^{ place(indicator, rect); };
    if (animated && self.window && !self.materialHidden && !CGRectIsEmpty(indicator.bounds))
        SGRAnimate(SGRMotionBar, move, nil);
    else [UIView performWithoutAnimation:move];
}

- (void)cancelPreview {
    self.pending = nil;
    [self positionIndicator:YES];
}
@end

// Move on touch-up. Keep the actual selection and accessibility state tied
// to Spotify. A rejected action can never leave the highlight stranded.
static void previewFilter(UIView *header, UIControl *chip) {
    SGRFocusFilters *strip = objc_getAssociatedObject(header, &kFocusFiltersKey);
    if (!strip || strip.hidden) return;
    strip.request++;
    for (SGRFocusFilter *button in strip.choices) {
        if (button.source != chip || button.hidden) continue;
        strip.pending = button;
        [strip positionIndicator:YES];
        if (!strip.pending) return;
        __weak SGRFocusFilters *weakStrip = strip;
        NSUInteger request = strip.request;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 450 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            SGRFocusFilters *live = weakStrip;
            if (live.request == request && live.pending) [live cancelPreview];
        });
        return;
    }
    [strip cancelPreview];
}

static BOOL filterIsInline(UIView *header, UIControl *chip) {
    SGRFocusFilters *strip = objc_getAssociatedObject(header, &kFocusFiltersKey);
    if (!strip || strip.hidden || !strip.userInteractionEnabled) return NO;
    for (SGRFocusFilter *button in strip.choices)
        if (button.source == chip) return !button.hidden;
    return NO;
}

// Fade only the foreground. A partially transparent ancestor breaks the glass backdrop.
static void riseFilters(UIView *header, CGAffineTransform transform, CGFloat alpha) {
    SGRFocusFilters *strip = objc_getAssociatedObject(header, &kFocusFiltersKey);
    if (!strip || strip.hidden) return;
    if (!CGAffineTransformEqualToTransform(strip.transform, transform)) strip.transform = transform;
    if (strip.labels.alpha != alpha) strip.labels.alpha = alpha;
    if (strip.materialHidden == (alpha <= 0.5)) return;
    strip.materialHidden = alpha <= 0.5;
    strip.userInteractionEnabled = !strip.materialHidden;
    strip.accessibilityElementsHidden = strip.materialHidden;
    UIView *pane = objc_getAssociatedObject(strip, &kPillGlassKey);
    [UIView animateWithDuration:kGlassFade animations:^{ SGRShowGlass(pane, !strip.materialHidden); }];
}

static BOOL placeFilters(UIView *header, UIStackView *stack, UILabel *title, CGFloat y, CGFloat width) {
    SGRFocusFilters *strip = objc_getAssociatedObject(header, &kFocusFiltersKey);
    UIControl *active = nil;
    NSArray<UIControl *> *available = focusChips(stack, &active);
    if (available.count < 2 || width < 112) {
        strip.pending = nil;
        strip.hidden = YES;
        return NO;
    }
    if (!strip) {
        strip = [[SGRFocusFilters alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(header, &kFocusFiltersKey, strip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (strip.superview != header) [header addSubview:strip];
    BOOL animate = !strip.hidden && strip.active != nil;
    CGFloat previousWidth = strip.bounds.size.width;
    [strip bindChips:available];
    UIControl *home = [available.firstObject.accessibilityIdentifier isEqual:kDefaultChip] ? available.firstObject : nil;
    BOOL contrast = SGRIncreaseContrast();
    strip.indicator.backgroundColor = SGRReduceTransparency() ? [UIColor colorWithWhite:0.34 alpha:1] :
        [UIColor colorWithWhite:1 alpha:contrast ? 0.25 : 0.16];
    strip.indicator.layer.borderWidth = contrast ? 1 : 1 / MAX(1, header.traitCollection.displayScale);
    strip.indicator.layer.borderColor = [UIColor colorWithWhite:1 alpha:contrast ? 0.65 : 0.20].CGColor;
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleFootnote, UIFontWeightSemibold, UIContentSizeCategoryExtraExtraExtraLarge);
    for (NSUInteger i = 0; i < available.count; i++) {
        UIControl *source = available[i];
        SGRFocusFilter *button = strip.choices[i];
        BOOL selected = source == active;
        NSString *label = source.accessibilityLabel;
        BOOL enabled = SGRSourceEnabled(source);
        if (button.enabled != enabled) button.enabled = enabled;
        if (button.selected != selected) button.selected = selected;
        UIAccessibilityTraits traits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0) |
            (enabled ? 0 : UIAccessibilityTraitNotEnabled);
        if (button.accessibilityTraits != traits) button.accessibilityTraits = traits;
        if (![button.currentTitle isEqualToString:label] || ![button.titleLabel.font isEqual:font]) {
            [button setTitle:label forState:UIControlStateNormal];
            button.titleLabel.font = font;
            button.minimumWidth = MAX(44, ceil([label sizeWithAttributes:@{NSFontAttributeName:font}].width) + 16);
        }
    }

    // Reserve the current filter and a way back to All, then fill in display order.
    // Only whole labels appear here. The sliders menu carries everything else.
    CGFloat pad = 4, remaining = floor(width) - 2 * pad;
    NSMutableIndexSet *visible = [NSMutableIndexSet indexSet];
    for (NSInteger priority = 0; priority < 3; priority++) {
        for (NSUInteger i = 0; i < available.count; i++) {
            SGRFocusFilter *button = strip.choices[i];
            NSInteger rank = button.selected ? 0 : button.source == home ? 1 : 2;
            if (rank != priority) continue;
            CGFloat w = button.minimumWidth;
            if (button.selected && w > remaining) {
                if ((w - 16) * 0.82 > remaining - 8) {
                    strip.hidden = YES; // Show the page title and all categories in the menu.
                    return NO;
                }
                w = remaining;
            }
            if (w > remaining) continue;
            [visible addIndex:i];
            remaining -= w;
        }
    }
    // A seasonal chip can give its slot to Following. Keep the leading
    // buttons fixed instead of redistributing a few points on every swap.
    CGFloat span = MIN(floor(width), floor(width) - remaining + 14 * visible.count);
    CGFloat spare = span - (floor(width) - remaining);
    CGFloat extra = floor(spare / MAX(1, visible.count));
    if (visible.count == 4) {
        // Give the last label up to 16pt of slack before widening the first three.
        extra = MAX(MIN(extra, 2), floor((spare - 16) / 3));
    }
    BOOL rtl = header.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat origin = rtl ? header.bounds.size.width - SGRSideMargin - span : SGRSideMargin;
    [UIView performWithoutAnimation:^{
        place(strip, CGRectMake(origin, round(y - kPillHeight / 2), span, kPillHeight));
        strip.hidden = NO;
        UIView *pane = SGRGlassCapsuleInside(strip, &kPillGlassKey, strip.bounds.size, NO);
        // Reduce Transparency can replace the pane while the header is scrolled out.
        if (strip.materialHidden) SGRShowGlass(pane, NO);
        place(strip.labels, strip.bounds);
        CGFloat x = pad;
        for (NSUInteger i = 0; i < strip.choices.count; i++) {
            SGRFocusFilter *button = strip.choices[i];
            button.hidden = ![visible containsIndex:i];
            if (button.hidden) continue;
            CGFloat w = i == visible.lastIndex ? span - pad - x : button.minimumWidth + extra;
            place(button, CGRectMake(rtl ? span - x - w : x, 0, w, kPillHeight));
            x += w;
        }
    }];
    strip.active = active;
    [strip positionIndicator:animate && fabs(span - previousWidth) < 1];
    riseFilters(header, title.transform, title.alpha);
    return YES;
}

// Both the title and the inline filters occupy the space before the avatar and its controls.
static void placeRow(UIView *header, UIStackView *stack, UIView *face, UILabel *title) {
    CGRect safe = SGRHeaderBounds(header);
    // Keep the original right-hand Home stack on phones without side exclusions.
    BOOL inset = !CGRectEqualToRect(safe, header.bounds);
    BOOL rtl = (inset || (SGRFocus() && SGRHomeLook())) && header.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    UISemanticContentAttribute direction = rtl ? UISemanticContentAttributeForceLeftToRight : UISemanticContentAttributeForceRightToLeft;
    if (stack.semanticContentAttribute != direction) {
        stack.semanticContentAttribute = direction;
        [stack setNeedsLayout];
    }
    CGRect group = CGRectZero;
    if (face) {
        group = facePlace(stack, face);
        // Preserve the stack's own margin when UIKit already included the safe area.
        CGFloat dx = !inset ? 0 : rtl ? MAX(0, CGRectGetMinX(safe) + SGRSideMargin - CGRectGetMinX(group))
                         : MIN(0, CGRectGetMaxX(safe) - SGRSideMargin - CGRectGetMaxX(group));
        CGAffineTransform move = face.transform;
        if (move.tx != dx) { move.tx = dx; face.transform = move; }
        group = CGRectOffset(group, dx, 0);
    }
    if (SGRHomeLook()) group = layoutPill(header, stack, face, group, safe, rtl);
    CGFloat trailing = CGRectIsEmpty(group) ? safe.size.width - SGRSideMargin :
        (rtl ? CGRectGetMaxX(safe) - CGRectGetMaxX(group) : CGRectGetMinX(group) - CGRectGetMinX(safe)) - SGRGrid;
    CGFloat width = MAX(0, trailing - SGRSideMargin);
    CGFloat height = ceil(title.font.lineHeight);
    place(title, CGRectMake(SGRHeaderX(safe, rtl, SGRSideMargin, width), round(CGRectGetMidY(untransformed(stack)) - height / 2), width, height));
    if (SGRFocus() && SGRHomeLook()) {
        title.hidden = placeFilters(header, stack, title, CGRectGetMidY(untransformed(stack)), width);
        return;
    }
    if (SGBelowiOS26() || !SGRHomeLook() || keepTitle()) return;
    UILabel *compact = objc_getAssociatedObject(header, &kCompactTitleKey);
    if (!compact) {
        compact = [UILabel new];
        compact.textAlignment = NSTextAlignmentCenter;
        compact.userInteractionEnabled = NO;
        compact.accessibilityTraits = UIAccessibilityTraitHeader;
        compact.isAccessibilityElement = NO;
        compact.accessibilityElementsHidden = YES;
        compact.alpha = 0;
        [header addSubview:compact];
        objc_setAssociatedObject(header, &kCompactTitleKey, compact, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![compact.text isEqual:title.text]) compact.text = title.text;
    if (![compact.textColor isEqual:title.textColor]) compact.textColor = title.textColor;
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]
        maximumPointSize:title.font.pointSize compatibleWithTraitCollection:header.traitCollection];
    if (![compact.font isEqual:font]) compact.font = font;
    CGFloat compactWidth = MAX(0, safe.size.width - 2 * SGRSideMargin);
    place(compact, CGRectMake(CGRectGetMidX(safe) - compactWidth / 2, title.center.y - height / 2, compactWidth, height));
}

static UIView *faceIn(UIStackView *stack) {
    for (UIView *part in stack.arrangedSubviews) {
        if (SGRIsAvatar(part)) return part;
    }
    return nil;
}

// After a pass of a header layoutHeader has placed (its title marks it), or of its stack: the row follows that header's
// own avatar, wherever its page is in the order of passes. The page's pass runs before its header's, and on a turn or a
// resize the stack lays the avatar out in its own pass after the page's, or the header moves the stack in its pass without
// the stack laying out again, with no pass of the page after either.
static void followStack(UIView *header, UIStackView *stack) {
    if (!stack || ![header isKindOfClass:sg_headerClass]) return;
    UILabel *title = objc_getAssociatedObject(header, &kTitleKey);
    if (title) {
        placeRow(header, stack, faceIn(stack), title);
        UIView *root = homeRoot(header);
        if (SGRHomeLook() && root && objc_getAssociatedObject(root, &kHomeRootKey) == header) {
            UIView *unshown = nil;
            publishFilter(root, stack, SGRFocus() ? nil : feedListIn(shownPage(root, &unshown)));
        }
    }
}

// The page's own pass can run before Spotify has sized its header at all (the header's view 0 by 0, its stack still
// a width to the left and centered on the origin: seen on a 440pt phone, with no pass of the page after, which
// left the pill beside the title). While the header has no size, this comes back a little later, for a few seconds
// at most, until it has one.
static const NSUInteger kHeaderWaits = 30;
static const NSTimeInterval kHeaderWait = 0.1;
static void layoutHeaderOnceSized(UIViewController *page, UIView *header) {
    // findHeader answers YES on the stack alone, so the header can be gone while the stack is not.
    if (!header) return;
    if (!CGRectIsEmpty(header.bounds)) {
        // Sized: a later spell without a size gets its waits again.
        if (objc_getAssociatedObject(header, &kWatchKey)) objc_setAssociatedObject(header, &kWatchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    NSUInteger waits = [objc_getAssociatedObject(header, &kWatchKey) unsignedIntegerValue];
    if (waits >= kHeaderWaits) return;
    objc_setAssociatedObject(header, &kWatchKey, @(waits + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakPage = page;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kHeaderWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *strongPage = weakPage;
        if (strongPage) layoutHeader(strongPage);
    });
}

static void layoutHeader(UIViewController *page) {
    UIView *view = page.viewIfLoaded;
    if (!view) return;
    if (!findHeader(view)) {
        publishFilter(view, nil, nil);
        return;
    }
    sg_pageView = view;
    UIView *header = sg_header;
    if (objc_getAssociatedObject(view, &kHomeRootKey) != header) objc_setAssociatedObject(view, &kHomeRootKey, header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIStackView *stack = sg_stack;
    SGRVanish(sg_scrim);
    syncPodcastChips(stack);
    layoutHeaderOnceSized(page, header);

    UIView *face = faceIn(stack);
    for (UIView *part in stack.arrangedSubviews) {
        if (part != face) SGRVanish(part);
    }
    // A face that stopped being the avatar drops the scroll's transform and fade.
    if (sg_face && sg_face != face) rise(sg_face, CGAffineTransformIdentity, 1);
    sg_face = face;
    // Brought back if an earlier pass took it for a pill (vanish). Its alpha is otherwise the scroll's (followScroll).
    if (!face.userInteractionEnabled && face.accessibilityElementsHidden) {
        face.alpha = 1;
        face.userInteractionEnabled = YES;
        face.accessibilityElementsHidden = NO;
    }
    UILabel *title = SGRLargeTitleIn(header, &kTitleKey);
    NSString *text = tabName(header.window);
    if (SGBelowiOS26()) {
        UIControl *chip = selectedChip(stack, chips(stack), NULL);
        if (![chip.accessibilityIdentifier isEqualToString:kDefaultChip] && chip.accessibilityLabel.length)
            text = chip.accessibilityLabel;
    }
    if (![title.text isEqualToString:text]) {
        title.text = text;
        title.accessibilityLabel = text;
    }
    UIFont *font = SGCategoryCappedFont(UIFontTextStyleLargeTitle, SGRHomeLook() ? UIFontWeightHeavy : UIFontWeightBold, UIContentSizeCategoryLarge);
    if (![title.font isEqual:font]) title.font = font;
    placeRow(header, stack, face, title);
    revealCompactTitle(title);
    reconcileHome(view);

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLog(@"redesign home: header %@, avatar %@ in the stack %@, title %@, scrim %@", NSStringFromCGRect(header.frame),
              face ? NSStringFromCGRect(face.frame) : @"not found", NSStringFromCGRect(stack.frame), NSStringFromCGRect(untransformed(title)),
              sg_scrim ? @"found" : @"not found");
    });
}

%hook UIStackView
- (void)layoutSubviews {
    %orig;
    followStack(self.superview, (UIStackView *)self);
}
%end

// The header's pass as a whole, after whatever its subclass does in layoutSubviews.
static void observeHeaderLayout(Class cls) {
    static char installed;
    if (cls == UIView.class || objc_getAssociatedObject(cls, &installed)) return;
    SEL selector = @selector(layoutSublayersOfLayer:);
    Method method = class_getInstanceMethod(cls, selector);
    IMP original = method_getImplementation(method);
    IMP layout = imp_implementationWithBlock(^(UIView *header, CALayer *layer) {
        ((void (*)(id, SEL, CALayer *))original)(header, selector, layer);
        followStack(header, stackIn(header));
    });
    class_replaceMethod(cls, selector, layout, method_getTypeEncoding(method));
    objc_setAssociatedObject(cls, &installed, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static char kFridayProbeKey;

// The page's cells are read on the next turn of the main queue: the list lays its cells out after its controller's
// pass, in the same pass. One reading for any number of passes before it, of the list the page holds by then.
static void scheduleFridayProbe(UIView *page) {
    if (objc_getAssociatedObject(page, &kFridayProbeKey)) return;
    objc_setAssociatedObject(page, &kFridayProbeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *strongPage = weakPage;
        if (!strongPage) return;
        objc_setAssociatedObject(strongPage, &kFridayProbeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UICollectionView *list = feedListIn(strongPage);
        if (list && strongPage.window) probeFriday(strongPage, list);
    });
}

// The page holding a view of what it shows.
static UIView *feedPageAround(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if (isFeedPage(v)) return v;
    }
    return nil;
}

void SGRHomeContentChanged(UIView *view) {
    UIView *root = sg_pageView;
    UIActivityIndicatorView *loading = objc_getAssociatedObject(root, &kLoadingKey);
    if (loading.superview && sg_feed && [view isDescendantOfView:sg_feed] && !view.hidden && view.alpha > 0 &&
        view.bounds.size.height > 2 && CGRectIntersectsRect([view convertRect:view.bounds toView:sg_feed], sg_feed.bounds))
        endLoading(root);
    if (!SGRHomeLook() || (!isFriday() && !legacyFeed())) return;
    UIView *page = feedPageAround(view);
    if (page) scheduleFridayProbe(page);
}

// The feed can come after the header's last pass (its page loads while the header is laid out, a few seconds on
// a slow account), and the page's view has no pass of its own after. The feed's own controller lays the page's tint out
// in its view, the page view, for the Home the title is in, has its Home choose its page again (reconcileHome), and on a
// Friday has the page read its artwork for the pill's ring once laid out; what its shelves show next comes with their
// own passes (SGRHomeContentChanged).
%hook _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    UIView *root = homeRoot(view);
    if (!view.window || !root) return;
    reconcileHome(root);
    if (SGRHomeLook() && (isFriday() || legacyFeed())) scheduleFridayProbe(view);
}
%end

%group SGRHomeThemeAppearance
%hook _TtC19Home_FunkisPageImpl20FunkisViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (SGRThemeEnabled()) [((UIViewController *)self).viewIfLoaded setNeedsLayout];
}
%end
%end

void SGRInstallHomeThemeAppearance(void) {
    %init(SGRHomeThemeAppearance);
}

%hook _TtC19Home_FunkisPageImpl20FunkisViewController
- (void)viewDidLayoutSubviews {
    %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    layoutHeader((UIViewController *)self);
    SGRHomeProbeEnd(SGRHomeProbeHeader, began);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    [((UIViewController *)self).viewIfLoaded setNeedsLayout];
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    sg_followsPlayer = SGHidden(SGRKeyHomePlayingColour) && SGRHomeLook();
    if (SGRedesignAvailable() && SGRHomeLook() && !keepTitle()) {
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                revealCompactTitle(objc_getAssociatedObject(sg_header, &kTitleKey));
            });
        }];
    }
    if (sg_followsPlayer) {
        [NSNotificationCenter.defaultCenter addObserverForName:SGRPlayingColourDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (sg_tintView) paintTint(sg_tintView, YES);
        }];
    }
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGRHomeTitleFollower *follower = objc_getAssociatedObject(sg_feed, &kFollowerKey);
                follower.observing = sg_feed.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
                if (follower.observing) followScroll(sg_feed);
            });
        }];
    }
    // The filter pill needs the mod's strings on its first layout. Start reading on
    // the first main turn (outside dyld); an earlier caller still gets its own language.
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ SGLanguage(); });
    });
    %init;
    SGRequireClasses(@[
        @"_TtC19Home_FunkisPageImpl20FunkisViewController",
        @"_TtC16Home_EvoPageImpl33EvoLoadableResourceViewController",
        @"_TtC29ListeningActivity_ElementsKit21AdaptiveFaceContainer",
    ]);
    // The switch applies live: a flip to hidden takes Home off a hidden filter at once. Posted on the writing thread, which
    // a main-queue observer would leave waiting on main.
    static BOOL hidingPodcasts;
    hidingPodcasts = SGHidden(SGRKeyHomeHidePodcasts);
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPrefsChanged();
            BOOL hidden = SGHidden(SGRKeyHomeHidePodcasts);
            if (hidden == hidingPodcasts) return;
            hidingPodcasts = hidden;
            syncPodcastChips(sg_stack);
            if (SGRFocus()) [sg_header setNeedsLayout];
        });
    }];
}
