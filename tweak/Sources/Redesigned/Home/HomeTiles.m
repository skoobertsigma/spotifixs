// Home shortcuts keep Spotify's button, constraints, artwork and playback indicator. A single translucent
// layer softens the cover tint behind the words. Its base color follows the image as it arrives, using
// the same off-main palette cache as Top picks.
//
// Tree (trees/home 3 more scrolled.txt:36-50, 2026-09-17): InteractableLayoutBackingButton id=Shortcut.Card.Home
// 181x48 clips > UIView 181x48 bg=#FFFFFF@0.10 (the fill), then Encore.StackView > AutoLayoutStackView >
// UIView 173x48 (the row) > UIView {0, 0} 48x48 bg=#000000@0.90 r=4 (the cover's square) > Encore.ImageView >
// UIImageView 48x48 and the PlaceholderView; then the row's 8pt spacer and the title's stack at x 56.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"
#import "HomeArtwork.h"
#import "Redesigned/Navigation/PageZoom.h"
#import "HomeCinema.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "Redesigned/Kit/SGRFocus.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Redesigned/Kit/SGRSurface.h"

// The cover's rounded corners follow the inside of the 14pt tile with a constant 5pt gap.
const CGFloat SGRHomeTileRadius = 14;
static const CGFloat kInset = 5, kCoverRadiusBefore = 4, kTrailing = 10;
static char kSurfaceKey, kImageKey, kShownKey, kTitleKey, kMineKey, kPlayingKey, kOwnershipKey, kPosterKey;

// Tints already worked out, by the image object while it lives, one table per strength (main thread only).
static NSMapTable<UIImage *, UIColor *> *tints(BOOL strong) {
    static NSMapTable *tables[2];
    if (!tables[strong]) tables[strong] = [NSMapTable weakToStrongObjectsMapTable];
    return tables[strong];
}

static UIColor *untinted(void) {
    static UIColor *color;
    if (!color) color = SGRElevated(UIColor.blackColor);
    return color;
}

static BOOL isPosterTile(UIView *tile) {
    return SGRHomeShowcase() && tile.bounds.size.height >= 90 && tile.bounds.size.width >= 60;
}

static UIColor *surfaceColor(UIColor *color, BOOL poster) {
    if (SGRHomeCinema() && SGRHomeShortcutGlass()) return SGRHomeCinemaFill();
    UIColor *card = poster ? nil : SGRBackgroundCard(@"home");
    if (card) return card;
    color = color ?: untinted();
    if (!SGRHomeShortcutGlass()) return SGRFocus() ? [color colorWithAlphaComponent:0.60] : color;
    if (SGRHomeSolidGlass()) return [color colorWithAlphaComponent:1];
    if (SGRGallery()) return [color colorWithAlphaComponent:0.34];
    return [color colorWithAlphaComponent:poster ? 0.64 : (SGRFocus() ? 0.54 : 0.60)];
}

// Only used during this layout pass. Keep the three references on the stack.
typedef struct {
    UIView *fill, *square;
    UIImageView *cover;
} SGRTileParts;

static SGRTileParts partsOf(UIView *tile) {
    UIView *holder = SGRFindByIdentifier(tile, @"Encore.ImageView", &kImageKey);
    SGRTileParts parts = {0};
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) parts.cover = (UIImageView *)sub;
    }
    if (!parts.cover && holder && SGCurrentVisualMode()) {
        static char nestedKey;
        parts.cover = (id)SGFindRemembered(holder, &nestedKey, ^BOOL(UIView *v) {
            return [v isKindOfClass:UIImageView.class] && !((UIImageView *)v).image.isSymbolImage;
        });
    }
    parts.square = holder.superview;
    UIView *first = tile.subviews.firstObject;
    if (object_getClass(first) == UIView.class && CGRectEqualToRect(first.frame, tile.bounds)) parts.fill = first;
    return parts;
}

// The reflection sits in the top few points. The rest is the cover tint with a little shade at the foot.
// The gradient is the surface's own layer, behind the artwork and text.
@interface SGRShortcutSurface : UIView
@property (nonatomic) BOOL poster;
@end

@implementation SGRShortcutSurface
+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerRadius = SGRHomeCinema() ? SGRHomeTileRadius : SGRModeTileRadius(SGRHomeTileRadius);
    self.layer.cornerCurve = kCACornerCurveContinuous;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refreshLight:) name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(refreshLight:) name:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    [self refreshLight:nil];
    return self;
}

- (void)setPoster:(BOOL)poster {
    if (_poster == poster) return;
    _poster = poster;
    [self refreshLight:nil];
}

- (void)refreshLight:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshLight:nil]; });
        return;
    }
    CAGradientLayer *light = (CAGradientLayer *)self.layer;
    light.startPoint = CGPointMake(0.5, 0);
    light.endPoint = CGPointMake(0.5, 1);
    if (SGRHomeSolidGlass() || SGRHomeCinema()) {
        light.colors = nil;
        light.locations = nil;
        light.borderWidth = 0;
    } else if (SGCurrentVisualMode() == SGModeLunaXP && !_poster) {
        light.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.96].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0.32].CGColor,
                         (id)[UIColor colorWithRed:0.714 green:0.816 blue:0.980 alpha:0.52].CGColor];
        light.locations = @[@0, @0.15, @1];
        light.borderWidth = 1;
        light.borderColor = [UIColor colorWithRed:0.412 green:0.588 blue:0.792 alpha:1].CGColor;
    } else if (SGRGallery()) {
        // A quiet edge on the shortcuts leaves the large sleeve as the source of colour.
        light.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.044].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0.012].CGColor];
        light.locations = @[@0, @1];
        light.borderWidth = 1 / MAX(2, self.traitCollection.displayScale ?: UIScreen.mainScreen.scale);
        light.borderColor = [UIColor colorWithWhite:1 alpha:0.055].CGColor;
    } else if (_poster) {
        // Let the tint show at the edge of the cover and deepen under the caption.
        light.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.035].CGColor,
                         (id)UIColor.clearColor.CGColor,
                         (id)[UIColor colorWithWhite:0.03 alpha:0.54].CGColor];
        light.locations = @[@0, @0.56, @1];
        light.borderWidth = 1 / MAX(2, self.traitCollection.displayScale ?: UIScreen.mainScreen.scale);
        light.borderColor = [UIColor colorWithWhite:1 alpha:0.06].CGColor;
    } else {
        light.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.085].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0.030].CGColor,
                         (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:0 alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:0 alpha:0.065].CGColor];
        light.locations = @[@0, @0.045, @0.34, @0.66, @1];
        light.borderWidth = 1 / MAX(2, self.traitCollection.displayScale ?: UIScreen.mainScreen.scale);
        light.borderColor = [UIColor colorWithWhite:1 alpha:0.065].CGColor;
    }
    self.backgroundColor = surfaceColor(self.backgroundColor, _poster);
}
@end

static void refresh(UIView *tile);

// Reused tiles may keep the same image across background and accessibility changes.
static NSHashTable<UIView *> *surfaces(void) {
    static NSHashTable *table;
    if (!table) {
        table = [NSHashTable weakObjectsHashTable];
        for (NSString *name in @[SGPageThemeDidChange, SGAppBackgroundChanged,
                                 UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                                 UIAccessibilityDarkerSystemColorsStatusDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                for (UIView *surface in table.allObjects) {
                    UIView *tile = surface.superview;
                    if (!tile) continue;
                    objc_setAssociatedObject(tile, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    [surface setNeedsLayout];
                    refresh(tile);
                }
            }];
        }
    }
    return table;
}

static UIView *surfaceIn(UIView *tile, UIView *fill) {
    UIView *surface = objc_getAssociatedObject(tile, &kSurfaceKey);
    if (!surface) {
        surface = SGRHomeShortcutGlass() ? [SGRShortcutSurface new] : [UIView new];
        surface.userInteractionEnabled = NO;
        surface.accessibilityElementsHidden = YES;
        [surfaces() addObject:surface];
        if (!SGRHomeShortcutGlass()) surface.backgroundColor = surfaceColor(nil, NO);
        objc_setAssociatedObject(tile, &kSurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.superview != tile) {
        if (fill) [tile insertSubview:surface aboveSubview:fill];
        else [tile insertSubview:surface atIndex:0];
    }
    if (!CGRectEqualToRect(surface.frame, tile.bounds)) surface.frame = tile.bounds;
    if (SGRHomeShortcutGlass()) ((SGRShortcutSurface *)surface).poster = isPosterTile(tile);
    return surface;
}

// The square scaled about its center so it clears the tile's edges by kInset, and everything after it in the
// row moved in by what that took off its trailing side.
static void inset(UIView *square) {
    CGFloat side = square.bounds.size.height;
    if (side <= kInset * 4) return;
    CGFloat scale = (side - kInset * 2) / side;
    CGAffineTransform shrink = CGAffineTransformMakeScale(scale, scale);
    if (!CGAffineTransformEqualToTransform(square.transform, shrink)) square.transform = shrink;
    CALayer *layer = square.layer;
    // The radius is drawn scaled with the square.
    BOOL cinema = SGRHomeCinema();
    if (!SGCurrentVisualMode() || (cinema && layer.cornerRadius < side / 2 - .5)) {
        CGFloat radius = cinema ? SGRCinemaCoverRadius(side * scale) :
            (SGRHomeShortcutGlass() ? SGRHomeTileRadius - kInset : kCoverRadiusBefore);
        if (layer.cornerRadius != radius / scale) layer.cornerRadius = radius / scale;
        if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
    }
    if (!layer.masksToBounds) layer.masksToBounds = YES;

    // Glass shortcuts position their own title. Plain shortcuts keep the Spotify stack and its spacing.
    if (SGRHomeShortcutGlass()) return;
    CGAffineTransform follow = CGAffineTransformMakeTranslation(-square.bounds.size.width * (1 - scale) / 2, 0);
    BOOL after = NO;
    for (UIView *sibling in square.superview.subviews) {
        if (sibling == square) {
            after = YES;
            continue;
        }
        if (after && !CGAffineTransformEqualToTransform(sibling.transform, follow)) sibling.transform = follow;
    }
}

// Measure from the actual artwork edge, including when Spotify lays out the cover on the right.
// Spotify's label stays in the stack for sizing and accessibility.
static void retitle(UIView *tile, UIView *square) {
    CGRect art = [square convertRect:square.bounds toView:tile];
    BOOL right = CGRectGetMidX(art) > CGRectGetMidX(tile.bounds);

    UIView *theirs = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    if (![theirs isKindOfClass:UILabel.class]) return;
    UILabel *mine = objc_getAssociatedObject(tile, &kMineKey);
    if (!mine) {
        mine = [UILabel new];
        mine.numberOfLines = 2;
        mine.lineBreakMode = NSLineBreakByTruncatingTail;
        mine.textColor = SGRPrimary();
        mine.userInteractionEnabled = NO;
        mine.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(tile, &kMineKey, mine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:SGRFocus() ? 13 : 14 weight:UIFontWeightSemibold] maximumPointSize:15];
    if (![mine.font isEqual:font]) mine.font = font;
    NSString *text = ((UILabel *)theirs).text;
    if (text ? ![mine.text isEqualToString:text] : mine.text != nil) mine.text = text;
    if (theirs.alpha != 0) theirs.alpha = 0;
    if (mine.superview != tile) [tile addSubview:mine];

    NSTextAlignment alignment = right ? NSTextAlignmentRight : NSTextAlignmentLeft;
    if (mine.textAlignment != alignment) mine.textAlignment = alignment;
    CGFloat x = right ? kTrailing : CGRectGetMaxX(art) + SGRGrid;
    CGFloat end = right ? CGRectGetMinX(art) - SGRGrid : CGRectGetWidth(tile.bounds) - kTrailing;
    UIView *playing = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.playback", &kPlayingKey);
    if (playing && !playing.hidden) {
        // UIView.center is independent of its transform. A second pass uses the same source geometry
        // without resetting Spotify's view, avoiding two transform writes per tile on each layout.
        CGPoint base = [playing.superview convertPoint:playing.center toView:tile];
        CGFloat width = CGRectGetWidth(playing.bounds);
        if (width > 0 && (right ? base.x < end : base.x > x)) {
            CGFloat target = right ? x + width / 2 : end - width / 2;
            CGAffineTransform moved = CGAffineTransformMakeTranslation(target - base.x, CGRectGetMidY(tile.bounds) - base.y);
            if (!CGAffineTransformEqualToTransform(playing.transform, moved)) playing.transform = moved;
            if (right) x += width + SGRGrid;
            else end -= width + SGRGrid;
        }
    }
    CGRect frame = CGRectMake(x, 0, MAX(0, end - x), tile.bounds.size.height);
    if (!CGRectEqualToRect(mine.frame, frame)) mine.frame = frame;
}

// Encore bakes the artist's circle into the image alpha. Only the loading placeholder needs Spotify's dark square.
static char kBackingKey;
static void setArtworkVisible(UIView *square, BOOL visible) {
    UIColor *backing = square.backgroundColor;
    if (visible) {
        if (!backing) return;
        objc_setAssociatedObject(square, &kBackingKey, backing, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        square.backgroundColor = nil;
    } else {
        UIColor *saved = objc_getAssociatedObject(square, &kBackingKey);
        if (!saved) return;
        if (!backing) square.backgroundColor = saved;
        objc_setAssociatedObject(square, &kBackingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void SGRHomeUnstyleTile(UIView *button) {
    UIView *surface = objc_getAssociatedObject(button, &kSurfaceKey);
    UILabel *mine = objc_getAssociatedObject(button, &kMineKey);
    if (!surface && !mine && !objc_getAssociatedObject(button, &kOwnershipKey)) return;
    if (SGRHomeCinema()) SGRHomeCinemaClear(button);
    UIView *square = partsOf(button).square;
    setArtworkVisible(square, NO);
    SGRModeRemoveReflection(square);
    objc_setAssociatedObject(button, &kOwnershipKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!surface && !mine) return;
    if (objc_getAssociatedObject(button, &kPosterKey)) {
        square.alpha = 1;
        objc_setAssociatedObject(button, &kPosterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [surface removeFromSuperview];
    [mine removeFromSuperview];
    objc_setAssociatedObject(button, &kSurfaceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button, &kMineKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(button, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *theirs = SGRFindByIdentifier(button, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    if (theirs.alpha == 0) theirs.alpha = 1;
    UIView *playing = SGRFindByIdentifier(button, @"Shortcut.Card.Home.Content.playback", &kPlayingKey);
    if (playing && !CGAffineTransformIsIdentity(playing.transform)) playing.transform = CGAffineTransformIdentity;
    for (UIView *sibling in square.superview.subviews) {
        if (!CGAffineTransformIsIdentity(sibling.transform)) sibling.transform = CGAffineTransformIdentity;
    }
}

static void tint(UIView *tile, UIView *surface, UIColor *color, BOOL animated) {
    BOOL poster = isPosterTile(tile);
    color = surfaceColor(color, poster);
    if ([surface.backgroundColor isEqual:color]) return;
    if (!animated || !tile.window || (SGRHomeShortcutGlass() && !poster)) {
        surface.backgroundColor = color;
        return;
    }
    SGRAnimate(SGRMotionFade, ^{ surface.backgroundColor = color; }, nil);
}

// Keep Spotify's animated bars in their own stack. Only their dark backing belongs to
// the cover, so it goes away with the poster and the title never shifts on playback.
@interface SGRShortcutPoster : UIImageView
- (void)placePlaybackInTile:(UIView *)tile;
@end

@implementation SGRShortcutPoster {
    UIView *_backing;
}
- (void)placePlaybackInTile:(UIView *)tile {
    UIView *playing = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.playback", &kPlayingKey);
    if (!playing || !SGShownUnder(playing, tile) || playing.alpha == 0 || CGRectIsEmpty(playing.bounds)) {
        if (_backing && !_backing.hidden) _backing.hidden = YES;
        return;
    }
    if (!_backing) {
        _backing = [UIView new];
        _backing.backgroundColor = [UIColor colorWithWhite:0.055 alpha:1];
        _backing.userInteractionEnabled = NO;
        _backing.accessibilityElementsHidden = YES;
        [self addSubview:_backing];
    }
    if (_backing.hidden) _backing.hidden = NO;
    CGFloat extent = MAX(playing.bounds.size.width, playing.bounds.size.height);
    CGFloat glyph = MIN(14, extent), diameter = glyph + 8;
    BOOL rtl = tile.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat x = rtl ? 4 : self.bounds.size.width - diameter - 4;
    CGRect disc = CGRectMake(x, self.bounds.size.height - diameter - 4, diameter, diameter);
    if (!CGRectEqualToRect(_backing.frame, disc)) _backing.frame = disc;
    if (_backing.layer.cornerRadius != diameter / 2) _backing.layer.cornerRadius = diameter / 2;

    CGPoint target = [self convertPoint:_backing.center toView:tile];
    CGPoint base = [playing.superview convertPoint:playing.center toView:tile];
    CGFloat scale = glyph / extent;
    CGAffineTransform moved = CGAffineTransformMake(scale, 0, 0, scale, target.x - base.x, target.y - base.y);
    if (!CGAffineTransformEqualToTransform(playing.transform, moved)) playing.transform = moved;
}
@end

// The native button keeps its full title for VoiceOver. A narrow column can fit a second
// caption line in the space below a full-width square without shrinking the artwork.
static void poster(UIView *tile, SGRTileParts parts, UIView *surface, UIImage *artwork) {
    CGFloat width = tile.bounds.size.width, height = tile.bounds.size.height;
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1]
        scaledFontForFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]
        maximumPointSize:15 compatibleWithTraitCollection:tile.traitCollection];
    CGFloat inset = 4, line = ceil(font.lineHeight);
    CGFloat side = MIN(width - 2 * inset, height - inset - MAX(22, line + 2 * inset));
    CGFloat spare = height - inset - side - (2 * line + 2 * inset);
    NSInteger lines = spare >= 0 ? 2 : 1;
    // Share any excess height above the artwork and on either side of the text.
    CGRect art = CGRectMake((width - side) / 2, inset + floor(MAX(0, spare) / 3), side, side);
    SGRShortcutPoster *image = objc_getAssociatedObject(tile, &kPosterKey);
    if (!image) {
        image = [SGRShortcutPoster new];
        image.accessibilityIdentifier = SGRPageZoomArtworkID;
        image.userInteractionEnabled = NO;
        image.accessibilityElementsHidden = YES;
        image.contentMode = UIViewContentModeScaleAspectFit;
        image.clipsToBounds = YES;
        image.layer.cornerCurve = kCACornerCurveContinuous;
        image.layer.cornerRadius = SGRHomeShortcutGlass() ? SGRHomeTileRadius - inset : kCoverRadiusBefore;
        objc_setAssociatedObject(tile, &kPosterKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (image.superview != surface) [surface addSubview:image];
    if (image.image != artwork) image.image = artwork;
    if (!CGRectEqualToRect(image.frame, art)) image.frame = art;
    if (SGRHomeCinema()) {
        CGFloat radius = SGRCinemaCoverRadius(art.size.width);
        if (image.layer.cornerRadius != radius) image.layer.cornerRadius = radius;
    } else SGRModeFinishCover(image);
    [image placePlaybackInTile:tile];
    if (parts.square.alpha != 0) parts.square.alpha = 0;
    UILabel *source = (UILabel *)SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    UILabel *label = objc_getAssociatedObject(tile, &kMineKey);
    if (![source isKindOfClass:UILabel.class]) {
        if (label.text) label.text = nil;
        return;
    }
    if (!label) {
        label = [UILabel new];
        label.textColor = SGRPrimary();
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.userInteractionEnabled = NO;
        label.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(tile, &kMineKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (label.superview != tile) [tile addSubview:label];
    if (source.alpha != 0) source.alpha = 0;
    NSString *text = source.text;
    if (text ? ![label.text isEqualToString:text] : label.text != nil) label.text = text;
    if (label.numberOfLines != lines) label.numberOfLines = lines;
    if (label.textAlignment != NSTextAlignmentCenter) label.textAlignment = NSTextAlignmentCenter;
    if (!label.allowsDefaultTighteningForTruncation) label.allowsDefaultTighteningForTruncation = YES;
    if (![label.font isEqual:font]) label.font = font;
    CGFloat y = CGRectGetMaxY(art);
    CGRect caption = CGRectMake(inset, y, width - 2 * inset, height - y - 2);
    if (!CGRectEqualToRect(label.frame, caption)) label.frame = caption;
}

static void refreshParts(UIView *tile, SGRTileParts parts) {
    UIImageView *cover = parts.cover;
    UIView *square = parts.square;
    BOOL tall = isPosterTile(tile);
    BOOL cinema = SGRHomeCinema();
    if (!cover || !square || square == tile) {
        if (cinema) SGRHomeCinemaClear(tile);
        return;
    }
    if (!tall && (square.bounds.size.width < 20 || tile.bounds.size.width <= square.bounds.size.width)) {
        if (cinema) SGRHomeCinemaClear(tile);
        else if (CGRectIsEmpty(square.bounds)) SGRModeFinishCover(square);
        return;
    }
    UIView *surface = surfaceIn(tile, parts.fill);
    UIImage *image = tall ? SGRHomeSquareCover(cover) : cover.image;
    setArtworkVisible(square, image != nil);
    if (tall) {
        poster(tile, parts, surface, image);
    } else {
        inset(square);
        if (!cinema) SGRModeFinishCover(square);
        if (SGRHomeShortcutGlass()) retitle(tile, square);
    }

    BOOL sceneGlass = cinema && SGRHomeShortcutGlass();
    if (sceneGlass) {
        SGRHomeCinemaPanel(tile, surface, SGRHomeTileRadius, nil);
        if (!SGRThemeStyle) {
            surface.backgroundColor = SGRHomeCinemaFill();
            return;
        }
    } else if (cinema) {
        SGRHomeCinemaClear(tile);
    }
    if (SGRThemeStyle) {
        SGRThemePalette *palette = SGRThemeForPage(@"home");
        UIColor *fill = sceneGlass ? SGRHomeCinemaFill() :
            (tall ? palette.card : (SGRBackgroundCard(@"home") ?: palette.card));
        SGRThemeStyle(surface, nil, fill);
        UILabel *title = objc_getAssociatedObject(tile, &kMineKey);
        if (title) SGRThemeStyle(title, palette.primary, nil);
        objc_setAssociatedObject(tile, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!image) {
        objc_setAssociatedObject(tile, &kShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        tint(tile, surface, nil, NO);
        return;
    }
    if (objc_getAssociatedObject(tile, &kShownKey) == image) return;
    objc_setAssociatedObject(tile, &kShownKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak UIView *weakTile = tile;
    SGRHomeTintForCover(image, SGRHomeShortcutGlass(), ^(UIColor *color) {
        UIView *strongTile = weakTile;
        // A tile reused for another cover in the meantime has asked for that one.
        if (!strongTile || objc_getAssociatedObject(strongTile, &kShownKey) != image) return;
        tint(strongTile, surfaceIn(strongTile, partsOf(strongTile).fill), color, YES);
    });
}

static void refresh(UIView *tile) {
    refreshParts(tile, partsOf(tile));
}

void SGRHomeTintForCover(UIImage *image, BOOL strong, void (^completion)(UIColor *color)) {
    SGRHomeProbeEnd(SGRHomeProbeTint, SGRHomeProbeBegin());
    UIColor *known = [tints(strong) objectForKey:image];
    if (known) {
        completion(known);
        return;
    }
    [SGRPalette tintForImage:image surface:untinted() strong:strong completion:^(UIColor *color) {
        if (color) [tints(strong) setObject:color forKey:image];
        completion(color);
    }];
}

void SGRHomeStyleTile(UIView *tile) {
    CFTimeInterval began = SGRHomeProbeBegin();
    SGRTileParts parts = partsOf(tile);
    UIImageView *cover = parts.cover;
    // Clear a reused poster before installing the next image observer.
    if (objc_getAssociatedObject(tile, &kPosterKey) && (!cover || !isPosterTile(tile))) {
        SGRHomeUnstyleTile(tile);
        parts = partsOf(tile);
        cover = parts.cover;
    }
    if (!cover) {
        if (SGRHomeCinema()) SGRHomeCinemaClear(tile);
        SGRHomeProbeEnd(SGRHomeProbeTiles, began);
        return;
    }
    NSObject *ownership = objc_getAssociatedObject(tile, &kOwnershipKey);
    if (!ownership) {
        ownership = [NSObject new];
        objc_setAssociatedObject(tile, &kOwnershipKey, ownership, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak UIView *weakTile = tile;
    // The block is replaced on every pass, so a cover taken into another tile tells the tile it is in now.
    SGRObserveImage(cover, ^(UIImageView *view) {
        UIView *strongTile = weakTile;
        if (strongTile && objc_getAssociatedObject(strongTile, &kOwnershipKey) == ownership
            && [view isDescendantOfView:strongTile]) refresh(strongTile);
    });
    refreshParts(tile, parts);
    SGRHomeProbeEnd(SGRHomeProbeTiles, began);
}
