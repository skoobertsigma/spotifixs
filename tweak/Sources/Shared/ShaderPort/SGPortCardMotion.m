#import "SGPortCardMotion.h"
#include <string.h>

void SGPortDrawCardMotion(CGContextRef c, const char *theme, CGFloat phase) {
    if (!theme) return;
    // Typography starts its text much higher than the other cards.
    CGFloat edge = !strcmp(theme, "Typography") ? 220 : 402;
    CGContextSaveGState(c);
    CGContextClipToRect(c, CGRectMake(0, 0, 480, edge));
    SGPortDrawNightMotion(c, theme, phase);
    SGPortDrawWorldMotion(c, theme, phase);
    SGPortDrawAnalogMotion(c, theme, phase);
    CGContextRestoreGState(c);
}
