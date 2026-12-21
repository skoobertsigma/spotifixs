#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

typedef CGContextRef Canvas;
typedef unsigned Ink;

static inline void paint(Canvas c, Ink rgb, CGFloat alpha) {
    CGContextSetRGBFillColor(c, (rgb >> 16) / 255., ((rgb >> 8) & 255) / 255., (rgb & 255) / 255., alpha);
}

static inline void box(Canvas c, Ink ink, CGFloat alpha, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    paint(c, ink, alpha);
    CGContextFillRect(c, CGRectMake(x, y, w, h));
}

static inline void oval(Canvas c, Ink ink, CGFloat alpha, CGFloat x, CGFloat y, CGFloat rx, CGFloat ry) {
    paint(c, ink, alpha);
    CGContextFillEllipseInRect(c, CGRectMake(x - rx, y - ry, 2 * rx, 2 * ry));
}

static inline void stroke(Canvas c, Ink ink, CGFloat alpha, CGFloat width) {
    CGContextSetRGBStrokeColor(c, (ink >> 16) / 255., ((ink >> 8) & 255) / 255., (ink & 255) / 255., alpha);
    CGContextSetLineWidth(c, width);
    CGContextStrokePath(c);
}

static inline void line(Canvas c, Ink ink, CGFloat alpha, CGFloat width, CGFloat x, CGFloat y, CGFloat u, CGFloat v) {
    CGContextMoveToPoint(c, x, y);
    CGContextAddLineToPoint(c, u, v);
    stroke(c, ink, alpha, width);
}

static inline void arc(Canvas c, Ink ink, CGFloat alpha, CGFloat width, CGFloat x, CGFloat y, CGFloat a, CGFloat b,
                CGFloat d, CGFloat e, CGFloat u, CGFloat v) {
    CGContextMoveToPoint(c, x, y);
    CGContextAddCurveToPoint(c, a, b, d, e, u, v);
    stroke(c, ink, alpha, width);
}

static inline void bank(Canvas c, Ink ink, CGFloat alpha, CGFloat y, CGFloat a, CGFloat b, CGFloat end) {
    paint(c, ink, alpha);
    CGContextMoveToPoint(c, 0, y);
    CGContextAddCurveToPoint(c, 160, a, 320, b, 480, end);
    CGContextAddLineToPoint(c, 480, 640);
    CGContextAddLineToPoint(c, 0, 640);
    CGContextClosePath(c);
    CGContextFillPath(c);
}

static inline void diamond(Canvas c, Ink ink, CGFloat alpha, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    paint(c, ink, alpha);
    CGContextMoveToPoint(c, x - w, y);
    CGContextAddLineToPoint(c, x, y - h);
    CGContextAddLineToPoint(c, x + w, y);
    CGContextAddLineToPoint(c, x, y + h);
    CGContextClosePath(c);
    CGContextFillPath(c);
}

static inline CGFloat scatter(int i) {
    unsigned n = (unsigned)i * 2654435761u;
    n ^= n >> 16;
    return (n * 2246822519u >> 8) / 16777216.;
}

static inline void glint(Canvas c, Ink ink, CGFloat x, CGFloat y, CGFloat w) {
    for (int i = 4; i >= 1; --i)
        oval(c, ink, .13, x, y, w * i * .24, i * 1.3);
    diamond(c, ink, .92, x, y, w, .92);
    diamond(c, 0xffffff, .9, x, y, 1.2, 5);
}

static inline CGFloat wrap(CGFloat cycles) {
    return cycles - floor(cycles);
}

static inline CGFloat wave(CGFloat cycles) {
    return sin(2 * M_PI * wrap(cycles));
}

// Feather a light source to zero at its rim. Keep the bright core small
// so moving signs and sparks don't wash out the underlying photograph.
static inline void glow(Canvas c, Ink rgb, CGFloat alpha, CGFloat x, CGFloat y, CGFloat radius) {
    if (radius <= 0 || alpha <= 0) return;
    CGFloat r = (rgb >> 16) / 255., g = ((rgb >> 8) & 255) / 255., b = (rgb & 255) / 255.;
    const CGFloat stops[] = {0, .32, .68, 1};
    const CGFloat colors[] = {r,g,b,alpha, r,g,b,.59*alpha, r,g,b,.135*alpha, r,g,b,0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, colors, stops, 4);
    CGContextDrawRadialGradient(c, gradient, CGPointMake(x, y), 0, CGPointMake(x, y), radius, 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}
