#include "SGPortCardMotion.h"
#include "SGPortMotionPaint.h"

// All coordinates follow the 480 x 640 poster crop. Fade moving highlights
// before their paths wrap, including those that start inside the picture.
static CGFloat envelope(CGFloat t) {
    CGFloat s = wave(.5 * t);
    return s * s;
}

static void aquarium(Canvas c, CGFloat p) {
    // Light refracts along the slanted top and bottom of the glass.
    CGFloat tide = wave(p);
    glow(c, 0x55ffdc, .25 + .1 * tide, 109 + 54 * wave(p + .25), 95, 83);
    glow(c, 0x1cffe6, .17 - .09 * tide, 105 - 66 * wave(p + .25), 304, 61);
    glow(c, 0xff3523, .19 + .13 * wave(p + .14), 397, 35, 91);
    for (int i = 0; i < 30; ++i) {
        CGFloat x = 17 + 165 * scatter(i + 1) + 9 * wave(p + i * .32);
        CGFloat y = i % 3 ? 89 + .082 * x + scatter(91 + i) * 20 : 310 - .036 * x;
        CGFloat k = .5 + .5 * wave(2 * p - x / 96 + i * .21);
        CGFloat w = 5 + 17 * k;
        arc(c, 0xbefff3, .43 * k, 1.3, x, y, x + .4 * w, y - 3, x + .6 * w, y + 3, x + w, y - 1);
    }
    // Two uneven bubble trails rise at the sides of the tank.
    for (int i = 0; i < 18; ++i) {
        CGFloat t = wrap(p + scatter(i + 38));
        CGFloat x = (i % 3 ? 193 : 25) + 13 * (scatter(i + 84) - .5);
        x += 5 * wave(2 * t + i * .39) + 2 * wave(4 * t + i * .25);
        CGFloat y = 304 - 205 * t;
        CGFloat r = (1.3 + 2.5 * scatter(i + 19)) * (.83 + .34 * t);
        CGFloat a = fmin(1, 6 * envelope(t));
        oval(c, 0x79ffed, .20 * a, x, y, r, r);
        arc(c, 0xdffff8, .75 * a, 1, x - r, y, x - r, y - r, x, y - r, x + .4 * r, y - .8 * r);
        oval(c, 0xffffff, .68 * a, x + .46 * r, y + .57 * r, .85, .6);
    }
}

static void tunnel(Canvas c, CGFloat p) {
    // Both fluorescent strips recede into the same bend. Quadratic
    // distance stretches each pool of light as it passes overhead.
    for (int side = 0; side < 2; ++side) {
        CGFloat dx = side ? 313 : -99, dy = side ? -241 : -153;
        for (int i = 0; i < 3; ++i) {
            CGFloat t = wrap(p + i / 3. + .08 * side);
            CGFloat u = t * t, v = u + .25 * t;
            CGFloat x = 86 + dx * u, y = 213 + dy * u;
            CGFloat a = fmin(1, 3.5 * envelope(t)) * (side ? .53 : .93);
            for (int j = 3; j >= 1; --j)
                line(c, j == 1 ? 0xcdffef : 0x2dffb2, a * (j == 1 ? .65 : .11),
                     (1.1 + 5 * u) * j * j, x, y, 86 + dx * v, 213 + dy * v);
        }
    }
    // A passing lamp spills down the wall, then catches the road stripe.
    CGFloat t = wrap(2 * p + .12);
    glow(c, 0x60ffb7, .48 * envelope(t), 91 - 101 * t, 205 - 98 * t, 103);
    glow(c, 0x9dffd0, .40 * envelope(t), 77 - 81 * t * t, 233 + 154 * t * t, 48);
    glow(c, 0x70ffa0, .19 * envelope(wrap(2 * p - .04)), 271 + 122 * wave(2 * p), 152, 119);
}

static void freeway(Canvas c, CGFloat p) {
    // Layers of blue haze move laterally through the beam. The paired
    // marker lights throw two much shorter reflections onto the rails.
    CGFloat beam = .5 + .34 * wave(p) + .16 * wave(2 * p + .31);
    glow(c, 0xbce4ff, .10 + .30 * beam, 186, 237, 129);
    for (int i = 0; i < 6; ++i) {
        CGFloat t = wrap(p + i / 6.);
        CGFloat x = 530 * t - 25, y = 200 + 86 * scatter(i + 12) + 13 * wave(t);
        for (int j = 1; j <= 4; ++j)
            oval(c, 0xa6d6ff, .039 * envelope(t), x, y, 28 * j, 7 * j);
    }
    oval(c, 0xe7faff, .10 + .22 * beam, 186, 236, 81 + 167 * beam, 1.5);
    for (int i = 0; i < 2; ++i) {
        CGFloat x = 168 + 37 * i;
        glow(c, 0xc3eaff, .12 + .34 * beam, x, 294, 40);
        for (int j = 0; j < 3; ++j) {
            CGFloat t = wrap(p + j / 3. + i * .04);
            CGFloat a = envelope(t) * (.29 + .39 * beam);
            CGFloat u = x - (i ? 29 : 91) * t, v = 325 + t * 49;
            line(c, 0x95ccff, .28 * a, 5, u, v, u - (i ? 6 : 19), v + 10);
            line(c, 0xdef5ff, a, 1.5, u, v, u - (i ? 6 : 19), v + 10);
        }
    }
}

static void jukebox(Canvas c, CGFloat p) {
    // Follow the photographed arc of incandescent bulbs under the sign.
    for (int i = -7; i <= 7; ++i) {
        CGFloat x = 240 + i * 21.8, y = 117 - .185 * i * i;
        CGFloat k = envelope(wrap(2 * p - i / 8.));
        CGFloat a = k * k * k;
        oval(c, 0xff7132, .13 * a, x, y, 17, 17);
        oval(c, 0xffb04d, .31 * a, x, y, 8, 8);
        oval(c, 0xffefa7, .94 * a, x, y, 3.4, 3.4);
        diamond(c, 0xfff9dc, .81 * a, x, y, 1.2, 8);
    }
    for (int i = 0; i < 2; ++i) {
        CGFloat x = i ? 419 : 61;
        CGFloat a = envelope(wrap(p + .5 * i));
        glow(c, 0xff9c75, .32 * a, x, 47, 57);
        diamond(c, 0xfff3d9, .79 * a, x, 47, 1.5, 27);
        diamond(c, 0xfff3d9, .79 * a, x, 47, 29, 1.2);
    }
    glow(c, 0xff304a, .23, 240 + 121 * wave(p), 63, 110);
    // A short travelling reflection on the chrome trim.
    CGFloat t = wrap(p + .18);
    oval(c, 0xe1feff, .63 * envelope(t), 480 * t, 383, 61, 2.4);
}

static void rain(Canvas c, CGFloat p) {
    // Uneven firelight behind the curtain of rain, with the brightest
    // reflections low on the street and a separate updraft at the right.
    CGFloat flame = .5 + .28 * wave(2 * p) + .16 * wave(3 * p + .42) + .06 * wave(5 * p);
    glow(c, 0xff9c36, .12 + .36 * flame, 145 + 25 * wave(p), 306, 123);
    glow(c, 0xff8a23, .39 - .27 * flame, 361, 117 + 13 * wave(2 * p), 80);
    glow(c, 0xff8736, .10 + .23 * flame, 338, 342, 66);
    for (int i = 0; i < 106; ++i) {
        int nearDrop = i % 4 == 0;
        CGFloat y = 446 * wrap(scatter(i + 17) + (nearDrop ? 3 : 2) * p) - 46;
        CGFloat x = 580 * scatter(i + 134) - 90 + .22 * y;
        CGFloat length = (nearDrop ? 23 : 8) + 12 * scatter(i + 4);
        CGFloat backlit = .5 + .5 * envelope(wrap((y + 65) / 560));
        CGFloat a = (nearDrop ? .47 : .26) * backlit * fmin(1, (400 - y) / 55);
        line(c, 0xffca83, a, nearDrop ? 1.4 : .85, x, y, x + .22 * length, y + length);
    }
    for (int i = 0; i < 14; ++i) {
        CGFloat t = wrap(p + scatter(i + 40));
        CGFloat x = 65 + 116 * scatter(i + 9) - 50 * t + 7 * wave(2 * t + i * .24);
        CGFloat y = 336 - t * (100 + 152 * scatter(i + 90));
        oval(c, 0xff5b1f, .22 * envelope(t), x, y, 4, 5);
        oval(c, 0xffce67, .95 * envelope(t), x, y, 1.4, 2.2);
    }
}

static void session(Canvas c, CGFloat p) {
    // Trace a pair of thin smoke ribbons from the two ember tips. The
    // changing bend travels upwards and spreads out as the smoke cools.
    for (int i = 0; i < 2; ++i) {
        CGFloat x = i ? 350 : 165, y = i ? 282 : 345;
        CGFloat heat = envelope(wrap(p + .43 * i));
        glow(c, 0xff6632, .18 + .59 * heat, x, y, 16 + 9 * heat);
        oval(c, 0xffe595, .42 + .52 * heat, x, y, 2.1, 1.7);
        for (int j = 0; j < 3; ++j) {
            CGFloat lastX = x, lastY = y;
            for (int k = 1; k <= 22; ++k) {
                CGFloat t = k / 22., age = p - 1.65 * t + .25 * i;
                CGFloat curl = 28 * wave(age + .06 * j) + 11 * wave(2 * age - .33 * t + .09 * j);
                CGFloat u = x + t * (curl + (i ? 51 : 109));
                CGFloat v = y - t * (y + 24);
                CGFloat a = (1 - t) * (.75 + .24 * wave(age));
                CGFloat w = (j ? 1.2 : 5) * (1 + 9 * t);
                line(c, 0xe3dbff, a * (j ? .15 : .066), w, lastX, lastY, u, v);
                lastX = u;
                lastY = v;
            }
        }
    }
    glow(c, 0xd8b5ff, .11 + .07 * wave(p + .14), 384 + 21 * wave(p), 114, 103);
    // A few pinpricks in the violet sky.
    for (int i = 0; i < 18; ++i) {
        CGFloat a = envelope(wrap(p + scatter(i + 19)));
        CGFloat x = 480 * scatter(i + 12), y = 105 * scatter(i + 20);
        oval(c, 0xfff3dc, .81 * a, x, y, 1.6, 1.4);
        diamond(c, 0xffefdc, .47 * a * a, x, y, .8, 5);
    }
}

static void projection(Canvas c, CGFloat p) {
    // A slow rolling band is strongest at the blue and pink margins of
    // the projection. Only a faint raster passes across the portrait.
    CGFloat t = wrap(p + .16), y = t * 536 - 84;
    CGFloat a = fmin(1, 5 * envelope(t));
    glow(c, 0x44eaff, .28 * a, 71, y - 9, 129);
    glow(c, 0xff50cd, .32 * a, 399, y + 15, 111);
    for (int i = -12; i <= 12; ++i) {
        CGFloat h = y + i * 5, k = a * envelope((i + 12) / 24.);
        box(c, 0xb9dfff, .071 * k, 0, h, 396, 1.4);
        box(c, 0x6adfff, .28 * k, 0, h, 28 + 112 * scatter(i + 17), 1.7);
        box(c, 0xff92dd, .31 * k, 349 + 76 * scatter(i + 35), h + 1, 134, 1.7);
    }
    for (int i = 0; i < 37; ++i) {
        CGFloat x = i % 2 ? 108 * scatter(i + 14) : 380 + 98 * scatter(i + 41);
        CGFloat u = wrap(p * (1 + i % 3) + scatter(i + 19));
        CGFloat v = 386 * u - 19;
        line(c, i % 2 ? 0x98faff : 0xffb6f2, .37 * envelope(u), 1.1,
             x, v, x - 1, v + 7 + 16 * scatter(i + 89));
    }
}

static void codeRain(Canvas c, CGFloat p) {
    // Keep glyphs on a fixed raster. Each column has an independent
    // travelling highlight, with a short white tip and a green afterglow.
    // Columns near the centre dissolve before reaching the silhouette.
    for (int i = 0; i < 19; ++i) {
        CGFloat x = 5 + 26 * i;
        CGFloat head = 44 * wrap(p + scatter(i + 34));
        for (int j = 0; j < 44; ++j) {
            CGFloat y = 9 * j;
            CGFloat behind = 44 * wrap((head - j + 1) / 44.);
            if (behind > 7) continue;
            CGFloat middle = fmax(0, fmin(1, fmax((150 - y) / 65, (y - 278) / 56)));
            CGFloat mask = (x < 47 || x > 429) ? 1 : middle;
            if (mask == 0) continue;
            CGFloat a = .88 * mask * fmin(1, behind) * (1 - behind / 7);
            CGFloat tip = fmax(0, 1 - fabs(behind - 1.2) / 1.2);
            int glyph = (int)(scatter(89 * i + j) * 8);
            Ink color = 0x49ff86;
            box(c, color, a, x, y + (glyph & 1 ? 4 : 0), 5, 1.3);
            box(c, color, a, x + (glyph & 2 ? 4 : 1), y, 1.3, 6);
            box(c, color, a, x, y + (glyph & 4 ? 2 : 6), 3, 1.2);
            if (tip > 0) {
                oval(c, color, .21 * tip * mask, x + 2, y + 3, 6, 7);
                box(c, 0xdcfff0, tip * mask, x, y + 4, 5, 2);
            }
        }
    }
}

void SGPortDrawNightMotion(CGContextRef c, const char *theme, CGFloat phase) {
    if (!theme) return;
    if (!strcmp(theme, "aquarium")) aquarium(c, phase);
    else if (!strcmp(theme, "tunnel")) tunnel(c, phase);
    else if (!strcmp(theme, "freeway")) freeway(c, phase);
    else if (!strcmp(theme, "jukebox")) jukebox(c, phase);
    else if (!strcmp(theme, "rain")) rain(c, phase);
    else if (!strcmp(theme, "session")) session(c, phase);
    else if (!strcmp(theme, "projection")) projection(c, phase);
    else if (!strcmp(theme, "code")) codeRain(c, phase);
}
