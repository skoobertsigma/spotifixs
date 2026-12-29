#import "HistoryPage.h"
#import "HistoryRules.h"
#import "Shared/PlaybackTools/PlaybackPage.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

enum { SessionsPerPage = 35, SessionPartSize = SGPresetUpcomingLimit + 1 };

@interface SGSessionPart : NSObject
@property (nonatomic, strong) NSDate *start, *end;
@property (nonatomic, copy) NSArray<SGPlay *> *plays;
@property (nonatomic) NSUInteger number, parts;
@property (nonatomic) int64_t ms;
@end
@implementation SGSessionPart
@end

// Keep the large log mapped. Only timestamps and positions are sorted, and
// only the current page of sessions retains decoded songs.
static NSArray *sessionParts(NSArray<SGPlay *> *snapshot, NSDate *now, NSUInteger offset) {
    NSMutableData *data = [NSMutableData dataWithLength:snapshot.count * sizeof(SGSessionEntry)];
    SGSessionEntry *entries = data.mutableBytes;
    NSUInteger count = 0;
    for (NSUInteger index = 0; index < snapshot.count; index++) @autoreleasepool {
        SGPlay *play = snapshot[index];
        if (play.end <= 0 || play.end > now.timeIntervalSince1970 || play.ms < 0 || !SGPlayIsMusic(play)) continue;
        entries[count++] = (SGSessionEntry){play.end, play.ms, index};
    }
    if (!count) return @[];
    qsort(entries, count, sizeof(*entries), SGSessionOrder);
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger seen = 0;
    for (NSUInteger past = count; past;) {
        NSUInteger first = SGSessionFirst(entries, past);
        NSUInteger parts = (past - first + SessionPartSize - 1) / SessionPartSize;
        for (NSUInteger part = 0; part < parts; part++) {
            if (seen++ < offset) continue;
            SGSessionPart *session = [SGSessionPart new];
            session.number = part + 1;
            session.parts = parts;
            NSUInteger from = first + part * SessionPartSize, to = MIN(past, from + SessionPartSize);
            session.start = [NSDate dateWithTimeIntervalSince1970:SGSessionStart(entries[from])];
            session.end = [NSDate dateWithTimeIntervalSince1970:entries[to - 1].end];
            NSMutableArray *plays = [NSMutableArray array];
            for (NSUInteger i = from; i < to; i++) @autoreleasepool {
                [plays addObject:snapshot[entries[i].index]];
                session.ms += entries[i].ms;
            }
            session.plays = plays;
            [result addObject:session];
            if (result.count > SessionsPerPage) return result;
        }
        past = first;
    }
    return result;
}

static NSString *sessionTitle(void) { return SGL(@"history.replay.title", @"Replay a Session"); }

@interface SGReplayDetail : SGModPage
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) NSDictionary *record;
@property (nonatomic) BOOL playing;
@end

@implementation SGReplayDetail
- (instancetype)initWithPart:(SGSessionPart *)part title:(NSString *)title account:(SGAccountScope *)account {
    NSString *intro = SGL(@"history.session.detail", @"Replay Spotify tracks in their original order, including repeats. Local files and entries without track links stay in the list but won’t play.");
    if (!(self = [super initWithTitle:title intro:intro sections:@[] footer:nil])) return nil;
    _account = account;
    NSMutableArray *songs = [NSMutableArray array], *rows = [NSMutableArray array];
    for (SGPlay *play in part.plays) {
        NSString *uri = SGHistorySongURI(play), *detail = play.artist;
        if (SGSpotifyValidURI(uri, @"track")) {
            [songs addObject:@{@"uri": uri, @"title": play.title.length && play.title.length <= 512 ? play.title : uri,
                               @"artist": play.artist.length <= 512 ? play.artist : @""}];
        } else {
            NSString *status = uri ? SGL(@"history.session.local", @"Local file") : SGHistoryNoLink();
            detail = [detail stringByAppendingFormat:@" · %@", status];
        }
        NSString *label = [NSString stringWithFormat:SGL(@"settings.stats.rank_format", @"%lu. %@"), (unsigned long)rows.count + 1, play.title];
        [rows addObject:SGActionRow(label, detail, nil)];
    }
    SGModRow *play;
    if (songs.count) {
        NSUInteger skipped = rows.count - songs.count;
        _record = @{@"name": sessionTitle(), @"id": NSUUID.UUID.UUIDString, @"songs": songs.copy,
                    @"skipped": @(skipped), @"seconds": @0};
        NSString *detail = SGStatsPlays(songs.count);
        if (skipped) detail = [detail stringByAppendingFormat:@" · %@",
            [NSString stringWithFormat:SGL(@"presets.skipped", @"Skipped · %lu"), (unsigned long)skipped]];
        __weak typeof(self) weakSelf = self;
        play = SGWithSymbol(SGActionRow(SGL(@"history.session.play", @"Play in order"), detail, ^{ [weakSelf confirm]; }), @"play.fill");
        play.color = SGAccentText();
    } else {
        play = SGStatRow(SGL(@"history.session.none", @"No linked Spotify tracks in this session"), nil);
    }
    [self updateIntro:intro sections:@[SGSection(nil, @[play]), SGSection(SGHistorySummary(rows.count, part.ms), rows)]];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[SGAccountDidChange, SGPlayLogDidEraseNotification])
        [center addObserver:self selector:@selector(invalidate) name:name object:nil];
    return self;
}

- (void)invalidate {
    self.record = nil;
    self.title = sessionTitle();
    [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    [self updateIntro:SGL(@"history.session.gone", @"History or account changed. Choose a session again.") sections:@[]];
}

- (void)confirm {
    if (_playing || !_record || self.presentedViewController) return;
    if (!_account || _account != SGAccountScope.current || SGPlayerPlaybackIsRemote() || SGIsDJSession(SGPlayerState())) {
        SGPresentInformation(self, self.title, SGHistoryPlaybackError());
        return;
    }
    NSString *warning = SGL(@"history.session.warning", @"Playback starts from the beginning and replaces your queue, including manually added tracks. Shuffle and repeat turn off. Spotify may skip unavailable tracks.");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"presets.replace", @"Replace your current queue?")
        message:warning preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    SPTPlayerState *state = SGPlayerState();
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"history.session.play", @"Play in order") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) {
            SGReplayDetail *page = weakSelf;
            if (!page.record || page.playing || page.account != SGAccountScope.current) return;
            if (epoch != SGPlayerPublishedSourceEpoch() || SGPlayerPlaybackIsRemote() || SGIsDJSession(SGPlayerState()) ||
                (state.track && SGPlayerFuture(state) && !SGListeningQueueStillCurrent(state))) {
                [SGGlassNotice showIn:page.view.window title:SGL(@"playtools.failed", @"Check the queue and play on this iPhone, then try again.")
                                detail:nil symbol:@"exclamationmark.circle"];
                return;
            }
            [page playSession];
        }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)playSession {
    self.playing = YES;
    [SGGlassNotice showIn:self.view.window title:SGL(@"presets.restoring", @"Restoring queue…") detail:nil symbol:@"clock.arrow.circlepath"];
    NSDictionary *before = SGPlaybackCapture();
    __weak typeof(self) weakSelf = self;
    SGPresetRestore(self.record, self.account, ^(SGPresetOutcome result) {
        if (result == SGPresetRestored) SGRememberQueueReplacement(before);
        SGReplayDetail *page = weakSelf;
        page.playing = NO;
        if (!page.viewIfLoaded.window || !page.record || page.account != SGAccountScope.current) return;
        NSString *message = result == SGPresetRestored ? SGL(@"presets.restored", @"Queue restored")
            : result == SGPresetUnconfirmed ? SGL(@"presets.unconfirmed", @"Couldn’t confirm the saved position or order. Check what’s playing before trying again.")
            : SGHistoryPlaybackError();
        [SGGlassNotice showIn:page.view.window title:message detail:nil symbol:result == SGPresetRestored ? @"checkmark.circle" : @"exclamationmark.circle"];
    });
}
@end

@interface SGReplayList : SGHistoryPage
@property (nonatomic) NSUInteger offset;
@end

@implementation SGReplayList
- (SGHistoryCalculation)calculation {
    NSUInteger offset = self.offset;
    return ^id(NSArray *plays, NSCalendar *calendar, NSDate *now) { return sessionParts(plays, now, offset); };
}

- (SGModRow *)sessionPageRow:(NSInteger)direction {
    NSString *title = direction > 0 ? SGL(@"history.session.older", @"Older sessions") : SGL(@"history.session.newer", @"Newer sessions");
    __weak typeof(self) weakSelf = self;
    return SGWithSymbol(SGActionRow(title, nil, ^{
        SGReplayList *page = weakSelf;
        if (!page.current) return;
        page.offset = (NSUInteger)MAX(0, (NSInteger)page.offset + direction * SessionsPerPage);
        [page reloadHistory];
        [page.tableView setContentOffset:CGPointMake(0, -page.tableView.adjustedContentInset.top) animated:NO];
    }), direction > 0 ? @"arrow.down" : @"arrow.up");
}

- (void)showResult:(NSArray<SGSessionPart *> *)parts {
    if (!parts.count && self.offset) { self.offset = 0; [self reloadHistory]; return; }
    if (!parts.count) {
        [self display:@[SGSection(nil, @[SGStatRow(SGL(@"settings.stats.empty", @"Nothing yet"), nil)]), self.historyLink]];
        return;
    }
    NSDateFormatter *date = SGStatsDateFormatter(self.calendar, @"yMMMdjm");
    NSDateFormatter *time = SGStatsDateFormatter(self.calendar, @"jm");
    NSMutableArray *rows = [NSMutableArray array], *sections = [NSMutableArray array];
    if (self.offset) [sections addObject:SGSection(nil, @[[self sessionPageRow:-1]])];
    SGAccountScope *account = self.account;
    for (SGSessionPart *part in parts) {
        if (rows.count == SessionsPerPage) break;
        NSDateFormatter *end = [self.calendar isDate:part.start inSameDayAsDate:part.end] ? time : date;
        NSString *span = [NSString stringWithFormat:@"%@ – %@", [date stringFromDate:part.start], [end stringFromDate:part.end]];
        NSString *summary = SGHistorySummary(part.plays.count, part.ms);
        if (part.parts > 1) {
            NSString *piece = [NSString stringWithFormat:SGL(@"history.session.part", @"Part %lu of %lu"), (unsigned long)part.number, (unsigned long)part.parts];
            summary = [piece stringByAppendingFormat:@" · %@", summary];
        }
        SGModRow *row = SGPageRow(span, ^UIViewController *{ return [[SGReplayDetail alloc] initWithPart:part title:span account:account]; });
        row.subtitle = [summary stringByAppendingFormat:@" · %@", part.plays.firstObject.title];
        [rows addObject:SGWithSymbol(row, @"music.note.list")];
    }
    [sections addObject:SGSection(nil, rows)];
    if (parts.count > SessionsPerPage) [sections addObject:SGSection(nil, @[[self sessionPageRow:1]])];
    [self display:sections];
}
@end

UIViewController *SGSessionReplayPage(void) {
    return [[SGReplayList alloc] initWithTitle:sessionTitle()
        explanation:SGL(@"history.session.intro", @"Choose a session from this device’s history to review and replay it. A 30-minute break starts a new session. Long sessions are split into parts of up to 101 plays.")];
}
