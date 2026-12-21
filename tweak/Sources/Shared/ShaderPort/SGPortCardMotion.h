#pragma once
#include <CoreGraphics/CoreGraphics.h>

// The source card is already composited. Paint only the light, weather
// and other moving details in its picture area, in top-left coordinates.
void SGPortDrawNightMotion(CGContextRef c, const char *theme, CGFloat phase);
void SGPortDrawWorldMotion(CGContextRef c, const char *theme, CGFloat phase);
void SGPortDrawAnalogMotion(CGContextRef c, const char *theme, CGFloat phase);

void SGPortDrawCardMotion(CGContextRef c, const char *theme, CGFloat phase);
