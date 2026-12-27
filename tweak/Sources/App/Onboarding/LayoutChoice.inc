// Keep the music, viewport and playback position fixed while comparing layouts.
#import "Redesigned/Home/HomeSizing.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
static const CGFloat kPreviewWidth = 390, kPreviewHeight = 578, kFeedBottom = 452;

static void layoutPanel(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat radius, NSInteger color) {
    [SGColorRGB(color) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, w, h) cornerRadius:radius] fill];
}

static void layoutFade(CGContextRef g, UIColor *top, UIColor *bottom, CGFloat start, CGFloat end) {
    NSArray *colors = @[(id)top.CGColor, (id)bottom.CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(g, gradient, CGPointMake(0, start), CGPointMake(0, end), 0);
    CGGradientRelease(gradient);
}

static void layoutText(NSString *text, CGFloat x, CGFloat y, CGFloat width, CGFloat size,
                       UIFontWeight weight, NSInteger rgb, BOOL centered) {
    if (!text.length) return;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = centered ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawInRect:CGRectMake(x, y, width, ceil(size * 1.45))
      withAttributes:@{NSFontAttributeName:[UIFont systemFontOfSize:size weight:weight],
                       NSForegroundColorAttributeName:SGColorRGB(rgb), NSParagraphStyleAttributeName:style}];
}

static void layoutGlyph(NSString *name, CGFloat x, CGFloat y, CGFloat size, NSInteger color) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    UIImage *icon = [[UIImage systemImageNamed:name withConfiguration:config]
                     imageWithTintColor:SGColorRGB(color) renderingMode:UIImageRenderingModeAlwaysOriginal];
    [icon drawAtPoint:CGPointMake(x - icon.size.width / 2, y - icon.size.height / 2)];
}

// On first open, Home may still be loading. Use a small set of typographic
// playlist sleeves until there is real artwork to compare.
static void layoutPoster(CGContextRef g, NSInteger i, NSString *name) {
    if (i == 2) {
        layoutFade(g, SGColorRGB(0x4122DD), SGColorRGB(0xBCE0D5), 0, 100);
        layoutGlyph(@"heart.fill", 50, 51, 27, 0xFFFFFF);
        return;
    }
    const NSInteger papers[] = {0xEEE9D9, 0xFF583C, 0, 0xAAE3D9, 0xFFD856, 0xE3BDE9, 0x9FBFEB, 0xFFA69B};
    NSInteger paper = papers[i];
    layoutPanel(0, 0, 100, 100, 0, paper);
    CGContextSaveGState(g);
    [SGColorRGB(0x161616) setStroke];
    CGContextSetLineWidth(g, 2.6);
    CGContextTranslateCTM(g, i % 2 ? 72 : 14, 38);
    CGContextRotateCTM(g, i % 2 ? -0.7 : 0.38);
    for (NSInteger j = 0; j < 14; j++) {
        CGFloat radius = 4 + j * 4.4;
        CGContextStrokeEllipseInRect(g, CGRectMake(-radius, -radius * 0.65, 2 * radius, radius * 1.3));
    }
    CGContextRestoreGState(g);
    layoutPanel(0, 69, 100, 31, 0, paper);
    layoutText(name, 4, 74, 92, 15, UIFontWeightHeavy, 0x101010, NO);
}

static void layoutCover(CGContextRef g, SGLayoutSample *sample, NSInteger i,
                        CGFloat x, CGFloat y, CGFloat side, CGFloat radius) {
    CGContextSaveGState(g);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, side, side) cornerRadius:radius] addClip];
    if (sample.image) [sample.image drawInRect:CGRectMake(x, y, side, side)];
    else {
        CGContextTranslateCTM(g, x, y);
        CGContextScaleCTM(g, side / 100, side / 100);
        layoutPoster(g, i, sample.title);
    }
    CGContextRestoreGState(g);
}

static NSArray<SGLayoutSample *> *layoutRecords(NSArray<SGLayoutSample *> *samples) {
    if (samples.count >= 8) return samples;
    NSMutableArray *records = [samples mutableCopy];
    NSArray *names = @[@"Daily Mix 1", @"On Repeat", SGL(@"settings.tabbar.tab.liked_songs", @"Liked Songs"),
                       @"daylist", @"Daily Mix 2", @"Pop Mix", @"Soul Mix", @"Rock Mix"];
    for (NSUInteger i = records.count; i < names.count; i++) {
        SGLayoutSample *sample = [SGLayoutSample new];
        sample.title = names[i];
        sample.detail = SGL(@"settings.pixie.category.playlist", @"Playlist");
        [records addObject:sample];
    }
    return records;
}

static void layoutHeader(BOOL filters) {
    if (filters) {
        layoutPanel(16, 13, 258, 44, 22, 0x333333);
        layoutPanel(20, 17, 46, 36, 18, 0x555555);
        layoutText(SGL(@"settings.nowplayingbar.artists.all", @"All"), 22, 27, 42, 13, UIFontWeightBold, 0xFFFFFF, YES);
        layoutText(SGL(@"settings.tabbar.tab.playlists", @"Playlists"), 70, 27, 94, 13, UIFontWeightSemibold, 0xDDDDDD, YES);
        layoutText(SGL(@"settings.tabbar.tab.podcasts", @"Podcasts"), 166, 27, 96, 13, UIFontWeightSemibold, 0xDDDDDD, YES);
        NSString *greeting = SGRHomeGreeting();
        layoutText(greeting, 16, 68, 318, 31, UIFontWeightBold, 0xFFFFFF, NO);
        layoutGlyph(@"ellipsis", 354, 87, 18, 0xB3B3B3);
    } else {
        layoutText(SGL(@"settings.tabbar.tab.home", @"Home"), 16, 14, 255, 34, UIFontWeightHeavy, 0xFFFFFF, NO);
    }
    layoutPanel(284, 13, 92, 44, 22, 0x333333);
    layoutGlyph(@"slider.horizontal.3", 309, 35, 19, 0xFFFFFF);
    layoutGlyph(@"person.crop.circle.fill", 352, 35, 30, 0xBBBBBB);
}

static void layoutRecord(CGContextRef g, CGFloat x, SGLayoutSample *record) {
    CGContextSaveGState(g);
    CGContextTranslateCTM(g, x, 82);
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 335, 208) cornerRadius:22] addClip];
    layoutPanel(0, 0, 335, 208, 0, record.tone ?: 0x45433B);
    layoutFade(g, [UIColor colorWithWhite:1 alpha:0.12], [UIColor colorWithWhite:0 alpha:0.55], 0, 208);
    NSString *kind = record.kind ?: SGL(@"settings.home.top_picks.title", @"Top picks");
    layoutText(kind.localizedUppercaseString, 18, 65, 125, 11, UIFontWeightBold, 0xDDDDDD, NO);
    layoutText(record.title, 18, 86, 125, 21, UIFontWeightBold, 0xFFFFFF, NO);
    layoutText(record.detail, 18, 117, 125, 14, UIFontWeightMedium, 0xDDDDDD, NO);
    for (NSInteger r = 69; r > 20; r -= 3) {
        layoutPanel(255 - r, 104 - r, 2 * r, 2 * r, r, r % 2 ? 0x252525 : 0x0C0C0C);
    }
    [[UIColor colorWithWhite:1 alpha:0.2] setFill];
    CGContextMoveToPoint(g, 255, 104);
    CGContextAddArc(g, 255, 104, 68, -0.55, -0.24, 0);
    CGContextFillPath(g);
    layoutCover(g, record, 0, 154, 32, 144, 9);
    CGContextRestoreGState(g);
}

// Use the same tab composition as the live bar. A first launch can precede Spotify's first tab labels.
typedef NSArray<NSArray<NSDictionary *> *> SGLayoutTabs;
static SGLayoutTabs *layoutTabs(BOOL filters) {
    NSArray *stock = SGRCurrentNavbarStock(NO);
    BOOL custom = SGEnabled(SGRKeyNavbar);
    if (stock.count) {
        SGRNavbarGroups *groups = SGRReadNavbarGroupsForLayout(NSUserDefaults.standardUserDefaults, stock, filters);
        return SGRVisibleNavbarGroups(groups, stock, custom, NULL);
    }
    NSMutableArray *main = [@[
        @{SGRNavbarID:@"Home", SGRNavbarTitle:SGL(@"settings.tabbar.tab.home", @"Home")},
        @{SGRNavbarID:@"Search", SGRNavbarTitle:SGL(@"settings.tabbar.tab.search", @"Search")},
        @{SGRNavbarID:@"Your Library", SGRNavbarTitle:SGL(@"settings.tabbar.tab.library", @"Your Library")}
    ] mutableCopy];
    NSDictionary *create = @{SGRNavbarID:@"Create", SGRNavbarTitle:SGL(@"settings.tabbar.tab.create", @"Create")};
    if (custom && filters && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone) return @[main, @[create]];
    [main addObject:create];
    return @[main, @[]];
}

// Read saved switches with each prospective layout's defaults. Never change the launch choice.
typedef struct {
    BOOL labels, roundedArt, next, like, device, artist;
} SGLayoutBars;

static SGLayoutBars layoutBars(NSInteger layout) {
    BOOL filters = SGRLayoutWithFilters(layout);
    id like = SGFlagOverride(SGRBarAddFlag);
    NSInteger shape = SGInt(SGRKeyBarArtworkShape, filters ? SGRBarArtworkShapeRoundedSquare : SGRBarArtworkShapeCircle);
    return (SGLayoutBars){
        .labels = !SGFlag(SGRKeyNavbarHideLabels, layout == SGRLayoutGallery),
        .roundedArt = shape == SGRBarArtworkShapeRoundedSquare,
        .next = SGFlag(SGRKeyBarNextButton, !filters),
        .like = like ? [like boolValue] : filters || SGFlag(SGKeyStock, NO),
        .device = !SGEnabled(SGRHideBarConnect),
        .artist = SGInt(SGRKeyBarArtists, SGRBarArtistsAll) != SGRBarArtistsNone,
    };
}

static NSString *layoutBarsDescription(SGLayoutBars bars, SGLayoutTabs *tabs) {
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:
        bars.labels ? SGL(@"settings.tabbar.labels.icons_and_names", @"Icons and names") : SGL(@"settings.tabbar.labels.icons_only", @"Icons only"),
        bars.roundedArt ? SGL(@"settings.nowplayingbar.artwork_shape.rounded_square", @"Rounded square") :
                          SGL(@"settings.nowplayingbar.artwork_shape.circle", @"Circle"), nil];
    if (bars.like) [parts addObject:SGL(@"settings.nowplayingbar.hide_like.title", @"Like button")];
    if (bars.next) [parts addObject:SGL(@"settings.nowplayingbar.next_button.title", @"Next button")];
    if (tabs[1].count) {
        [parts addObject:SGL(@"settings.tabbar.split_row.title", @"Split tabs")];
        for (NSDictionary *entry in tabs[1]) {
            NSString *title = SGRNavbarEntryTitle(entry);
            if (title.length) [parts addObject:title];
        }
    }
    return [parts componentsJoinedByString:@", "];
}

static void layoutTabGroup(NSArray<NSDictionary *> *group, CGFloat x, CGFloat width, BOOL labels) {
    if (!group.count) return;
    CGFloat top = kFeedBottom + 62, height = labels ? 58 : 50, radius = height / 2;
    layoutPanel(x, top, width, height, radius, 0x252529);
    NSDictionary *symbols = SGRNavbarPageSymbols();
    CGFloat item = (width - 10) / group.count;
    for (NSUInteger i = 0; i < group.count; i++) {
        NSDictionary *entry = group[i];
        NSString *route = entry[SGRNavbarURI] ?: SGRNavbarStockPage(entry[SGRNavbarID]);
        BOOL home = [route isEqual:@"spotify:home"];
        CGFloat center = x + 5 + (i + 0.5) * item;
        if (home) layoutPanel(center - item / 2, top + 5, item, height - 10, radius - 5, 0x444449);
        NSString *icon = entry[SGRNavbarIcon];
        if (![icon isKindOfClass:NSString.class] || ![UIImage systemImageNamed:icon])
            icon = home ? @"house.fill" : (route ? symbols[route] : nil) ?: @"circle";
        NSInteger ink = home ? 0xFFFFFF : 0xDBDBDF;
        layoutGlyph(icon, center, top + (labels ? 21 : radius), MIN(18, item * 0.7), ink);
        if (labels) {
            CGFloat labelWidth = MAX(1, item - 2);
            layoutText(SGRNavbarEntryTitle(entry), center - labelWidth / 2, top + 34, labelWidth, 10, UIFontWeightSemibold, ink, YES);
        }
    }
}

static void layoutPlayback(CGContextRef g, SGLayoutSample *record, SGLayoutBars bars, SGLayoutTabs *tabs) {
    CGFloat y = kFeedBottom, mid = y + 27;
    layoutPanel(16, y, 358, 54, 27, 0x505055);
    layoutPanel(17, y + 1, 356, 52, 26, record.tone ?: 0x29292E);
    layoutCover(g, record, 0, 25, y + 9, 36, bars.roundedArt ? 7 : 18);
    CGFloat x = 345;
    if (bars.next) { layoutGlyph(@"forward.fill", x, mid, 17, 0xFFFFFF); x -= 39; }
    layoutGlyph(@"play.fill", x, mid, 19, 0xFFFFFF);
    if (bars.like) { x -= 39; layoutGlyph(@"plus.circle", x, mid, 20, 0xFFFFFF); }
    if (bars.device) { x -= 39; layoutGlyph(@"hifispeaker", x, mid, 17, 0xFFFFFF); }
    BOOL subtitle = bars.artist && record.detail.length;
    layoutText(record.title, 72, mid - (subtitle ? 18 : 9), x - 92, 14, UIFontWeightSemibold, 0xFFFFFF, NO);
    if (subtitle) layoutText(record.detail, 72, mid + 1, x - 92, 12, UIFontWeightRegular, 0xCCCCD1, NO);

    NSUInteger main = tabs[0].count, apart = tabs[1].count;
    if (!main || !apart) layoutTabGroup(tabs[main ? 0 : 1], 16, 358, bars.labels);
    else {
        CGFloat diameter = bars.labels ? 58 : 50;
        CGFloat right = apart == 1 ? diameter : main == 1 ? 348 - diameter : round(348.0 * apart / (main + apart));
        right = MIN(348 - diameter, MAX(diameter, right));
        layoutTabGroup(tabs[0], 16, 348 - right, bars.labels);
        layoutTabGroup(tabs[1], 374 - right, right, bars.labels);
    }
}

static UIImage *layoutPreview(NSInteger layout, NSArray<SGLayoutSample *> *samples, SGLayoutBars bars, SGLayoutTabs *tabs) {
    BOOL gallery = layout == SGRLayoutGallery, focus = layout == SGRLayoutFocus;
    BOOL showcase = layout == SGRLayoutShowcase, filters = SGRLayoutWithFilters(layout);
    NSArray<SGLayoutSample *> *records = layoutRecords(samples);
    // A fixed-size illustration displayed at or below phone width. Four opaque 2× previews cost under 15 MiB.
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.opaque = YES;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    format.scale = MIN(2, format.scale);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kPreviewWidth, kPreviewHeight) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef g = context.CGContext;
        layoutPanel(0, 0, kPreviewWidth, kPreviewHeight, 0, 0);
        UIColor *tint = SGColorRGB(records[0].tone ?: 0x262626);
        layoutFade(g, UIColor.blackColor, tint, 0, 85);
        layoutFade(g, tint, UIColor.blackColor, 85, 260);
        layoutHeader(filters);
        CGFloat side = filters ? SGRHomeCoverWidth(kPreviewWidth, gallery) : 211;
        CGFloat top = filters ? 124 : 82, h = filters ? SGRHomeCoverHeight(kPreviewWidth, gallery) : side + 52;
        if (showcase) {
            layoutRecord(g, 16, records[0]);
            layoutRecord(g, 367, records[1]);
        } else for (NSInteger i = 0; i < (focus ? 3 : 2); i++) {
            SGLayoutSample *record = records[i];
            CGFloat x = 16 + i * (side + 16);
            CGContextSaveGState(g);
            if (focus) {
                layoutPanel(x + 12, top, side - 24, 20, 7, 0x363636);
                layoutPanel(x + 6, top + 4, side - 12, 20, 7, 0x525252);
                layoutCover(g, record, i, x, top + 8, side, 8);
            } else {
                [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, top, side, h) cornerRadius:20] addClip];
                layoutPanel(x, top, side, h, 0, record.tone ?: 0x282828);
                CGFloat mat = gallery ? 0 : 6;
                layoutCover(g, record, i, x + mat, top + mat, side - 2 * mat, gallery ? 0 : 14);
            }
            CGFloat inset = focus ? 0 : 14, labelY = top + side + (gallery ? 11 : focus ? 15 : 4);
            NSString *title = record.title, *detail = record.detail;
            if (gallery && !detail.length) detail = record.kind;
            if (!gallery && record.kind.length) {
                title = record.kind;
                detail = detail.length ? [NSString stringWithFormat:@"%@ – %@", record.title, detail] : record.title;
            }
            layoutText(title, x + inset, labelY, side - 2 * inset, gallery ? 18 : focus ? 14 : 16, UIFontWeightBold, 0xFFFFFF, NO);
            layoutText(detail, x + inset, labelY + (gallery ? 23 : 19), side - 2 * inset, 13, UIFontWeightRegular, 0xBBBBBB, NO);
            CGContextRestoreGState(g);
        }
        NSInteger columns = showcase ? 4 : 2;
        CGFloat w = (358 - (columns - 1) * 8) / columns, tileH = showcase ? 104 : 48;
        CGFloat gridY = (showcase ? 290 : top + h) + 24;
        for (NSInteger i = 0; i < 8; i++) {
            CGFloat x = 16 + (i % columns) * (w + 8), y = gridY + (i / columns) * (tileH + 8);
            if (y >= kFeedBottom) break;
            NSInteger index = (i + 3) % 8;
            SGLayoutSample *record = records[index];
            layoutPanel(x, y, w, tileH, 13, record.tone ?: (index == 2 ? 0x29205D : 0x242424));
            if (showcase) {
                layoutCover(g, record, index, x + 4, y + 4, w - 8, 9);
                layoutText(record.title, x + 5, y + 82, w - 10, 11, UIFontWeightSemibold, 0xFFFFFF, YES);
            } else {
                layoutCover(g, record, index, x + 5, y + 5, 38, 8);
                layoutText(record.title, x + 51, y + 15, w - 60, 13, UIFontWeightSemibold, 0xFFFFFF, NO);
            }
        }
        layoutFade(g, [UIColor colorWithWhite:0 alpha:0], UIColor.blackColor, gallery ? 432 : 396, kFeedBottom);
        layoutPanel(0, kFeedBottom, kPreviewWidth, kPreviewHeight - kFeedBottom, 0, 0);
        layoutPlayback(g, records[0], bars, tabs);
    }];
}
