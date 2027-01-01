// Player redesign: the ⋯ beside the title, where the Music app has it, opens the system menu (Redesigned/ContextMenu):
// the song's actions first and Retrine's after them. Share, Add to playlist and Add to queue in a row at its top, then
// the title row's own buttons, which the ⋯ takes the place of -- the add button (Save to Your Library, or Change
// Where It's Saved once saved) and Spotify's X when it shows one (feedback_headunit_right_ban_button, "Don't play
// this") -- each fired as a tap on it would be, and each left out while Spotify's rows have its action (Add to Liked
// Songs for a song not saved yet, Hide in this playlist or album). With Star add button on, the add button stays on the
// row as a star (Kit/SGRPlainCheck.x) and the ⋯ stands in the row's end after it, so the menu has no add item. Then
// the rest of Spotify's rows, and then the
// player's own items here, which take over what Speed and pitch's block is on Spotify's sheet:
//
//     Speed, Pitch & Reverb   opens the sliders in a popover from the ⋯ (SGPlayerShowSpeedPitchPanel): speed,
//                             pitch, reverb and Pitch follows speed, as on Spotify's sheet (issue #14)
//     Audio effects           Mod Settings' Audio effects page as a sheet over the player (AudioEffectsPage.h),
//                             what the effects are doing under its name, as Mod Settings' row reads it
//     Share Song Card         a song's cover, title and artist as a picture, through the share sheet (ShareCards.h)
//     Search Lyrics           LRCLIB searched by hand for the song, its pick pinned to it (Redesigned/Lyrics/LyricsTools.h)
//     Background              the background and visualizer controls, without leaving the player
//     Lyrics Source           a song's lyrics from another source than the one the order chose (issue #67), in a
//                             popover from the ⋯ that asks every source and lists each as it answers
//     AutoMix Transition      while AutoMix is on and a song follows: where this song hands over to the next one,
//                             in the editor's sheet (Shared/AutoMix/AutoMixEditor.m)
//     DJ                      for a song: Spotifix's DJ, its switch, its pick and the vibe (Shared/MixDJ/MixDJSheet.m)
//
// The item says under its name what is not as Spotify plays it, so the menu reads as a settings summary.
#import "Redesigned/Kit/SGRPlaybackGlass.h"
#import "Core/SGCore.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/AutoMixMark.h"
#import "Shared/MixDJ/MixDJ.h"
#import "Shared/MixDJ/MixDJBadge.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Settings/SGPageStyle.h"
#import "Player.h"
#import "PlayerLyricLine.h"
#import "Redesigned/Lyrics/LyricsTools.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Core/SGLocalize.h"
#import "Shared/LyricsPiP/LyricsPiP.h"
#import "Shared/CustomVideo/CustomVideo.h"
#import "PlayerQueue.h"
#import "Shared/ListeningTools/ListeningTools.h"
#import "Shared/ListeningTools/LibraryActions.h"
#import "Shared/SongBookmarks/SongBookmarks.h"
#import "PlayerImmersive.h"
#import "PlayerStyles.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import "ShareCards.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/AudioEffects/AudioEffectsPage.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRefinements.h"
#import "Redesigned/Kit/SGRModeFinish.h"
#import "PlayerBackgroundSheet.h"

static __weak UIView *sg_moreButton;
static __weak UIView *sg_menuTitle;
static __weak UIView *sg_spotifyMore;  // Spotify's own ⋯ in the header, whose action brings its sheet up
static UIControl *(^sg_chaptersLive)(void);
static BOOL (^sg_chaptersFire)(void);

NSArray<NSString *> *SGRPlayerMenuIdentity(void) {
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    if (!uri.length) return @[];
    id uid = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    return [uid isKindOfClass:NSString.class] && [uid length] ? @[[uri copy], [uid copy]] : @[[uri copy]];
}

BOOL SGRPlayerMenuAvailableIn(UIWindow *window) {
    UIView *more = sg_moreButton;
    if (!window || !more || more.window != window || CGRectIsEmpty(more.bounds)) return NO;
    for (UIView *v = more; v; v = v.superview) {
        if (v.hidden || v.alpha <= 0.01) return NO;
        if (v == window) break;
    }
    return YES;
}

void SGRPlayerMenuSetChaptersProvider(UIControl *(^live)(void), BOOL (^fire)(void)) {
    sg_chaptersLive = [live copy];
    sg_chaptersFire = [fire copy];
}
// The title row's buttons the ⋯ took the place of: the add button (a UIButton) and the X (an Encore button, a UIControl).
static char kAddKey, kBanKey;
static UIControl *rowControl(UIView *row, NSString *identifier, const void *key) {
    UIView *view = SGRFindByIdentifier(row, identifier, key);
    return [view isKindOfClass:UIControl.class] ? (UIControl *)view : nil;
}

static UIImage *symbol(NSString *name) {
    return [UIImage systemImageNamed:name];
}

static NSString *speedText(double speed) {
    NSString *text = [NSString stringWithFormat:@"%.2f", speed];
    while ([text hasSuffix:@"0"]) text = [text substringToIndex:text.length - 1];
    if ([text hasSuffix:@"."]) text = [text substringToIndex:text.length - 1];
    return [text stringByAppendingString:@"×"];
}

static NSString *semitonesText(float semitones) {
    if (semitones == 0) return @"Original";
    return [NSString stringWithFormat:@"%@%.0f %@", semitones > 0 ? @"+" : @"−", fabsf(semitones), fabsf(semitones) == 1 ? @"Semitone" : @"Semitones"];
}

// While pitch follows a speed that is not normal, the speed sets the pitch and the semitones are not played
// (SGTimePitch.h), so they stand aside, as on the sheet.
static BOOL pitchFollowing(void) {
    return SGPlayerSpeedAllowed() && SGPlayerPitchFollowsSpeed() && SGPlayerSpeed() != 1;
}

// One item for the three, which says what is not as Spotify plays it, or Normal.
static UIAction *soundMenu(__weak UIView *source) {
    NSMutableArray<NSString *> *changed = [NSMutableArray array];
    if (SGPlayerSpeedAllowed() && fabs(SGPlayerSpeed() - 1) >= 0.01) [changed addObject:speedText(SGPlayerSpeed())];
    if (SGPlayerPitchAvailable() && !pitchFollowing() && SGPlayerPitch() != 0) [changed addObject:semitonesText(SGPlayerPitch())];
    if (SGPlayerReverb() > 0) [changed addObject:[NSString stringWithFormat:@"Reverb %.0f%%", SGPlayerReverb()]];
    UIAction *open = [UIAction actionWithTitle:SGL(@"settings.player.sound_menu", @"Speed, Pitch & Reverb") image:symbol(@"slider.horizontal.3") identifier:@"sound"
                                       handler:^(UIAction *action) { SGPlayerShowSpeedPitchPanel(source); }];
    open.subtitle = changed.count ? [changed componentsJoinedByString:@", "] : @"Normal";
    return open;
}

static UIAction *audioEffectsItem(__weak UIView *source) {
    UIAction *open = [UIAction actionWithTitle:SGL(@"settings.main.audio_effects.title", @"Audio effects") image:symbol(@"slider.vertical.3") identifier:@"audioEffects"
                                       handler:^(UIAction *action) { SGDSPShowSettingsSheet(source); }];
    open.subtitle = SGDSPSummary();
    return open;
}

static NSString *sheetKind(void);

static NSString *timingText(NSArray<SGKaraokeLine *> *lines) {
    switch (SGKaraokeLinesTiming(lines)) {
        case SGKaraokeTimingWords: return SGL(@"settings.lyricssources.timing.words", @"Word by word");
        case SGKaraokeTimingLine: return SGL(@"settings.lyricssources.timing.lines", @"Line by line");
        default: return SGL(@"settings.lyricssources.timing.none", @"Not synced");
    }
}

// A row of the panel: a source to pick (nil key: Automatic), or one still asked, or the note that none has lines.
@interface SGRSourceRow : NSObject
@property (nonatomic, copy) NSString *key, *title, *subtitle;
@property (nonatomic) BOOL picked, asking, note;
@end

@implementation SGRSourceRow
@end

// The Lyrics Source panel, a popover from the ⋯ like Speed, Pitch & Reverb's: a menu's submenu ran its rows
// under its own title when scrolled, and could not take a source that answered after it opened. Here the title
// scrolls with the rows, and each answer fills its row in while the panel is open.
@interface SGRLyricsSourcePanel : UITableViewController
@property (nonatomic, copy) NSString *track;
@end

@implementation SGRLyricsSourcePanel {
    NSArray<SGRSourceRow *> *_rows;
}

static const CGFloat kSourcePanelWidth = 300, kSourcePanelMaxHeight = 440;

- (instancetype)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = UIColor.clearColor;
    UILabel *title = [UILabel new];
    title.text = SGL(@"settings.lyricssources.pick.menu", @"Lyrics Source");
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    title.textColor = UIColor.labelColor;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    title.frame = CGRectMake(20, 16, kSourcePanelWidth - 40, ceil(title.font.lineHeight));
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kSourcePanelWidth, CGRectGetMaxY(title.frame) + 6)];
    [header addSubview:title];
    self.tableView.tableHeaderView = header;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(offersChanged:) name:SGLyricsOffersDidChangeNotification object:nil];
    SGLyricsAskOffers(_track);
    [self rebuild];
}

- (void)offersChanged:(NSNotification *)note {
    if ([note.object isEqual:_track]) [self rebuild];
}

// Automatic, checked while nothing is picked and naming what the order chose, then the sources in the order:
// those with lines for the track, the one picked checked, and those still asked with a spinner.
- (void)rebuild {
    NSArray<NSString *> *asking = nil;
    NSDictionary<NSString *, SGLyricsResult *> *offers = SGLyricsOffersSoFar(_track, &asking);
    NSString *current = SGLyricsChosenSource(_track);
    SGRSourceRow *automatic = [SGRSourceRow new];
    automatic.title = SGL(@"settings.lyricssources.pick.automatic", @"Automatic");
    automatic.subtitle = current ? SGL(@"settings.lyricssources.pick.order", @"As the order chooses") : SGLyricsCreditFor(_track);
    automatic.picked = !current;
    NSMutableArray<SGRSourceRow *> *rows = [NSMutableArray arrayWithObject:automatic];
    for (NSString *key in SGLyricsOrder()) {
        SGLyricsResult *offer = offers[key];
        BOOL out = [asking containsObject:key];
        if (!offer && !out) continue;
        SGRSourceRow *row = [SGRSourceRow new];
        row.key = key;
        row.title = SGLyricsProviderFor(key).name;
        row.subtitle = offer ? timingText(offer.karaokeLines) : SGL(@"settings.lyricssources.offers.loading", @"Asking…");
        row.asking = !offer;
        row.picked = offer && [key isEqualToString:current];
        [rows addObject:row];
    }
    if (rows.count == 1) {
        SGRSourceRow *none = [SGRSourceRow new];
        none.title = SGL(@"settings.lyricssources.offers.empty", @"No Source Has Lyrics");
        none.note = YES;
        [rows addObject:none];
    }
    _rows = rows;
    [self.tableView reloadData];
    [self.tableView layoutIfNeeded];
    self.preferredContentSize = CGSizeMake(kSourcePanelWidth, MIN(self.tableView.contentSize.height, kSourcePanelMaxHeight));
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _rows.count;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGRSourceRow *row = _rows[path.row];
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"source"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"source"];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = row.title;
    content.secondaryText = row.subtitle;
    BOOL dim = row.asking || row.note;
    content.textProperties.color = dim ? UIColor.secondaryLabelColor : UIColor.labelColor;
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    cell.contentConfiguration = content;
    cell.backgroundColor = UIColor.clearColor;
    cell.tintColor = UIColor.labelColor;
    cell.selectionStyle = dim ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    cell.accessoryType = row.picked ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    UIActivityIndicatorView *spinner = nil;
    if (row.asking) {
        spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
    }
    cell.accessoryView = spinner;
    cell.accessibilityTraits = dim ? UIAccessibilityTraitNotEnabled : UIAccessibilityTraitButton | (row.picked ? UIAccessibilityTraitSelected : 0);
    return cell;
}

- (NSIndexPath *)tableView:(UITableView *)table willSelectRowAtIndexPath:(NSIndexPath *)path {
    SGRSourceRow *row = _rows[path.row];
    return row.asking || row.note ? nil : path;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    SGRSourceRow *row = _rows[path.row];
    if (row.key) SGLyricsChooseSource(_track, row.key);
    else SGLyricsChooseAutomatic(_track);
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

static NSString *lyricsMenuTrack(void) {
    NSString *track = SGKaraokePlayingTrack();
    if (!SGLyricsEnabled() || !track.length || [sheetKind() isEqualToString:@"episode"]) return nil;
    return track;
}

static UIAction *lyricsSourceItem(NSString *track, __weak UIView *anchor) {
    NSArray *identity = SGRPlayerMenuIdentity();
    UIAction *open = [UIAction actionWithTitle:SGL(@"settings.lyricssources.pick.menu", @"Lyrics Source") image:symbol(@"quote.bubble") identifier:@"lyricsSource" handler:^(UIAction *action) {
        if (![identity isEqual:SGRPlayerMenuIdentity()] || ![track isEqual:SGKaraokePlayingTrack()]) return;
        SGRLyricsSourcePanel *panel = [SGRLyricsSourcePanel new];
        panel.track = track;
        panel.preferredContentSize = CGSizeMake(kSourcePanelWidth, 200);
        SGPresentPopover(panel, anchor);
    }];
    open.subtitle = SGLyricsCreditFor(track);
    return open;
}

UIMenu *SGRPlayerLyricsHoldMenu(UIView *glyph) {
    NSString *track = lyricsMenuTrack();
    if (!track) return nil;
    NSArray *identity = SGRPlayerMenuIdentity();
    UIAction *sync = [UIAction actionWithTitle:SGL(@"settings.lyricstools.menu.sync", @"Sync") image:symbol(@"timer") identifier:nil
                                       handler:^(UIAction *action) {
        if ([identity isEqual:SGRPlayerMenuIdentity()] && [track isEqual:SGKaraokePlayingTrack()]) SGRShowLyricsSync(track);
    }];
    return [UIMenu menuWithChildren:@[lyricsSourceItem(track, glyph), sync]];
}

static NSArray<UIMenuElement *> *playerItems(__weak UIButton *button) {
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray arrayWithObjects:soundMenu(button), audioEffectsItem(button), nil];
    SPTPlayerTrack *track = SGPlayerState().track;
    NSArray *identity = SGRPlayerMenuIdentity();
    NSString *uri = identity.firstObject;
    if ([uri hasPrefix:@"spotify:track:"]) {
        // The song as a picture to share: its cover, title and artist (ShareCards.h).
        [items addObject:[UIAction actionWithTitle:SGL(@"settings.player.song_card.menu", @"Share Song Card") image:symbol(@"photo.on.rectangle")
                                        identifier:@"songCard" handler:^(UIAction *action) {
            if ([identity isEqual:SGRPlayerMenuIdentity()]) SGRShareSongCard(button);
        }]];
        BOOL blocked = SGSongBlocked(uri);
        NSString *title = track.trackTitle;
        NSString *artist = track.artistName;
        UIAction *block = [UIAction actionWithTitle:blocked ? SGL(@"settings.songblock.unblock", @"Unblock This Song") : SGL(@"settings.songblock.block", @"Block This Song")
                                              image:symbol(blocked ? @"hand.raised.slash" : @"hand.raised") identifier:@"blockSong"
                                            handler:^(UIAction *action) {
            if ([identity isEqual:SGRPlayerMenuIdentity()] && SGSongBlocked(uri) == blocked)
                SGSetSongBlocked(uri, title, artist, !blocked);
        }];
        if (!blocked) block.attributes = UIMenuElementAttributesDestructive;
        UIMenuElement *snooze = SGSongSnoozeMenu();
        if (snooze) [items addObject:snooze];
        [items addObject:block];
    }
    [items addObject:[UIAction actionWithTitle:SGLyricsPiPMenuTitle() image:symbol(@"pip") identifier:@"lyricsPiP"
        handler:^(UIAction *action) { if ([identity isEqual:SGRPlayerMenuIdentity()]) SGLyricsPiPToggle(button); }]];
    // What plays after this, a song's or an episode's (PlayerQueue.m).
    [items addObject:[UIAction actionWithTitle:SGL(@"settings.player.queue.menu", @"Playing Next") image:symbol(@"list.bullet") identifier:@"queue"
        handler:^(UIAction *action) { if ([identity isEqual:SGRPlayerMenuIdentity()]) SGRPlayerShowQueue(button, NO); }]];
    if ([uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"]) {
        [items addObject:[UIAction actionWithTitle:SGL(@"settings.listening.title", @"Listening tools")
            image:symbol(@"music.note.list") identifier:@"listeningTools" handler:^(UIAction *action) {
                if ([identity isEqual:SGRPlayerMenuIdentity()]) SGShowListeningTools();
            }]];
        [items addObject:[UIAction actionWithTitle:SGL(@"bookmarks.add", @"Bookmark this moment")
            image:symbol(@"bookmark") identifier:@"bookmarkNow" handler:^(UIAction *action) {
                if ([identity isEqual:SGRPlayerMenuIdentity()]) SGBookmarkNow();
            }]];
        UIAction *styles = SGRPlayerStylesAction(button);
        if (styles) [items addObject:styles];
        UIAction *immersive = SGRImmersiveAction(button);
        if (immersive) [items addObject:immersive];
        UIMenu *library = SGLibrarySongMenu(uri);
        if (library) [items addObject:library];
    }
    // Not for a podcast: LRCLIB has songs.
    NSString *lyrics = [SGKaraokePlayingTrack() copy];
    UIAction *search = [sheetKind() isEqualToString:@"episode"] ? nil : SGRLyricsSearchAction(lyrics);
    if (search) {
        UIAction *open = [UIAction actionWithTitle:search.title image:search.image identifier:search.identifier handler:^(UIAction *action) {
            if ([identity isEqual:SGRPlayerMenuIdentity()] && [lyrics isEqual:SGKaraokePlayingTrack()]) [button sendAction:search];
        }];
        open.subtitle = search.subtitle;
        open.attributes = search.attributes;
        open.state = search.state;
        [items addObject:open];
    }
    if (![sheetKind() isEqualToString:@"episode"])
        [items addObject:SGRLyricsStyleMenu(SGL(@"settings.lyricsstyle.menu", @"Lyrics Style"))];
    __weak UIView *row = button.superview;
    dispatch_block_t present = SGRPlayerBackgroundPresentation(button, ^BOOL(UIView *source) { return row && source.superview == row; });
    UIAction *background = [UIAction actionWithTitle:SGL(@"settings.player.background.a11y", @"Background") image:symbol(@"photo")
        identifier:@"background" handler:^(UIAction *action) { present(); }];
    SGRPlayerBackgroundKind kind = SGRPlayerBackground();
    NSString *name = SGRPlayerPrimaryBackgroundNames()[kind];
    background.subtitle = kind == SGRPlayerBackgroundVisualiser ? [NSString stringWithFormat:@"%@ · %@", name,
        SGRVisualiserStyleNames()[[SGRVisualiserStyleIDs() indexOfObject:SGRVisualiserStyle()]]] : name;
    UIMenu *video = [SGCustomVideos() menuFrom:button sheet:nil];
    if (video) [items addObject:video];
    [items addObject:background];
    NSString *lyricsTrack = lyricsMenuTrack();
    if (lyricsTrack) [items addObject:lyricsSourceItem(lyricsTrack, button)];
    // Identified, as every item here is, for the menu's layout (MenuLayout.m): a custom layout places items by it.
    if (SGAutoMixEditorAvailable()) {
        UIAction *transition = [UIAction actionWithTitle:SGL(@"menu.automix_transition", @"AutoMix transition") image:SGAutoMixMark(14) identifier:@"autoMixTransition"
                                                 handler:^(UIAction *action) { SGAutoMixShowEditor(); }];
        transition.subtitle = SGAutoMixEditorSubtitle();
        [items addObject:transition];
    }
    // Spotifix's DJ, for any song: its switch, what it picked and the vibe, in its sheet (Shared/MixDJ).
    if ([sheetKind() isEqualToString:@"track"]) {
        UIAction *dj = [UIAction actionWithTitle:SGL(@"menu.dj", @"DJ") image:SGMixDJBadge(SGMixDJOn(), 20) identifier:@"dj"
                                         handler:^(UIAction *action) { SGMixDJShowSheet(); }];
        dj.subtitle = SGMixDJMenuSubtitle();
        [items addObject:dj];
    }
    return items;
}

// What the player is playing, from its URI (spotify:track:…, spotify:episode:…, spotify:local:…): a podcast's
// sheet has other rows than a song's.
static NSString *sheetKind(void) {
    NSArray<NSString *> *parts = [SGURIString(SGPlayerState().track.URI) componentsSeparatedByString:@":"];
    return parts.count > 2 ? parts[1] : @"";
}

#pragma mark - the title row's buttons

// Whether Spotify shows `button`: neither it nor a view above it in `row` hidden. Its slot's alpha is the mod's (the ⋯
// is drawn in its place), so alpha is not asked.
static BOOL shownBySpotify(UIView *button, UIView *row) {
    if (!button.window || button.bounds.size.width < 1) return NO;
    for (UIView *view = button; view && view != row; view = view.superview) {
        if (view.hidden) return NO;
    }
    return YES;
}

static UIAction *titleRowAction(UIControl *button, NSString *title, NSString *symbol, NSString *slot) {
    NSArray *identity = SGRPlayerMenuIdentity();
    BOOL selected = button.selected;
    __weak UIControl *source = button;
    UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:symbol] identifier:slot
                                         handler:^(UIAction *picked) {
        UIControl *control = source;
        if ([identity isEqual:SGRPlayerMenuIdentity()] && control.window && control.enabled && control.selected == selected)
            SGRFireControl(control);
    }];
    if (!button.enabled) action.attributes = UIMenuElementAttributesDisabled;
    return action;
}

// The native Add button reports membership in any playlist. Its selection colours
// the heart, but never determines what a tap does. A tap can only add to Liked Songs.
@interface SGRPlayerHeart : UIButton <SGPlayerStateObserver>
@property (nonatomic, weak) UIView *titleElement;
@property (nonatomic, weak) UIButton *more;
@property (nonatomic, weak) UIControl *nativeAdd;
@property (nonatomic, copy) NSString *displayedURI;
@property (nonatomic, copy) NSString *pressedURI;
@end

// The default action in a visual mode uses the existing Like button and
// playlist picker. A chosen Add style (including legacy Off) always wins.
static BOOL modeStar(void) {
    static BOOL star;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        star = ![defaults objectForKey:SGRKeyPlayerAddStyle]
            && ![defaults objectForKey:SGRKeyPlayerStarAdd];
    });
    return star && SGCurrentVisualMode();
}

static NSString *heartTrack(void) {
    NSString *uri = SGURIString(SGPlayerState().track.URI);
    if (![uri hasPrefix:@"spotify:track:"] || uri.length <= @"spotify:track:".length) return nil;
    if (!modeStar() && SGRPlayerAddStyleChosen() == SGRPlayerAddStyleEchoHeart && !SGMixDJPlayingPick()) return nil;
    return uri;
}

@implementation SGRPlayerHeart {
    CGFloat _symbolSize;
    BOOL _star;
    UIColor *_savedInk;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = SGRPlayerHeartIdentifier;
    self.accessibilityLabel = SGL(@"player.heart.like", @"Add to Liked Songs");
    self.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc]
        initWithName:SGL(@"settings.context_menu.quick.add_to_playlist", @"Add to Playlist")
        target:self selector:@selector(choosePlaylist:)]];
    [self addTarget:self action:@selector(pressed) forControlEvents:UIControlEventTouchDown];
    [self addTarget:self action:@selector(released) forControlEvents:UIControlEventTouchUpInside];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)];
    hold.minimumPressDuration = 0.45;
    [self addGestureRecognizer:hold];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshTrack:) name:SGMixDJChangedNotification object:nil];
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)refreshTrack:(NSNotification *)note {
    if (!self.window || self.titleElement.superview != self.superview) return;
    NSString *uri = heartTrack();
    if (uri == _displayedURI || [uri isEqualToString:_displayedURI]) return;
    SGRPlayerMenuInTitleRow(self.titleElement);
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self refreshTrack:nil];
}

- (void)refreshSaved:(NSNotification *)note {
    if (note && note.object != self.nativeAdd) return;
    BOOL saved = self.nativeAdd.isSelected;
    BOOL mode = SGCurrentVisualMode() != SGModeNormal;
    BOOL star = modeStar();
    CGFloat points = mode ? 17 : 22;
    if (_symbolSize != points || _star != star) {
        _symbolSize = points;
        _star = star;
        UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:points weight:UIImageSymbolWeightMedium];
        [self setImage:[UIImage systemImageNamed:star ? @"star" : @"heart" withConfiguration:size] forState:UIControlStateNormal];
        [self setImage:[UIImage systemImageNamed:star ? @"star.fill" : @"heart.fill" withConfiguration:size] forState:UIControlStateSelected];
    }
    if (self.selected != saved) self.selected = saved;
    UIImageView *glyph = self.imageView;
    BOOL painted = [glyph.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier];
    // Follow the cover can repaint the saved mark between passes. Only replace
    // our own previous accent when the visual mode changes underneath it.
    if (saved && painted && _savedInk && ![glyph.tintColor isEqual:_savedInk] && SGHidden(SGRKeyPlayerFollowsCover)) return;
    UIColor *ink = saved ? (mode ? SGRModeAccent() : SGRAccent()) : (mode ? SGRModeTint() : SGRPrimary());
    if (![glyph.tintColor isEqual:ink]) glyph.tintColor = ink;
    _savedInk = saved ? ink : nil;
    if (painted != saved) glyph.accessibilityIdentifier = saved ? SGRPlainCheckIdentifier : nil;
}

- (void)setNativeAdd:(UIControl *)nativeAdd {
    if (_nativeAdd == nativeAdd) return;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:SGRPlayerSaveDidChangeNotification object:nil];
    _nativeAdd = nativeAdd;
    if (nativeAdd) [center addObserver:self selector:@selector(refreshSaved:) name:SGRPlayerSaveDidChangeNotification object:nativeAdd];
}

- (BOOL)matches:(NSString *)uri {
    return self.window && !self.hidden && self.more.superview == self.superview &&
        [uri isEqualToString:self.displayedURI] && [uri isEqualToString:heartTrack()];
}

- (BOOL)openPicker:(NSString *)uri {
    if (![self matches:uri]) return NO;
    if (SGRPlayerOpenPlaylistPicker(self.more, uri)) return YES;
    // An already-saved song can open Saved In if Spotify has no menu source.
    if (!sg_spotifyMore.window && self.nativeAdd.enabled && self.nativeAdd.isSelected) {
        SGRFireControl(self.nativeAdd);
        return YES;
    }
    return [self.more accessibilityActivate];
}

- (BOOL)choosePlaylist:(UIAccessibilityCustomAction *)action {
    return [self openPicker:self.displayedURI];
}

- (BOOL)like:(NSString *)uri {
    if (![self matches:uri]) return NO;
    if (!SGLikePlayingTrack()) return [self openPicker:uri];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    return YES;
}

- (BOOL)accessibilityActivate {
    return [self like:self.displayedURI];
}

- (void)pressed {
    self.pressedURI = self.displayedURI;
}

- (void)released {
    NSString *uri = self.pressedURI;
    self.pressedURI = nil;
    [self like:uri];
}

- (void)held:(UILongPressGestureRecognizer *)hold {
    if (hold.state != UIGestureRecognizerStateBegan) return;
    NSString *uri = self.pressedURI;
    self.pressedURI = nil;
    [self openPicker:uri];
}

@end

// The add button, named for what its tap does: an unsaved song's saves it (where, Spotify decides), a saved one's
// opens Spotify's Saved in sheet to change where it is saved. Spotify marks a saved song by selecting the button, in
// any playlist, so the selection is not read as Liked Songs (Spotify's Like row in the menu is its own). Its glyph is
// Spotify's plus or circled tick. Left out with Star add button on, the button then on the row itself. Then
// Spotify's X, in Spotify's words, while Spotify shows it. Each fires its button, and stands aside for Spotify's row
// that does the same.
static NSArray<UIMenuElement *> *titleRowItems(UIButton *button) {
    NSMutableArray<UIMenuElement *> *items = [NSMutableArray array];
    UIView *row = button.superview;
    UIControl *add = rowControl(row, @"Components.UI.AddToButton", &kAddKey);
    UIControl *ban = SGHidden(SGRKeyPlayerHideDislike) ? nil : rowControl(row, SGRPlayerDislikeIdentifier, &kBanKey);
    if (add && (!SGRStarAddOn() || SGRPlayerHeartIn(row)) && shownBySpotify(add, row)) {
        BOOL saved = add.isSelected;
        NSString *title = saved ? SGL(@"player.menu.add.saved", @"Change Where It's Saved") : SGL(@"player.menu.add.save", @"Save to Your Library");
        [items addObject:titleRowAction(add, title, saved ? @"checkmark.circle.fill" : @"plus.circle", @"save")];
    }
    if (ban && shownBySpotify(ban, row) && ban.accessibilityLabel.length)
        [items addObject:titleRowAction(ban, ban.accessibilityLabel, @"xmark.circle", @"hide")];
    // Spotify's own Lyrics switch controls its preview. Surface the player's
    // separate line switch even when Spotify has no preview row for this track.
    if ([sheetKind() isEqual:@"track"]) {
        NSArray *track = SGRPlayerMenuIdentity();
        BOOL on = SGHidden(SGRKeyPlayerLyricLine);
        UIAction *line = [UIAction actionWithTitle:SGL(@"settings.player.lyric_line.title", @"Lyrics Line")
            image:symbol(@"text.quote") identifier:@"lyricsLine" handler:^(UIAction *picked) {
                if (![track isEqual:SGRPlayerMenuIdentity()] || SGHidden(SGRKeyPlayerLyricLine) != on) return;
                SGSetEnabled(SGRKeyPlayerLyricLine, !on);
                [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerLyricLineChangedNotification object:nil];
            }];
        line.subtitle = on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        [items addObject:line];
    }
    UIControl *chapters = sg_chaptersLive ? sg_chaptersLive() : nil;
    NSArray *identity = chapters ? SGRPlayerMenuIdentity() : nil;
    if (identity.count) {
        NSString *title = chapters.accessibilityLabel.length ? chapters.accessibilityLabel
            : ([chapters isKindOfClass:UIButton.class] && ((UIButton *)chapters).currentTitle.length ? ((UIButton *)chapters).currentTitle
            : SGL(@"menu.chapters", @"Chapters"));
        UIAction *action = [UIAction actionWithTitle:title image:[UIImage systemImageNamed:@"list.bullet"] identifier:@"chapters"
                                             handler:^(UIAction *picked) {
                                                 if (![identity isEqual:SGRPlayerMenuIdentity()]) return;
                                                 if (sg_chaptersFire) sg_chaptersFire();
                                             }];
        [items addObject:action];
    }
    return items;
}

static SGRMenuItems sg_leadItems = ^NSArray<UIMenuElement *> *(UIButton *button) { return titleRowItems(button); };
static SGRMenuItems sg_playerItems = ^NSArray<UIMenuElement *> *(UIButton *button) { return playerItems(button); };
static SGRMenuKind sg_kind = ^NSString *{ return sheetKind(); };

void SGRPlayerMenuWatch(UIView *button) {
    sg_spotifyMore = button;
    UIView *host = sg_moreButton.superview;
    if (host) SGRSystemMenuButtonIn(host, button, sg_leadItems, sg_playerItems, sg_kind);
}

// Keep the three dots legible without competing with the track title or the footer icons.
static const CGFloat kMoreGlyphSize = 18;
static char kMoreSurfaceKey;
// The slot the ⋯ takes in the row's end, where the row has no add button or keeps it for the star: Spotify's add
// button's own size.
static const CGFloat kMoreSlot = 48;
// The Music app's ⋯ stands this much nearer the title than the slot's middle puts it: measured over two animated covers
// (402 by 874 pt), its dots end 39.3 pt in from the screen's trailing edge, where the slot's ended 37.3.
static const CGFloat kMoreTowardTitle = 2;

// Reuse the same glass as the header. The control still owns the whole
// target, including taps outside the smaller visible circle.
static void placeModeSurface(UIControl *button, BOOL visible) {
    if (!button) return;
    static char glassKey;
    if (visible) SGRPlaybackGlassInside(button, &glassKey, CGSizeMake(36, 36));
    else [objc_getAssociatedObject(button, &glassKey) removeFromSuperview];
}

// A track or schedule can change the mode while the same button stays mounted.
// Detach the offset 34 pt fill before showing centered glass, and vice versa.
static void placeMoreSurface(UIButton *button, CGFloat offset, BOOL mode, BOOL glass) {
    UIView *surface = objc_getAssociatedObject(button, &kMoreSurfaceKey);
    if (mode || !glass) [surface removeFromSuperview];
    placeModeSurface(button, mode && glass);
    if (mode || !glass) return;
    if (!surface) {
        surface = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 34, 34)];
        surface.layer.cornerRadius = 17;
        surface.userInteractionEnabled = NO;
        surface.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(button, &kMoreSurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.subviews.firstObject != surface) [button insertSubview:surface atIndex:0];
    surface.center = CGPointMake(CGRectGetMidX(button.bounds) + offset, CGRectGetMidY(button.bounds));
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled();
    surface.backgroundColor = solid ? [UIColor colorWithWhite:0.2 alpha:1] : [UIColor colorWithWhite:1 alpha:0.13];
}

// `button`'s slot in `row`: the arranged view holding it (Spotify's ElementView).
static UIView *slotIn(UIView *button, UIView *row) {
    UIView *slot = button;
    while (slot && slot.superview != row) slot = slot.superview;
    return slot;
}

// The slot, not the button, is put away: Spotify gives the add button its alpha back as it redraws its state (9.2.0
// simulator, 2026-11-18), and leaves the slot's to its hidden flag.
static void hideForMore(UIView *slot) {
    if (slot.alpha != 0) slot.alpha = 0;
    if (!slot.accessibilityElementsHidden) slot.accessibilityElementsHidden = YES;
}

// PlayerTitle can translate either button to the other side of a centered
// title. Lay out its underlying slot without resetting that translation.
static BOOL setActionSlot(UIView *button, CGRect frame) {
    CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    BOOL resized = !CGSizeEqualToSize(button.bounds.size, frame.size);
    if (!resized && CGPointEqualToPoint(button.center, center)) return NO;
    if (resized) button.bounds = (CGRect){button.bounds.origin, frame.size};
    button.center = center;
    return YES;
}

BOOL SGRStyleSongSaved(void) {
    UIView *row = sg_menuTitle.superview;
    return row.window && rowControl(row, @"Components.UI.AddToButton", &kAddKey).isSelected;
}

void SGRPlayerMenuInTitleRow(UIView *title) {
    UIView *row = title.superview;
    if (!row) return;
    [row layoutIfNeeded];
    UIControl *add = rowControl(row, @"Components.UI.AddToButton", &kAddKey);
    UIControl *ban = rowControl(row, SGRPlayerDislikeIdentifier, &kBanKey);
    UIButton *more = SGRSystemMenuButtonIn(row, sg_spotifyMore, sg_leadItems, sg_playerItems, sg_kind);
    if (!more) return;
    BOOL mode = SGCurrentVisualMode() != SGModeNormal;
    BOOL created = (sg_moreButton != more);
    sg_menuTitle = title;
    if (created) {
        sg_moreButton = more;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            [NSNotificationCenter.defaultCenter addObserverForName:SGVisualModeDidChange object:nil queue:nil usingBlock:^(NSNotification *note) {
                UIView *live = sg_menuTitle;
                if (live.window && live.superview == sg_moreButton.superview) SGRPlayerMenuInTitleRow(live);
            }];
        });
        UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:kMoreGlyphSize weight:UIImageSymbolWeightSemibold];
        [more setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:size] forState:UIControlStateNormal];
        SGLog(@"redesign player: the ⋯ beside the title, %@%@", !add ? @"in place of no add button"
              : SGRStarAddOn() ? @"in the row's end after the add button" : @"in place of the add button",
              ban ? @" and Spotify's X" : @"");
    }
    UIColor *tint = mode ? SGRModeTint() : SGRPrimary();
    if (![more.tintColor isEqual:tint]) more.tintColor = tint;
    SGRPlayerAddStyle style = SGRPlayerAddStyleChosen();
    BOOL heartStyle = style == SGRPlayerAddStyleHeart || style == SGRPlayerAddStyleEchoHeart;
    SGRPlayerHeart *heart = nil;
    NSString *uri = nil;
    if (heartStyle) {
        heart = (SGRPlayerHeart *)SGRPlayerHeartIn(row);
        if (!heart) {
            heart = [[SGRPlayerHeart alloc] initWithFrame:CGRectZero];
            [row addSubview:heart];
        }
        heart.titleElement = title;
        heart.more = more;
        heart.nativeAdd = add;
        if (row.bounds.size.width >= 2 * kMoreSlot + 92) uri = heartTrack();
        if (![heart.displayedURI isEqualToString:uri]) heart.pressedURI = nil;
        heart.displayedURI = uri;
        [heart refreshSaved:nil];
    }
    BOOL visibilityChanged = heart && (heart.hidden != (uri == nil));
    if (visibilityChanged) heart.hidden = !uri;
    UIView *slot = (!SGRStarAddOn() || heartStyle) ? slotIn(add, row) : nil;
    UIView *banSlot = slotIn(ban, row);
    if (slot) hideForMore(slot);
    // Keep More at the same trailing edge as Echo hands off to a regular track.
    // The arranged slot can still be at its previous position for this layout pass.
    if (heartStyle) slot = nil;
    if (banSlot) hideForMore(banSlot);
    // In the add button's slot, else the row's trailing one, PlayerTitle.x holding the row's arranged views in before it.
    CGRect frame;
    if (!mode && slot && !slot.hidden && slot.bounds.size.width >= 1) {
        frame = slot.frame;
    } else {
        BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGRect bounds = row.bounds;
        frame = CGRectMake(rtl ? CGRectGetMinX(bounds) : CGRectGetMaxX(bounds) - kMoreSlot, CGRectGetMidY(bounds) - kMoreSlot / 2, kMoreSlot, kMoreSlot);
    }
    BOOL rtl = row.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    // Compact add-button slots can be as small as their icon. Grow around their center, with title layout
    // using the resulting frame to reserve room for the hit target.
    frame = CGRectInset(frame, MIN(0, (frame.size.width - 44) / 2), MIN(0, (frame.size.height - 44) / 2));
    CGFloat offset = mode ? 0 : rtl ? kMoreTowardTitle : -kMoreTowardTitle;
    more.imageView.transform = CGAffineTransformMakeTranslation(offset, 0);
    BOOL moved = setActionSlot(more, frame);
    BOOL glass = SGEnabled(SGRKeyPlayerHeaderGlass);
    placeMoreSurface(more, offset, mode, glass);
    placeModeSurface(add, mode && glass && !heartStyle && SGRStarAddOn());
    if (uri) {
        CGRect heartFrame = CGRectOffset(frame, rtl ? kMoreSlot : -kMoreSlot, 0);
        moved |= setActionSlot(heart, heartFrame);
    }
    placeModeSurface(heart, mode && glass && uri != nil);
    if (created || moved || visibilityChanged) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGRPlayerTitleMenuDidUpdateNotification object:row];
    }
}
