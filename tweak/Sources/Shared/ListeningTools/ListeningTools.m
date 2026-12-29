#import "ListeningTools.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/LinkedSongs/LinkedSongs.h"
#import "Shared/TrueShuffle/TrueShuffle.h"
#import "Shared/MixOrder/MixOrder.h"
#import "Shared/SmartPlaylists/SmartPlaylists.h"
#import "Shared/SongBookmarks/SongBookmarks.h"
#import "Shared/QueuePresets/QueuePresets.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import "Shared/AlbumMode/AlbumMode.h"
#import "Shared/AlbumTransitions/AlbumTransitions.h"
#import "Shared/AlbumThemes/AlbumThemes.h"
#import "Shared/FavouriteLyrics/FavouriteLyrics.h"
#import "Shared/LyricsSearch/LyricsSearch.h"
#import "Core/SGUIMode.h"

static NSString *shuffleTitle(void) { return SGL(@"settings.listening.shuffle", @"True Shuffle"); }
static NSString *smartTitle(void) { return SGL(@"settings.listening.smart", @"Smart Playlists"); }

static void shuffleResult(BOOL ok) {
    if (ok) {
        [SGGlassNotice showIn:SGTopController().viewIfLoaded.window title:shuffleTitle()
            detail:SGL(@"settings.listening.shuffled", @"Your queue is ready.") symbol:@"shuffle"];
    } else {
        SGPresentInformation(SGTopController(), shuffleTitle(),
            SGL(@"settings.listening.unavailable", @"Couldn’t reorder the queue. Add at least two songs from the same source on this iPhone and try again."));
    }
}

static void shuffle(void) {
    static BOOL working;
    if (working) return;
    SGAccountScope *account = SGAccountScope.current;
    SPTPlayerState *state = SGPlayerState();
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    NSArray *future = SGPlayerFuture(state);
    NSMutableArray *tracks = [NSMutableArray array], *before = [NSMutableArray array];
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    NSString *last = nil;
    for (SPTPlayerTrack *item in future) {
        NSString *uri = [item respondsToSelector:@selector(URI)] ? SGURIString(item.URI) : nil;
        [before addObject:uri ?: @""];
        if ((![uri hasPrefix:@"spotify:track:"] && ![uri hasPrefix:@"spotify:local:"]) ||
            ![item respondsToSelector:@selector(provider)] || ![item respondsToSelector:@selector(trackTitle)] ||
            ![item respondsToSelector:@selector(artistName)]) {
            last = nil;
            continue;
        }
        NSString *source = item.provider ?: @"";
        NSRange range = NSMakeRange(before.count - 1, 1);
        if ([last isEqual:source]) {
            range = ranges.lastObject.rangeValue;
            range.length++;
            [ranges removeLastObject];
        }
        [ranges addObject:[NSValue valueWithRange:range]];
        last = source;
        [tracks addObject:@{@"uri":uri, @"title":item.trackTitle ?: @"", @"artist":item.artistName ?: @"",
                            @"album":SGTrackAlbumURI(item) ?: @"", @"section":@(ranges.count)}];
    }
    if (tracks.count <= ranges.count || !account || SGPlayerPlaybackIsRemote()) { shuffleResult(NO); return; }
    working = YES;
    // Read history once. Project the shuffled order back into each contiguous
    // section so manual additions, playlist tracks and autoplay cannot mix.
    SGTrueShuffleOrderAsync(tracks, ^(NSArray<NSString *> *order) {
        if (account != SGAccountScope.current) { working = NO; return; }
        if (epoch != SGPlayerPublishedSourceEpoch() || !SGListeningQueueStillCurrent(state) ||
            order.count != tracks.count) { working = NO; shuffleResult(NO); return; }
        NSMutableArray *after = [before mutableCopy];
        NSUInteger offset = 0;
        for (NSValue *boxed in ranges) {
            NSRange range = boxed.rangeValue;
            NSArray *section = [order subarrayWithRange:NSMakeRange(offset, range.length)];
            offset += range.length;
            if (range.length < 2) continue;
            [after replaceObjectsInRange:range withObjectsFromArray:SGLinkedSongsOrder(section)];
        }
        SGListeningApplyOrder(before, after, ^(BOOL success) {
            working = NO;
            if (account == SGAccountScope.current) shuffleResult(success);
        });
    });
}

static SGModRow *destination(NSString *title, NSString *icon, UIColor *color, NSString *name,
                             UIViewController *(*make)(void)) {
    SGModRow *row = SGPageRow(title, ^UIViewController *{ return make(); });
    return SGSearchIdentified(SGWithTile(row, icon, color), [@"listening." stringByAppendingString:name]);
}

UIViewController *SGListeningToolsPage(void) {
    SGModRow *random = SGActionRow(shuffleTitle(), SGL(@"settings.listening.shuffle_hint", @"Shuffle upcoming songs, space out artists and favour songs you rarely hear."), ^{ shuffle(); });
    SGWithTile(SGSearchIdentified(random, @"listening.shuffle"), @"shuffle", UIColor.systemBlueColor);
    SGModRow *themes = destination(SGL(@"settings.albumthemes.title", @"Album themes"), @"rectangle.stack.fill",
        UIColor.systemPinkColor, @"albumThemes", SGAlbumThemesPage);
    themes.visible = ^BOOL { return SGRedesignedUI(); };
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.listening.title", @"Listening tools") intro:nil sections:@[
        SGSection(SGL(@"settings.player.queue.menu", @"Playing Next"), @[
            random,
            destination(SGL(@"settings.listening.order", @"Smart queue order"), @"waveform.path", UIColor.systemIndigoColor, @"order", SGMixOrderPage),
            destination(SGL(@"settings.listening.linked", @"Linked Songs"), @"link", UIColor.systemTealColor, @"linked", SGLinkedSongsPage),
            destination(SGL(@"settings.listening.presets", @"Queue Presets"), @"text.badge.plus", UIColor.systemPurpleColor, @"presets", SGQueuePresetsPage),
        ]),
        SGSection(nil, @[
            destination(smartTitle(), @"music.note.list", UIColor.systemPinkColor, @"smart", SGSmartPlaylistsPage),
            destination(SGL(@"settings.listening.bookmarks", @"Song Bookmarks"), @"bookmark.fill", UIColor.systemOrangeColor, @"bookmarks", SGSongBookmarksPage),
            destination(SGL(@"settings.listening.snoozed", @"Snoozed songs"), @"moon.zzz.fill", UIColor.systemIndigoColor, @"snoozed", SGSongSnoozePage),
        ]),
        SGSection(SGL(@"settings.lyrics.title", @"Lyrics"), @[
            destination(SGL(@"settings.listening.favourite_lyrics", @"Favourite lyrics"), @"heart.text.square", UIColor.systemPinkColor, @"favouriteLyrics", SGFavouriteLyricsPage),
            destination(SGL(@"settings.listening.search_lyrics", @"Search saved lyrics"), @"text.magnifyingglass", UIColor.systemBlueColor, @"searchLyrics", SGSavedLyricsSearchPage),
        ]),
        SGSection(nil, @[SGAlbumModeRow(), SGAlbumTransitionsRow(), themes]),
    ] footer:nil];
    page.tiles = YES;
    return page;
}

void SGShowListeningTools(void) { SGShowPage(SGTopController(), SGListeningToolsPage()); }
void SGShowSmartPlaylists(void) { SGShowPage(SGTopController(), SGSmartPlaylistsPage()); }
