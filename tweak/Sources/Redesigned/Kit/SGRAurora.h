#pragma once
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

static inline NSDictionary *SGRAuroraRoles(void) {
    return @{@"canvas":@0x0B171B, @"card":@0x192D2E, @"glass":@0x152726,
             @"primary":@0xF4FCFF, @"secondary":@0xC2D6F4, @"accent":@0x79F1D2};
}

static inline void SGRAuroraGradient(CAGradientLayer *layer, BOOL bar, BOOL selected, BOOL play) {
    // Softly frosted media keys, lit by the green sweep in the photograph.
    NSInteger top = selected ? 0xD7FFF2 : play ? 0x166456 : bar ? 0x203738 : 0x344345;
    NSInteger bottom = selected ? 0x86EEC7 : play ? 0x123D37 : 0x0C191E;
    layer.colors = @[(id)SGColorRGB(top).CGColor, (id)SGColorRGB(bottom).CGColor];
    layer.borderColor = [SGColorRGB(0xB1FFE1) colorWithAlphaComponent:play || selected ? 0.74 : 0.32].CGColor;
    layer.borderWidth = 1;
}

// Two ribbons in the shared cover texture leave the middle of the artwork clear.
static inline void SGRAuroraReflection(CGContextRef ctx) {
    CGFloat colors[] = {0.46, 1, 0.86, 0.24, 0.49, 0.74, 1, 0.08, 0.7, 0.61, 1, 0.18};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGGradientRef light = CGGradientCreateWithColorComponents(rgb, colors, NULL, 3);
    CGContextSaveGState(ctx);
    CGContextMoveToPoint(ctx, 0, 20);
    CGContextAddCurveToPoint(ctx, 43, 53, 78, -8, 160, 10);
    CGContextAddCurveToPoint(ctx, 97, 8, 46, 73, 0, 34);
    CGContextClosePath(ctx);
    CGContextMoveToPoint(ctx, 0, 159);
    CGContextAddCurveToPoint(ctx, 63, 125, 96, 168, 160, 115);
    CGContextAddCurveToPoint(ctx, 120, 171, 51, 141, 0, 159);
    CGContextClosePath(ctx);
    CGContextClip(ctx);
    CGContextDrawLinearGradient(ctx, light, CGPointZero, CGPointMake(160, 0), 0);
    CGContextRestoreGState(ctx);
    CGGradientRelease(light);
    CGColorSpaceRelease(rgb);
}
