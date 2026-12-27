#import "SGRModeTransport.h"
#import "SGRModeRail.h"

// A key is drawn once per mode and pixel size. Previous and Next share one
// bitmap. Keep the native button (including its transform) in charge of touch,
// press feedback, the spinner, switching glyphs and accessibility.
static UIBezierPath *transportOutline(SGVisualMode mode, CGRect rect, BOOL primary) {
    CGFloat x = CGRectGetMinX(rect), y = CGRectGetMinY(rect);
    CGFloat right = CGRectGetMaxX(rect), bottom = CGRectGetMaxY(rect);
    CGFloat side = MIN(rect.size.width, rect.size.height);
    const SGRCinemaFinish *film = SGRCinemaFinishFor(mode);
    CGFloat radius = film ? MIN(side / 2, film->keyRadius * side / 48) : side / 2;
    switch (mode) {
        case SGModeNightCity:
        case SGModePixelCity:
        case SGModeTheSignal:
        case SGModeBlackout:
        case SGModeBlueSession:
        case SGModeTotem: {
            // Repeating a corner in quarter turns also keeps the two steps
            // level when the same outline spans the whole strip of controls.
            CGFloat cut = side * (mode == SGModePixelCity ? .19 : mode == SGModeTheSignal ? .25 : .17);
            UIBezierPath *p = [UIBezierPath bezierPath];
            CGPoint corners[] = {{x,y}, {right,y}, {right,bottom}, {x,bottom}};
            CGPoint along[] = {{1,0}, {0,1}, {-1,0}, {0,-1}};
            for (int i = 0; i < 4; ++i) {
                CGPoint c = corners[i], u = along[i], v = along[(i+1)%4];
                CGFloat d = ((mode == SGModeNightCity || mode == SGModeBlueSession) && i%2) ? 0 : cut;
                CGPoint a = CGPointMake(c.x+v.x*d, c.y+v.y*d);
                if (i) [p addLineToPoint:a]; else [p moveToPoint:a];
                if (mode == SGModePixelCity || mode == SGModeBlueSession) {
                    CGFloat h = d/2;
                    [p addLineToPoint:CGPointMake(c.x+v.x*d+u.x*h, c.y+v.y*d+u.y*h)];
                    [p addLineToPoint:CGPointMake(c.x+(v.x+u.x)*h, c.y+(v.y+u.y)*h)];
                    [p addLineToPoint:CGPointMake(c.x+v.x*h+u.x*d, c.y+v.y*h+u.y*d)];
                } else if (mode == SGModeTotem) {
                    // Echo the square recesses of the three-level progress bar.
                    [p addLineToPoint:CGPointMake(c.x+(v.x+u.x)*d, c.y+(v.y+u.y)*d)];
                }
                [p addLineToPoint:CGPointMake(c.x+u.x*d, c.y+u.y*d)];
            }
            [p closePath];
            return p;
        }
        case SGModeWingsOfLight: {
            // The two angled tips repeat the alternating wings on the rail.
            CGFloat shoulder = side * .21, mid = CGRectGetMidY(rect);
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(x+shoulder,y)];
            [p addLineToPoint:CGPointMake(right-shoulder,y)];
            [p addLineToPoint:CGPointMake(right,mid)];
            [p addLineToPoint:CGPointMake(right-shoulder,bottom)];
            [p addLineToPoint:CGPointMake(x+shoulder,bottom)];
            [p addLineToPoint:CGPointMake(x,mid)];
            [p closePath];
            return p;
        }
        case SGModeJellyfishJam: {
            // A broad dome with a soft, flatter foot. Keep the bevel inside
            // the outline even on a one-line playlist button.
            CGFloat cap = side / 2, foot = side * .20;
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(x,y+cap)];
            [p addQuadCurveToPoint:CGPointMake(x+cap,y) controlPoint:CGPointMake(x,y)];
            [p addLineToPoint:CGPointMake(right-cap,y)];
            [p addQuadCurveToPoint:CGPointMake(right,y+cap) controlPoint:CGPointMake(right,y)];
            [p addLineToPoint:CGPointMake(right,bottom-foot)];
            [p addQuadCurveToPoint:CGPointMake(right-foot,bottom) controlPoint:CGPointMake(right,bottom)];
            [p addLineToPoint:CGPointMake(x+foot,bottom)];
            [p addQuadCurveToPoint:CGPointMake(x,bottom-foot) controlPoint:CGPointMake(x,bottom)];
            [p closePath];
            return p;
        }
        case SGModeLastFloor:
        case SGModeSixthStation: {
            UIBezierPath *p = [UIBezierPath bezierPath];
            CGFloat r = side * .075, m = CGRectGetMidY(rect);
            // Include both half-round cuts in the contour so the stroke as
            // well as the fill stays inside the row's bounds.
            [p moveToPoint:CGPointMake(x+radius,y)];
            [p addLineToPoint:CGPointMake(right-radius,y)];
            [p addQuadCurveToPoint:CGPointMake(right,y+radius) controlPoint:CGPointMake(right,y)];
            [p addLineToPoint:CGPointMake(right,m-r)];
            [p addArcWithCenter:CGPointMake(right,m) radius:r startAngle:-M_PI_2 endAngle:-3*M_PI_2 clockwise:NO];
            [p addLineToPoint:CGPointMake(right,bottom-radius)];
            [p addQuadCurveToPoint:CGPointMake(right-radius,bottom) controlPoint:CGPointMake(right,bottom)];
            [p addLineToPoint:CGPointMake(x+radius,bottom)];
            [p addQuadCurveToPoint:CGPointMake(x,bottom-radius) controlPoint:CGPointMake(x,bottom)];
            [p addLineToPoint:CGPointMake(x,m+r)];
            [p addArcWithCenter:CGPointMake(x,m) radius:r startAngle:M_PI_2 endAngle:-M_PI_2 clockwise:NO];
            [p addLineToPoint:CGPointMake(x,y+radius)];
            [p addQuadCurveToPoint:CGPointMake(x+radius,y) controlPoint:CGPointMake(x,y)];
            [p closePath];
            return p;
        }
        case SGModeOctoberFlight:
            if (primary) break;
            return [UIBezierPath bezierPathWithRoundedRect:rect
                byRoundingCorners:UIRectCornerTopRight | UIRectCornerBottomLeft
                cornerRadii:CGSizeMake(radius, radius)];
        case SGModePeriapsis:
            // The central dial stays round, with two instrument housings beside it.
            if (!primary) radius = side * .40;
            break;
        case SGModeAurora:
        case SGModeLastRide:
        case SGModeWildfire:
            return [UIBezierPath bezierPathWithRoundedRect:rect
                byRoundingCorners:UIRectCornerTopLeft | UIRectCornerBottomRight
                cornerRadii:CGSizeMake(radius, radius)];
        case SGModeLunaXP: radius = side * .19; break;
        case SGModeDigitalRain: radius = 1; break;
        case SGModeTokyoStereo: radius = side * (primary ? .5 : .095); break;
        case SGModeSundown: radius = side * (primary ? .31 : .2); break;
        case SGModeAeroDay: if (!primary) radius = side * .34; break;
        case SGModeAeroNight: if (!primary) radius = side * .23; break;
        default: break;
    }
    return [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
}

// Bake the existing plate's stops into the silhouette instead of asking Core
// Animation to composite a shaped mask on every video or shader frame.
static void drawPlate(CGContextRef ctx, CAGradientLayer *plate, CGFloat side) {
    NSArray *colors = plate.colors;
    NSArray<NSNumber *> *locations = plate.locations;
    CGFloat stops[16];
    BOOL spaced = locations.count == colors.count && colors.count <= sizeof(stops)/sizeof(*stops);
    if (spaced) for (NSUInteger i = 0; i < colors.count; ++i) stops[i] = locations[i].doubleValue;
    CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, spaced ? stops : NULL);
    if (!gradient) return;
    CGPoint a = CGPointMake(side * plate.startPoint.x, side * plate.startPoint.y);
    CGPoint b = CGPointMake(side * plate.endPoint.x, side * plate.endPoint.y);
    CGGradientDrawingOptions extend = kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation;
    if ([plate.type isEqual:kCAGradientLayerRadial])
        CGContextDrawRadialGradient(ctx, gradient, a, 0, a, side/2, extend);
    else CGContextDrawLinearGradient(ctx, gradient, a, b, extend);
    CGGradientRelease(gradient);
}

static void drawRim(CGContextRef ctx, SGVisualMode mode, BOOL play, CGFloat side) {
    UIColor *ink = play ? SGRModePlayInk(mode) : SGRModeRailInk(mode);
    CGFloat middle = side/2, edge = MAX(2, side * .069);
    CGContextSetLineWidth(ctx, MAX(.7, side/54));
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetStrokeColorWithColor(ctx, [ink colorWithAlphaComponent:.62].CGColor);
    if (mode == SGModePeriapsis) {
        CGContextTranslateCTM(ctx, middle, middle);
        for (int i = 0; i < 36; ++i) {
            CGContextMoveToPoint(ctx, 0, 1.8-middle);
            CGContextAddLineToPoint(ctx, 0, (i%3 ? side * .067 : side * .105)-middle);
            CGContextRotateCTM(ctx, M_PI/18);
        }
        CGContextStrokePath(ctx);
    } else if (mode == SGModeDigitalRain || mode == SGModeTimeSignal || mode == SGModeBlackout) {
        CGContextSetLineCap(ctx, kCGLineCapSquare);
        CGContextSetLineWidth(ctx, MAX(1, side/35));
        for (int i = 0; i < 4; ++i) {
            CGFloat x = i&1 ? side-edge : edge, y = i&2 ? side-edge : edge;
            CGContextMoveToPoint(ctx, x, y + (i&2 ? -1 : 1)*edge*2);
            CGContextAddLineToPoint(ctx, x, y);
            CGContextAddLineToPoint(ctx, x + (i&1 ? -1 : 1)*edge*2, y);
        }
        CGContextStrokePath(ctx);
    } else if (mode == SGModeAeroDay || mode == SGModeAeroNight || mode == SGModeBubbles ||
               mode == SGModeOctoberFlight || mode == SGModeJellyfishJam) {
        BOOL lower = mode == SGModeAeroNight;
        CGContextSetLineWidth(ctx, side * .032);
        CGFloat begin = lower ? M_PI*.22 : M_PI*1.22;
        CGContextAddArc(ctx, middle, middle, middle-edge, begin, begin+M_PI*.56, NO);
        CGContextStrokePath(ctx);
        if (mode == SGModeBubbles || mode == SGModeJellyfishJam) {
            CGContextSetLineWidth(ctx, .8);
            CGContextStrokeEllipseInRect(ctx, CGRectMake(edge, edge, side-2*edge, side-2*edge));
        }
    } else if (mode == SGModeTokyoStereo) {
        if (!play) {
            CGContextSetFillColorWithColor(ctx, SGColorRGB(0xFF923F).CGColor);
            CGContextFillRect(ctx, CGRectMake(.35*side, side-edge-1, .30*side, 1.5));
        }
    } else if (mode == SGModePixelCity || mode == SGModeLunaXP || mode == SGModeBlueSession) {
        CGContextMoveToPoint(ctx, side*.26, edge);
        CGContextAddLineToPoint(ctx, side*.74, edge);
        CGContextStrokePath(ctx);
    } else {
        UIBezierPath *inset = transportOutline(mode, CGRectMake(edge, edge, side-2*edge, side-2*edge), play);
        inset.lineWidth = mode == SGModeSundown ? 1 : .75;
        [[ink colorWithAlphaComponent:mode == SGModeSundown ? .76 : .39] setStroke];
        [inset stroke];
    }
}

static UIImage *keyFace(SGVisualMode mode, BOOL play, CGFloat side, CGFloat scale) {
    static NSCache<NSString *, UIImage *> *faces;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        faces = [NSCache new];
        faces.totalCostLimit = 4 * 1024 * 1024;
        faces.countLimit = 48;
    });
    NSString *key = [NSString stringWithFormat:@"%ld/%d/%.3f/%.2f", (long)mode, play, side, scale];
    UIImage *image = [faces objectForKey:key];
    if (image) return image;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side,side) format:format];
    image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *drawing) {
        CGContextRef ctx = drawing.CGContext;
        CAGradientLayer *plate = SGRModePlateFor(mode, play ? SGRModePlay : SGRModeSkip);
        CGFloat lip = MAX(.5, plate.borderWidth);
        CGRect rect = CGRectInset(CGRectMake(0,0,side,side), lip/2, lip/2);
        UIBezierPath *edge = transportOutline(mode, rect, play);
        CGContextSaveGState(ctx);
        CGContextClipToRect(ctx, rect);
        [edge addClip];
        drawPlate(ctx, plate, side);
        drawRim(ctx, mode, play, side);
        CGContextRestoreGState(ctx);
        if (plate.borderColor) {
            CGContextSetStrokeColorWithColor(ctx, plate.borderColor);
            edge.lineWidth = lip;
            [edge stroke];
        }
    }];
    [faces setObject:image forKey:key cost:CGImageGetBytesPerRow(image.CGImage) * CGImageGetHeight(image.CGImage)];
    return image;
}

@interface SGRModeFace : CALayer
@property(nonatomic) SGVisualMode mode;
@property(nonatomic) BOOL primary;
@end
@implementation SGRModeFace
@end

CGFloat SGRModePlaceKey(UIView *host, SGVisualMode mode, BOOL play, CGFloat diameter, CGFloat verticalOffset) {
    static char faceKey;
    static __weak SGRModeFace *lastSkip;
    if (!host) return 0;
    SGRModeFace *face = objc_getAssociatedObject(host, &faceKey);
    CGRect bounds = host.bounds;
    CGFloat side = MIN(diameter, MIN(bounds.size.width, bounds.size.height));
    if (!mode || !isfinite(side) || side < 12) {
        if (face) {
            [face removeFromSuperlayer];
            objc_setAssociatedObject(host, &faceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return 0;
    }
    CGFloat scale = host.traitCollection.displayScale ?: 2;
    CGFloat drop = copysign(MIN(fabs(verticalOffset), (bounds.size.height-side)/2), verticalOffset);
    CGRect rect = CGRectMake(CGRectGetMidX(bounds)-side/2, CGRectGetMidY(bounds)-side/2+drop, side, side);
    BOOL redraw = !face || face.mode != mode || face.primary != play || face.contentsScale != scale ||
                  face.bounds.size.width != side;
    if (!redraw && CGRectEqualToRect(face.frame, rect) && face.superlayer == host.layer) return drop;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!face) {
        face = [SGRModeFace layer];
        objc_setAssociatedObject(host, &faceKey, face, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (redraw) {
        // NSCache may evict even the newest entry. The other skip key still
        // owns its bitmap, so share that layer's contents when the sizes match.
        // A weak reference keeps neither the previous screen nor its image alive.
        SGRModeFace *peer = play ? nil : lastSkip;
        id bitmap = peer && peer != face && !peer.primary && peer.mode == mode &&
                    peer.contentsScale == scale && peer.bounds.size.width == side ? peer.contents : nil;
        face.mode = mode;
        face.primary = play;
        face.contentsScale = scale;
        face.contents = bitmap ?: (__bridge id)keyFace(mode, play, side, scale).CGImage;
        if (!play) lastSkip = face;
    }
    face.frame = rect;
    if (face.superlayer != host.layer) [host.layer insertSublayer:face atIndex:0];
    [CATransaction commit];
    return drop;
}

@interface SGRModeStrip : CAShapeLayer
@property(nonatomic) SGVisualMode mode;
@property(nonatomic) BOOL contrast, page;
@property(nonatomic) CGRect left, centerKey, right;
@end
@implementation SGRModeStrip
@end

static CGRect visibleKey(UIView *host, UIView *view) {
    if (!view || CGRectIsEmpty(view.bounds)) return CGRectNull;
    for (UIView *v = view; v != host; v = v.superview)
        if (!v || v.hidden || v.alpha < .01) return CGRectNull;
    return [view convertRect:view.bounds toView:host];
}

static UIColor *stripInk(SGVisualMode mode, BOOL page) {
    if (page && mode == SGModeAeroDay) return SGColorRGB(0x0C5988);
    if (page && mode == SGModeLunaXP) return SGColorRGB(0x164B9C);
    return SGRModeRailInk(mode);
}

// The gaps carry the same markings as the elapsed-time rail. They shrink to
// nothing on compact rows. Key positions always come from the live buttons,
// including Spotify's transformed slots and the mirrored Beside layout.
static void bridge(SGRModeStrip *strip, SGVisualMode mode, CGFloat from, CGFloat to, UIColor *ink) {
    CGFloat width = MIN(54, to-from-(strip.page ? 6 : 10));
    if (width < 8) return;
    CGFloat height = SGRModeRailHeight(mode);
    CAShapeLayer *line = SGRModeRailMask(mode, CGSizeMake(width, height));
    line.position = CGPointMake((from+to)/2, CGRectGetMidY(strip.bounds));
    if (line.strokeColor) line.strokeColor = ink.CGColor;
    else line.fillColor = ink.CGColor;
    line.opacity = strip.contrast ? .82 : .54;
    line.transform = CATransform3DMakeScale(1, .73, 1);
    [strip addSublayer:line];
}

// A thin surround stays behind each original glass key. The actual glyph
// (including Shuffle state and the download ring) owns the entire interior.
static void pageKeyEdge(SGRModeStrip *strip, CGRect key, UIColor *ink) {
    if (CGRectIsNull(key)) return;
    CGRect here = CGRectOffset(key, -strip.frame.origin.x, -strip.frame.origin.y);
    CGRect rect = CGRectIntersection(CGRectInset(here, -1.5, -1.5), CGRectInset(strip.bounds, .5, .5));
    if (CGRectIsEmpty(rect)) return;
    CAShapeLayer *rim = [CAShapeLayer layer];
    rim.frame = strip.bounds;
    rim.path = transportOutline(strip.mode, rect, NO).CGPath;
    rim.fillColor = [ink colorWithAlphaComponent:.07].CGColor;
    rim.strokeColor = [ink colorWithAlphaComponent:strip.contrast ? .76 : .38].CGColor;
    rim.lineWidth = strip.contrast ? 1.5 : .75;
    [strip addSublayer:rim];
}

void SGRModeConnectKeys(UIView *host, SGVisualMode mode, UIView *previous, UIView *play, UIView *next, BOOL onPage) {
    if (!host) return;
    static char stripKey;
    SGRModeStrip *strip = objc_getAssociatedObject(host, &stripKey);
    CGRect center = mode ? visibleKey(host, play) : CGRectNull;
    CGRect left = mode ? visibleKey(host, previous) : CGRectNull;
    CGRect right = mode ? visibleKey(host, next) : CGRectNull;
    if ((!CGRectIsNull(left) && CGRectGetMidX(left) > CGRectGetMidX(center)) ||
        (!CGRectIsNull(right) && CGRectGetMidX(right) < CGRectGetMidX(center))) {
        CGRect temp = left;
        left = right;
        right = temp;
    }
    CGRect span = CGRectUnion(CGRectUnion(left, right), center);
    // Never bridge wrapped or transitional button rows.
    CGFloat mid = CGRectGetMidY(center);
    if (CGRectIsNull(center) || (CGRectIsNull(left) && CGRectIsNull(right)) ||
        center.size.height < 12 || CGRectGetHeight(host.bounds) < 12 ||
        (!CGRectIsNull(left) && fabs(CGRectGetMidY(left)-mid) > 8) ||
        (!CGRectIsNull(right) && fabs(CGRectGetMidY(right)-mid) > 8) ||
        !CGRectIntersectsRect(span, host.bounds)) {
        if (strip) {
            [strip removeFromSuperlayer];
            objc_setAssociatedObject(host, &stripKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    CGFloat side = MIN(onPage ? 46 : 48, center.size.height * (onPage ? 1 : .76));
    CGFloat height = MIN(host.bounds.size.height, side + (onPage ? 7 : 4));
    CGFloat pad = MIN(6, MAX(0, (host.bounds.size.width-span.size.width)/2));
    CGRect frame = CGRectMake(CGRectGetMinX(span)-pad, mid-height/2, span.size.width+2*pad, height);
    frame = CGRectIntersection(frame, host.bounds);
    if (CGRectGetWidth(frame) < 12 || CGRectGetHeight(frame) < 12) {
        [strip removeFromSuperlayer];
        return;
    }
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled();
    if (strip && strip.mode == mode && strip.page == onPage && contrast == strip.contrast &&
        CGRectEqualToRect(strip.frame, frame) && CGRectEqualToRect(strip.left, left) &&
        CGRectEqualToRect(strip.centerKey, center) && CGRectEqualToRect(strip.right, right) &&
        strip.superlayer == host.layer) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!strip) {
        strip = [SGRModeStrip layer];
        objc_setAssociatedObject(host, &stripKey, strip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    strip.mode = mode;
    strip.page = onPage;
    strip.contrast = contrast;
    strip.left = left;
    strip.centerKey = center;
    strip.right = right;
    strip.frame = frame;
    strip.sublayers = nil;
    strip.lineWidth = contrast ? 1.5 : .8;
    UIColor *ink = stripInk(mode, onPage);
    BOOL light = onPage && (mode == SGModeAeroDay || mode == SGModeLunaXP);
    const SGCinemaStyle *film = SGModeCinema(mode);
    UIColor *base = light ? UIColor.whiteColor : film && film->glass ? SGColorRGB(film->glass) : UIColor.blackColor;
    strip.fillColor = [base colorWithAlphaComponent:contrast ? .68 : light ? .33 : .26].CGColor;
    strip.strokeColor = [ink colorWithAlphaComponent:contrast ? .64 : .33].CGColor;
    UIBezierPath *edge = transportOutline(mode, CGRectInset(strip.bounds, 1, 1), NO);
    strip.path = edge.CGPath;
    if (onPage) {
        pageKeyEdge(strip, left, ink);
        pageKeyEdge(strip, right, ink);
    }
    if (!CGRectIsNull(left)) bridge(strip, mode, CGRectGetMaxX(left)-frame.origin.x, CGRectGetMinX(center)-frame.origin.x, ink);
    if (!CGRectIsNull(right)) bridge(strip, mode, CGRectGetMaxX(center)-frame.origin.x, CGRectGetMinX(right)-frame.origin.x, ink);
    if (strip.superlayer != host.layer) [host.layer insertSublayer:strip atIndex:0];
    [CATransaction commit];
}

// The separator is already positioned at the text edge. A small repeat of
// the rail stays on the line, clear of both native labels and badges.
void SGRModeMarkSeparator(CALayer *line, SGVisualMode mode, BOOL rtl) {
    CGFloat height = SGRModeRailHeight(mode);
    if (!height || line.bounds.size.width < 32) {
        [line.sublayers.firstObject removeFromSuperlayer];
        return;
    }
    CAShapeLayer *mark = (id)line.sublayers.firstObject;
    if (!mark) {
        mark = SGRModeRailMask(mode, CGSizeMake(25, height));
        UIColor *ink = stripInk(mode, YES);
        if (mark.strokeColor) mark.strokeColor = ink.CGColor;
        else mark.fillColor = ink.CGColor;
        mark.opacity = .44;
        [line addSublayer:mark];
    }
    mark.transform = CATransform3DMakeScale(rtl ? -1 : 1, 4/height, 1);
    mark.position = CGPointMake(rtl ? line.bounds.size.width - 12.5 : 12.5, -1.5);
}

// Attach to the cell so a replaced or reparented row can give up its paint
// even after the old row has disappeared from Spotify's hierarchy.
void SGRModeMarkPlaying(UIView *cell, UIView *row, SGVisualMode mode, BOOL playing) {
    static char playingKey;
    SGRModeStrip *band = objc_getAssociatedObject(cell, &playingKey);
    if (!playing || !mode || CGRectGetWidth(row.bounds) < 64 || CGRectGetHeight(row.bounds) < 28) {
        if (band) {
            [band removeFromSuperlayer];
            objc_setAssociatedObject(cell, &playingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    CGRect frame = CGRectInset(row.bounds, 5, 2);
    BOOL contrast = UIAccessibilityDarkerSystemColorsEnabled();
    if (band && band.mode == mode && band.contrast == contrast &&
        band.superlayer == row.layer && CGRectEqualToRect(frame, band.frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!band) {
        band = [SGRModeStrip layer];
        objc_setAssociatedObject(cell, &playingKey, band, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    band.frame = frame;
    band.mode = mode;
    band.contrast = contrast;
    UIColor *ink = stripInk(mode, YES);
    band.fillColor = [ink colorWithAlphaComponent:contrast ? .05 : .10].CGColor;
    band.strokeColor = [ink colorWithAlphaComponent:contrast ? .86 : .42].CGColor;
    band.lineWidth = contrast ? 1.5 : .8;
    UIBezierPath *edge = transportOutline(mode, CGRectInset(band.bounds, 1, 1), NO);
    band.path = edge.CGPath;
    if (band.superlayer != row.layer) [row.layer insertSublayer:band atIndex:0];
    [CATransaction commit];
}
