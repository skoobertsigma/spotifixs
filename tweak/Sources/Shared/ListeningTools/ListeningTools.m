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
#import "Shared/LibraryExtras/LibraryExtras.h"
#import "Shared/HistoryExtras/HistoryExtras.h"
#import "Shared/PlayerExtras/PlayerExtras.h"
#import "Shared/PlaybackTools/PlaybackTools.h"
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
    row.searchLeaf = YES;
    SGWithNew(row, [@"160.listening." stringByAppendingString:name]);
    return SGSearchIdentified(SGWithTile(row, icon, color), [@"listening." stringByAppendingString:name]);
}

static SGModRow *inRedesign(SGModRow *row) {
    row.visible = ^BOOL { return SGRedesignedUI(); };
    return row;
}

// The controls themselves live in a song, album or lyrics menu. Give them a
// searchable explanation without requiring that particular screen to be open.
static SGModRow *guide(NSString *name, NSString *title, NSString *help) {
    SGModRow *row = SGActionRow(title, nil, ^{ SGPresentInformation(SGTopController(), title, help); });
    SGSearchKeywords(row, help);
    SGSearchIdentified(row, [@"listening.help." stringByAppendingString:name]);
    return SGWithNew(SGWithTile(row, @"info.circle", UIColor.systemBlueColor), [@"160.listening." stringByAppendingString:name]);
}

UIViewController *SGListeningToolsPage(void) {
    SGModRow *random = SGActionRow(shuffleTitle(), SGL(@"settings.listening.shuffle_hint", @"Shuffle upcoming songs, space out artists and favour songs you rarely hear."), ^{ shuffle(); });
    SGWithTile(SGSearchIdentified(random, @"listening.shuffle"), @"shuffle", UIColor.systemBlueColor);
    SGWithNew(random, @"160.listening.shuffle");
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.listening.title", @"Listening tools") intro:nil sections:@[
        SGSection(SGL(@"settings.player.queue.menu", @"Playing Next"), @[
            destination(SGL(@"playtools.undo", @"Queue Undo"), @"arrow.uturn.backward", UIColor.systemOrangeColor, @"undo", SGQueueUndoPage),
            destination(SGL(@"playtools.detour", @"Play Next, Then Resume"), @"arrow.triangle.branch", UIColor.systemTealColor, @"detour", SGDetourPage),
            destination(SGL(@"playtools.finish", @"Finish By"), @"clock.badge.checkmark", UIColor.systemBlueColor, @"finish", SGFinishByPage),
            destination(SGL(@"playtools.timeline", @"Queue Timeline"), @"clock", UIColor.systemIndigoColor, @"timeline", SGTimelinePage),
            destination(SGL(@"settings.listening.presets", @"Queue Presets"), @"text.badge.plus", UIColor.systemPurpleColor, @"presets", SGQueuePresetsPage),
        ]),
        SGSection(SGL(@"settings.playback.rules", @"Playback"), @[
            random,
            destination(SGL(@"settings.listening.order", @"Smart queue order"), @"waveform.path", UIColor.systemIndigoColor, @"order", SGMixOrderPage),
            destination(SGL(@"settings.listening.linked", @"Linked Songs"), @"link", UIColor.systemTealColor, @"linked", SGLinkedSongsPage),
            destination(SGL(@"playtools.trim", @"Custom Song Trimming"), @"scissors", UIColor.systemOrangeColor, @"trim", SGTrimPage),
            SGWithNew(SGAlbumModeRow(), @"160.listening.albumMode"),
            SGWithNew(SGAlbumTransitionsRow(), @"160.listening.protect"),
        ]),
        SGSection(SGL(@"settings.library.title", @"Library"), @[
            destination(SGL(@"library.later", @"Listen Later"), @"tray.fill", UIColor.systemBlueColor, @"later", SGListenLaterPage),
            destination(SGL(@"library.compare", @"Playlist Comparison"), @"square.on.square", UIColor.systemTealColor, @"compare", SGComparePlaylistsPage),
            destination(SGL(@"library.versions", @"Preferred Song Versions"), @"checkmark.seal.fill", UIColor.systemIndigoColor, @"versions", SGPreferredVersionsPage),
            destination(SGL(@"library.tags", @"Personal Tags"), @"tag.fill", UIColor.systemOrangeColor, @"tags", SGPersonalTagsPage),
            destination(SGL(@"library.producers", @"Producer Explorer"), @"person.2.fill", UIColor.systemPurpleColor, @"producers", SGProducerPage),
            destination(smartTitle(), @"music.note.list", UIColor.systemPinkColor, @"smart", SGSmartPlaylistsPage),
            destination(SGL(@"settings.listening.bookmarks", @"Song Bookmarks"), @"bookmark.fill", UIColor.systemOrangeColor, @"bookmarks", SGSongBookmarksPage),
            destination(SGL(@"settings.listening.snoozed", @"Snoozed songs"), @"moon.zzz.fill", UIColor.systemIndigoColor, @"snoozed", SGSongSnoozePage),
            destination(SGJournalTitle(), @"book.closed.fill", UIColor.systemBrownColor, @"journal", SGJournalPage),
        ]),
        SGSection(SGL(@"settings.echo.history", @"Listening history"), @[
            destination(SGL(@"history.day.title", @"On This Day"), @"calendar", UIColor.systemRedColor, @"day", SGOnThisDayPage),
            destination(SGL(@"history.heat.title", @"Listening Heatmap"), @"square.grid.3x3.fill", UIColor.systemGreenColor, @"heat", SGHeatmapPage),
            destination(SGL(@"history.replay.title", @"Replay a Session"), @"clock.arrow.circlepath", UIColor.systemBlueColor, @"replay", SGSessionReplayPage),
            destination(SGL(@"history.overplayed.title", @"Overplayed Detector"), @"gauge.with.dots.needle.67percent", UIColor.systemOrangeColor, @"overplayed", SGOverplayedPage),
            destination(SGL(@"history.evolution.title", @"Music Evolution"), @"chart.line.uptrend.xyaxis", UIColor.systemPurpleColor, @"evolution", SGEvolutionPage),
        ]),
        SGSection(SGL(@"settings.lyrics.title", @"Lyrics"), @[
            destination(SGTrainingTitle(), @"mic.fill", UIColor.systemRedColor, @"training", SGTrainingPage),
            inRedesign(destination(SGBilingualTitle(), @"character.book.closed", UIColor.systemIndigoColor, @"bilingual", SGBilingualPage)),
            destination(SGL(@"settings.listening.favourite_lyrics", @"Favourite lyrics"), @"heart.text.square", UIColor.systemPinkColor, @"favouriteLyrics", SGFavouriteLyricsPage),
            destination(SGL(@"settings.listening.search_lyrics", @"Search saved lyrics"), @"text.magnifyingglass", UIColor.systemBlueColor, @"searchLyrics", SGSavedLyricsSearchPage),
        ]),
        SGSection(SGL(@"settings.main.player.title", @"Player"), @[
            destination(SGBlindTitle(), @"eye.slash.fill", UIColor.systemPurpleColor, @"blind", SGBlindPage),
            inRedesign(destination(SGAdaptiveTitle(), @"lightspectrum.horizontal", UIColor.systemBlueColor, @"adaptive", SGAdaptivePage)),
            inRedesign(destination(SGL(@"settings.albumthemes.title", @"Album themes"), @"rectangle.stack.fill",
                UIColor.systemPinkColor, @"albumThemes", SGAlbumThemesPage)),
        ]),
        SGSection(SGL(@"settings.listening.how", @"How to use menu shortcuts"), @[
            guide(@"compatibility", SGL(@"settings.mixfit.title", @"Mix compatibility"),
                  SGL(@"settings.listening.compatibility_help", @"Open a song’s ⋯ menu or find it in an album search. Mix compatibility compares its tempo and key with the last song in your queue before you add it.")),
            guide(@"templates", SGL(@"settings.mixtemplate.title", @"Transition templates"),
                  SGL(@"settings.listening.templates_help", @"Open a transition in the AutoMix editor and choose Save as template. Apply it to a different pair of songs to reuse the effects and timing, then hold to save.")),
            inRedesign(guide(@"practice", SGL(@"practice.title", @"Practice lyrics"),
                  SGL(@"settings.listening.practice_help", @"In the lyrics menu, choose Practice lyrics. Tap one timed line to repeat it, or tap two lines to loop the section between them."))),
            inRedesign(guide(@"immersive", SGL(@"settings.player.immersive", @"Immersive mode"),
                  SGL(@"settings.listening.immersive_help", @"Choose Immersive mode in the player’s ⋯ menu to hide controls and show artwork with synced lyrics. Tap the screen to return."))),
            inRedesign(guide(@"localArtist", SGL(@"settings.localartists.link", @"Link a local artist"),
                  SGL(@"settings.listening.artists_help", @"Open an artist page to see imported releases with matching artist and album names. Use Link a local artist to choose a different match."))),
        ]),
    ] footer:nil];
    page.tiles = YES;
    return page;
}

void SGShowListeningTools(void) {
    SGMarkFeatureSeen(@"160.listening.tools");
    SGShowPage(SGTopController(), SGListeningToolsPage());
}
void SGShowSmartPlaylists(void) {
    SGMarkFeatureSeen(@"160.listening.smart");
    SGShowPage(SGTopController(), SGSmartPlaylistsPage());
}
