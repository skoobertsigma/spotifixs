#pragma once
#import <Foundation/Foundation.h>

// Preserve the original Home layout key and the Classic (0) and Showcase (1) values.
#define SGRKeyHomeLayout @"spotifyglass.redesign.home.layout"
enum { SGRLayoutClassic = 0, SGRLayoutShowcase = 1, SGRLayoutFocus = 2, SGRLayoutGallery = 3 };

static inline BOOL SGRLayoutWithFilters(NSInteger layout) {
    return layout == SGRLayoutFocus || layout == SGRLayoutGallery;
}
