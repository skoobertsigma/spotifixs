// Keep the same music at the same scale in all previews. The full-width crop
// ends as the shortcuts fade under the layout tabs. Nothing here is tappable.
#import "Redesigned/Home/HomeSizing.h"
static const CGFloat kPreviewWidth = 390, kPreviewHeight = 446;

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

static UIImage *layoutPreview(NSInteger layout, NSArray<SGLayoutSample *> *samples) {
    BOOL gallery = layout == SGRLayoutGallery, focus = layout == SGRLayoutFocus;
    BOOL showcase = layout == SGRLayoutShowcase, filters = SGRLayoutWithFilters(layout);
    NSArray<SGLayoutSample *> *records = layoutRecords(samples);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(kPreviewWidth, kPreviewHeight)];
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
            if (y >= kPreviewHeight) break;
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
        layoutFade(g, [UIColor colorWithWhite:0 alpha:0], UIColor.blackColor, 380, kPreviewHeight);
    }];
}
