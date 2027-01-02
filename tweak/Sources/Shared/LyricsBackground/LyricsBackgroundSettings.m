#import "LyricsBackgroundSettings.h"
#import "LyricsBackground.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"

// A dusk sky over a bay. The sharp silhouette and distinct quadrant colors
// keep the clear, monochrome, blurred and sampled gradient modes legible.
UIImage *SGLyricsSampleCover(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.opaque = YES;
        format.scale = 1;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(576, 576) format:format];
        image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *canvas) {
            CGContextRef c = canvas.CGContext;
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGFloat colors[] = {.12,.11,.29,1, .50,.31,.60,1, 1,.53,.35,1, .46,.25,.48,1, .08,.09,.21,1};
            CGFloat stops[] = {0, .28, .53, .64, 1};
            CGGradientRef sky = CGGradientCreateWithColorComponents(space, colors, stops, 5);
            CGContextDrawLinearGradient(c, sky, CGPointZero, CGPointMake(0, 576), 0);
            CGGradientRelease(sky);
            CGColorSpaceRelease(space);
            CGContextSetRGBFillColor(c, 1, .84, .60, 1);
            CGContextFillEllipseInRect(c, CGRectMake(292, 146, 136, 136));
            for (NSInteger i = 0; i < 30; i++) {
                CGFloat width = 86 - i * 2 + 15 * sin(i * 7);
                CGContextSetRGBFillColor(c, 1, .81, .68, .7 - i * .02);
                CGContextFillRect(c, CGRectMake(360 - width / 2 + 9 * cos(i * 4), 307 + i * 6, width, 2));
            }
            CGContextSetRGBFillColor(c, .18, .14, .31, 1);
            CGContextMoveToPoint(c, 0, 168);
            CGContextAddCurveToPoint(c, 180, 226, 160, 275, 324, 304);
            CGContextAddLineToPoint(c, 0, 312);
            CGContextFillPath(c);
            CGContextSetRGBFillColor(c, .08, .08, .19, 1);
            CGContextMoveToPoint(c, 576, 245);
            CGContextAddCurveToPoint(c, 456, 295, 488, 405, 0, 480);
            CGContextAddLineToPoint(c, 0, 576);
            CGContextAddLineToPoint(c, 576, 576);
            CGContextFillPath(c);
        }];
    });
    return image;
}

NSArray<SGModRow *> *SGLyricsBackgroundRows(NSString *prefix) {
    NSArray<NSString *> *modes = @[
        SGL(@"settings.background.mode.cover", @"Clear album cover"),
        SGL(@"settings.background.mode.monochrome", @"Monochrome album cover"),
        SGL(@"settings.background.mode.blur", @"Blurred album cover"),
        SGL(@"settings.background.mode.gradient", @"Album-color gradient"),
        SGL(@"settings.background.mode.solid", @"Solid color")];
    SGModRow *mode = SGChoiceRow(SGL(@"settings.background.mode.title", @"Background"), nil,
        [prefix stringByAppendingString:@".mode"], modes, SGLyricsBackgroundDefault(prefix).mode);
    SGModRow *darkness = SGSliderRow(SGL(@"settings.background.darkness.title", @"Darken background"),
        SGL(@"settings.background.darkness.subtitle", @"Keeps lyrics readable without hiding album details."),
        0, 85, 1, ^double { return SGLyricsBackgroundRead(prefix).darkness * 100; },
        ^(double value) { [NSUserDefaults.standardUserDefaults setDouble:value forKey:[prefix stringByAppendingString:@".darkness"]]; },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value]; });
    SGModRow *blur = SGSliderRow(SGL(@"settings.background.blur.title", @"Blur strength"),
        SGL(@"settings.background.blur.subtitle", @"Only applies to the blurred album cover."),
        0, SGLyricsBackgroundMaxBlur, 1, ^double { return SGLyricsBackgroundRead(prefix).blur; },
        ^(double value) { [NSUserDefaults.standardUserDefaults setDouble:value forKey:[prefix stringByAppendingString:@".blur"]]; },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f", value]; });
    blur.visible = ^BOOL { return SGLyricsBackgroundRead(prefix).mode == SGLyricsBackgroundBlur; };
    blur.searchPrerequisite = mode;
    blur.searchRequirement = modes[SGLyricsBackgroundBlur];
    NSString *colorTitle = SGL(@"settings.background.color.title", @"Background color");
    SGModRow *color = SGStatActionRow(colorTitle,
        SGL(@"settings.background.color.subtitle", @"Only applies to the solid background."),
        ^NSString *{ return [NSString stringWithFormat:@"#%06X", SGLyricsBackgroundRead(prefix).color]; }, ^{
            SGPickColor(colorTitle, SGLyricsBackgroundRead(prefix).color, ^(NSInteger rgb) {
                [NSUserDefaults.standardUserDefaults setInteger:rgb forKey:[prefix stringByAppendingString:@".color"]];
            });
        });
    color.swatch = ^UIColor *{ return SGColorRGB(SGLyricsBackgroundRead(prefix).color); };
    color.visible = ^BOOL { return SGLyricsBackgroundRead(prefix).mode == SGLyricsBackgroundSolid; };
    color.searchPrerequisite = mode;
    color.searchRequirement = modes[SGLyricsBackgroundSolid];
    return @[mode, darkness, blur, color];
}
