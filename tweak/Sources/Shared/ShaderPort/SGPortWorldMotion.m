#include "SGPortCardMotion.h"
#include "SGPortMotionPaint.h"

// Fade moving highlights at both ends of their path. This also hides the
// reset when a particle wraps in the middle of the four-second loop.
static CGFloat envelope(CGFloat t) {
    return .5 - .5 * wave(t + .25);
}

static void hangar(Canvas c, CGFloat t) {
    // Red spill from the two lamps behind the mesh. The amber reflection
    // travels down the painted chevrons before reaching the four indicators.
    CGFloat power = envelope(2 * t);
    glow(c, 0xff2808, .13 + .46 * power, 261, 123, 46 + 31 * power);
    glow(c, 0xffaa76, .12 + .55 * power, 263, 120, 13);
    oval(c, 0xff6444, .18 * power, 261, 122, 12 + power * 89, 2);
    for (int i = 0; i < 13; ++i) {
        CGFloat light = pow(envelope(2 * t - i / 19.), 5);
        line(c, 0xffde75, light * .68, 8, 150 + i * 15, 393, 165 + i * 15, 373);
    }
    for (int i = 0; i < 4; ++i) {
        CGFloat light = pow(envelope(2 * t - (14 + i) / 19.), 4);
        box(c, 0xecff98, .85 * light, 387 + 17 * i, 374, 12, 17);
    }
    glow(c, 0xff5526, .26 * power, 71, 377, 73);
}

static void harvestMoon(Canvas c, CGFloat t) {
    glow(c, 0xffc654, .23 + .12 * wave(t), 85, 100, 87);
    // A falling star arcs past the roof, above the scarf.
    CGFloat u = wrap(t + .32), x = 485 - 155 * u, y = 16 + 112 * u * u;
    CGFloat light = envelope(u);
    for (int i = 0; i < 8; ++i) {
        CGFloat v = u - .038 * i;
        line(c, 0xffdf92, light * (.8 - .1 * i), 2.4 - .23 * i,
             485 - 155 * v, 16 + 112 * v * v, 485 - 155 * (v - .04), 16 + 112 * (v - .04) * (v - .04));
    }
    glow(c, 0xffcf65, light * .55, x, y, 21);
    diamond(c, 0xfff4b2, light, x, y, 3, 8);
    diamond(c, 0xfff4b2, light, x, y, 7, 2);
    // Fluttering autumn leaves at the edges of the pumpkin patch.
    for (int i = 0; i < 7; ++i) {
        CGFloat p = wrap(t + i / 7.), s = scatter(i + 23);
        CGFloat cx = (i % 2 ? 367 : 34) + 63 * s + 22 * wave(p * 1.5 + s);
        CGFloat cy = 115 + 241 * p + 10 * wave(p * 3 + s);
        CGFloat dx = 8 * wave(p * 2 + s), dy = 6 * wave(p * 3 + s + .25);
        CGFloat curl = 5 * wave(p * 3 + s + .1);
        arc(c, i % 3 ? 0xf68629 : 0xffcd60, .85 * envelope(p), 3.5, cx - dx, cy - dy,
            cx + curl, cy - curl, cx + curl, cy - curl, cx + dx, cy + dy);
    }
}

static void island(Canvas c, CGFloat t) {
    // The bright break in the clouds is reflected below the island.
    CGFloat sun = 211 + 84 * wave(t);
    glow(c, 0xffebbc, .32, sun, 193, 112);
    glow(c, 0xffcd72, .23, sun, 344, 66);
    for (int i = 0; i < 54; ++i) {
        CGFloat depth = scatter(i + 31);
        CGFloat p = wrap(t + scatter(i + 98));
        CGFloat x = 480 * scatter(i + 41) + (13 + depth * 20) * wave(p);
        CGFloat y = 323 + depth * 59 + 3 * wave(2 * p + .3);
        CGFloat w = (6 + 23 * scatter(i + 82)) * (.65 + .35 * wave(2 * p));
        line(c, i % 3 ? 0xc6eff6 : 0xffdb8c, .55 * envelope(2 * p), 1.1 + depth, x, y, x + w, y);
    }
    for (int j = 0; j < 14; ++j) {
        CGFloat p = t - j * .083, y = 324 + 4.8 * j;
        CGFloat x = sun + (7 + j * 2) * wave(2 * p);
        CGFloat w = 4 + (6 + j) * envelope(p * 3);
        oval(c, 0xffebad, .22 + .53 * envelope(p * 2), x, y, w, .95);
    }
}

static void reef(Canvas c, CGFloat t) {
    // Bubbles wobble as they rise through the two channels beside the record.
    for (int i = 0; i < 16; ++i) {
        CGFloat p = wrap(t + scatter(i + 64)), s = scatter(i + 27);
        CGFloat x = (i % 2 ? 360 : 17) + s * 99 + 11 * wave(2 * p + s);
        CGFloat y = 381 - p * 397, r = (4 + 9 * scatter(i + 53)) * (.8 + .4 * p);
        CGFloat a = fmin(1, 4 * envelope(p));
        oval(c, 0x9cfcff, .15 * a, x, y, r, r);
        for (int k = -1; k <= 1; k += 2)
            arc(c, 0xbfffff, (k < 0 ? .8 : .53) * a, 1.35, x - r, y,
                x - r, y + k * r * 1.333, x + r, y + k * r * 1.333, x + r, y);
        oval(c, 0xffffff, a * .92, x - r * .43, y - r * .52, r * .18, r * .23);
    }
    // Paired moving reflections on the pressed vinyl.
    for (int k = -1; k <= 1; k += 2) {
        CGFloat dx = k * wave(t + .25), dy = k * wave(t);
        for (int i = -3; i <= 3; ++i)
            line(c, 0x8edcff, .18 - .014 * i * i, 4, 240 + 29 * dx, 236 + 29 * dy,
                 240 + 62 * dx - 4 * i * dy, 236 + 62 * dy + 4 * i * dx);
        glow(c, 0xd5ffff, .46, 240 + dx * 72, 236 + dy * 72, 22);
    }
}

static void lightFront(Canvas c, CGFloat t) {
    // Brightness gathers above the horizon, then spreads over the curved
    // surface. Perspective makes each wave deeper as it approaches.
    CGFloat pulse = envelope(t * 2);
    glow(c, 0xdcabff, .15 + .33 * pulse, 240, 184, 45 + 37 * pulse);
    oval(c, 0xffdaff, .32 * pulse, 240, 184, 31 + 95 * pulse, 1.8);
    glow(c, 0xc9bdff, .16 + .33 * envelope(t * 2 - .16), 240, 338, 72);
    for (int i = 0; i < 3; ++i) {
        CGFloat p = wrap(t + i / 3.), width = 263 * p;
        CGFloat y = 339 + 12 * p * p, h = 58 * p * p;
        for (int j = 0; j < 2; ++j)
            arc(c, j ? 0xfff9ff : 0xd293ff, envelope(p) * (j ? .83 : .25), j ? 1.7 : 7,
                240 - width, y, 240 - width * .62, y + h, 240 + width * .62, y + h, 240 + width, y);
    }
    for (int i = 0; i < 18; ++i) {
        CGFloat p = wrap(t + scatter(i + 43));
        CGFloat x = 240 + (i % 2 ? 1 : -1) * (21 + scatter(i + 22) * 188) * p;
        CGFloat y = 332 - (21 + scatter(i + 63) * 127) * p;
        diamond(c, 0xffeaff, .86 * envelope(p), x, y, 1.5, 4);
    }
}

static void firelight(Canvas c, CGFloat t) {
    // Different frequencies on either side of the flame keep the light
    // uneven. Its reflection reaches the field but stays below the face.
    CGFloat gust = .5 + .26 * wave(t * 3) + .15 * wave(t * 5) + .09 * wave(t * 7);
    glow(c, 0xff7819, .21 + .25 * gust, 239, 357, 105 + 42 * gust);
    glow(c, 0xffcf58, .36 + .33 * gust, 226 + wave(t * 2) * 12, 355 - 15 * gust, 38);
    glow(c, 0xffad34, .44 - .25 * wave(4 * t), 269, 370 + 8 * wave(t * 3), 46);
    for (int i = 0; i < 33; ++i) {
        CGFloat p = wrap(t * (1 + i % 2) + scatter(i + 3)), s = scatter(i + 64);
        CGFloat drift = wave(p * 1.5 + s);
        CGFloat x = 240 + (s - .5) * (87 + 182 * p) - 22 * p + 14 * drift;
        CGFloat y = 379 - (93 + 163 * scatter(i + 93)) * p;
        CGFloat a = envelope(p) * (.68 + .28 * wave(t * 4 + s));
        line(c, i % 3 ? 0xff8b26 : 0xffdc78, a, 1 + scatter(i + 31) * 1.4, x, y,
             x + drift * 2, y - 2 - 5 * scatter(i + 90));
    }
}

static void desertWind(Canvas c, CGFloat t) {
    // The background's 41-point lift places the sun at (175, 58).
    glow(c, 0xffeda0, .24 + .17 * wave(t), 175, 58, 127);
    // Dust pours off the long ridge from left to right. Keep the narrower
    // foreground stream on the far side of the figures.
    for (int bank = 0; bank < 2; ++bank) {
        CGFloat base = bank ? 321 : 0, span = bank ? 171 : 465;
        CGFloat gust = wrap(t + .43 * bank);
        glow(c, 0xffce79, .33 * envelope(gust), base + gust * span, bank ? 290 - gust * 61 : 260 - gust * 64, 76);
        for (int i = 0; i < 33; ++i) {
            CGFloat s = scatter(i + 31 + bank * 52), p = wrap(t + scatter(i + 11 + bank));
            CGFloat x = base + span * p;
            CGFloat y = (bank ? 307 : 266) - 64 * p - s * 35 + 6 * wave(p * 2 + s);
            CGFloat length = 2 + 23 * scatter(i + 32);
            line(c, 0xffecb1, envelope(p) * (.19 + .42 * s), 1 + .6 * s, x, y,
                 x + length, y - length * (bank ? .34 : .14));
        }
    }
}

static void accretion(Canvas c, CGFloat t) {
    // Light curves over the upper limb, then crosses the near side of the
    // disk in the opposite direction. Keep its shadow completely dark.
    for (int i = 0; i < 25; ++i) {
        CGFloat p = wrap(t + scatter(i + 37)), r = 141 + 18 * scatter(i + 3);
        CGFloat x = 302 + r * wave(.5 * p + .25), y = 304 - r * wave(.5 * p);
        CGFloat length = 6 + scatter(i + 4) * 14;
        line(c, i % 3 ? 0xfff6ce : 0xdd8136, .72 * envelope(p), 1.8, x, y,
             x + length * wave(.5 * p), y + length * wave(.5 * p + .25));
        if (i < 2) glow(c, 0xffba5e, .54 * envelope(p), x, y, 66);
    }
    for (int i = 0; i < 28; ++i) {
        CGFloat p = wrap(t + scatter(i + 63)), x = p * 371;
        CGFloat y = 335 + scatter(i + 38) * 57 - .00078 * (x - 302) * (x - 302);
        CGFloat length = 8 + 22 * scatter(i + 95);
        line(c, i % 3 ? 0xfff4ce : 0xb86b22, .7 * envelope(p), 1 + scatter(i + 32) * 2,
             x, y, x - length, y + length * .00156 * (x - 302));
    }
}

void SGPortDrawWorldMotion(CGContextRef c, const char *theme, CGFloat phase) {
    if (!theme) return;
    static const struct {
        const char *theme;
        void (*draw)(Canvas, CGFloat);
    } motions[] = {
        {"cage", hangar},       {"pumpkin", harvestMoon}, {"rail", island},       {"lagoon", reef},
        {"impact", lightFront}, {"bonfire", firelight},   {"sietch", desertWind}, {"orbit", accretion},
    };
    for (size_t i = 0; i < sizeof(motions) / sizeof(motions[0]); ++i) {
        if (!strcmp(theme, motions[i].theme)) {
            motions[i].draw(c, wrap(phase));
            return;
        }
    }
}
