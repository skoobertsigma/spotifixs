#import "MixOrder.h"
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AutoMix/SGAutoMixStructure.h"
#import "Shared/LinkedSongs/LinkedSongs.h"
#import "Shared/ListeningTools/ListeningTools.h"
#import "Shared/MixDJ/MixDJSources.h"
#import "Shared/Player/PlayerState.h"

SGMixFitSound SGMixFitForURI(NSString *uri) {
    NSDictionary *data = SGMixDJSoundKnown(uri);
    if (!data) data = SGAutoMixStructureFor(SGAutoMixTrackID(uri))[@"track"];
    int key = data[@"key"] ? [data[@"key"] intValue] : -1;
    int mode = data[@"mode"] ? [data[@"mode"] intValue] : -1;
    double confidence = data[@"key_confidence"] ? [data[@"key_confidence"] doubleValue] : NAN;
    return (SGMixFitSound){
        [data[@"tempo"] doubleValue], data[@"loudness"] ? [data[@"loudness"] doubleValue] : NAN,
        SGMixDJCamelot(key, mode, confidence), mode == 0
    };
}

static NSString *soundDetail(SGMixFitSound s) {
    if (!SGMixFitKnown(s)) return SGL(@"settings.mixorder.unavailable", @"No analysis · stays in place");
    NSMutableArray *parts = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%.0f BPM", s.bpm]];
    if (s.wheel) [parts addObject:[NSString stringWithFormat:@"%d%@", s.wheel, s.minor ? @"A" : @"B"]];
    if (isfinite(s.loudness)) [parts addObject:[NSString stringWithFormat:@"%.1f dB", s.loudness]];
    return [parts componentsJoinedByString:@" · "];
}

static NSString *uriOf(id track) {
    return [track respondsToSelector:@selector(URI)] ? SGURIString([track URI]) ?: @"" : @"";
}

static NSString *providerOf(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(provider)] ? track.provider ?: @"" : @"";
}

static NSString *uidOf(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(UID)] ? track.UID ?: @"" : @"";
}

@interface SGMixOrderController : SGPage
@end

@implementation SGMixOrderController {
    NSArray<SPTPlayerTrack *> *_tracks;
    NSArray<NSString *> *_before, *_after;
    NSArray<NSNumber *> *_preview;
    NSData *_analysis;
    SGAccountScope *_account;
    NSMutableIndexSet *_selected;
    NSString *_currentURI, *_currentUID, *_note;
    uint64_t _epoch;
    NSUInteger _generation;
    NSMutableArray<NSString *> *_pending;
    NSUInteger _inFlight;
    BOOL _applying, _linked, _remote;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _linked = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadQueue)];
    [self reloadQueue];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (_pending) {
        _generation++;
        _pending = nil;
        [self.tableView reloadData];
    }
}

- (void)reloadQueue {
    if (_applying) return;
    _generation++;
    _pending = nil;
    _preview = nil;
    _analysis = nil;
    _after = nil;
    _note = nil;
    SPTPlayerState *state = SGPlayerState();
    _remote = SGPlayerPlaybackIsRemote();
    _account = SGAccountScope.current;
    _epoch = SGPlayerPublishedSourceEpoch();
    _currentURI = uriOf(state.track);
    _currentUID = uidOf(state.track);
    _tracks = _remote ? @[] : [SGPlayerFuture(state) copy] ?: @[];
    _selected = [NSMutableIndexSet indexSet];
    NSMutableArray *uris = [NSMutableArray array];
    for (SPTPlayerTrack *track in _tracks) {
        NSString *uri = uriOf(track);
        if (_selected.count < 12 && SGMixDJIsTrackURI(uri)) [_selected addIndex:uris.count];
        [uris addObject:uri];
    }
    _before = [uris copy];
    [self.tableView reloadData];
}

- (BOOL)queueStillMatches {
    SPTPlayerState *state = SGPlayerState();
    NSArray *now = SGPlayerFuture(state);
    if (_account != SGAccountScope.current || SGPlayerPlaybackIsRemote() ||
        _epoch != SGPlayerPublishedSourceEpoch() || now.count != _before.count ||
        ![_currentURI isEqual:uriOf(state.track)] || ![_currentUID isEqual:uidOf(state.track)]) return NO;
    for (NSUInteger i = 0; i < now.count; i++) {
        if (![uriOf(now[i]) isEqual:_before[i]] || ![uidOf(now[i]) isEqual:uidOf(_tracks[i])] ||
            ![providerOf(now[i]) isEqual:providerOf(_tracks[i])]) return NO;
    }
    return YES;
}

- (void)queueChanged {
    [self reloadQueue];
    _note = SGL(@"settings.mixorder.stale", @"Couldn’t apply this order. Check the current queue and try again.");
    [self.tableView reloadData];
}

// Only consecutive selected, analysed positions in the same provider block
// can be linked. Match occurrences individually, including repeated URIs.
- (void)linkRun:(SGMixFitSlot *)run count:(NSUInteger)count {
    NSMutableArray *uris = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) [uris addObject:_before[run[i].source]];
    NSArray *linked = SGLinkedSongsOrder(uris);
    if (linked.count != count) return;
    for (NSUInteger i = 0; i < count; i++) {
        for (NSUInteger j = i; j < count; j++) {
            if ([_before[run[j].source] isEqual:linked[i]]) {
                SGMixFitSwap(run + i, run + j);
                break;
            }
        }
    }
}

- (void)makePreview {
    _generation++;  // late replies may warm the DJ cache, never change this preview
    _pending = nil;
    if (![self queueStillMatches]) { [self queueChanged]; return; }
    NSUInteger n = _before.count;
    NSMutableData *storage = [NSMutableData dataWithLength:(n + 1) * sizeof(SGMixFitSlot)];
    SGMixFitSlot *slots = storage.mutableBytes;
    slots[0].sound = SGMixFitForURI(_currentURI);
    NSUInteger group = 0;
    for (NSUInteger i = 0; i < n; i++) {
        if (!i || !SGMixDJIsTrackURI(_before[i]) || !SGMixDJIsTrackURI(_before[i - 1]) ||
            ![providerOf(_tracks[i]) isEqual:providerOf(_tracks[i - 1])]) group++;
        SGMixFitSound s = SGMixFitForURI(_before[i]);
        slots[i + 1] = (SGMixFitSlot){s, group, i, [_selected containsIndex:i] && SGMixFitKnown(s)};
    }
    BOOL enough = SGMixFitArrange(slots, n + 1);
    if (_linked && enough) {
        for (NSUInteger start = 1; start <= n; ) {
            if (!slots[start].selected) { start++; continue; }
            NSUInteger end = start + 1;
            while (end <= n && slots[end].selected && slots[end].group == slots[start].group) end++;
            if (end > start + 1) [self linkRun:slots + start count:end - start];
            start = end;
        }
    }
    NSMutableArray *order = [NSMutableArray array], *uris = [NSMutableArray array];
    for (NSUInteger i = 1; i <= n; i++) {
        [order addObject:@(slots[i].source)];
        [uris addObject:_before[slots[i].source]];
    }
    _preview = [order copy];
    _analysis = storage;
    _after = [uris copy];
    if (!enough) _note = SGL(@"settings.mixorder.missing", @"Analysis is available for fewer than two selected songs. Try again later.");
    else if ([_before isEqual:_after]) _note = SGL(@"settings.mixorder.same", @"No smoother order found for this selection.");
    [self.tableView reloadData];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
}

// Reuse the DJ's bounded cache. Keep only four requests active, including
// fixed neighbours needed to evaluate a non-contiguous selection.
- (void)analyseNext {
    if (!_pending) return;
    if (!_pending.count && !_inFlight) { [self makePreview]; return; }
    while (_pending.count && _inFlight < 4) {
        NSString *uri = _pending.lastObject;
        [_pending removeLastObject];
        _inFlight++;
        NSUInteger generation = _generation;
        __weak typeof(self) weakSelf = self;
        SGMixDJSoundOf(uri, 8, ^(NSDictionary *sound) {
            dispatch_async(dispatch_get_main_queue(), ^{
                SGMixOrderController *page = weakSelf;
                if (!page || page->_generation != generation) return;
                page->_inFlight--;
                [page analyseNext];
            });
        });
    }
}

- (void)analyse {
    if (![self queueStillMatches]) { [self queueChanged]; return; }
    _note = nil;
    _generation++;
    _inFlight = 0;
    NSMutableOrderedSet *needed = [NSMutableOrderedSet orderedSet];
    [_selected enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        [needed addObject:i ? self->_before[i - 1] : self->_currentURI];
        if (i + 1 < self->_before.count) [needed addObject:self->_before[i + 1]];
    }];
    // Requests pop from the tail. Prioritise the selected songs over fixed neighbours.
    [_selected enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger i, BOOL *stop) {
        [needed removeObject:self->_before[i]];
        [needed addObject:self->_before[i]];
    }];
    _pending = [NSMutableArray array];
    for (NSString *uri in needed)
        if (SGMixDJIsTrackURI(uri) && !SGMixFitKnown(SGMixFitForURI(uri))) [_pending addObject:uri];
    [self.tableView reloadData];
    NSUInteger generation = _generation;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        SGMixOrderController *page = weakSelf;
        if (page && page->_generation == generation && page->_pending) [page makePreview];
    });
    [self analyseNext];
}

- (void)applyPreview {
    if (![self queueStillMatches]) { [self queueChanged]; return; }
    if (!_after || [_before isEqual:_after]) return;
    _applying = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    SGListeningApplyOrder(_before, _after, ^(BOOL success) {
        SGMixOrderController *page = weakSelf;
        if (!page) return;
        page->_applying = NO;
        page.navigationItem.rightBarButtonItem.enabled = YES;
        if (!success) { [page queueChanged]; return; }
        [page reloadQueue];
        page->_note = SGL(@"settings.mixorder.applied", @"Queue updated");
        [page.tableView reloadData];
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, page->_note);
    });
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _before.count ? 2 : 1; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if (section) return _before.count;
    return !_before.count || _applying ? 1 : _pending || _preview ? 2 : 3;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"mixOrder");
    BOOL enabled = !_applying;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.tintColor = SGAccentMark();
    if (path.section) {
        NSUInteger source = _preview ? _preview[path.row].unsignedIntegerValue : path.row;
        SPTPlayerTrack *track = _tracks[source];
        NSString *title = [track respondsToSelector:@selector(trackTitle)] ? track.trackTitle : nil;
        NSString *artist = [track respondsToSelector:@selector(artistName)] ? track.artistName : nil;
        BOOL playable = SGMixDJIsTrackURI(_before[source]);
        NSMutableArray *detail = [NSMutableArray array];
        if (artist.length) [detail addObject:artist];
        if (_preview) [detail addObject:soundDetail(((const SGMixFitSlot *)_analysis.bytes)[path.row + 1].sound)];
        else if (!playable) [detail addObject:soundDetail((SGMixFitSound){0})];
        if (!title.length) title = _before[source].length ? _before[source] : SGL(@"settings.karaoke.status.unavailable", @"Unavailable");
        NSString *label = [NSString stringWithFormat:@"%ld. %@", (long)path.row + 1, title];
        BOOL checked = [_selected containsIndex:source];
        SGFillCell(cell, label, [detail componentsJoinedByString:@" · "], playable ? nil : SGGrey(),
                   _preview && source != (NSUInteger)path.row ? @"arrow.up.arrow.down" : nil);
        enabled = playable && !_pending && !_preview;
        if (enabled && checked) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else if (!_before.count) {
        SGFillCell(cell, _remote ? SGL(@"settings.mixorder.remote", @"Switch playback to this iPhone to reorder songs.")
                                 : SGL(@"settings.player.queue.empty", @"Nothing is playing next."), nil, SGGrey(), nil);
        enabled = NO;
    } else if (!path.row) {
        NSString *label = SGL(@"settings.mixorder.preview", @"Preview order");
        NSString *hint = _note;
        if (_pending) {
            label = SGL(@"settings.mixorder.loading", @"Analysing songs…");
            enabled = NO;
        } else if (_applying) {
            label = SGL(@"settings.audioeffects.headphones.applying.value", @"Applying");
        } else if (_preview) {
            label = SGL(@"settings.mixorder.apply", @"Apply this order");
            enabled = ![_before isEqual:_after];
        } else {
            enabled = _selected.count >= 2;
            if (!hint) hint = SGL(@"settings.mixorder.hint", @"Choose 2–30 songs. Match tempo, key and energy within each queue section. Other songs stay in place.");
        }
        SGFillCell(cell, label, hint, enabled ? SGAccentText() : SGGrey(), @"waveform");
    } else if (_preview || _pending) {
        SGFillCell(cell, _preview ? SGL(@"settings.mixorder.edit", @"Change selection") : SGL(@"common.cancel", @"Cancel"), nil, SGAccentText(), nil);
    } else if (path.row == 1) {
        SGFillCell(cell, SGL(@"settings.mixorder.linked", @"Keep linked songs together"), nil, nil, @"link");
        if (_linked) cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else {
        NSString *label = _selected.count ? SGL(@"liked.none", @"Deselect All") : SGL(@"settings.mixorder.choose", @"Select up to 30 songs");
        SGFillCell(cell, label, nil, SGAccentText(), @"checklist");
    }
    cell.accessibilityTraits = enabled ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    if (cell.accessoryType == UITableViewCellAccessoryCheckmark) cell.accessibilityTraits |= UIAccessibilityTraitSelected;
    if (enabled) cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (_applying || !_before.count) return;
    if (path.section) {
        if (_preview || _pending || !SGMixDJIsTrackURI(_before[path.row])) return;
        if ([_selected containsIndex:path.row]) [_selected removeIndex:path.row];
        else if (_selected.count < SGMixFitLimit) [_selected addIndex:path.row];
        else {
            SGPresentInformation(self, self.title, SGL(@"settings.mixorder.choose", @"Select up to 30 songs"));
            return;
        }
    } else if (!path.row) {
        if (_preview) [self applyPreview];
        else if (!_pending && _selected.count >= 2) [self analyse];
        return;
    } else if (_pending || _preview) {
        _generation++;
        _pending = nil;
        _preview = nil;
        _analysis = nil;
        _after = nil;
    } else if (path.row == 1) _linked = !_linked;
    else if (_selected.count) [_selected removeAllIndexes];
    else {
        for (NSUInteger i = 0; i < _before.count && _selected.count < SGMixFitLimit; i++)
            if (SGMixDJIsTrackURI(_before[i])) [_selected addIndex:i];
    }
    _note = nil;
    [table reloadData];
}
@end

UIViewController *SGMixOrderPage(void) {
    SGMixOrderController *page = [[SGMixOrderController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = SGL(@"settings.listening.order", @"Smart queue order");
    return page;
}
