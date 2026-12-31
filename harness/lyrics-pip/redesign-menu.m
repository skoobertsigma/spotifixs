#import "tests.h"
#import "../player/mode-glass.h"
#import "Core/SGVisualMode.h"
// Only the included player menu changes mode. The shared PiP engine stays in its default UI.
static SGVisualMode titleMode;
#define SGCurrentVisualMode() titleMode
#import "../../tweak/Sources/Redesigned/Player/PlayerMenu.m"
#undef SGCurrentVisualMode

// ContextMenu.x's button beside the title, kept with the items it was handed; the title row's buttons are not under test.
// The button stands in the player's window, as Spotify's ⋯ (the test source) does. It is not put in the row: UIKit
// would take the source's stand-in window for a real one as it adds it.
@interface TestMenuButton : UIButton
@property (nonatomic, weak) UIView *spotify;
@end
@implementation TestMenuButton {
    NSInteger _hidingWindow;
}
- (UIWindow *)window { return _hidingWindow > 0 ? nil : self.spotify.window; }
// Lazily attaching UIButton's internal imageView calls _willMoveToWindow: with self.window;
// hide the NSObject stand-in window so UIKit does not send -[UIWindow screen] to it.
- (UIImageView *)imageView {
    _hidingWindow++;
    @try { return [super imageView]; }
    @finally { _hidingWindow--; }
}
@end
static SGRMenuItems menuItems, leadingItems;
static TestMenuButton *button;
static SGRMenuKind menuKind;
UIButton *SGRSystemMenuButtonIn(UIView *host, UIView *spotify, SGRMenuItems lead, SGRMenuItems items, SGRMenuKind kind) {
    if (!button) button = [TestMenuButton buttonWithType:UIButtonTypeSystem];
    button.spotify = spotify;
    leadingItems = [lead copy]; menuItems = [items copy]; menuKind = [kind copy];
    return button;
}
NSString *SGRFireControl(UIControl *control) { return @"not fired"; }
void SGRShowLyricsSync(NSString *track) {}
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *key) { return nil; }
UIColor *SGRPrimary(void) { return UIColor.labelColor; }
NSNotificationName const SGMixDJChangedNotification = @"MixDJChanged";
BOOL SGMixDJOn(void) { return NO; }
UIImage *SGMixDJBadge(BOOL on, CGFloat height) { return nil; }
void SGMixDJShowSheet(void) {}
NSString *SGMixDJMenuSubtitle(void) { return nil; }
BOOL SGMixDJPlayingPick(void) { return NO; }
static BOOL hasTransition;
static NSUInteger transitionOpens;
BOOL SGAutoMixEditorAvailable(void) { return hasTransition; }
NSString *SGAutoMixEditorSubtitle(void) { return @"Saved transition"; }
UIImage *SGAutoMixMark(CGFloat height) { return nil; }
void SGAutoMixShowEditor(void) { transitionOpens++; }
BOOL SGLikePlayingTrack(void) { return NO; }
SGRPlayerAddStyle SGRPlayerAddStyleChosen(void) { return SGRPlayerAddStyleOff; }
UIColor *SGRAccent(void) { return UIColor.systemPurpleColor; }
BOOL SGRPlayerOpenPlaylistPicker(UIButton *more, NSString *uri) { return NO; }
BOOL SGRStarAddOn(void) { return NO; }
UIAction *SGRLyricsSearchAction(NSString *track) {
    return [UIAction actionWithTitle:@"Search Lyrics" image:nil identifier:nil handler:^(UIAction *action) {}];
}
// LyricsStyle.m and PlayerQueue.m: the lyrics style submenu and Playing Next, whose own items are not under test.
UIMenu *SGRLyricsStyleMenu(NSString *title) { return [UIMenu menuWithTitle:title children:@[]]; }
void SGRPlayerShowQueue(UIView *from, BOOL fromBar) {}
void SGShowListeningTools(void) {}
UIMenu *SGLibrarySongMenu(NSString *uri) { return nil; }
void SGBookmarkNow(void) {}
UIMenuElement *SGSongSnoozeMenu(void) { return nil; }
UIAction *SGRImmersiveAction(UIView *source) { return nil; }
// Audio effects owns its settings sheet; this lane exercises the lyrics menu.
void SGDSPShowSettingsSheet(UIView *from) {}
NSString *SGDSPSummary(void) { return @"Off"; }
// ShareCards.m and ArtistBlock.m: the song card and the song block, offered for a song, are not under test.
void SGRShareSongCard(UIView *source) {}
BOOL SGSongBlocked(NSString *uri) { return NO; }
void SGSetSongBlocked(NSString *uri, NSString *title, NSString *artist, BOOL blocked) {}
// Source selection is covered by lyrics-sources' state check; keep the real menu entry in this integration check.
BOOL SGLyricsEnabled(void) { return YES; }
void SGLyricsAskOffers(NSString *track) {}
NSDictionary *SGLyricsOffersSoFar(NSString *track, NSArray **asking) { if (asking) *asking = @[]; return @{}; }
NSString *SGLyricsChosenSource(NSString *track) { return nil; }
void SGLyricsChooseSource(NSString *track, NSString *key) {}
void SGLyricsChooseAutomatic(NSString *track) {}
NSArray *SGLyricsOrder(void) { return @[]; }
SGLyricsProvider *SGLyricsProviderFor(NSString *key) { return nil; }
NSNotificationName const SGLyricsOffersDidChangeNotification = @"harness.offers";
void SGPresentPopover(UIViewController *panel, UIView *from) {}
static SGRPlayerBackgroundKind background;
SGRPlayerBackgroundKind SGRPlayerBackground(void) { return background; }
NSArray *SGRPlayerPrimaryBackgroundNames(void) { return @[@"Still", @"Colors", @"Fluid", @"Animated", @"Visualizer", @"Pure Black", @"Your Photo"]; }
NSArray *SGRVisualiserStyleIDs(void) { return @[@"builtin:cut"]; }
NSArray *SGRVisualiserStyleNames(void) { return @[@"Cut"]; }
NSString *SGRVisualiserStyle(void) { return @"builtin:cut"; }
dispatch_block_t SGRPlayerBackgroundPresentation(UIView *source, BOOL (^current)(UIView *)) { return ^{}; }

static void tap(UIAction *action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button addAction:action forControlEvents:UIControlEventTouchUpInside];
    [button sendActionsForControlEvents:UIControlEventTouchUpInside];
}

// Album themes can switch a live menu button repeatedly without recreating its row.
static void checkMoreSurfaces(void) {
    UIButton *more = [UIButton buttonWithType:UIButtonTypeCustom];
    more.frame = CGRectMake(0, 0, 48, 48);
    [more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
    placeMoreSurface(more, -2, NO, YES);
    UIView *flat = more.subviews.firstObject;
    SGTestAssert(CGRectEqualToRect(flat.frame, CGRectMake(5, 7, 34, 34)) && !flat.userInteractionEnabled,
                 @"the normal fill follows the offset dots");
    placeMoreSurface(more, 0, YES, YES);
    UIView *mode = more.subviews.firstObject;
    SGTestAssert(!flat.superview && CGRectEqualToRect(mode.frame, CGRectMake(6, 6, 36, 36)) && !mode.userInteractionEnabled,
                 @"centered playback glass replaces the smaller fill");
    placeMoreSurface(more, 2, NO, YES);
    SGTestAssert(!mode.superview && more.subviews.firstObject == flat && flat.center.x == 26,
                 @"returning to normal in RTL leaves one mirrored fill");
    placeMoreSurface(more, 0, YES, YES);
    SGTestAssert(!flat.superview && more.subviews.firstObject == mode, @"mode reuses its original glass");
    placeMoreSurface(more, 0, YES, NO);
    SGTestAssert(!mode.superview && !flat.superview && more.currentImage && more.bounds.size.width == 48,
                 @"glass off leaves the glyph and the full tap target");
}

static void checkTitleModeChanges(UIView *title) {
    SGRPlayerHeart *heart = [[SGRPlayerHeart alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    UIControl *save = [UIControl new];
    save.selected = YES;
    heart.nativeAdd = save;
    [heart refreshSaved:nil];
    UIImage *large = [heart imageForState:UIControlStateSelected];
    UIImage *dots = [button imageForState:UIControlStateNormal];
    SGTestAssert(large && [heart.imageView.tintColor isEqual:SGRAccent()], @"normal saved heart uses the accent");
    titleMode = SGModeAurora;
    SGRPlayerMenuInTitleRow(title);
    [heart refreshSaved:nil];
    UIImage *compact = [heart imageForState:UIControlStateSelected];
    SGTestAssert(compact && compact != large && [heart.imageView.tintColor isEqual:SGRModeAccent()] &&
                 [button.tintColor isEqual:SGRModeTint()], @"the same title row takes the mode symbols and colors");
    titleMode = SGModePixelCity;
    [heart refreshSaved:nil];
    SGTestAssert([heart imageForState:UIControlStateSelected] == compact, @"switching colors keeps the compact symbol");
    titleMode = SGModeNormal;
    SGRPlayerMenuInTitleRow(title);
    [heart refreshSaved:nil];
    SGTestAssert([heart imageForState:UIControlStateSelected] != compact && [heart.imageView.tintColor isEqual:SGRAccent()] &&
                 [button.tintColor isEqual:SGRPrimary()] && [button imageForState:UIControlStateNormal] == dots,
                 @"return to normal resets the saved accent and keeps the ellipsis");
    SGSetEnabled(SGRKeyPlayerFollowsCover, YES);
    heart.imageView.tintColor = UIColor.orangeColor;
    titleMode = SGModeAurora;
    [heart refreshSaved:nil];
    SGTestAssert([heart.imageView.tintColor isEqual:UIColor.orangeColor], @"mode changes respect Follow the cover");
    save.selected = NO;
    [heart refreshSaved:nil];
    SGTestAssert([heart.imageView.tintColor isEqual:SGRModeTint()], @"the outline releases the cover tint");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlayerFollowsCover];
    titleMode = SGModeNormal;
}

void SGTestRedesignMenu(void) {
    checkMoreSurfaces();
    SGTestSetTrack(@"spotify:track:menu", nil);
    // The inert window stand-in cannot host the optional header glass.
    SGSetEnabled(SGRKeyPlayerHeaderGlass, NO);
    SGSetEnabled(SGRKeyPlayerLyricLine, NO);
    UIView *source = SGTestSourceView();
    SGRPlayerMenuWatch(source);
    // The title row the ⋯ is put in, as PlayerLyrics.x hands it over, before the menu's items are asked for.
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 48)];
    UIView *title = [UIView new];
    [row addSubview:title];
    SGRPlayerMenuInTitleRow(title);
    checkTitleModeChanges(title);
    SGTestAssert(menuItems != nil, @"redesign ⋯ is put in the title row with the player's items");
    SGTestPiPState(NO, NO, NO);
    NSArray *items = menuItems(button);
    SGTestAssert(items.count == 13 && [((UIAction *)items[11]).title isEqual:@"Lyrics Source"] &&
        [((UIAction *)items.lastObject).identifier isEqual:@"dj"] && [((UIAction *)items[0]).title isEqual:@"Speed, Pitch & Reverb"]
        && [((UIAction *)items[1]).title isEqual:@"Audio effects"]
        && [((UIAction *)items[2]).title isEqual:@"Share Song Card"] && [((UIAction *)items[5]).title isEqual:@"Playing Next"]
        && [((UIAction *)items[6]).identifier isEqual:@"listeningTools"] && [((UIAction *)items[7]).identifier isEqual:@"bookmarkNow"]
        && [((UIAction *)items[8]).title isEqual:@"Search Lyrics"] && [items[9] isKindOfClass:UIMenu.class]
        && [menuKind() isEqual:@"track"],
        @"redesign preserves sound, queue, lyric search, lyric style, background and DJ items");
    UIAction *line = (UIAction *)leadingItems(button).firstObject;
    SGTestAssert([line.identifier isEqual:@"lyricsLine"] && [line.subtitle isEqual:@"Off"],
        @"the player's separate line toggle starts off");
    tap(line);
    UIAction *on = (UIAction *)leadingItems(button).firstObject;
    SGTestAssert(SGHidden(SGRKeyPlayerLyricLine) && [on.subtitle isEqual:@"On"], @"line toggle updates immediately");
    tap(line);
    SGTestAssert(SGHidden(SGRKeyPlayerLyricLine), @"stale menu action cannot invert a newer choice");
    hasTransition = YES;
    NSArray *withTransition = menuItems(button);
    UIAction *transition = (UIAction *)withTransition[12];
    SGTestAssert(withTransition.count == 14 && [transition.identifier isEqual:@"autoMixTransition"] &&
        [transition.subtitle isEqual:@"Saved transition"] && [((UIAction *)withTransition.lastObject).identifier isEqual:@"dj"],
        @"saved transition appears alongside DJ without displacing PiP");
    tap(transition);
    SGTestAssert(transitionOpens == 1, @"transition opens its editor");
    hasTransition = NO;
    for (NSString *subtitle in @[@"Still", @"Colors", @"Fluid", @"Animated", @"Visualizer · Cut", @"Pure Black", @"Your Photo"]) {
        UIAction *item = (UIAction *)menuItems(button)[10];
        SGTestAssert([item.title isEqual:@"Background"] && [item.subtitle isEqual:subtitle], @"live background choice when rebuilding the song menu");
        if (background != SGRPlayerBackgroundPhoto) background++;
    }
    UIAction *pip = items[4];
    SGTestAssert([pip.title isEqual:@"Open lyrics Picture in Picture"] && !(pip.attributes & UIMenuElementAttributesDisabled),
        @"redesign exposes enabled action even when launch flag is off");
    NSUInteger alerts = SGTestDisabledAlerts();
    tap(pip);
    SGTestAssert(SGTestDisabledAlerts() == alerts + 1, @"redesign disabled entry explains activation");
    SGTestPiPState(YES, NO, NO);
    tap((UIAction *)menuItems(button)[4]);
    SGTestAssert(SGLyricsPiPStarting(), @"redesign open invokes user-started shared engine");
    pip = (UIAction *)menuItems(button)[4];
    SGTestAssert([pip.title isEqual:@"Close lyrics Picture in Picture"], @"redesign rebuild labels pending start as close");
    tap(pip);
    SGTestAssert(!SGLyricsPiPStarting(), @"redesign close cancels starting session");
    SGTestPiPState(YES, YES, NO);
    SGTestAssert([((UIAction *)menuItems(button)[4]).title isEqual:@"Close lyrics Picture in Picture"], @"redesign active entry is close");
    SGTestSetTrack(@"spotify:episode:episode", nil);
    tap(on);
    SGTestAssert(SGHidden(SGRKeyPlayerLyricLine) && !leadingItems(button).count,
        @"a stale song menu cannot change the line preference during a podcast");
    items = menuItems(button);
    SGTestAssert(items.count == 5 && [menuKind() isEqual:@"episode"] && [((UIAction *)items[4]).title isEqual:@"Background"] &&
        [((UIAction *)items[4]).subtitle isEqual:@"Your Photo"], @"podcast keeps PiP, Playing Next and Background, and excludes lyric search and style");
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlayerHeaderGlass];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyPlayerLyricLine];
    SGTestPiPState(NO, NO, NO);
}
