#pragma once

#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Native/Appearance/Appearance.h"

// A passive surface for the native settings gallery. The gallery owns the
// gestures and announces the proposed choice. Nothing here starts playback.
static inline void SGConfigureNativePreview(UIView *page) {
    page.userInteractionEnabled = NO;
    page.accessibilityElementsHidden = YES;
    page.clipsToBounds = YES;
    page.backgroundColor = SGFlag(SGKeyAmoled, NO) ? UIColor.blackColor : SGColorRGB(0x121212);
}

static inline UILabel *SGNativePreviewText(UIView *page, NSString *text, CGFloat size, UIFontWeight weight) {
    UILabel *label = [UILabel new];
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = UIColor.whiteColor;
    label.text = text;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .72;
    [page addSubview:label];
    return label;
}

static inline UIImageView *SGNativePreviewIcon(UIView *page, NSString *name, CGFloat size, UIColor *tint) {
    UIImage *icon = [UIImage systemImageNamed:name withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold]];
    UIImageView *image = [[UIImageView alloc] initWithImage:icon];
    image.tintColor = tint;
    image.contentMode = UIViewContentModeScaleAspectFit;
    [page addSubview:image];
    return image;
}

typedef struct {
    CAGradientLayer *background;
    UIImageView *icon;
} SGNativeTile;

static inline SGNativeTile SGNativePreviewTile(UIView *page, NSInteger top, NSInteger bottom, NSString *glyph) {
    CAGradientLayer *tile = [CAGradientLayer layer];
    tile.cornerRadius = 5;
    tile.startPoint = CGPointZero;
    tile.endPoint = CGPointMake(1, 1);
    tile.colors = @[(id)SGColorRGB(top).CGColor, (id)SGColorRGB(bottom).CGColor];
    [page.layer addSublayer:tile];
    return (SGNativeTile){tile, SGNativePreviewIcon(page, glyph, 40, UIColor.whiteColor)};
}

static inline void SGPlaceNativeTile(SGNativeTile *tile, CGRect box) {
    if (box.size.width > 0 && box.size.width != tile->background.bounds.size.width)
        tile->icon.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:box.size.width * .39
                                                                                                   weight:UIImageSymbolWeightSemibold];
    tile->background.frame = box;
    tile->icon.frame = CGRectInset(box, box.size.width * .28, box.size.height * .28);
}
