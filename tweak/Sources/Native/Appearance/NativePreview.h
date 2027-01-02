#pragma once

#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Native/Appearance/Appearance.h"

// A passive surface for the native settings gallery. The gallery owns the
// gestures and announces the proposed choice. Nothing here starts playback.
static inline UIView *SGNativePreview(CGSize size) {
    UIView *page = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    page.userInteractionEnabled = NO;
    page.accessibilityElementsHidden = YES;
    page.clipsToBounds = YES;
    page.backgroundColor = SGFlag(SGKeyAmoled, NO) ? UIColor.blackColor : SGColorRGB(0x121212);
    return page;
}

static inline UILabel *SGNativePreviewText(UIView *page, NSString *text, CGRect frame, CGFloat size, UIFontWeight weight) {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = UIColor.whiteColor;
    label.text = text;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .72;
    [page addSubview:label];
    return label;
}

static inline void SGNativePreviewIcon(UIView *page, NSString *name, CGPoint center, CGFloat size, UIColor *tint) {
    UIImage *icon = [UIImage systemImageNamed:name withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]];
    UIImageView *image = [[UIImageView alloc] initWithImage:icon];
    image.tintColor = tint;
    image.center = center;
    [page addSubview:image];
}

static inline void SGNativePreviewTile(UIView *page, CGRect box, NSInteger top, NSInteger bottom, NSString *glyph) {
    CAGradientLayer *tile = [CAGradientLayer layer];
    tile.frame = box;
    tile.cornerRadius = 5;
    tile.startPoint = CGPointZero;
    tile.endPoint = CGPointMake(1, 1);
    tile.colors = @[(id)SGColorRGB(top).CGColor, (id)SGColorRGB(bottom).CGColor];
    [page.layer addSublayer:tile];
    SGNativePreviewIcon(page, glyph, CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box)), box.size.width * .39, UIColor.whiteColor);
}
