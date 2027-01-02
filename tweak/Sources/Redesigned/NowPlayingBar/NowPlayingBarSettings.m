// The now playing bar's rows of the redesign, the Mini player section of the Player page
// (Redesigned/Player/PlayerSettings.m puts them there).
#import "Redesigned/Kit/SGRFocus.h"
#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Settings/SGModPage.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Navbar/BarTint.h"
#import "Redesigned/Kit/SGRAlbumSample.inc"
#import "NowPlayingBar.h"

BOOL SGRBarAddHidden(void) {
    id shown = SGFlagOverride(SGRBarAddFlag);
    return shown ? ![shown boolValue] : !SGRFocus() && !SGFlag(SGKeyStock, NO);
}

// After an override (the row's own or the All flags page's), so a stored choice wins; read once, as Spotify reads the
// flag at launch, and only in the redesign.
__attribute__((constructor)) static void registerAddForcer(void) {
    SGRegisterFlagForcer(NO, ^id(NSString *key) {
        if (![key isEqualToString:SGRBarAddFlag]) return nil;
        if (!SGRedesignedUI() || SGFlag(SGKeyStock, NO)) return nil;
        return SGRFocus() ? @YES : @NO;
    }, nil);
}

@interface SGRMiniSampleView : UIView
@property (nonatomic) SGRAlbumSample sample;
@property (nonatomic) SGRBarArtists artists;
@property (nonatomic) SGRBarArtworkShape shape;
@property (nonatomic) SGRMiniTintMode tint;
@end

@implementation SGRMiniSampleView
- (void)drawRect:(CGRect)rect {
    drawAlbumSample(self.bounds.size, _sample, ^(CGRect frame) {
        SGVisualMode mode = SGCurrentVisualMode();
        CGFloat radius = mode ? SGRModeSurfaceRadiusFor(mode, SGRModeBar, frame.size.height) : 24;
        UIBezierPath *bar = [UIBezierPath bezierPathWithRoundedRect:frame cornerRadius:radius];
        sampleGlass(bar, self.sample);
        if (mode) {
            CAGradientLayer *plate = SGRModePlateFor(mode, SGRModeBar);
            plate.frame = (CGRect){CGPointZero, frame.size};
            plate.cornerRadius = radius;
            plate.opacity = SGRCinemaBarOpacity();
            CGContextRef ctx = UIGraphicsGetCurrentContext();
            CGContextSaveGState(ctx);
            CGContextTranslateCTM(ctx, frame.origin.x, frame.origin.y);
            [plate renderInContext:ctx];
            CGContextRestoreGState(ctx);
        } else {
            UIColor *color = self.tint == SGRMiniTintCustom ? SGColorRGB(SGRMiniTintRGB()) :
                             self.tint == SGRMiniTintArtwork ? SGColorRGB(sampleCoverRGB) : nil;
            UIColor *film = SGRBarFilmColor(color);
            if (film) { [film setFill]; [bar fill]; }
        }
        CGFloat middle = CGRectGetMidY(frame), right = CGRectGetMaxX(frame) - 30;
        CGRect art = CGRectMake(frame.origin.x + 10, middle - 22, 44, 44);
        CGFloat corner = mode ? SGRModeMiniCoverRadiusFor(mode, art.size.width, frame.size.height) :
                         self.shape == SGRBarArtworkShapeRoundedSquare ? 8 : art.size.width / 2;
        CGContextSaveGState(UIGraphicsGetCurrentContext());
        [[UIBezierPath bezierPathWithRoundedRect:art cornerRadius:corner] addClip];
        [sampleCover() drawInRect:art];
        CGContextRestoreGState(UIGraphicsGetCurrentContext());

        UIColor *ink = SGRBarTextInk(NO);
        if (SGFlag(SGRKeyBarNextButton, !SGRFocus())) {
            sampleSymbol(@"forward.end.fill", right, middle, 19, ink);
            right -= 40;
        }
        sampleSymbol(@"pause.fill", right, middle, 21, mode ? SGRModeTint() : ink);
        if (!SGRBarAddHidden()) {
            right -= 40;
            sampleSavedMark(self.sample.mark, right, middle, SGRBarSelectedInk());
        }
        if (!SGHidden(SGRHideBarConnect)) {
            right -= 40;
            sampleSymbol(@"hifispeaker.and.homepodmini", right, middle, 17, ink);
        }
        CGFloat x = CGRectGetMaxX(art) + 12, width = right - 22 - x;
        BOOL line = self.artists != SGRBarArtistsNone;
        sampleLine(sampleTitle, x, middle - (line ? 9 : 0), width, 15, UIFontWeightSemibold, ink);
        if (line) sampleLine(self.artists == SGRBarArtistsMain ? sampleArtist : sampleArtists,
                             x, middle + 10, width, 13, UIFontWeightRegular, SGRBarTextInk(YES));
    });
}
@end

static UIView *(^miniSample(NSString *key))(NSInteger, CGSize) {
    return ^UIView *(NSInteger index, CGSize size) {
        SGRMiniSampleView *view = [[SGRMiniSampleView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        view.sample = sampleSettings();
        view.contentMode = UIViewContentModeRedraw;
        view.userInteractionEnabled = NO;
        view.artists = [key isEqual:SGRKeyBarArtists] ? index : SGInt(SGRKeyBarArtists, SGRBarArtistsAll);
        view.shape = [key isEqual:SGRKeyBarArtworkShape] ? index :
            SGInt(SGRKeyBarArtworkShape, SGRFocus() ? SGRBarArtworkShapeRoundedSquare : SGRBarArtworkShapeCircle);
        view.tint = [key isEqual:SGRKeyMiniTintMode] ? index : SGInt(SGRKeyMiniTintMode, SGRMiniTintDefault);
        return view;
    };
}

NSArray<SGModRow *> *SGRNowPlayingBarRows(void) {
    NSArray *modes = @[SGL(@"menu.default", @"Default"), SGL(@"settings.player.follows_cover.title", @"Follow the cover"),
                       SGL(@"menu.custom", @"Custom")];
    SGModRow *tint = SGChoiceRow(SGRBarTintTitle(), nil, SGRKeyMiniTintMode, modes, SGRMiniTintDefault);
    tint.chosen = ^(NSInteger mode) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRKeyMiniTintMode object:nil];
    };
    SGModRow *color = SGStatActionRow(modes[SGRMiniTintCustom], nil, ^NSString *{
        return [NSString stringWithFormat:@"#%06lX", (long)SGRMiniTintRGB()];
    }, ^{
        SGPickColor(SGRBarTintTitle(), SGRMiniTintRGB(), ^(NSInteger rgb) {
            SGSetInt(SGRKeyMiniTint, rgb);
            [NSNotificationCenter.defaultCenter postNotificationName:SGRKeyMiniTintMode object:nil];
        });
    });
    color.swatch = ^UIColor *{ return SGColorRGB(SGRMiniTintRGB()); };
    color.visible = ^BOOL { return SGInt(SGRKeyMiniTintMode, SGRMiniTintDefault) == SGRMiniTintCustom; };
    color.searchPrerequisite = tint;
    color.searchRequirement = modes[SGRMiniTintCustom];
    // The tab bar reads the switch as each scroll goes; a bar minimized when it goes off grows back at once.
    SGModRow *minimize = SGSwitchRow(SGL(@"settings.nowplayingbar.minimize.title", @"Minimize while scrolling"), SGL(@"settings.nowplayingbar.minimize.subtitle", @"Between two tabs as a page scrolls down"), SGRKeyNavbarMinimize);
    minimize.defaultOn = !SGRFocus();
    minimize.changed = ^(BOOL on) {
        if (!on) SGRSetTabBarMinimized(NO, NO);
        SGRRefreshTabBar();
    };
    SGModRow *inlineConnect = SGOptionRow(SGL(@"settings.nowplayingbar.device_button.title", @"Device button when minimized"), SGL(@"settings.nowplayingbar.device_button.subtitle", @"Kept on the bar between the tabs"), SGRKeyBarInlineConnect);
    inlineConnect.waitsOn = SGRKeyNavbarMinimize;
    SGModRow *inlineArtist = SGOptionRow(SGL(@"settings.nowplayingbar.inline_artist.title", @"Artist under the title when minimized"), SGL(@"settings.nowplayingbar.inline_artist.subtitle", @"A second line on the bar between the tabs, when it fits"), SGRKeyBarInlineArtist);
    inlineArtist.waitsOn = SGRKeyNavbarMinimize;
    inlineArtist.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *artists = SGChoiceRow(SGL(@"settings.nowplayingbar.artists.title", @"Artists"), nil, SGRKeyBarArtists,
        @[SGL(@"settings.nowplayingbar.artists.all", @"All"), SGL(@"settings.nowplayingbar.artists.main", @"Main artist"),
          SGL(@"settings.nowplayingbar.artists.none", @"None")], SGRBarArtistsAll);
    artists.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *next = SGSwitchRow(SGL(@"settings.nowplayingbar.next_button.title", @"Next button"), SGL(@"settings.nowplayingbar.next_button.subtitle", @"After play on the full mini player"), SGRKeyBarNextButton);
    next.defaultOn = !SGRFocus();
    next.changed = ^(BOOL on) { SGRNowPlayingBarFollowTabBar(); };
    SGModRow *shape = SGChoiceRow(SGL(@"settings.nowplayingbar.artwork_shape.title", @"Artwork shape"), nil, SGRKeyBarArtworkShape,
                                  @[SGL(@"settings.nowplayingbar.artwork_shape.rounded_square", @"Rounded square"), SGL(@"settings.nowplayingbar.artwork_shape.circle", @"Circle")],
                                  SGRFocus() ? SGRBarArtworkShapeRoundedSquare : SGRBarArtworkShapeCircle);
    shape.chosen = ^(NSInteger index) { SGRNowPlayingBarFollowTabBar(); };
    artists.visualPreview = miniSample(SGRKeyBarArtists);
    // Visual modes supply both the film and the cover shape. Keep those two
    // preferences as lists there, since the cards would all look identical.
    if (!SGCurrentVisualMode()) {
        tint.visualPreview = miniSample(SGRKeyMiniTintMode);
        shape.visualPreview = miniSample(SGRKeyBarArtworkShape);
    }
    // Spotify's own flag for the bar's save button, off unless shown (SGRBarAddFlag): a flip stores the override
    // either way, so a stored choice wins over the redesign's default.
    SGModRow *like = SGBlockSwitchRow(SGL(@"settings.nowplayingbar.hide_like.title", @"Like button"), SGRestartNote,
        ^BOOL { return !SGRBarAddHidden(); },
        ^(BOOL on) { SGSetFlagOverride(SGRBarAddFlag, @(on)); });
    like.searchIdentifier = SGRBarAddFlag;
    SGModRow *device = SGShownRow(SGL(@"settings.nowplayingbar.hide_device_button.title", @"Device button"),
        SGL(@"settings.nowplayingbar.hide_device_button.subtitle", @"On the full mini player"), SGRHideBarConnect);
    device.defaultOn = YES;
    NSMutableArray *rows = [NSMutableArray arrayWithObject:minimize];
    if (SGBelowiOS26()) {
        SGModRow *expand = SGSwitchRow(SGL(@"settings.nowplayingbar.expand.title", @"Expand on scroll up"),
            SGL(@"settings.nowplayingbar.expand.subtitle", @"Off: only at the top of the page or on a tap on a tab"), SGRKeyNavbarExpandOnScrollUp);
        expand.waitsOn = SGRKeyNavbarMinimize;
        [rows addObject:expand];
    }
    [rows addObjectsFromArray:@[
        inlineConnect,
        inlineArtist,
        artists,
        next,
        shape,
        tint, color,
        device,
        SGShownRow(SGL(@"settings.nowplayingbar.listening_banner.title", @"“Listening on” banner"), nil, SGHideListeningBanner),
        like,
    ]];
    return rows;
}
