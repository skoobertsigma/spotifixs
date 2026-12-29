#import "AlbumThemes.h"
#import "AlbumThemeRules.h"
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ModeSchedule/ModeSchedule.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

@interface SPTPlayerTrack (SGAlbumThemeIdentity)
@property (nonatomic, readonly) id albumURI;
@end

static NSString *text(id value) {
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static NSDictionary *metadata(SPTPlayerTrack *song) {
    id tags = [song respondsToSelector:@selector(metadata)] ? song.metadata : nil;
    return [tags isKindOfClass:NSDictionary.class] ? tags : nil;
}

static NSString *albumURI(SPTPlayerState *state) {
    SPTPlayerTrack *song = state.track;
    if (!song) return nil;
    NSString *album = SGTrackAlbumURI(song);
    if (!SGSpotifyValidURI(album, @"album") && [song respondsToSelector:@selector(albumURI)])
        album = SGURIString(song.albumURI);
    NSString *context = SGURIString(state.contextURI);
    NSString *provider = [song respondsToSelector:@selector(provider)] ? song.provider : nil;
    NSDictionary *tags = metadata(song);
    switch (SGThemeAlbumForSong([SGURIString(song.URI) hasPrefix:@"spotify:track:"],
                                SGSpotifyValidURI(album, @"album"), SGSpotifyValidURI(context, @"album"),
                                [provider isEqual:@"queue"] || [tags[@"is_queued"] description].boolValue,
                                [provider isEqual:@"autoplay"] || [tags[@"autoplay.is_autoplay"] description].boolValue)) {
        case SGThemeTrackAlbum: return album;
        case SGThemeContextAlbum: return context;
        case SGThemeNoAlbum: return nil;
    }
}

static NSDictionary *assignments(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return nil;
    id albums = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyAlbumThemes][account.key];
    return [albums isKindOfClass:NSDictionary.class] ? albums : nil;
}

static NSInteger themeMode(id record) {
    NSNumber *mode = [record isKindOfClass:NSDictionary.class] ? record[@"mode"] : nil;
    if (![mode isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)mode) == CFBooleanGetTypeID()) return -1;
    return SGAlbumThemeMode(mode.doubleValue, SGModeCount);
}

NSInteger SGAlbumThemeForState(SPTPlayerState *state) {
    NSDictionary *albums = assignments(SGAccountScope.current);
    if (!albums.count) return -1;
    NSString *uri = albumURI(state);
    return uri ? themeMode(albums[uri]) : -1;
}

static void setTheme(SGAccountScope *account, NSString *uri, NSString *title, NSString *artist, NSInteger mode) {
    // Menus can survive an account change. Never carry the selection over.
    if (!account.key.length || account != SGAccountScope.current || !SGSpotifyValidURI(uri, @"album") ||
        mode < -1 || mode >= SGModeCount) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableDictionary *all = [defaults dictionaryForKey:SGKeyAlbumThemes].mutableCopy ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *albums = [all[account.key] isKindOfClass:NSDictionary.class]
        ? [all[account.key] mutableCopy] : [NSMutableDictionary dictionary];
    if (mode < 0) [albums removeObjectForKey:uri];
    else albums[uri] = @{@"mode":@(mode), @"title":text(title) ?: uri, @"artist":text(artist) ?: @""};
    if (albums.count) all[account.key] = albums;
    else [all removeObjectForKey:account.key];
    if (all.count) [defaults setObject:all forKey:SGKeyAlbumThemes];
    else [defaults removeObjectForKey:SGKeyAlbumThemes];
    SGRefreshAutomaticMode();
}

static NSArray<NSString *> *choices(void) {
    return [@[SGL(@"settings.albumthemes.default", @"Use default")] arrayByAddingObjectsFromArray:SGAllVisualModeTitles()];
}

@implementation SGAlbumThemeMenu
+ (UIMenu *)menuForAlbumURI:(NSString *)uri title:(NSString *)title artist:(NSString *)artist {
    SGAccountScope *account = SGAccountScope.current;
    if (!account || !SGSpotifyValidURI(uri, @"album")) return nil;
    NSInteger selected = themeMode(assignments(account)[uri]);
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *name in choices()) {
        NSInteger mode = (NSInteger)items.count - 1;
        UIAction *item = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *action) {
            setTheme(account, uri, title, artist, mode);
        }];
        if (mode == selected) item.state = UIMenuElementStateOn;
        [items addObject:item];
    }
    return [UIMenu menuWithTitle:SGL(@"settings.albumthemes.menu", @"Theme for this album")
                           image:[UIImage systemImageNamed:@"paintpalette"] identifier:nil
                         options:UIMenuOptionsSingleSelection children:items];
}
@end

@interface SGAlbumThemesController : SGModPage <SGPlayerStateObserver>
@end

@implementation SGAlbumThemesController
- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged:) name:SGAccountDidChange object:nil];
    SGAddPlayerStateObserver(self);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
}

- (void)accountChanged:(NSNotification *)note {
    [self rebuild];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (self.viewIfLoaded.window) [self rebuild];
}

- (void)rebuild {
    SGAccountScope *account = SGAccountScope.current;
    if (!account) {
        [self updateIntro:SGL(@"settings.albumthemes.sign_in", @"Sign in to save album themes.") sections:@[]];
        return;
    }
    NSDictionary *albums = assignments(account);
    SPTPlayerState *state = SGPlayerState();
    NSString *current = albumURI(state);
    NSArray *names = choices();
    __weak typeof(self) weakSelf = self;
    SGModRow *(^rowFor)(NSString *) = ^SGModRow *(NSString *uri) {
        NSDictionary *saved = [albums[uri] isKindOfClass:NSDictionary.class] ? albums[uri] : nil;
        SPTPlayerTrack *song = [current isEqual:uri] ? state.track : nil;
        NSDictionary *tags = metadata(song);
        NSString *title = text(tags[@"album_title"]) ?: text(saved[@"title"]) ?: uri;
        NSString *artist = text(tags[@"album_artist_name"]) ?: text(saved[@"artist"]) ?: text(song.artistName);
        NSInteger mode = themeMode(saved);
        SGModRow *row = SGMenuRow(title, names, ^NSString *{ return names[mode + 1]; }, ^(NSInteger index) {
            setTheme(account, uri, title, artist, index - 1);
            [weakSelf rebuild];
        });
        row.subtitle = artist;
        return row;
    };
    NSMutableArray *sections = [NSMutableArray array];
    if (current) [sections addObject:SGSection(SGL(@"settings.albumthemes.playing", @"Now playing"), @[rowFor(current)])];
    NSMutableArray *others = [NSMutableArray array];
    for (NSString *uri in albums) {
        if (![uri isEqual:current] && SGSpotifyValidURI(uri, @"album") && themeMode(albums[uri]) >= 0)
            [others addObject:rowFor(uri)];
    }
    if (others.count) {
        [others sortUsingComparator:^NSComparisonResult(SGModRow *a, SGModRow *b) {
            return [a.title localizedStandardCompare:b.title];
        }];
        [sections addObject:SGSection(SGL(@"settings.albumthemes.saved", @"Saved albums"), others)];
    }
    NSString *intro = SGL(@"settings.albumthemes.intro", @"Album themes also apply in playlists. Select “Use default” to remove a theme and return to your usual mode or schedule.");
    if (!current) intro = [intro stringByAppendingFormat:@"\n\n%@", SGL(@"settings.albumthemes.play", @"Play a Spotify song to choose a theme for its album.")];
    [self updateIntro:intro sections:sections];
}
@end

UIViewController *SGAlbumThemesPage(void) {
    return [[SGAlbumThemesController alloc] initWithTitle:SGL(@"settings.albumthemes.title", @"Album themes")
                                                  intro:nil sections:@[] footer:nil];
}
