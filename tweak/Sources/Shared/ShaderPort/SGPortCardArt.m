#import "SGPortCardArt.h"
#import "SGPortMotionPaint.h"

static void drawAquarium(Canvas c, CGFloat phase) {
    // Window reflections and a sign bleeding into wet glass.
    bank(c, 0x021b20, .75, 370, 432, 342, 396);
    for (int i = 0; i < 54; ++i) {
        CGFloat x = scatter(i) * 480, y = 355 + scatter(i + 63) * 43;
        box(c, x < 218 ? 0x53e0de : 0xff453a, .15 + .24 * scatter(i + 7), x, y, 4 + 26 * scatter(i + 6), 1.3);
    }
    for (int i = 0; i < 10; ++i) {
        box(c, 0xfc3a31, .11, 0, 605 - i * 3, 122 + 222 * phase - i * 7, 5);
        box(c, 0x18dfe2, .14, 9 + i * 2, 309 + i * 8, 2, 227 - i * 23);
    }
    glint(c, 0xff6956, 323 + 90 * phase, 365, 59);
}

static void drawTunnel(Canvas c, CGFloat phase) {
    // Let the light disappear into the road, clear of the faces.
    for (int i = 0; i < 8; ++i) {
        arc(c, 0x16f49d, .093, 27 - i * 3, -8, 402, 41, 358, 52 + phase * 10, 271, 76, 235);
    }
    arc(c, 0x9dffe8, .94, 2, -9, 396, 31, 351, 44 + phase * 10, 279, 75, 235);
    for (int i = 0; i < 6; ++i)
        line(c, 0x18cc95, .36, 2, 176 + i * 24, 642, 480, 577 + i * 4);
}

static void drawFreeway(Canvas c, CGFloat phase) {
    // Two distant headlights on a steel-blue city horizon.
    bank(c, 0x071828, .83, 382, 381, 381, 382);
    for (int i = 0; i < 96; ++i) {
        CGFloat x = scatter(i) * 480, h = 4 + scatter(i + 79) * 37;
        box(c, 0x05121b, .8, x, 390 - h, 5 + scatter(i + 44) * 11, h);
        box(c, i % 6 ? 0x96d2ef : 0xffbd77, .6, x, 393 - h, 2, 1.4);
    }
    for (int i = 0; i < 5; ++i)
        line(c, 0x659ed3, .35, 1, 0, 389 + i * 2, 480, 390 + i * 2);
    glint(c, 0x91ceff, 51 + 346 * phase, 388, 82);
    glint(c, 0xffefe0, 79 + 346 * phase, 388, 67);
}

static void drawJukebox(Canvas c, CGFloat phase) {
    // A jukebox title strip between two polished metal dividers.
    box(c, 0x350e1a, 1, 0, 380, 480, 260);
    box(c, 0xfce4b4, 1, 0, 391, 480, 200);
    for (int i = 0; i < 2; ++i) {
        CGFloat y = i ? 592 : 379;
        box(c, 0x91b6bf, 1, 0, y, 480, 10);
        box(c, 0xeafaff, 1, 0, y + 1, 480, 2);
        box(c, 0x263849, 1, 0, y + 7, 480, 3);
        box(c, 0xad2835, 1, 0, i ? 584 : 396, 480, 2);
        for (int j = 0; j < 3; ++j)
            diamond(c, 0xad2835, 1, i ? 466 : 14, 458 + j * 28, 6, j == 1 ? 13 : 6);
    }
    for (int j = 0; j < 9; ++j)
        oval(c, 0xffce71, j == (int)(phase * 9) ? 1 : .38, 32 + j * 52, 615, 4, 4);
}

static void drawRain(Canvas c, CGFloat phase) {
    bank(c, 0x250909, .55, 375, 454, 329, 380);
    for (int i = 0; i < 100; ++i) {
        CGFloat x = scatter(i + 29) * 480, y = fmod(scatter(i) * 640 + phase * 110, 640);
        if (y > 363 && x > 17 && x < 465) continue;
        line(c, 0xfd9950, .08 + .34 * scatter(i + 70), .9, x, y, x + 6, y + 22 + scatter(i + 91) * 19);
    }
    line(c, 0xde2920, .97, 8, -4, 388, 125, 373);
    line(c, 0xf34828, .8, 2, 109, 378, 216, 361);
    line(c, 0x970d0c, .85, 16, 300, 647, 510, 570);
}

static void drawSession(Canvas c, CGFloat phase) {
    // A screen-printed jazz sleeve with a curl of smoke.
    bank(c, 0x171432, .97, 370, 382, 394, 406);
    line(c, 0xe75b39, 1, 10, -20, 362, 510, 402);
    for (int i = 0; i < 6; ++i)
        line(c, 0xffb753, .95, 5, 384 + i * 17, 399, 410 + i * 17, 365);
    arc(c, 0xf6d8ac, .69, 2.2, 206, 381, 343, 307, 145 + 80 * phase, 342, 245, 250);
    arc(c, 0xf6d8ac, .35, 1, 219, 383, 296, 328, 182 + 80 * phase, 329, 245, 250);
    for (int j = 0; j < 4; ++j)
        oval(c, 0xf27947, .5, 417 + 24 * j, 634, 54, 43);
}

static void drawCage(Canvas c, CGFloat phase) {
    bank(c, 0x170e12, .96, 369, 370, 371, 372);
    box(c, 0xda391d, 1, 0, 373, 142, 20);
    for (int i = 0; i < 13; ++i)
        line(c, 0xff602c, 1, 10, 150 + i * 15, 393, 165 + i * 15, 373);
    for (int i = 0; i < 4; ++i)
        box(c, i == (int)(phase * 4) ? 0xe7ff76 : 0x8a9675, 1, 387 + 17 * i, 374, 12, 17);
    for (int i = 0; i < 5; ++i)
        box(c, 0xfd522b, 1, 5, 415 + 32 * i, 8, 25);
    box(c, 0xfc5225, 1, 0, 591, 480, 3);
}

static void drawPumpkin(Canvas c, CGFloat phase) {
    bank(c, 0x1c1622, 1, 376, 333, 418, 362);
    bank(c, 0xffe7af, 1, 382, 339, 425, 368);
    for (int i = 0; i < 9; ++i) {
        CGFloat x = i % 2 ? 360 + scatter(i) * 100 : 20 + scatter(i) * 102, y = 296 + scatter(i + 40) * 65;
        diamond(c, 0xffcb55, .92, x, y, 4, 9);
        diamond(c, 0xffec8b, .85, x, y, 8, 3);
    }
    arc(c, 0x381915, 1, 3, 0, 596, 166, 577, 330, 615, 480, 582);
    bank(c, 0x231c22, 1, 601, 582, 620, 587);
    for (int i = 0; i < 6; ++i) {
        CGFloat x = 31 + i * 87;
        for (int j = -1; j <= 1; ++j)
            oval(c, j == 0 ? 0xff9533 : 0xe65624, 1, x + 12 * j, 629, 15, 23 - abs(j) * 4);
        line(c, 0x769350, 1, 4, x, 610, x + 3 + phase * 5, 599);
    }
}

static void drawRail(Canvas c, CGFloat phase) {
    bank(c, 0x072339, .72, 380, 373, 377, 375);
    for (int i = 0; i < 85; ++i) {
        CGFloat x = 480 * scatter(i + 47), y = 365 + 35 * scatter(i + 132);
        box(c, i % 3 ? 0xbde5dd : 0xffba58, .2 + scatter(i) * .53, x, y, 2 + scatter(i + 6) * 26, 1.5);
    }
    for (int j = 0; j < 9; ++j)
        box(c, 0xfbc670, .35, 80 + 300 * phase + scatter(j) * 19, 370 + j * 3, j * 2 + 2, 1.6);
    for (int i = 0; i < 2; ++i)
        line(c, 0xc08958, .85, 3, 208 + i * 64, 579, -69 + i * 618, 640);
    for (int j = 0; j < 4; ++j)
        box(c, 0xc08958, .55, 160 - j * j * 18, 583 + 5 * j * j, 160 + j * j * 36, 2 + j * .65);
}

static void drawLagoon(Canvas c, CGFloat phase) {
    bank(c, 0x64f7e1, 1, 376, 427, 315, 383);
    bank(c, 0x056778, 1, 380, 431, 319, 387);
    bank(c, 0x033a57, 1, 407, 370, 430, 390);
    for (int i = 0; i < 13; ++i) {
        CGFloat x = i % 2 ? 4 : 477, y = 338 + scatter(i) * 268, r = 5 + scatter(i + 38) * 13;
        oval(c, 0x7aedf2, .54, x, y, r, r);
        oval(c, 0x035976, .92, x, y, r - 2, r - 2);
        oval(c, 0xc6fff7, .95, x - r * .42, y - r * .44, 1.8, 2.8);
    }
    for (int i = 0; i < 5; ++i) {
        CGFloat angle = phase + i * 1.25664, x = 240 + cos(angle) * 15, y = 606 + sin(angle) * 15;
        oval(c, 0xff99cb, 1, x, y, 10, 10);
        oval(c, 0x033a57, 1, x, y, 7, 7);
    }
    oval(c, 0xffdd58, 1, 240, 606, 6, 6);
}

static void drawImpact(Canvas c, CGFloat phase) {
    for (int i = 0; i < 4; ++i) {
        CGFloat s = 346 + 13 * i;
        arc(c, 0xe6d9ff, .72 - .15 * i, 1.8, -25, s, 86, s + 11, 394, s + 11, 505, s);
    }
    for (int j = -1; j <= 1; ++j) {
        CGFloat x = 240 + j * 62;
        diamond(c, 0xffcfff, .82, x, 372, 1.4, j ? 14 : 28);
        diamond(c, 0xffffff, 1, x, 367, j ? 7 : 13, 1.3);
    }
    glint(c, 0xe4acff, 240, 367, 60 + 96 * phase);
    arc(c, 0xd0a0ff, .65, 1, 0, 632, 116, 580, 364, 580, 480, 632);
}

static void drawBonfire(Canvas c, CGFloat phase) {
    for (int j = 0; j < 15; ++j) {
        CGFloat y = 617 + j * 2.1;
        arc(c, 0xf17512, .054, 19, 0, y, 76, y - 87, 223, y + 88, 480, y - 46);
    }
    for (int j = 0; j < 85; ++j) {
        CGFloat x = 480 * scatter(j), y = fmod(scatter(j + 61) + phase, 1) * 128 + 282;
        if (j > 47) y = 582 + scatter(j + 131) * 49;
        line(c, j % 3 ? 0xff9a38 : 0xffed93, .45 + .48 * scatter(j + 49), .8 + scatter(j + 111) * 1.3, x, y,
             x + 1.6, y - 5 * scatter(j + 8));
    }
}

static void drawOverlook(Canvas c, CGFloat phase) {
    (void)phase;
    // Three colours of nested carpeting around the hotel stationery.
    box(c, 0x2a0b0b, 1, 0, 362, 480, 278);
    for (int i = 0; i < 2; ++i)
        for (int j = -1; j < 10; ++j) {
            CGFloat x = j * 60 + i * 30, y = i ? 625 : 369;
            for (int k = 0; k < 3; ++k) {
                CGFloat r = 29 - 6 * k;
                Ink ink = k == 0 ? 0xa12713 : k == 1 ? 0xec641b : 0x451814;
                for (int n = -1; n <= 1; n += 2) {
                    line(c, ink, 1, 5, x - r * .92, y, x - .46 * r, y + n * .79 * r);
                    line(c, ink, 1, 5, x - .46 * r, y + n * .79 * r, x + .46 * r, y + n * .79 * r);
                    line(c, ink, 1, 5, x + .46 * r, y + n * .79 * r, x + .92 * r, y);
                }
            }
        }
    box(c, 0xe6bf86, 1, 9, 383, 462, 220);
    box(c, 0x6e2617, 1, 12, 386, 456, 214);
    box(c, 0xf6e3be, 1, 15, 389, 450, 208);
    for (int i = 0; i < 2; ++i)
        diamond(c, 0x95311d, 1, 240, i ? 586 : 398, 13, 3);
}

static void drawTempo(Canvas c, CGFloat phase) {
    bank(c, 0x140d0a, .93, 403, 376, 393, 349);
    for (int i = 0; i < 5; ++i)
        arc(c, 0xffc860, .55, 1, -20, 368 + i * 7, 94, 348 + i * 7, 278, 388 + i * 7, 510, 301 + i * 7);
    for (int i = 0; i < 7; ++i) {
        CGFloat x = 56 + i * 52, y = 377 - 30 * pow(x / 360., 3) + 7 * (i % 2);
        oval(c, 0xffd080, 1, x, y, 6, 4);
        line(c, 0xffd080, 1, 1.8, x + 5, y, x + 5, y - 24);
    }
    line(c, 0xffae41, 1, 4, 14, 423, 14, 566);
    for (int j = 0; j < 16; ++j)
        box(c, 0xffc570, j == (int)(phase * 16) ? 1 : .42, 28 + 26 * j, 593, 16, j % 4 ? 3 : 8);
}

static void drawDashboard(Canvas c, CGFloat phase) {
    box(c, 0x241f21, 1, 0, 366, 480, 274);
    box(c, 0x050c09, 1, 12, 389, 456, 208);
    for (int j = 0; j < 2; ++j) {
        CGFloat y = j ? 600 : 374;
        box(c, 0x7d7368, 1, 0, y, 480, 7);
        box(c, 0xc2aa89, 1, 0, y, 480, 1);
        for (int i = 0; i < 2; ++i) {
            CGFloat x = i ? 463 : 17;
            oval(c, 0x0d0a08, 1, x, y + 3, 6, 6);
            line(c, 0x826c54, 1, 1.5, x - 3, y + 5, x + 3, y + 1);
        }
    }
    for (int j = 0; j < 15; ++j)
        box(c, 0x71d776, .055, 16, 394 + j * 13, 448, 1);
    for (int j = 0; j < 3; ++j)
        box(c, j ? j == 1 ? 0x66ff79 : 0xffb445 : 0xff3727, j == (int)(3 * phase) ? .98 : .48, 184 + 40 * j, 616,
            32, 6);
}

static void drawProjection(Canvas c, CGFloat phase) {
    (void)phase;
    for (int j = 0; j < 52; ++j) {
        CGFloat y = 327 + j * 5.5, w = 5 + scatter(j) * 17;
        box(c, 0x6de5ff, .32, 0, y, w, 1.5);
        box(c, 0xff60b8, .55, 480 - w, y, w, 1.5);
    }
    for (int i = 0; i < 3; ++i) {
        CGFloat y = 393 - i * 8;
        arc(c, i == 1 ? 0x4be3ff : 0xff5fbc, .5, 1.3, 0, y, 114, y - 44, 366, y - 44, 480, y);
    }
    for (int i = 0; i < 12; ++i)
        box(c, 0xfa57cf, .18, 0, 587 + scatter(i) * 39, 71 + 352 * scatter(i + 8), 1.6);
}

static void drawSietch(Canvas c, CGFloat phase) {
    // The ridge continues into the type, from deep shadow to dry sand.
    bank(c, 0x98502b, .64, 345, 378, 445, 332);
    bank(c, 0xffd88f, 1, 359, 368, 444, 348);
    bank(c, 0xe6ad63, 1, 363, 382, 427, 371);
    bank(c, 0xfad297, 1, 395, 365, 426, 376);
    bank(c, 0xa45729, 1, 593, 643, 546, 611);
    bank(c, 0x5d301f, 1, 637, 577, 666, 599);
    for (int i = 0; i < 47; ++i) {
        CGFloat x = scatter(i) * 480, y = 313 + scatter(i + 37) * 60;
        line(c, 0xffebbc, .28, 1, x, y, x + scatter(i + 18) * 16 * phase, y - 3);
    }
}

static void drawFold(Canvas c, CGFloat phase) {
    bank(c, 0x15100d, .86, 387, 389, 389, 387);
    for (int j = 0; j < 2; ++j) {
        CGFloat x = j ? 480 : 0, dir = j ? -1 : 1;
        for (int i = 0; i < 13; ++i) {
            line(c, 0xdbb181, .44, 1, x, 224 + i * 13, 240, 384);
            line(c, 0xdbb181, .39, 1, x, 581 + i * 13, 240, 589);
        }
        for (int i = 0; i < 6; ++i)
            line(c, 0xfcd9ae, .65, 1, x + dir * i * 22, 224 + i * 14, x + dir * i * 22, 386 - i * .25);
    }
    diamond(c, 0xffdda8, 1, 240, 384, 7 + phase * 10, 8);
}

static void drawOrbit(Canvas c, CGFloat phase) {
    for (int i = 0; i < 5; ++i) {
        CGFloat y = 305 + i * 6;
        arc(c, 0xffc592, .43, 1.2, 0, y, 119, y + 80, 361, y + 80, 480, y);
    }
    CGFloat t = .11 + phase * .78, x = t * 480, y = 317 + 240 * t * (1 - t);
    oval(c, 0xffecce, .95, x, y, 10, 10);
    oval(c, 0x100d12, 1, x + 1.6, y, 9.5, 9.5);
    glint(c, 0xffeaaa, x - 9, y, 32);
    arc(c, 0xd6c9b1, .68, 1, 0, 640, 86, 574, 394, 574, 480, 640);
}

static void drawCode(Canvas c, CGFloat phase) {
    // Phosphor trails sit in the gutters, away from the text.
    bank(c, 0x03130a, .86, 376, 393, 366, 378);
    for (int i = 0; i < 44; ++i) {
        int col = i < 22 ? i : 46 + i - 22;
        CGFloat x = i < 22 ? i * 10 : 270 + (i - 22) * 10;
        CGFloat start = 287 + scatter(col + 11) * 65;
        int count = x < 23 || x > 455 ? 38 : 6;
        for (int j = 0; j < count; ++j) {
            CGFloat y = start + j * 8;
            CGFloat l = fmod(scatter(col) * .9 + phase + j * .12, 1.);
            Ink ink = l > .93 ? 0xc0ffd7 : 0x36f579;
            if (y > 392 && x > 11 && x < 465) continue;
            box(c, ink, .07 + .53 * l, x, y, 5, 1);
            box(c, ink, .07 + .53 * l, x + (j % 3) * 2, y, 1, 6);
            box(c, ink, .07 + .53 * l, x, y + 4, 4, 1);
        }
    }
    box(c, 0x58ff8e, 1, 28, 590, 13, 5);
    box(c, 0x289f58, .63, 47, 593, 405, 1);
}

static void drawSleeve(Canvas c, CGFloat phase) {
    (void)phase;
    // Perforated negative carrier, with the sleeve in the open gate.
    for (int i = 0; i < 2; ++i) {
        CGFloat x = i ? 395 : 37;
        box(c, 0x0b0a0c, .93, x, 73, 48, 310);
        for (int j = 0; j < 11; ++j)
            box(c, 0xfff2cb, .64, x + 14, 84 + j * 27, 20, 13);
        box(c, 0x0b0a0c, .93, 37, i ? 383 : 64, 406, 9);
    }
    line(c, 0xff9741, 1, 2, 37, 391, 153, 391);
    for (int i = 0; i < 3; ++i)
        diamond(c, 0xffad5f, .84, 221 + 19 * i, 597, 6, 3);
}

static void drawListeningRoom(Canvas c, CGFloat phase) {
    (void)phase;
    // Tonearm and cartridge over the exposed side of the LP.
    line(c, 0x05050a, .7, 11, 444, 75, 397, 242);
    line(c, 0x05050a, .7, 11, 397, 242, 366, 268);
    line(c, 0xaa8153, 1, 9, 442, 72, 395, 237);
    line(c, 0xffebc7, 1, 3, 440, 72, 393, 237);
    line(c, 0xceb68a, 1, 9, 395, 235, 364, 261);
    line(c, 0xffdb96, 1, 16, 379, 247, 355, 268);
    oval(c, 0x0d0b0b, 1, 438, 81, 20, 20);
    oval(c, 0xe4c088, 1, 438, 81, 17, 17);
    oval(c, 0x392d22, 1, 438, 81, 11, 11);
    oval(c, 0xe4c088, 1, 438, 81, 3, 3);
    line(c, 0xffd69d, .68, 1, 28, 392, 452, 392);
    for (int i = 0; i < 6; ++i)
        line(c, 0xf2b964, .85, 5, 27 + i * 13, 607, 40 + i * 13, 587);
}

static void drawAtmospheres(Canvas c, CGFloat phase) {
    // Distant ridges pick up the light from the cover.
    bank(c, 0xb68981, .28, 387, 264, 443, 309);
    bank(c, 0x2d2944, .65, 310, 392, 417, 339);
    bank(c, 0x131725, .62, 391, 403, 283, 369);
    bank(c, 0x090b13, .66, 396, 351, 437, 367);
    for (int i = 0; i < 32; ++i) {
        CGFloat x = scatter(i) * 480, y = 351 + scatter(i + 55) * 40;
        oval(c, 0xffdeaa, .35 + scatter(i + 66) * .59, x, y, 1.2, 1);
    }
    glint(c, 0xffbd77, 64 + 352 * phase, 368, 34);
}

static void drawTypography(Canvas c, CGFloat phase) {
    // Screen print with offset registration and an overrun ink edge.
    box(c, 0xf35832, 1, 0, 211, 480, 9);
    box(c, 0x110f16, .87, 0, 220, 480, 420);
    box(c, 0xf35832, 1, 0, 220, 9, 216 + phase * 166);
    for (int j = 0; j < 16; ++j) {
        CGFloat x = 169 + 19 * j;
        line(c, 0xff7349, 1, 8, x, 197, x + 37, 74);
        line(c, 0xffddab, .82, 2, x + 6, 197, x + 43, 74);
    }
    arc(c, 0xc64b2a, 1, 9, 320, 661, 335, 578, 433, 580, 501, 621);
    arc(c, 0xffd29d, 1, 3, 334, 661, 350, 590, 444, 589, 501, 638);
}

static void drawVisualizers(Canvas c, CGFloat phase) {
    // Two halves of a stereo phase trace under the lenticular cover.
    for (int i = 0; i < 6; ++i) {
        CGFloat y = 391 - i * 1.8;
        Ink hue = i % 2 ? 0x5de5ff : 0xf28aff;
        arc(c, hue, .69, 1.4, 0, y, 99, y, 118, 349 + phase * 12 + i * 6, 240, y);
        arc(c, hue, .69, 1.4, 240, y, 328, 349 + phase * 12 + i * 6, 395, y, 480, y);
    }
    for (int i = 0; i < 21; ++i)
        box(c, i % 5 ? 0xc3a9ff : 0x82f7ff, .72, 79 + 16 * i, 595, 1.5, i % 5 ? 4 : 12);
}

// Card coordinates are 480 x 640. The active caption can fill x=28…452,
// y=404…572. Keep hard edges, flares and patterns outside that rectangle.
// Keep the base art stable across lyric changes. Only the overlay moves.
void SGPortDrawCardArt(Canvas c, const char *theme, unsigned seed) {
    if (!theme) return;
    CGFloat phase = scatter((int)(seed & 65535));
    static const struct {
        const char *name;
        void (*draw)(Canvas, CGFloat);
    } designs[] = {
        {"aquarium", drawAquarium},
        {"tunnel", drawTunnel},
        {"freeway", drawFreeway},
        {"jukebox", drawJukebox},
        {"rain", drawRain},
        {"session", drawSession},
        {"cage", drawCage},
        {"pumpkin", drawPumpkin},
        {"rail", drawRail},
        {"lagoon", drawLagoon},
        {"impact", drawImpact},
        {"bonfire", drawBonfire},
        {"overlook", drawOverlook},
        {"tempo", drawTempo},
        {"dashboard", drawDashboard},
        {"projection", drawProjection},
        {"sietch", drawSietch},
        {"fold", drawFold},
        {"orbit", drawOrbit},
        {"code", drawCode},
        {"Sleeve", drawSleeve},
        {"Listening Room", drawListeningRoom},
        {"Atmospheres", drawAtmospheres},
        {"Typography", drawTypography},
        {"Visualizers", drawVisualizers},
    };
    for (size_t i = 0; i < sizeof(designs) / sizeof(designs[0]); ++i) {
        if (strcmp(theme, designs[i].name) == 0) {
            CGContextSaveGState(c);
            designs[i].draw(c, phase);
            CGContextRestoreGState(c);
            return;
        }
    }
}
