#import "SGPageStyle.h"
#import "SGPageTheme.h"
#import <CoreText/SFNTLayoutTypes.h>
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import <objc/runtime.h>

static UIFont *sg_spotifyFont;
id<SGPageTheme> SGPageColors;

void SGOfferRestart(NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.redesign.restart.alert.title", @"Restart Spotify")
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.later", @"Later") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.redesign.action.restart_now", @"Restart now") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { SGRestartSpotify(); }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

// The dark appearance's secondary label, fixed rather than dynamic so a view that is not set dark reads it too.
UIColor *SGGrey(void) { return SGPageColors.secondary ?: [UIColor colorWithRed:0xEB / 255.0 green:0xEB / 255.0 blue:0xF5 / 255.0 alpha:0.6]; }

// Spotify's typeface at the sizes of its own lists, asked for by name so the app font of Shared/Fonts follows,
// and the system font before Spotify has registered it. Grown with Dynamic Type through the accessibility
// sizes, with no cap: the rows laid out by hand measure their text from these fonts.
static UIFont *cachedScaledFont(UIFontTextStyle style, CGFloat size, UIFont *__strong *slot,
                                UIContentSizeCategory __strong *cachedCategory, BOOL *cachedCustom) {
    UIContentSizeCategory category = UITraitCollection.currentTraitCollection.preferredContentSizeCategory;
    if (!category || [category isEqualToString:UIContentSizeCategoryUnspecified]) {
        category = UIApplication.sharedApplication.preferredContentSizeCategory;
    }
    static BOOL spotifyMixLoaded = NO;
    UIFont *base = nil;
    if (!spotifyMixLoaded) {
        base = [UIFont fontWithName:@"SpotifyMixUI-Regular" size:size];
        if (base) spotifyMixLoaded = YES;
    }
    BOOL custom = spotifyMixLoaded;
    if (*slot && *cachedCustom == custom &&
        (*cachedCategory == category || [*cachedCategory isEqualToString:category])) {
        return *slot;
    }
    if (!base) {
        base = (custom ? [UIFont fontWithName:@"SpotifyMixUI-Regular" size:size] : nil) ?: [UIFont systemFontOfSize:size];
    }
    UIFont *result = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base];
    *slot = result;
    *cachedCategory = [category copy];
    *cachedCustom = custom;
    return result;
}

UIFont *SGTitleFont(void) {
    static UIFont *cached;
    static UIContentSizeCategory category;
    static BOOL custom;
    return cachedScaledFont(UIFontTextStyleBody, 13, &cached, &category, &custom);
}

UIFont *SGSubtitleFont(void) {
    static UIFont *cached;
    static UIContentSizeCategory category;
    static BOOL custom;
    return cachedScaledFont(UIFontTextStyleFootnote, 11, &cached, &category, &custom);
}

// The title's face a step heavier, at the title's 13pt. Where the app font of Shared/Fonts stands in for Spotify's
// (the title's face is then no longer Spotify's), it is asked for the way Spotify's text components ask, by family
// and weight, which that feature answers with the chosen font's semibold. Spotify's own typeface has a Regular and
// a Bold and nothing between, so there it is the Bold; before Spotify has registered either, the system's semibold.
static UIFont *semiboldTitleBase(CGFloat size) {
    UIFont *regular = [UIFont fontWithName:@"SpotifyMixUI-Regular" size:size];
    if (!regular) return [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    if (![regular.fontName hasPrefix:@"SpotifyMix"]) {
        UIFontDescriptor *asked = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
            UIFontDescriptorFamilyAttribute: @"Spotify Mix UI",
            UIFontDescriptorTraitsAttribute: @{UIFontWeightTrait: @(UIFontWeightSemibold)},
        }];
        UIFont *made = [UIFont fontWithDescriptor:asked size:size];
        // Anything but the title's own family is a fallback face, not the page's.
        if (made && [made.familyName isEqualToString:regular.familyName]) return made;
    }
    return [UIFont fontWithName:@"SpotifyMixUI-Bold" size:size] ?: [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
}

// Made again whenever the title's font is: at another Dynamic Type size, or once Spotify's typeface is there.
UIFont *SGSectionHeaderFont(void) {
    static UIFont *cached, *madeFor;
    UIFont *title = SGTitleFont();
    if (cached && madeFor == title) return cached;
    // Capped: a header is one line, and past 28pt the longest of them is cut short even at its smallest scale.
    cached = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:semiboldTitleBase(14) maximumPointSize:28];
    madeFor = title;
    return cached;
}

// Made again whenever the title's font is, like the section header's.
UIFont *SGStatusFont(void) {
    static UIFont *cached, *madeFor;
    UIFont *title = SGTitleFont();
    if (cached && madeFor == title) return cached;
    cached = [title fontWithSize:round(title.pointSize * 15 / 13)];
    madeFor = title;
    return cached;
}

UIFont *SGCappedFont(UIFont *font, CGFloat largest) {
    return font.pointSize > largest ? [font fontWithSize:largest] : font;
}

UIFont *SGCategoryCappedFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    UIContentSizeCategory current = UIApplication.sharedApplication.preferredContentSizeCategory;
    if (largest && UIContentSizeCategoryCompareToCategory(current, largest) == NSOrderedDescending) current = largest;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:current];
    CGFloat size = [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:traits].pointSize;
    return [UIFont systemFontOfSize:size weight:weight];
}

void SGPositionPinnedPreview(UITableView *table, UIView *header, CGFloat height) {
    UIEdgeInsets insets = table.contentInset;
    if (insets.top != height) {
        BOOL top = table.contentOffset.y <= 0.5 - table.adjustedContentInset.top;
        insets.top = height;
        table.contentInset = insets;
        table.verticalScrollIndicatorInsets = insets;
        if (top) table.contentOffset = CGPointMake(table.contentOffset.x, -table.adjustedContentInset.top);
    }
    header.frame = CGRectMake(0, table.contentOffset.y + table.adjustedContentInset.top - height, table.bounds.size.width, height);
    [table bringSubviewToFront:header];
}

void SGPresentInformation(UIViewController *presenter, NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    SGPresentDark(alert);
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

UIFont *SGMonospacedDigitsFont(UIFont *font) {
    if (!font) return nil;
    NSArray *features = @[@{UIFontFeatureTypeIdentifierKey: @(kNumberSpacingType), UIFontFeatureSelectorIdentifierKey: @(kMonospacedNumbersSelector)}];
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorFeatureSettingsAttribute: features}];
    return [UIFont fontWithDescriptor:descriptor size:font.pointSize];
}

BOOL SGAccessibilityTextSize(void) {
    return UIContentSizeCategoryIsAccessibilityCategory(UIApplication.sharedApplication.preferredContentSizeCategory);
}

static CGFloat textHeight(NSString *text, UIFont *font, CGFloat width) {
    if (!text.length) return 0;
    return ceil([text boundingRectWithSize:CGSizeMake(MAX(1, width), CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: font} context:nil].size.height);
}

// Use the same width test for measurement and placement. Reserve enough space for the changing number
// so dragging a slider never pushes its title onto another line.
static BOOL stackSlider(NSString *title, UIFont *font, CGFloat width) {
    CGFloat valueColumn = MAX(60, ceil(font.pointSize * 4.5));
    return SGAccessibilityTextSize() || [title sizeWithAttributes:@{NSFontAttributeName:font}].width + valueColumn + 8 > width;
}

CGFloat SGSliderTextHeightWithFonts(NSString *title, NSString *subtitle, CGFloat width, UIFont *titleFont, UIFont *detailFont) {
    CGFloat height = ceil(titleFont.lineHeight);
    if (stackSlider(title, titleFont, width)) height += textHeight(title, titleFont, width);
    return height + textHeight(subtitle, detailFont, width);
}

CGFloat SGSliderTextHeight(NSString *title, NSString *subtitle, CGFloat width) {
    return SGSliderTextHeightWithFonts(title, subtitle, width, SGTitleFont(), SGSubtitleFont());
}

CGFloat SGLayOutSliderText(UILabel *title, UILabel *value, UILabel *subtitle, CGFloat x, CGFloat y, CGFloat width) {
    CGFloat line = ceil(title.font.lineHeight);
    BOOL stacked = stackSlider(title.text, title.font, width);
    // Right to left, the value sits at the left end of the line and the title at the right.
    BOOL rtl = title.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    title.numberOfLines = stacked ? 0 : 1;
    value.textAlignment = stacked ? NSTextAlignmentNatural : rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
    if (stacked) {
        CGFloat height = textHeight(title.text, title.font, width);
        title.frame = CGRectMake(x, y, width, height);
        y += height;
        value.frame = CGRectMake(x, y, width, line);
    } else {
        [value sizeToFit];
        CGFloat valueWidth = MIN(width, MAX(value.bounds.size.width, 44));
        CGFloat titleWidth = MAX(1, width - valueWidth - 8);
        value.frame = CGRectMake(rtl ? x : x + width - valueWidth, y, valueWidth, line);
        title.frame = CGRectMake(rtl ? x + width - titleWidth : x, y, titleWidth, line);
    }
    y += line;
    if (subtitle && !subtitle.hidden && subtitle.text.length) {
        subtitle.numberOfLines = 0;
        CGFloat height = textHeight(subtitle.text, subtitle.font, width);
        subtitle.frame = CGRectMake(x, y, width, height);
        y += height;
    }
    return y;
}

UIFont *SGSpotifyListFont(void) { return sg_spotifyFont ?: [UIFont systemFontOfSize:13 weight:UIFontWeightBold]; }

UIImageView *SGSymbolView(NSString *name, CGFloat size, UIImageSymbolWeight weight, CGFloat box) {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
    UIImageView *view = [[UIImageView alloc] initWithImage:image];
    view.tintColor = SGPagePrimary();
    view.contentMode = UIViewContentModeCenter;
    view.frame = CGRectMake(0, 0, box, box);
    return view;
}

// Table layout runs while scrolling. Reuse the last measurement until UIKit invalidates the text metrics or
// the available width changes, including when a live note, the app font or the Dynamic Type size changes.
@interface SGNoteLabel : UILabel
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation SGNoteLabel {
    CGFloat _fitWidth, _fitHeight;
}
- (void)setText:(NSString *)text {
    _fitWidth = 0;
    [super setText:text];
}
- (void)invalidateIntrinsicContentSize {
    _fitWidth = 0;
    [super invalidateIntrinsicContentSize];
}
- (CGFloat)heightForWidth:(CGFloat)width {
    if (_fitWidth != width) {
        _fitHeight = ceil([self sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
        _fitWidth = width;
    }
    return _fitHeight;
}
@end

// A gray note in a wrapper view, for the table header and footer.
UIView *SGNote(NSString *text) {
    UILabel *label = [SGNoteLabel new];
    label.text = text;
    label.font = SGTitleFont();
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    UIView *wrapper = [UIView new];
    [wrapper addSubview:label];
    return wrapper;
}

// Header and footer views keep the height they are given, so size them to their text. Only the
// size is compared: the table moves the footer's origin itself, and reassigning on that would
// loop forever.
void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom) {
    UILabel *label = wrapper.subviews.firstObject;
    UIColor *ink = SGGrey();
    UIFont *font = SGTitleFont();
    if (![label.textColor isEqual:ink]) label.textColor = ink;
    if (![label.font isEqual:font]) label.font = font;
    CGFloat inset = table.layoutMargins.left;
    CGFloat width = MAX(1, table.bounds.size.width - inset - table.layoutMargins.right);
    CGFloat height = [label isKindOfClass:SGNoteLabel.class] ? [(SGNoteLabel *)label heightForWidth:width]
        : ceil([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    CGRect frame = CGRectMake(inset, top, width, height);
    if (!CGRectEqualToRect(label.frame, frame)) label.frame = frame;
    CGSize size = CGSizeMake(table.bounds.size.width, top + height + bottom);
    if (CGSizeEqualToSize(wrapper.bounds.size, size)) return;
    wrapper.frame = (CGRect){wrapper.frame.origin, size};
    if (wrapper == table.tableHeaderView) table.tableHeaderView = wrapper;
    else table.tableFooterView = wrapper;
}

// The bars found in a window, held weakly and hidden or not, so a layout measures them without
// walking the window's view tree (Spotify's is large, and a scroll lays the table out on every frame).
@interface SGBarsMemory : NSObject
@property (nonatomic, weak) UITableView *lastTable;
@property (nonatomic, strong) NSHashTable<UIView *> *bars;
@property (nonatomic) NSUInteger generation;
@end

@implementation SGBarsMemory
@end

static const void *kBarsMemoryKey = &kBarsMemoryKey;

static Class tabBarClass, nowPlayingClass;

// Counts the times a bar was put into a window or taken out of one, anywhere. UIKit calls
// -didMoveToWindow on the main thread, where the layouts that read this run too.
static NSUInteger barGeneration;

// The bar classes tell the count when one of their views changes window, which is the one signal a table has
// that a bar came or went. The classes are the ones the walk below recognizes, and each is given its own
// -didMoveToWindow that counts and then runs the one it had; no other class and no UIView method is touched.
static void hookBarMoves(Class cls) {
    SEL moved = @selector(didMoveToWindow);
    Method method = class_getInstanceMethod(cls, moved);
    IMP original = method_getImplementation(method);
    class_replaceMethod(cls, moved, imp_implementationWithBlock(^(UIView *view) {
        barGeneration++;
        ((void (*)(UIView *, SEL))original)(view, moved);
    }), method_getTypeEncoding(method));
    // Instances may already have moved into a cached window before this hook.
    barGeneration++;
}

static void countBarMoves(void) {
    if (tabBarClass && nowPlayingClass) return;
    if (!tabBarClass) {
        Class tab = objc_lookUpClass("_TtC23NavigationUI_TabBarImpl10TabBarView");
        for (Class ancestor = tab; ancestor; ancestor = class_getSuperclass(ancestor)) {
            if (ancestor != UIView.class) continue;
            tabBarClass = tab;
            hookBarMoves(tab);
            break;
        }
    }
    if (!nowPlayingClass) {
        nowPlayingClass = SGFileprivateViewClass("_TtC22NowPlaying_BarPageImplP33_CCC0D2EEA6D4725EECD8965E8C38C86D20TouchPassthroughView", UIView.class);
        if (nowPlayingClass) hookBarMoves(nowPlayingClass);
    }
}

// All pages in this window share its walk until a bar comes or goes.
static NSArray<UIView *> *barsIn(UIWindow *window, UITableView *table) {
    SGBarsMemory *memory = objc_getAssociatedObject(window, kBarsMemoryKey);
    if (memory.lastTable != table || memory.generation != barGeneration) countBarMoves();
    memory.lastTable = table;
    if (memory && memory.generation == barGeneration) return memory.bars.allObjects;
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    SGForEachView(window, ^(UIView *v) {
        if ((tabBarClass && [v isKindOfClass:tabBarClass]) || (nowPlayingClass && [v isKindOfClass:nowPlayingClass])) [found addObject:v];
    });
    if (!memory) {
        memory = [SGBarsMemory new];
        memory.lastTable = table;
        objc_setAssociatedObject(window, kBarsMemoryKey, memory, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    memory.bars = [NSHashTable weakObjectsHashTable];
    for (UIView *bar in found) [memory.bars addObject:bar];
    memory.generation = barGeneration;
    return found;
}

static CGFloat barsHeight(UITableView *table) {
    UIWindow *window = table.window;
    if (!window) return 0;
    CGFloat top = window.bounds.size.height;
    for (UIView *v in barsIn(window, table)) {
        if (v.hidden || v.alpha == 0 || v.bounds.size.height == 0) continue;
        CGRect frame = SGFrameIn(v, window);
        // A vertical tab bar reserves space on one side, never the entire
        // height of the settings list. UIKit handles its horizontal inset.
        if (frame.size.height >= frame.size.width || !CGRectIntersectsRect(window.bounds, frame)) continue;
        top = MIN(top, CGRectGetMinY(frame));
    }
    return window.bounds.size.height - top;
}

// The now playing bar and the tab bar float over the content, and the safe area does not cover
// them, so the pages inset themselves by however much of the window the bars take.
void SGInsetForBars(UITableView *table) {
    CGFloat bottom = MAX(0, barsHeight(table) - table.safeAreaInsets.bottom);
    if (table.contentInset.bottom == bottom) return;
    UIEdgeInsets inset = table.contentInset;
    inset.bottom = bottom;
    table.contentInset = inset;
    table.verticalScrollIndicatorInsets = inset;
}

// The pages follow the running look's accent color, read here by its key so the page framework depends on no
// layer: the native look's (Native/Appearance) or the redesign's (Redesigned/Kit/SGRAccent.h).
static NSString *const kAccentKey = @"spotifyglass.accent";
static NSString *const kRedesignAccentKey = @"spotifyglass.redesign.accent";

// The redesign's own colour while nothing is stored (SGRDefaultAccent, Spotifix's violet); the native look keeps Spotify's.
static const NSInteger kRedesignDefault = 0x8B5CF6;

static UIColor *lookAccent(void) {
    NSInteger rgb = SGRedesignedUI() ? SGInt(kRedesignAccentKey, kRedesignDefault) : SGInt(kAccentKey, -1);
    if (rgb < 0 || rgb > 0xFFFFFF) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

UIColor *SGGreen(void) { return SGPageColors.accent ?: lookAccent() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1]; }
// Relative sRGB luminance, shared by filled controls and small marks on the dark cards.
static CGFloat luminance(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    [color getRed:&r green:&g blue:&b alpha:&a];
    CGFloat (^linear)(CGFloat) = ^CGFloat(CGFloat c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); };
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
}

UIColor *SGOnAccent(void) {
    CGFloat light = luminance(SGGreen());
    return (light + 0.05) / 0.05 >= 1.05 / (light + 0.05) ? UIColor.blackColor : UIColor.whiteColor;
}

BOOL SGColorReadsOn(UIColor *ink, UIColor *surface, CGFloat minimumContrast) {
    CGFloat a = luminance(ink) + 0.05, b = luminance(surface) + 0.05;
    return MAX(a, b) / MIN(a, b) >= minimumContrast;
}

UIColor *SGAccentMark(void) {
    if (SGPageColors) return SGPageColors.accent;
    CGFloat contrast = (luminance(SGGreen()) + 0.05) / (luminance(SGCardBackground()) + 0.05);
    return contrast >= (UIAccessibilityDarkerSystemColorsEnabled() ? 4.5 : 3) ? SGGreen() : UIColor.whiteColor;
}

// The accent may be darker than the card on a light theme.
UIColor *SGAccentText(void) {
    UIColor *ink = SGGreen();
    if (SGColorReadsOn(ink, SGCardBackground(), 4.5)) return ink;
    return SGPageColors.primary ?: SGBrandAccentText();
}

UIColor *SGQuietText(void) { return SGPageColors.secondary ?: [UIColor colorWithWhite:1 alpha:0.72]; }

// The dark appearance's system red, and its grouped background and the cards on it, whichever look runs.
UIColor *SGRed(void) {
    if (SGPageColors.style == UIUserInterfaceStyleLight) return [UIColor colorWithRed:0.64 green:0.03 blue:0.06 alpha:1];
    return [UIColor colorWithRed:0xFF / 255.0 green:0x45 / 255.0 blue:0x3A / 255.0 alpha:1];
}
UIColor *SGPageBackground(void) { return SGPageColors.canvas ?: UIColor.blackColor; }
UIColor *SGCardBackground(void) { return SGPageColors.card ?: [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:1]; }

// Shared icon geometry keeps search, feature pages and separators on the same text column.
static const CGFloat kTileGap = 12;
const CGFloat SGTileSide = 32;
const CGFloat SGTileRowInset = 16 + SGTileSide + kTileGap;

void SGApplyTile(UIListContentConfiguration *content, NSString *symbol, UIImage *glyph, UIColor *tint) {
    content.image = glyph ? SGTileImageWithGlyph(glyph, tint ?: UIColor.systemGrayColor)
                          : tint ? SGTileImageTinted(symbol, tint) : SGTileImage(symbol);
    if (!content.image) return;
    content.imageProperties.reservedLayoutSize = CGSizeMake(SGTileSide, SGTileSide);
    content.imageProperties.maximumSize = content.imageProperties.reservedLayoutSize;
    content.imageToTextPadding = kTileGap;
}

// Keep white artwork distinct on bright mint, cyan and orange without changing the hue.
static UIImage *drawTile(UIImage *glyph, UIColor *color, UIGraphicsImageRendererFormat *format) {
    if (!glyph || glyph.size.width <= 0 || glyph.size.height <= 0) return nil;
    glyph = [glyph imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGRect box = CGRectMake(0, 0, SGTileSide, SGTileSide);
    UIImage *tile = [[[UIGraphicsImageRenderer alloc] initWithSize:box.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:box cornerRadius:8];
        [color setFill];
        [shape fill];
        CGFloat light = luminance(color);
        if (light > 0.28) {
            [[UIColor colorWithWhite:0 alpha:1 - sqrt(0.28 / light)] setFill];
            [shape fill];
        }
        // Allow a little extra width for paired rings and other wide marks.
        CGSize size = glyph.size;
        CGFloat fit = MIN(23 / size.width, 20 / size.height);
        size = CGSizeMake(round(size.width * fit * format.scale) / format.scale,
                          round(size.height * fit * format.scale) / format.scale);
        CGFloat x = round((SGTileSide - size.width) * format.scale / 2) / format.scale;
        CGFloat y = round((SGTileSide - size.height) * format.scale / 2) / format.scale;
        [glyph drawInRect:(CGRect){CGPointMake(x, y), size}];
    }];
    return [tile imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *cachedTile(NSString *symbol, UIImage *glyph, UIColor *color) {
    if ((!symbol && !glyph) || !color) return nil;
    static NSCache<NSArray *, UIImage *> *tiles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tiles = [NSCache new];
        tiles.countLimit = 64;
    });
    // A system color is drawn in its dark appearance, the one the pages wear, whatever the phone's.
    color = [color resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.defaultFormat;
    CGFloat red, green, blue, alpha;
    NSArray *key = [color getRed:&red green:&green blue:&blue alpha:&alpha]
        ? @[(id)glyph ?: [symbol copy], @(red), @(green), @(blue), @(alpha), @(format.scale)] : nil;
    UIImage *cached = key ? [tiles objectForKey:key] : nil;
    if (cached) return cached;
    if (!glyph) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
        glyph = [UIImage systemImageNamed:symbol withConfiguration:config]
                ?: [UIImage systemImageNamed:@"slider.horizontal.3" withConfiguration:config];
    }
    UIImage *tile = drawTile(glyph, color, format);
    if (tile && key) [tiles setObject:tile forKey:key];
    return tile;
}

UIImage *SGTileImageTinted(NSString *symbol, UIColor *color) {
    return cachedTile(symbol, nil, color);
}

// Custom artwork is supplied by the feature itself.
UIImage *SGTileImageWithGlyph(UIImage *glyph, UIColor *color) {
    return cachedTile(nil, glyph, color);
}

UIImage *SGTileImage(NSString *symbol) {
    return SGTileImageTinted(symbol, [UIColor colorWithRed:0x8E / 255.0 green:0x8E / 255.0 blue:0x93 / 255.0 alpha:1]);
}

UIImageView *SGChevronView(void) {
    UIImageView *chevron = SGSymbolView(@"chevron.right", 13, UIImageSymbolWeightBold, 16);
    // Points the way the page goes: to the left in a right-to-left layout.
    chevron.image = chevron.image.imageFlippedForRightToLeftLayoutDirection;
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled();
    chevron.tintColor = (contrast ? SGPageColors.primary : SGPageColors.secondary)
        ?: [UIColor colorWithWhite:1 alpha:contrast ? 0.75 : 0.48];
    return chevron;
}

CGFloat SGSectionHeaderHeight(void) { return MAX(44, ceil(SGSectionHeaderFont().lineHeight) + 14); }
const CGFloat SGSectionGap = 20;

// A 15pt white title over a 13pt gray subtitle in the selected typeface,
// with an optional symbol in the leading slot.
UIListContentConfiguration *SGPrepareCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title;
    content.secondaryText = subtitle;
    content.textProperties.font = SGStatusFont();
    content.textProperties.numberOfLines = 0;
    content.textProperties.color = color ?: SGPagePrimary();
    content.secondaryTextProperties.font = SGTitleFont();
    content.secondaryTextProperties.numberOfLines = 0;
    content.secondaryTextProperties.color = SGGrey();
    content.textToSecondaryTextVerticalPadding = 3;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(13, 16, 13, 16);
    if (symbolName) {
        content.image = [UIImage systemImageNamed:symbolName withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]];
        content.imageProperties.tintColor = content.textProperties.color;
        content.imageToTextPadding = 13;
    }
    cell.backgroundColor = SGCardBackground();
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return content;
}

void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName) {
    cell.contentConfiguration = SGPrepareCell(cell, title, subtitle, color, symbolName);
}

// The words as their owner wrote them, in sentence case: a heading, not a label in capitals.
UIView *SGSectionHeader(UITableView *table, NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = SGSectionHeaderFont();
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SGQuietText();
    // One line: a long heading at the largest text sizes is set smaller before it is cut short.
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    label.accessibilityTraits = UIAccessibilityTraitStaticText | UIAccessibilityTraitHeader;
    // On the header's foot, 7pt over the card, however tall Dynamic Type makes the line.
    CGFloat height = ceil(label.font.lineHeight);
    label.frame = CGRectMake(16, SGSectionHeaderHeight() - 7 - height, table.bounds.size.width - 32, height);
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionHeaderHeight())];
    [header addSubview:label];
    return header;
}

static const CGFloat kFooterTop = 8, kFooterBottom = 4;

static CGFloat footerTextHeight(UITableView *table, NSString *text) {
    // An inset grouped table narrows its footers by its side margins, and the label wraps at that width.
    CGFloat inset = table.style == UITableViewStyleInsetGrouped ? table.layoutMargins.left + table.layoutMargins.right : 0;
    CGFloat width = MAX(table.bounds.size.width - inset - 32, 100);
    return ceil([text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                   options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: SGTitleFont()}
                                   context:nil].size.height);
}

UIView *SGSectionFooter(UITableView *table, NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGTitleFont();
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    label.frame = CGRectMake(16, kFooterTop, table.bounds.size.width - 32, footerTextHeight(table, text));
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, CGRectGetMaxY(label.frame) + kFooterBottom)];
    [footer addSubview:label];
    return footer;
}

CGFloat SGSectionFooterHeight(UITableView *table, NSString *text) {
    return kFooterTop + footerTextHeight(table, text) + kFooterBottom;
}

UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) {
    return [table dequeueReusableCellWithIdentifier:identifier]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
}

// Spotify's list titles carry its typeface at 13pt.
void SGAdoptFonts(UIView *list, UIView *row) {
    if (sg_spotifyFont) return;
    SGForEachView(list, ^(UIView *v) {
        if (sg_spotifyFont || ![v isKindOfClass:UILabel.class] || SGIsInside(v, row)) return;
        UILabel *label = (UILabel *)v;
        if (label.text.length >= 2 && label.font.pointSize == 13) sg_spotifyFont = label.font;
    });
}

UIViewController *SGTopController(void) {
    UIViewController *top = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden) continue;
            if (!top || window.isKeyWindow) top = window.rootViewController;
        }
    }
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

@interface SGPopoverStyle : NSObject <UIPopoverPresentationControllerDelegate>
@end

@implementation SGPopoverStyle
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller
                                                               traitCollection:(UITraitCollection *)traits {
    return UIModalPresentationNone;
}
@end

void SGPresentPopover(UIViewController *panel, UIView *from) {
    if (!from.window) return;
    static SGPopoverStyle *style;
    if (!style) style = [SGPopoverStyle new];
    panel.modalPresentationStyle = UIModalPresentationPopover;
    UIPopoverPresentationController *popover = panel.popoverPresentationController;
    popover.sourceView = from;
    popover.sourceRect = from.bounds;
    popover.permittedArrowDirections = UIPopoverArrowDirectionUp | UIPopoverArrowDirectionDown;
    popover.delegate = style;
    SGPresentDark(panel);
    __block int tries = 0;
    __block void (^present)(void);
    present = ^{
        UIViewController *top = SGTopController();
        if (!from.window || from.window != top.viewIfLoaded.window) {
            present = nil;
            return;
        }
        if ((top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator) && ++tries < 20) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), present);
            return;
        }
        present = nil;
        [top presentViewController:panel animated:YES completion:nil];
    };
    dispatch_async(dispatch_get_main_queue(), present);
}

// The fork's repo. Its links stay hidden while this is nil.
// None: Spotifix is a private fork, so upstream's issues and releases are not its own.
NSString *const SGRepoURL = nil;

void SGOpenURL(NSString *url) {
    NSURL *target = url ? [NSURL URLWithString:url] : nil;
    if (![target.scheme.lowercaseString isEqual:@"https"] || !target.host.length) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];
    });
}
