#import "SongSnooze.h"
#import "SnoozeStore.h"
#import "SnoozeRules.h"
#import <os/lock.h>
#include <stdatomic.h>
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SongMenuURI.h"

static NSNotificationName const snoozesChanged = @"SGSongSnoozesChanged";
static NSString *pageTitle(void) { return SGL(@"settings.listening.snoozed", @"Snoozed songs"); }
static NSString *undoTitle(void) { return SGL(@"snooze.end", @"End snooze"); }

static NSString *untilText(NSDate *date) {
    NSString *when = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle];
    return [NSString stringWithFormat:SGL(@"snooze.until", @"Snoozed until %@"), when];
}

static NSDate *expiry(NSDictionary *record) {
    return [NSDate dateWithTimeIntervalSince1970:[record[@"until"] doubleValue]];
}

// Echo filters whole candidate pools. Only refreshes read preferences.
static os_unfair_lock cacheLock = OS_UNFAIR_LOCK_INIT;
static SGAccountScope *loaded;
static NSDictionary *snapshot;

BOOL SGSongSnoozed(NSString *uri) {
    SGAccountScope *account = SGAccountScope.current;
    if (!account || ![uri isKindOfClass:NSString.class] || !uri.length) return NO;
    os_unfair_lock_lock(&cacheLock);
    NSDictionary *entries = account == loaded ? snapshot : nil;
    os_unfair_lock_unlock(&cacheLock);
    if (!entries.count) return NO;
    NSNumber *until = entries[SGSongMenuCanonicalURI(uri)][@"until"];
    return until && SGSnoozeInEffect(NSDate.date.timeIntervalSince1970, until.doubleValue) &&
           account == SGAccountScope.current;
}

// One timer for the nearest expiry keeps a visible list up to date. Playback
// always checks the absolute deadline itself, including while the app sleeps.
static void refreshSnoozes(void) {
    static NSTimer *timer;
    [timer invalidate];
    timer = nil;
    SGAccountScope *account = SGAccountScope.current;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDate *now = NSDate.date;
    SGPruneSnoozes(defaults, account.key, now);
    NSDictionary *entries = SGSnoozeList(defaults, account.key, now);
    NSDate *next = nil;
    for (NSString *uri in entries) {
        NSDate *date = expiry(entries[uri]);
        if (!next || [date compare:next] == NSOrderedAscending) next = date;
    }
    if (next) {
        timer = [[NSTimer alloc] initWithFireDate:next interval:0 repeats:NO block:^(NSTimer *fired) { refreshSnoozes(); }];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    }
    NSString *current = SGSongMenuCanonicalURI(SGURIString(SGPlayerState().track.URI));
    os_unfair_lock_lock(&cacheLock);
    BOOL newlyHidden = current && entries[current] && (loaded != account || ![snapshot[current] isEqual:entries[current]]);
    loaded = account;
    snapshot = entries;
    os_unfair_lock_unlock(&cacheLock);
    SGUpdateSongSnoozes(entries.count ? SGSongSnoozed : NULL, newlyHidden ? current : nil);
    [NSNotificationCenter.defaultCenter postNotificationName:snoozesChanged object:nil];
}

__attribute__((constructor)) static void installSongSnoozes(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSString *name in @[SGAccountDidChange, UIApplicationDidBecomeActiveNotification, UIApplicationSignificantTimeChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                usingBlock:^(NSNotification *note) { refreshSnoozes(); }];
        }
        // Also follow settings reset/import. Defaults notifications may arrive
        // off main. Coalesce them and do nothing for unrelated preferences.
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:NSUserDefaults.standardUserDefaults
            queue:nil usingBlock:^(NSNotification *note) {
                static atomic_bool pending;
                if (atomic_exchange(&pending, true)) return;
                dispatch_async(dispatch_get_main_queue(), ^{
                    atomic_store(&pending, false);
                    SGAccountScope *account = SGAccountScope.current;
                    if (!account) return;
                    id raw = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeySongSnooze][account.key];
                    if (![snapshot isEqual:raw ?: @{}]) refreshSnoozes();
                });
            }];
        refreshSnoozes();
    });
}

static void notice(NSString *title, NSString *detail, NSString *symbol) {
    [SGGlassNotice showIn:SGTopController().viewIfLoaded.window title:title detail:detail symbol:symbol];
}

static void failed(void) {
    notice(pageTitle(), SGL(@"snooze.failed", @"Couldn’t update this snooze. Check the current song and try again."), @"exclamationmark.circle");
}

static void change(SGAccountScope *account, NSString *uri, NSString *title, NSString *artist,
                   SGSnoozeTerm term, NSDictionary *expected) {
    if (!account || account != SGAccountScope.current) return;
    NSDate *now = NSDate.date;
    NSDate *until = SGSnoozeEndDate(term, now, NSCalendar.currentCalendar);
    if ((term != SGSnoozeEnd && (!until || SGSongBlocked(uri))) ||
        !SGChangeSnooze(NSUserDefaults.standardUserDefaults, account.key, uri, title, artist, now, until, expected)) {
        refreshSnoozes();
        failed();
        return;
    }
    refreshSnoozes();
    NSString *result = until ? untilText(until) : SGL(@"snooze.ended", @"Snooze ended");
    if (!until && SGSongBlocked(uri)) result = SGL(@"snooze.blocked", @"This song is still blocked.");
    notice(result, title, until ? @"moon.zzz" : @"checkmark.circle");
}

static NSString *trackUID(SPTPlayerTrack *track) {
    id value = [track respondsToSelector:@selector(UID)] ? track.UID : nil;
    return [value isKindOfClass:NSString.class] ? value : @"";
}

UIMenuElement *SGSongSnoozeMenu(void) {
    SGAccountScope *account = SGAccountScope.current;
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = [SGSongMenuCanonicalURI(SGURIString(track.URI)) copy];
    if (!account || !SGSnoozeSongURI(uri)) return nil;
    NSDictionary *existing = SGSnoozeEntry(NSUserDefaults.standardUserDefaults, account.key, uri, NSDate.date);
    BOOL blocked = SGSongBlocked(uri);
    if (blocked && !existing) return nil;
    NSString *uid = [trackUID(track) copy];
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    NSString *title = [track respondsToSelector:@selector(trackTitle)] ? [track.trackTitle copy] : nil;
    NSString *artist = [track respondsToSelector:@selector(artistName)] ? [track.artistName copy] : nil;
    NSMutableArray *actions = [NSMutableArray array];
    void (^add)(SGSnoozeTerm, NSString *, NSString *) = ^(SGSnoozeTerm term, NSString *label, NSString *symbol) {
        [actions addObject:[UIAction actionWithTitle:label image:[UIImage systemImageNamed:symbol] identifier:nil handler:^(UIAction *action) {
            if (account != SGAccountScope.current) return;
            SPTPlayerTrack *live = SGPlayerState().track;
            if (epoch != SGPlayerPublishedSourceEpoch() || ![uri isEqual:SGSongMenuCanonicalURI(SGURIString(live.URI))] ||
                ![uid isEqual:trackUID(live)]) { failed(); return; }
            change(account, uri, title, artist, term, existing);
        }]];
    };
    if (!blocked) {
        add(SGSnoozeDay, SGL(@"snooze.day", @"For one day"), @"sun.max");
        add(SGSnoozeWeek, SGL(@"snooze.week", @"For one week"), @"calendar");
        add(SGSnoozeMonth, SGL(@"snooze.month", @"For one month"), @"calendar.badge.clock");
    }
    if (existing) add(SGSnoozeEnd, undoTitle(), @"arrow.uturn.backward");
    NSString *label = existing ? untilText(expiry(existing)) : SGL(@"settings.listening.snooze", @"Snooze this song");
    return [UIMenu menuWithTitle:label image:[UIImage systemImageNamed:@"moon.zzz"] identifier:@"songSnooze" options:0 children:actions];
}

@interface SGSnoozedSongsPage : SGPage
@end

@implementation SGSnoozedSongsPage {
    SGAccountScope *_account;
    NSDictionary<NSString *, NSDictionary *> *_songs;
    NSArray<NSString *> *_uris;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    for (NSString *name in @[snoozesChanged, SGBlockedSongsDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadSongs:) name:name object:nil];
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSongs:nil];
}

- (void)reloadSongs:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self reloadSongs:nil]; });
        return;
    }
    _account = SGAccountScope.current;
    _songs = SGSnoozeList(NSUserDefaults.standardUserDefaults, _account.key, NSDate.date);
    _uris = [_songs.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSComparisonResult order = [self->_songs[a][@"until"] compare:self->_songs[b][@"until"]];
        return order == NSOrderedSame ? [a compare:b] : order;
    }];
    [self.tableView reloadData];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return MAX(1UL, _uris.count); }

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return _account ? SGL(@"snooze.hint", @"Snooze a song from the player’s ⋯ menu to skip it temporarily. Tap a song here to end its snooze. Permanent blocks stay in place.") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"snoozed");
    BOOL enabled = (NSUInteger)path.row < _uris.count;
    if (!enabled) {
        NSString *text = _account ? SGL(@"snooze.empty", @"No snoozed songs") : SGL(@"snooze.account", @"Sign in to Spotify to snooze songs.");
        SGFillCell(cell, text, nil, SGGrey(), nil);
    } else {
        NSString *uri = _uris[path.row];
        NSDictionary *record = _songs[uri];
        NSMutableArray *detail = [NSMutableArray array];
        if ([record[@"artist"] length]) [detail addObject:record[@"artist"]];
        [detail addObject:untilText(expiry(record))];
        if (SGSongBlocked(uri)) [detail addObject:SGL(@"snooze.blocked", @"This song is still blocked.")];
        SGFillCell(cell, record[@"title"], [detail componentsJoinedByString:@"\n"], nil, @"moon.zzz");
    }
    cell.accessibilityTraits = enabled ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    cell.accessibilityHint = enabled ? undoTitle() : nil;
    cell.selectionStyle = enabled ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if ((NSUInteger)path.row >= _uris.count) return;
    NSString *uri = _uris[path.row];
    NSDictionary *record = _songs[uri];
    change(_account, uri, record[@"title"], record[@"artist"], SGSnoozeEnd, record);
}
@end

UIViewController *SGSongSnoozePage(void) {
    SGPage *page = [[SGSnoozedSongsPage alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page.title = pageTitle();
    return page;
}
