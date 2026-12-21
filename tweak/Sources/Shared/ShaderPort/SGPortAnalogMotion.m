#include "SGPortCardMotion.h"
#include "SGPortMotionPaint.h"

// Fade moving details at both ends of their path, including across a loop.
static CGFloat envelope(CGFloat t) {
    return .5 - .5 * wave(t + .25);
}

static void hallway(Canvas c, CGFloat t) {
    // The ceiling lamp spills onto the carpet. A draft carries dust through
    // its pool of light and a narrow reflection across the pleated curtain.
    CGFloat lamp = .53 + .32 * wave(t) + .15 * wave(3 * t + .14);
    glow(c, 0xffad6a, .16 + .43 * lamp, 241, 33, 78 + 42 * lamp);
    glow(c, 0xffd588, .15 + .39 * lamp, 241, 33, 32);
    CGFloat drift = wave(t - .12);
    for (int i = 0; i < 7; ++i)
        box(c, 0xc0d8fc, .11 * pow(envelope(t - i * .075), 4), 206 + i * 10, 95, 4, 116);
    for (int i = 0; i < 27; ++i) {
        CGFloat u = wrap(t + scatter(i)), x = 240 + (scatter(i + 37) - .5) * (96 + 192 * u);
        CGFloat r = .6 + scatter(i + 9);
        oval(c, 0xffedb5, (.32 + .56 * lamp) * envelope(u), x + 11 * wave(u + scatter(i + 3)),
             36 + 232 * u, r, r);
    }
    for (int j = 0; j < 5; ++j)
        oval(c, 0xff8735, .024 + .046 * lamp, 240 + 26 * drift, 319 + 10 * drift, 108 - 15 * j, 26 - 4 * j);
}

static void percussion(Canvas c, CGFloat t) {
    // A soft four-count on the cymbal, echoed by the notes on the staff.
    CGFloat beat = pow(envelope(4 * t), 3);
    CGFloat x = 130 + 67 * wave(t), y = 331 + (x - 135) * (x - 135) / 365;
    glow(c, 0xffae3d, .23 + .29 * beat, x, y, 64);
    diamond(c, 0xffe7a1, .42 + .35 * beat, x, y, 12 + 22 * beat, 1.8);
    for (int j = 0; j < 24; ++j) {
        CGFloat p = wrap(2 * t + scatter(j)), spread = 2 * scatter(91 + j) - 1;
        CGFloat a = 119 + spread * (34 + 90 * p), b = 339 - p * (35 + 82 * scatter(j + 13));
        line(c, 0xffda8b, .67 * envelope(p), 1.3, a, b, a + 2 * spread, b - 2.4);
    }
    for (int i = 0; i < 7; ++i) {
        CGFloat a = 56 + i * 52, b = 377 - 30 * pow(a / 360., 3) + 7 * (i % 2);
        CGFloat light = pow(envelope(t - i / 7. + .5), 8);
        oval(c, 0xffb630, .23 * light, a, b, 16, 11);
        oval(c, 0xfff9d9, .88 * light, a, b, 8, 5);
        line(c, 0xfff9d9, .9 * light, 2.2, a + 5, b, a + 5, b - 24);
    }
}

static void timeDisplay(Canvas c, CGFloat t) {
    // The poster is raised 80 points. The windshield ends at y=73.
    for (int i = 0; i < 42; ++i) {
        CGFloat p = wrap((2 + i % 3) * t + scatter(i)), x = 498 * scatter(i + 51) - 17 * p;
        CGFloat y = -18 + 74 * p, h = 7 + 10 * scatter(i + 28);
        line(c, 0x9fddff, .46 * envelope(p), 1.1, x, y, x - h * .2, y + h);
    }
    const Ink lamps[] = {0xff4220, 0x7cff51, 0xffb039};
    for (int j = 0; j < 3; ++j) {
        CGFloat y = 119 + j * 96, pulse = envelope(4 * t - j * .08);
        CGFloat x = 236 + 194 * wave(t - j * .16);
        glow(c, lamps[j], .36, x, y, 53);
        for (int i = 0; i < 2; ++i) {
            CGFloat a = 385 - j * 2.5, b = y - 6 + 12 * i;
            oval(c, lamps[j], .24 * pulse, a, b, 7, 7);
            oval(c, lamps[j], .91 * pulse, a, b, 3, 3);
        }
    }
}

static void perspective(Canvas c, CGFloat t) {
    // Catch the bevel of the brass top with a travelling specular highlight.
    CGFloat x = 243 + 65 * wave(2 * t), y = 370 + 21 * wave(2 * t - .25);
    glow(c, 0xffd782, .58, x, y, 35);
    diamond(c, 0xfff1c3, .9, x, y, 12, 2);
    diamond(c, 0xfff8ec, .85, x, y, 1, 5);
    // Paired reflections approach the vanishing point along the existing grid.
    for (int side = -1; side <= 1; side += 2) {
        for (int i = 0; i < 13; ++i) {
            CGFloat p = wrap(t + i * .036), d = 160 - i * 13;
            CGFloat a = 240 + side * 240 * (1 - p), b = 384 - d * (1 - p);
            line(c, 0xffdb92, .7 * envelope(p), 1.5, a, b, a + side * 42, b - d * .175);
            oval(c, 0xffefc4, .83 * envelope(p), a, b, 2, 1.3);
        }
    }
}

static void lightTable(Canvas c, CGFloat t) {
    // Light leaks around the perforations of the film carrier.
    for (int side = 0; side < 2; ++side) {
        CGFloat x = side ? 419 : 61, p = t + side * .17;
        glow(c, 0xff7426, .43, x, 228 + 143 * wave(p), 83);
        for (int j = 0; j < 11; ++j) {
            CGFloat a = (90 + 27 * j - 228 - 143 * wave(p)) / 55;
            box(c, 0xffedac, .84 * exp(-a * a), x - 10, 84 + j * 27, 20, 13);
        }
    }
    // A diagonal reflection stays within the 310-point square sleeve.
    for (int j = -5; j <= 5; ++j) {
        CGFloat u = 85 + 410 * t + 9 * j;
        CGFloat a = fmax(0, (u - 390) / 100), b = fmin(1, (u - 90) / 100);
        if (a < b)
            line(c, 0xfff8ed, (.16 - .025 * abs(j)) * envelope(t), 9,
                 u - 100 * a, 73 + 310 * a, u - 100 * b, 73 + 310 * b);
    }
}

static void turntable(Canvas c, CGFloat t) {
    // Follow the native record's spindle and groove spacing. Occlude the
    // rotating reflections behind the sleeve's right edge at x=301.
    for (int i = 0; i < 39; ++i) {
        CGFloat r = 62 + i * 2.45, angle = t + i * .0009;
        for (int side = -1; side <= 1; side += 2) {
            CGFloat a = side * wave(angle + .25), b = side * wave(angle);
            if (r * a < 8) continue;
            CGFloat x = 294 + r * a, y = 228 + r * b;
            CGFloat shine = fmin(1, (r * a - 8) / 27) * (side > 0 ? 1 : .73);
            CGFloat w = fmin(r * .092, x - 301);
            line(c, 0xc2d6ff, .33 * shine, 1.5, x - b * w, y + a * w, x + b * w, y - a * w);
            oval(c, 0xe1ecff, .42 * shine, x, y, 2.1, 1);
        }
    }
    CGFloat p = .5 + .35 * wave(t - .08);
    glow(c, 0xffda8a, .37, 442 - 47 * p, 72 + 165 * p, 24);
    diamond(c, 0xfff5dd, .94, 442 - 47 * p, 72 + 165 * p, 10, 1.2);
}

static void dusk(Canvas c, CGFloat t) {
    // Mist rolls between the ridges. Nearer pinlights rise faster.
    CGFloat x = 240 + 161 * wave(t);
    glow(c, 0xffb778, .42, x, 356, 89);
    glow(c, 0xa480ff, .22, 480 - x, 322, 76);
    for (int j = 0; j < 6; ++j) {
        CGFloat y = 352 + 3 * j, d = 36 * wave(t + .045 * j);
        arc(c, 0xffdec2, .052, 7, 0, y, 147, y + d, 325, y - d - 22, 480, y - 10);
    }
    for (int i = 0; i < 34; ++i) {
        CGFloat p = wrap(t + scatter(i)), depth = scatter(i + 47);
        CGFloat a = scatter(i + 17) * 480 + 17 * wave(p + depth), b = 384 - (36 + depth * 93) * p;
        CGFloat r = .75 + 1.25 * depth;
        oval(c, 0xffc481, .18 * envelope(p), a, b, 3 * r, 3 * r);
        oval(c, 0xffefbc, .92 * envelope(p), a, b, r, r);
    }
}

static void printing(Canvas c, CGFloat t) {
    // A raking reflection reveals the relief of each printed stripe.
    for (int i = 0; i < 16; ++i) {
        CGFloat x = 169 + 19 * i, p = t - i / 16.;
        CGFloat light = pow(envelope(p + .5), 5);
        line(c, 0xffdf94, .76 * light, 8, x, 197, x + 37, 74);
        line(c, 0xff6039, .48 * light, 2, x - 7, 197, x + 30, 74);
        CGFloat u = wrap(2 * p);
        line(c, 0xfff4da, .85 * envelope(u), 7, x + u * 32, 197 - u * 106,
             x + u * 32 + 5, 180 - u * 106);
    }
    diamond(c, 0xffdfa2, .87 * envelope(t), 480 * t, 215, 92, 3);
}

static void lenticular(Canvas c, CGFloat t) {
    // Light runs through the exposed glass flutes, over and under the
    // central sleeve. The opposite channels meet in the phase trace below.
    for (int i = 0; i < 24; ++i) {
        CGFloat x = i * 20, h = 48 + 109 * wave((i + .5) / 48.);
        CGFloat end = i >= 5 && i <= 18 ? 125 : 0;
        if (h <= end) continue;
        for (int j = 0; j < 2; ++j) {
            CGFloat light = pow(envelope((j ? t : 2 * t) + (j ? 1 : -1) * i / 12.), 5);
            CGFloat y = j ? 228 + end : 228 - h;
            box(c, j ? 0x92eeff : 0xe5a4ff, .38 * light, x, y, 19, h - end);
            box(c, 0xffffff, .83 * light, x, y, 2, h - end);
        }
    }
    for (int i = 0; i < 3; ++i) {
        CGFloat a = (17 + 5 * wave(t)) * wave(2 * t + .14 * i);
        Ink ink = i == 1 ? 0xff97ff : 0x8eefff;
        arc(c, ink, .86, 1.6, 0, 386, 84, 386 + a, 156, 375 - a, 240, 386);
        arc(c, ink, .86, 1.6, 240, 386, 324, 375 + a, 396, 386 - a, 480, 386);
    }
}

// Three native takes on the older lyric cards. All movement stays within
// the album plate, even when the lead fills the entire caption area.
static void voiceMessage(Canvas c, CGFloat t) {
    for (int i = 0; i < 3; ++i) {
        CGFloat a = envelope(wrap(2 * t - i * .12));
        oval(c, 0xaacbff, .28 + .72 * a, 393 + 19 * i, 274 - 7 * a, 5.5, 5.5);
    }
    for (int i = 0; i < 31; ++i) {
        CGFloat a = envelope(wrap(t - i / 44.));
        CGFloat h = 3 + (5 + 9 * scatter(i + 101)) * a * (.78 + .22 * wave(3 * t - i * .15));
        box(c, 0xaad9ff, .48 + .52 * a, 77 + 5 * i, 356 - h, 3, 2 * h);
    }
}

static void newsprint(Canvas c, CGFloat t) {
    // Registration marks travel down one margin and up the other.
    for (int i = 0; i < 2; ++i) {
        CGFloat x = i ? 389 : 24;
        CGFloat u = i ? 1 - t : t;
        CGFloat y = 126 + 250 * u;
        CGFloat light = envelope(u);
        box(c, 0xffefd0, .12 * light, x, y - 14, 67, 28);
        for (int j = -1; j <= 1; ++j)
            box(c, 0xffefd0, light * (j == 0 ? .95 : .35), x, y + j * 4, 67, 1.5);
        CGFloat cx = i ? 418 : 62;
        oval(c, 0xf2e8d5, 1, cx, 66, 14, 14);
        CGFloat p = 2 * M_PI * t * (i ? -1 : 1);
        for (int j = 0; j < 8; ++j, p += M_PI / 4)
            line(c, 0x843122, .9, 2, cx + cos(p) * 3, 66 + sin(p) * 3, cx + cos(p) * 11, 66 + sin(p) * 11);
    }
}

static void splitPrint(Canvas c, CGFloat t) {
    for (int i = 0; i < 4; ++i) {
        CGFloat y = 32 + (4 - i) * 19;
        CGFloat a = envelope(t - i * .16);
        box(c, 0xff774d, .48 * a, 16 * i, y, 12, 420 - y * 2);
        box(c, 0xff774d, .48 * (1 - a), 468 - 16 * i, y, 12, 420 - y * 2);
    }
    // A second ink pass moves across the print, feathered on both sides.
    CGContextSaveGState(c);
    CGContextClipToRect(c, CGRectMake(62, 32, 356, 356));
    for (int i = -6; i <= 6; ++i) {
        CGFloat x = -168 + 690 * t + i * 8;
        line(c, 0xffb481, .08 * envelope(t) * (1 - fabs(i / 7.)), 9, x + 142, 30, x, 388);
    }
    CGContextRestoreGState(c);
}

void SGPortDrawAnalogMotion(CGContextRef c, const char *theme, CGFloat phase) {
    if (!theme) return;
    if (!strcmp(theme, "overlook")) hallway(c, phase);
    else if (!strcmp(theme, "tempo")) percussion(c, phase);
    else if (!strcmp(theme, "dashboard")) timeDisplay(c, phase);
    else if (!strcmp(theme, "fold")) perspective(c, phase);
    else if (!strcmp(theme, "Sleeve")) lightTable(c, phase);
    else if (!strcmp(theme, "Listening Room")) turntable(c, phase);
    else if (!strcmp(theme, "Typography")) printing(c, phase);
    else if (!strcmp(theme, "Atmospheres")) dusk(c, phase);
    else if (!strcmp(theme, "Visualizers")) lenticular(c, phase);
    else if (!strcmp(theme, "Duotone")) splitPrint(c, phase);
    else if (!strcmp(theme, "Messages")) voiceMessage(c, phase);
    else if (!strcmp(theme, "Newspaper")) newsprint(c, phase);
}
