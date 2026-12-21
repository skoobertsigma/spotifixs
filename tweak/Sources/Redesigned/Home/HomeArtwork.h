#pragma once
#import <UIKit/UIKit.h>

@protocol SGRHomeImageFields
+ (id)field:(NSString *)name on:(id)object ofClass:(Class)expected;
@end

// Encore can render a wide banner for the shelf and a tall slice for a
// shortcut. Its stored image precedes both crops. Never revive an old
// image after the loader clears its bitmap or replace a custom DJ cover.
static inline UIImage *SGRHomeSquareCover(UIImageView *bitmap) {
    UIImage *rendered = bitmap.image;
    UIView *holder = bitmap.superview;
    if (!rendered || rendered.isSymbolImage || rendered.images.count || !rendered.CGImage ||
        [bitmap.accessibilityIdentifier hasPrefix:@"SGR.DJArtwork"] ||
        ![holder.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) return rendered;

    Class<SGRHomeImageFields> fields = (Class<SGRHomeImageFields>)NSClassFromString(@"SGStoredField");
    UIImage *source = [fields field:@"image" on:holder ofClass:UIImage.class];
    if (!source || source == rendered || source.isSymbolImage || source.images.count || !source.CGImage) return rendered;
    CGFloat w = CGImageGetWidth(source.CGImage), h = CGImageGetHeight(source.CGImage);
    return fabs(w - h) <= MAX(w, h) * 0.015 ? source : rendered;
}
