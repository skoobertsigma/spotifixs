#import "EchoBridge.h"
#import "EchoBridgeRules.h"
#import "EchoPreview.h"
#import "MixDJSources.h"
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/MixOrder/MixOrder.h"
#import "Shared/Player/PlayerState.h"

static NSString *bridgeTitle(void) { return SGL(@"echo.bridge.title", @"Bridge two songs"); }
static NSString *bridgeIntro(void) {
    return SGL(@"echo.bridge.hint", @"Choose two songs from the queue or paste Spotify links. Echo finds songs that gradually connect their tempo, key and loudness. Review the order before adding it.");
}

static NSString *linkURI(NSString *text) {
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (SGMixDJIsTrackURI(text)) return text;
    NSURL *url = [NSURL URLWithString:text];
    if (![url.host.lowercaseString isEqual:@"open.spotify.com"] || ![url.scheme.lowercaseString isEqual:@"https"] ||
        ![url.URLByDeletingLastPathComponent.lastPathComponent isEqual:@"track"]) return nil;
    NSString *uri = [@"spotify:track:" stringByAppendingString:url.lastPathComponent ?: @""];
    return SGMixDJIsTrackURI(uri) ? uri : nil;
}

static NSString *displayName(NSDictionary *info) {
    NSString *artist = [info[@"artists"] componentsJoinedByString:@", "];
    return artist.length ? [NSString stringWithFormat:@"%@ · %@", info[@"title"], artist] : info[@"title"];
}

@interface SGEchoBridge : SGModPage
@end

@implementation SGEchoBridge {
    SGAccountScope *_account;
    NSMutableOrderedSet<NSString *> *_choices;
    NSMutableDictionary<NSString *,NSString *> *_names;
    NSString *_start, *_end;
    NSUInteger _steps, _revision, _active;
    NSInteger _targetMinutes;
    NSMutableArray<NSString *> *_remaining;
    NSArray<NSString *> *_analysing;
    NSArray<NSString *> *_route;
    NSDictionary<NSString *,NSDictionary *> *_metadata;
    BOOL _busy, _sending;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _steps = 3;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reset)];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changedAccount:) name:SGAccountDidChange object:nil];
    [self reset];
}

- (void)changedAccount:(NSNotification *)note { [self reset]; }

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!_sending && _busy) {
        ++_revision;
        _busy = NO;
        [self render:nil];
    }
}

- (void)reset {
    if (_sending && _account == SGAccountScope.current) return;
    _account = SGAccountScope.current;
    ++_revision;
    _busy = _sending = NO;
    _analysing = nil;
    _remaining = nil;
    _route = nil;
    _metadata = nil;
    _choices = [NSMutableOrderedSet orderedSet];
    _names = [NSMutableDictionary dictionary];
    SPTPlayerState *state = SGPlayerState();
    NSMutableArray *tracks = [NSMutableArray array];
    if (state.track) [tracks addObject:state.track];
    [tracks addObjectsFromArray:SGPlayerFuture(state) ?: @[]];
    for (SPTPlayerTrack *track in tracks) {
        if (![track respondsToSelector:@selector(URI)] || ![track respondsToSelector:@selector(trackTitle)]) continue;
        NSString *uri = SGURIString(track.URI);
        if (!SGMixDJIsTrackURI(uri) || !track.trackTitle.length || [_choices containsObject:uri]) continue;
        [_choices addObject:uri];
        NSString *artist = [track respondsToSelector:@selector(artistName)] ? track.artistName : nil;
        _names[uri] = artist.length ? [NSString stringWithFormat:@"%@ · %@", track.trackTitle, artist] : track.trackTitle;
        if (_choices.count >= 50) break;
    }
    _start = _choices.firstObject;
    _end = _choices.count > 1 ? _choices[MIN(5, _choices.count - 1)] : nil;
    [self render:nil];
}

- (BOOL)valid:(NSUInteger)revision {
    return _account && _account == SGAccountScope.current && revision == _revision;
}

- (void)finish:(NSString *)note {
    ++_revision;
    _busy = _sending = NO;
    _analysing = nil;
    _remaining = nil;
    [self render:note];
}

- (NSUInteger)begin {
    _busy = YES;
    _route = nil;
    _metadata = nil;
    NSUInteger revision = ++_revision;
    [self render:SGL(@"echo.bridge.working", @"Finding matching songs…")];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 35 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        SGEchoBridge *page = weakSelf;
        if (![page valid:revision]) return;
        // A few missing analyses need not discard a usable route.
        if (page->_analysing) [page buildRoute:page->_analysing];
        else [page finish:SGL(@"echo.bridge.failed", @"Couldn’t find a match. Check your connection or choose different songs.")];
    });
    return revision;
}

- (void)enterLinkForStart:(BOOL)start {
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:start ? SGL(@"echo.bridge.start", @"First song") : SGL(@"echo.bridge.end", @"Last song")
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeURL;
        field.placeholder = @"https://open.spotify.com/track/…";
    }];
    [dialog addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    __weak UITextField *input = dialog.textFields.firstObject;
    NSUInteger old = _revision;
    [dialog addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if (![weakSelf valid:old]) return;
        NSString *uri = linkURI(input.text);
        if (!uri) { [weakSelf finish:SGL(@"echo.bridge.bad_link", @"Paste a Spotify song link or track URI.")]; return; }
        NSUInteger revision = [weakSelf begin];
        SGMixDJTrackInfo(@[uri], ^(NSDictionary *info) {
            SGEchoBridge *page = weakSelf;
            if (![page valid:revision]) return;
            NSString *name = displayName(info[uri]);
            if (!name.length) { [page finish:SGL(@"echo.bridge.failed", @"Couldn’t find a match. Check your connection or choose different songs.")]; return; }
            [page->_choices addObject:uri];
            page->_names[uri] = name;
            if (start) page->_start = uri;
            else page->_end = uri;
            [page finish:nil];
        });
    }]];
    SGPresentDark(dialog);
    [self presentViewController:dialog animated:YES completion:nil];
}

- (void)buildRoute:(NSArray<NSString *> *)pool {
    SGMixFitSound sounds[SGEchoBridgePool];
    double seconds[SGEchoBridgePool];
    for (NSUInteger i = 0; i < pool.count; i++) {
        sounds[i] = SGMixFitForURI(pool[i]);
        seconds[i] = [_metadata[pool[i]][@"duration"] doubleValue];
    }
    size_t selected[SGEchoBridgeMax];
    size_t count = _targetMinutes ? SGEchoBridgeTimed(sounds, seconds, pool.count, _targetMinutes * 60., selected) :
                                   SGEchoBridgeChoose(sounds, pool.count, _steps, selected);
    if (!count) {
        [self finish:SGL(@"echo.bridge.failed", @"Couldn’t find a match. Check your connection or choose different songs.")];
        return;
    }
    NSMutableArray *route = [NSMutableArray arrayWithObject:_start];
    for (size_t i = 0; i < count; i++) [route addObject:pool[selected[i]]];
    [route addObject:_end];
    _route = [route copy];
    [self finish:nil];
}

// Keep no more than four analysis requests in flight. Every asynchronous
// result belongs to a single draft and is dropped when that draft is closed.
- (void)analyse:(NSArray<NSString *> *)pool {
    if (!_remaining.count && !_active) { [self buildRoute:pool]; return; }
    while (_remaining.count && _active < 4) {
        NSString *uri = _remaining.lastObject;
        [_remaining removeLastObject];
        ++_active;
        __weak typeof(self) weakSelf = self;
        NSUInteger revision = _revision;
        SGMixDJSoundOf(uri, 5, ^(NSDictionary *sound) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGEchoBridge *page = weakSelf;
                if (![page valid:revision]) return;
                page->_active--;
                [page analyse:pool];
            });
        });
    }
}

- (void)lookup:(NSArray *)candidates {
    NSUInteger revision = _revision;
    __weak typeof(self) weakSelf = self;
    SGMixDJTrackInfo(candidates, ^(NSDictionary *info) {
        SGEchoBridge *page = weakSelf;
        if (![page valid:revision]) return;
        page->_metadata = info;
        NSMutableArray *pool = [NSMutableArray arrayWithObjects:page->_start, page->_end, nil];
        for (NSString *uri in candidates) {
            if (![pool containsObject:uri] && SGEchoPreviewAllowed(uri, info[uri])) [pool addObject:uri];
            if (pool.count == SGEchoBridgePool) break;
        }
        page->_active = 0;
        page->_analysing = pool;
        page->_remaining = [NSMutableArray array];
        for (NSString *uri in pool.reverseObjectEnumerator)
            if (!SGMixFitKnown(SGMixFitForURI(uri))) [page->_remaining addObject:uri];
        [page analyse:pool];
    });
}

- (void)match {
    if (_busy || ![self valid:_revision] || !_start || !_end || [_start isEqual:_end]) return;
    NSUInteger revision = [self begin];
    __weak typeof(self) weakSelf = self;
    dispatch_group_t wait = dispatch_group_create();
    NSMutableOrderedSet *candidates = [NSMutableOrderedSet orderedSetWithArray:@[_start, _end]];
    for (NSString *uri in @[_start, _end]) {
        dispatch_group_enter(wait);
        SGMixDJSongMix(uri, ^(NSString *playlist) {
            if (!playlist.length || ![weakSelf valid:revision]) { dispatch_group_leave(wait); return; }
            SGMixDJPlaylistTracks(playlist, 14, ^(NSArray *tracks, NSString *name) {
                for (NSString *track in tracks) if (SGMixDJIsTrackURI(track)) [candidates addObject:track];
                dispatch_group_leave(wait);
            });
        });
    }
    dispatch_group_notify(wait, dispatch_get_main_queue(), ^{
        SGEchoBridge *page = weakSelf;
        if (![page valid:revision]) return;
        for (NSString *uri in page->_choices) {
            if (candidates.count >= SGEchoBridgePool) break;
            [candidates addObject:uri];
        }
        [page lookup:candidates.array];
    });
}

- (void)enqueue {
    if (_busy || _route.count < 3 || ![self valid:_revision]) return;
    if (SGPlayerPlaybackIsRemote() || !SGPlayerState().track) {
        [self render:SGL(@"echo.bridge.local", @"Play a song on this iPhone before adding the mix.")];
        return;
    }
    for (NSUInteger i = 1; i + 1 < _route.count; i++) {
        NSString *uri = _route[i];
        if (SGEchoPreviewAllowed(uri, _metadata[uri])) continue;
        _route = nil;
        [self finish:SGL(@"echo.preview.stale", @"The queue or recommendations changed. Refresh to see the latest picks.")];
        return;
    }
    NSMutableArray *tracks = [_route mutableCopy];
    if ([_start isEqual:SGURIString(SGPlayerState().track.URI)]) [tracks removeObjectAtIndex:0];
    _busy = _sending = YES;
    NSUInteger revision = ++_revision;
    [self render:SGL(@"settings.album.queue.add", @"Add to Queue")];
    __weak typeof(self) weakSelf = self;
    SGQueueTrackURIs(tracks, ^(BOOL queued) {
        SGEchoBridge *page = weakSelf;
        if (![page valid:revision]) return;
        if (queued) page->_route = nil;
        [page finish:queued ? SGL(@"echo.bridge.queued", @"Mix added to the queue.") :
            SGL(@"echo.bridge.queue_error", @"Spotify couldn’t add the mix. Check your queue and try again.")];
    });
}

- (void)render:(NSString *)note {
    NSMutableArray *sections = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    if (_busy || !_account) {
        [self updateIntro:_account ? note : SGL(@"echo.bridge.sign_in", @"Sign in to build a mix.") sections:@[]];
        return;
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger i = 0; i < 2; i++) {
        NSString *label = !i ? SGL(@"echo.bridge.start", @"First song") : SGL(@"echo.bridge.end", @"Last song");
        NSString *current = !i ? _start : _end;
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *uri in _choices) [names addObject:_names[uri]];
        [names addObject:SGL(@"echo.bridge.paste", @"Paste song link…")];
        NSString *name = current ? _names[current] : names.lastObject;
        SGModRow *song = SGMenuRow(label, names, ^NSString *{ return name; }, ^(NSInteger index) {
            SGEchoBridge *page = weakSelf;
            if (!page || page->_busy || index < 0) return;
            if ((NSUInteger)index >= page->_choices.count) { [page enterLinkForStart:!i]; return; }
            page->_route = nil;
            if (i) page->_end = page->_choices[index];
            else page->_start = page->_choices[index];
            [page render:nil];
        });
        [rows addObject:song];
    }
    NSArray *minutes = @[@0, @15, @20, @30, @45];
    NSMutableArray *times = [NSMutableArray arrayWithObject:SGL(@"common.off", @"Off")];
    for (NSNumber *m in minutes) if (m.integerValue)
        [times addObject:[NSString stringWithFormat:SGL(@"settings.player.queue.sleep.minutes", @"%ld min"), m.longValue]];
    NSString *duration = SGL(@"settings.journey.duration", @"Duration");
    NSString *timeChoice = times[[minutes indexOfObject:@(_targetMinutes)]];
    [rows addObject:SGMenuRow(duration, times, ^NSString *{ return timeChoice; }, ^(NSInteger index) {
        SGEchoBridge *page = weakSelf;
        if (!page || page->_busy || index < 0 || (NSUInteger)index >= minutes.count) return;
        page->_targetMinutes = [minutes[index] integerValue];
        page->_route = nil;
        [page render:nil];
    })];
    NSArray *counts = @[@"1", @"2", @"3", @"4", @"5"];
    NSString *countChoice = counts[_steps - 1];
    if (!_targetMinutes) [rows addObject:SGMenuRow(SGL(@"echo.bridge.count", @"Songs in between"), counts,
        ^NSString *{ return countChoice; }, ^(NSInteger index) {
            SGEchoBridge *page = weakSelf;
            if (!page || page->_busy || index < 0 || (NSUInteger)index >= counts.count) return;
            page->_steps = index + 1;
            page->_route = nil;
            [page render:nil];
        })];
    if (_start && _end && ![_start isEqual:_end])
        [rows addObject:SGWithSymbol(SGActionRow(SGL(@"echo.bridge.build", @"Find matching songs"), nil, ^{ [weakSelf match]; }), @"sparkles")];
    [sections addObject:SGSection(nil, rows)];
    if (_route) {
        NSMutableArray *songs = [NSMutableArray array];
        double total = 0;
        for (NSString *uri in _route) {
            total += SGEchoSongSeconds([_metadata[uri][@"duration"] doubleValue]);
            NSString *title = _names[uri] ?: displayName(_metadata[uri]);
            NSString *bpm = [NSString stringWithFormat:@"%.0f BPM", SGMixFitForURI(uri).bpm];
            [songs addObject:SGStatRow(title, ^NSString *{ return bpm; })];
        }
        long seconds = lround(total);
        NSString *estimate = [NSString stringWithFormat:@"%@ ≈ %ld:%02ld", duration, seconds / 60, seconds % 60];
        [sections addObject:SGSection(estimate, songs)];
        NSString *hint = SGL(@"echo.bridge.add_note", @"Adds this mix after songs you queued. The first song is skipped if it’s playing now.");
        [sections addObject:SGSection(nil, @[SGWithSymbol(SGActionRow(SGL(@"settings.album.queue.add", @"Add to Queue"), hint,
            ^{ [weakSelf enqueue]; }), @"plus.circle")])];
    }
    [self updateIntro:note ?: bridgeIntro() sections:sections];
}

@end

SGModRow *SGEchoBridgeRow(void) {
    SGModRow *row = SGPageRow(bridgeTitle(), ^UIViewController *{
        return [[SGEchoBridge alloc] initWithTitle:bridgeTitle() intro:bridgeIntro() sections:@[] footer:nil];
    });
    row.searchLeaf = YES;
    return SGWithTile(SGSearchIdentified(row, @"echo.bridge"), @"point.3.connected.trianglepath.dotted", UIColor.systemPurpleColor);
}
