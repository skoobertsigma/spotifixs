#import "EchoPreview.h"
#import "EchoPreviewRules.h"
#import "EchoCooldown.h"
#import "MixDJ.h"
#import "MixDJTaste.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

@implementation SGEchoPreview
@end

BOOL SGEchoPreviewAllowed(NSString *uri, NSDictionary *info) {
    if (![info[@"title"] length] || !SGEchoCooldownAllows(uri) || SGSongSnoozed(uri) ||
        SGSongBlocked(uri) || SGMixDJTasteBanned(info[@"artistIDs"])) return NO;
    if (!SGFlag(SGKeyArtistBlock, NO)) return YES;
    BOOL featured = SGFlag(SGKeyArtistBlockFeatured, NO);
    for (NSString *gid in info[@"artistIDs"]) {
        if (SGArtistBlocked(SGSpotifyURIFromGID(gid, @"artist"))) return NO;
        if (!featured) break;
    }
    return YES;
}

static NSString *previewTitle(void) { return SGL(@"echo.preview", @"Preview Echo picks"); }
static NSString *stale(void) {
    return SGL(@"echo.preview.stale", @"The queue or recommendations changed. Refresh to see the latest picks.");
}

@interface SGEchoPreviewPage : SGModPage <SGPlayerStateObserver>
@end

@implementation SGEchoPreviewPage {
    SGEchoPreview *_draft;
    BOOL _visible, _applying;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    SGAddPlayerStateObserver(self);
    for (NSString *name in @[SGMixDJChangedNotification, SGAccountDidChange,
                              SGBlockedSongsDidChangeNotification, SGBlockedArtistsDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(validateDraftForChange:) name:name object:nil];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self reloadPicks];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO;
    _draft = nil;
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self validateDraft]; }
- (void)playerUpNextDidChange:(SPTPlayerState *)state { [self validateDraft]; }
- (void)validateDraftForChange:(NSNotification *)note { [self validateDraft]; }

- (void)validateDraft {
    if (!_visible || _applying) return;
    if (!_draft) { [self reloadPicks]; return; }
    SGEchoPreview *now = SGEchoPreviewSnapshot();
    if ([_draft.identity isEqual:now.identity] &&
        [[NSSet setWithArray:_draft.choices] isSubsetOfSet:[NSSet setWithArray:now.pool]]) return;
    _draft = nil;
    [self render:stale()];
}

- (void)reloadPicks {
    _draft = SGEchoPreviewSnapshot();
    [self render:nil];
}

- (void)replace:(NSUInteger)slot {
    if (!_draft || slot >= _draft.choices.count) return;
    SGEchoPreview *now = SGEchoPreviewSnapshot();
    if (![_draft.identity isEqual:now.identity] ||
        ![[NSSet setWithArray:_draft.choices] isSubsetOfSet:[NSSet setWithArray:now.pool]]) {
        _draft = nil;
        [self render:stale()];
        return;
    }
    size_t indices[SGEchoPreviewSize];
    for (NSUInteger i = 0; i < _draft.choices.count; ++i) indices[i] = [now.pool indexOfObject:_draft.choices[i]];
    NSUInteger index = SGEchoPreviewNext(now.pool.count, indices, _draft.choices.count, slot);
    NSMutableArray *choices = [_draft.choices mutableCopy];
    if (index != now.pool.count) {
        NSUInteger start = index;
        index = now.pool.count;
        for (NSUInteger offset = 0; offset < now.pool.count; offset++) {
            NSUInteger candidate = (start + offset) % now.pool.count;
            if ([_draft.choices containsObject:now.pool[candidate]]) continue;
            choices[slot] = now.pool[candidate];
            if (!SGEchoPreviewFitsRotation(choices, now.info)) continue;
            index = candidate;
            break;
        }
    }
    if (index == now.pool.count) {
        SGPresentInformation(self, previewTitle(), SGL(@"echo.preview.no_more", @"No other picks are available for this song."));
        return;
    }
    _draft.choices = choices;
    [self render:nil];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, _draft.info[now.pool[index]][@"title"]);
}

- (void)usePicks {
    _applying = YES;
    BOOL ok = _draft && SGEchoPreviewCommit(_draft);
    _applying = NO;
    if (!ok) { _draft = nil; [self render:stale()]; return; }
    [self reloadPicks];
    SGPresentInformation(self, previewTitle(), SGL(@"echo.preview.saved", @"Echo will use these picks in order. Songs you queue still play first."));
}

- (void)render:(NSString *)message {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *sections = [NSMutableArray array];
    NSMutableArray *buttons = [NSMutableArray array];
    if (_draft) {
        SGEchoPreview *shown = _draft;
        NSMutableArray *rows = [NSMutableArray array];
        for (NSUInteger i = 0; i < _draft.choices.count; ++i) {
            NSDictionary *info = _draft.info[_draft.choices[i]];
            NSString *title = [NSString stringWithFormat:@"%lu. %@", (unsigned long)i + 1, info[@"title"]];
            NSString *artist = [info[@"artists"] componentsJoinedByString:@", "];
            [rows addObject:SGWithSymbol(SGActionRow(title, artist, ^{
                SGEchoPreviewPage *page = weakSelf;
                if (page && page->_draft == shown) [page replace:i];
            }), @"arrow.triangle.2.circlepath")];
        }
        message = _draft.queuedTitle.length
            ? [NSString stringWithFormat:SGL(@"echo.preview.after", @"%@ is already queued. Tap any pick below to replace it."), _draft.queuedTitle]
            : SGL(@"echo.preview.tap", @"Tap a pick to replace it. Nothing changes until you confirm.");
        [sections addObject:SGSection(nil, rows)];
        [buttons addObject:SGWithSymbol(SGActionRow(SGL(@"echo.preview.apply", @"Use these picks"), nil,
            ^{
                SGEchoPreviewPage *page = weakSelf;
                if (page && page->_draft == shown) [page usePicks];
            }), @"checkmark.circle")];
    } else if (!message) {
        message = SGL(@"echo.preview.wait", @"Turn on Echo and play a song. Picks appear when Echo is ready and your manual queue is clear.");
    }
    [buttons addObject:SGWithSymbol(SGActionRow(SGL(@"echo.preview.refresh", @"Refresh picks"), nil,
        ^{ [weakSelf reloadPicks]; }), @"arrow.clockwise")];
    [sections addObject:SGSection(nil, buttons)];
    [self updateIntro:message sections:sections];
}
@end

SGModRow *SGEchoPreviewRow(void) {
    SGModRow *row = SGPageRow(previewTitle(), ^UIViewController *{
        SGEchoPreviewPage *page = [[SGEchoPreviewPage alloc] initWithTitle:previewTitle() intro:nil sections:@[] footer:nil];
        page.tiles = YES;
        return page;
    });
    row.subtitle = SGL(@"echo.preview.hint", @"Review and replace up to five upcoming picks.");
    row.searchLeaf = YES;
    return SGWithTile(SGSearchIdentified(row, @"echo.preview"), @"list.number", UIColor.systemIndigoColor);
}
