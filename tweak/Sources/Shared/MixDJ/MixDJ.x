// MixDJ.h says what the DJ is. Here is how it picks, for each song as it starts:
//
//   1. The pool: the song's mix (its song radio, the whole of its first 80), the vibe's songs (60), and the
//      listener's own lists from the Made For You hub, Discover Weekly and Release Radar (60 each) and the Daily Mixes
//      (two at most, 40 each) that share a song with the song playing, its mix or the vibe. Without a song mix or a
//      vibe it leaves the song's own next alone: the lists alone would not follow the music.
//   2. Out go the song playing, the songs played lately (SGKeyMixDJHistory, the last 150) and other versions of the
//      song playing, and songs by an artist the listener said not to play. The rest are weighed for this listener, not
//      for fame: in the vibe, an artist of the vibe's, on two lists at once, a Discover Weekly or Release Radar song by
//      an artist of the song's mix, an artist the listener plays (Listening stats) count for; popularity above 70, the
//      first 10 of the song's mix (its hits), a song the listener already plays a lot, a list's song with nothing tying
//      it to this one, and the artist playing now or lately count against; the taste memory (MixDJTaste.h: the DJ's
//      picks skipped, played out or played again, fading over weeks) counts either way; a little chance.
//   3. Tempo and key, as Spotify's own mixing matches songs: those already known (kept in Caches) and the best 20
//      more are read (8 s at most). Within 5% (half or double counted the same) and the same Camelot key count most;
//      within 10% and one or two steps round the wheel next. The candidates are ranked by that first (both, tempo only,
//      unknown, too far), then by weight, so a song that does not blend wins only when none does.
//   4. With Claude Haiku (or Apple Intelligence), the brain chooses among the best 5 and says why (MixDJClaude.m).
//      With Opus or Sonnet the DJ plans a set instead: Claude chooses up to 15 of the best 24 (28 asked their tempo
//      and key) and writes their lines, and the DJ orders them (orderSet: tempo gap, Camelot steps, an energy curve on
//      loudness). With no brain the DJ plans its own sets the same way (planLocalSet: 8 songs with a vibe, 6 following
//      the song, the best that blend), and writes every line itself (MixDJLines.h). A song of the set playing goes on
//      to the next one of it with no request, and so does a song off the set (a skip, Spotify's own next: continueSet);
//      a new set is planned once it is used up, for another vibe or context, or after three skips close together. Whatever the brain
//      fails at falls back to the DJ's own: a set Claude could not plan to the DJ's sets for ten minutes, a pick not
//      made to the DJ's best ranked, and a line missing to the DJ's own, each noted in the log as a fallback.
//   Every step is noted in the DJ's log: the pools by source, the tempo and key read, the best five and why.
//   A song is picked for only once it has played kSettle seconds, so skipping through songs asks for nothing.
//   5. The pick waits until the song has played kQueueAfter seconds (so a vibe changed early still counts), until it
//      is within kQueueBefore of its end, or until AutoMix starts gathering the song's end, and then goes first in
//      Spotify's queue (Play next), ahead of the mix's own songs. An earlier pick of the DJ's left next in the queue
//      becomes the pick instead (adoptLeftover). A song queued by hand anywhere in the songs to come comes first: the DJ
//      queues nothing then and picks again when it plays. The DJ then watches that Spotify has the pick next
//      (lookAtPick): one refused, or never shown nor acknowledged, is sent again; one shown that then leaves was taken
//      out by the listener and stays out. One Spotify has further on, never next, with nothing of the listener's before
//      it, is skipped to as the song ends, or by AutoMix's transition (SGMixDJWantedNext); one the listener moved down
//      stays there. The listener's own queue always wins. What came instead of a pick is said in the log ("played: ...").
//   6. As the pick goes in the queue, with AutoMix on and a Claude key, Haiku plans AutoMix's handover into it
//      (MixDJTransitions.h).
//
// Steering (MixDJ.h: More energy, Calmer, More like this, Not this artist) adds to step 2's weights and step 4's order
// at once: a pick not yet queued is picked again and a set's rest chosen again on the iPhone; a pick queued already that
// goes against the nudge is replaced by one put ahead of it while nothing of the listener's is in the way, and the DJ
// skips the old copy when it comes up; only when the songs at hand are used up is a new set planned (Claude's, told it,
// with a key).
//
// As its pick starts, the DJ's line shows under the Dynamic Island (SGKeyMixDJSayWhy), and the DJ of the vibe may
// say it out loud (MixDJVoice.h), as it says each change of mood.
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGLog.h"
#import "Shared/Player/PlaybackLog.h"
#import "Shared/AlbumMode/AlbumMode.h"
#import "EchoJourney.h"
#import "EchoTools.h"
#import "EchoControls.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/DJQueue.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGAutoMixEngine.h"
#import "MixDJBadge.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Headers/SPTPlayer.h"
#import "MixDJ.h"
#import "EchoStage.h"
#import "MixDJPlaybackIdentity.h"
#import "MixDJChoice.h"
#import "MixDJSettle.h"
#import "MixDJSources.h"
#import "MixDJClaude.h"
#import "MixDJVoice.h"
#import "MixDJVibes.h"
#import "MixDJTransitions.h"
#import "MixDJEleven.h"
#import "MixDJLines.h"
#import "MixDJTaste.h"
#import "EchoCooldown.h"
#import "EchoDiscovery.h"
#import "EchoDiscoveryScore.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import "Shared/SongSnooze/SnoozeStore.h"
#import "EchoPreview.h"
#import "EchoPreviewRules.h"
#import "Shared/Account/SGAccountScope.h"

NSNotificationName const SGMixDJChangedNotification = @"SGMixDJChangedNotification";

static const NSTimeInterval kQueueAfter = 12, kQueueBefore = 45, kSoundWait = 8, kSoundWaitForSet = 12, kSettle = 4;
// The pool: songs taken from the song's mix, the vibe, Discover Weekly and Release Radar (each), a Daily Mix (each, two
// at most), and the most weighed. How many have their tempo and key asked (those known already cost nothing), and how
// many Claude chooses from.
static const NSUInteger kHistory = 150, kMixSongs = 80, kVibeSongs = 60, kListSongs = 60, kDailySongs = 40, kPoolMost = 240;
static const NSUInteger kSounded = 20, kForBrain = 5;
// A set: the candidates Claude chooses from, how many have their tempo and key asked, and how long it is at most.
static const NSUInteger kForSet = 24, kSoundedForSet = 28, kSetLength = 15;
// Spotify's own AI DJ plays from this playlist; its songs are its own business.
static NSString *const kSpotifyDJ = @SGSpotifyDJPlaylist;
// Every Made For You mix's playlist id starts so.
static NSString *const kMadeForYou = @"spotify:playlist:37i9dQZF1E";

@interface SPTPlayerTrack (SGMixDJ)
- (instancetype)initWithURI:(NSURL *)uri albumURI:(NSURL *)album artistURI:(NSURL *)artist andUID:(NSString *)uid;
@end
@interface SPTask : NSObject
- (id)addCallback:(void (^)(id))callback on:(dispatch_queue_t)queue;
- (id)addErrorCallback:(void (^)(NSError *))callback on:(dispatch_queue_t)queue;
@end
@interface SPTPlayerQueueWrapperImpl : NSObject
- (instancetype)initWithPlayer:(id)player;
- (SPTask *)queueMultipleTracks:(NSArray *)tracks loggingParams:(id)params;
@end

#pragma mark - the log

static NSMutableArray<NSString *> *sg_log;
static NSLock *sg_logLock;

void SGMixDJNote(NSString *line) {
    SGLog(@"dj: %@", line);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_log = [NSMutableArray array];
        sg_logLock = [NSLock new];
    });
    static NSDateFormatter *clock;
    [sg_logLock lock];
    if (!clock) {
        clock = [NSDateFormatter new];
        clock.dateFormat = @"HH:mm:ss";
    }
    [sg_log addObject:[NSString stringWithFormat:@"%@ %@", [clock stringFromDate:NSDate.date], line]];
    if (sg_log.count > 400) [sg_log removeObjectsInRange:NSMakeRange(0, 100)];
    [sg_logLock unlock];
}

NSString *SGMixDJLog(void) {
    [sg_logLock lock];
    NSString *lines = [sg_log componentsJoinedByString:@"\n"];
    [sg_logLock unlock];
    NSString *head = [NSString stringWithFormat:@"Spotifix DJ %@ · %@ · vibe %@ · %@ · brain %@ (%@)\n", @(SG_VERSION), SGMixDJOn() ? @"on" : @"off",
                      SGMixDJVibeName() ?: @"none", SGMixDJHasKey() ? SGMixDJModelName() : @"no DJ API key",
                      SGMixDJBrainChoices()[SGMixDJBrainSetting()], SGMixDJOnDeviceUnavailable() ?: @"Apple Intelligence ready"];
    return [head stringByAppendingString:lines ?: @"(nothing yet)"];
}

#pragma mark - settings

BOOL SGMixDJOn(void) {
    return SGHidden(SGKeyMixDJ) && !SGAlbumModeActive();
}

BOOL SGMixDJSuggestionsOnly(void) {
    return SGFlag(SGKeyMixDJSuggestions, NO);
}

// Following a playlist is session state. Never write an observed context into the
// preference for a pinned vibe, or it would still be selected on the next album.
static NSString *sg_playingPlaylist, *sg_vibeFor, *sg_vibeName;

static NSString *pinnedVibe(void) {
    NSString *uri = SGString(SGKeyMixDJVibe);
    return SGMixDJPlaylistContext(uri.UTF8String) || SGMixDJIsMadeVibe(uri) ? uri : nil;
}

BOOL SGMixDJFollowsPlaylist(void) {
    return SGMixDJResolveVibe(pinnedVibe() != nil, SGHidden(SGKeyMixDJFollowSong)) == SGMixDJVibeAutomatic;
}

NSString *SGMixDJPlayingPlaylist(void) {
    return sg_playingPlaylist;
}

NSString *SGMixDJVibeURI(void) {
    NSString *pin = pinnedVibe();
    SGMixDJVibeMode mode = SGMixDJResolveVibe(pin != nil, SGHidden(SGKeyMixDJFollowSong));
    return mode == SGMixDJVibeAutomatic ? sg_playingPlaylist : pin;
}

NSString *SGMixDJVibeName(void) {
    NSString *uri = SGMixDJVibeURI();
    if (!uri) return nil;
    if ([sg_vibeFor isEqualToString:uri] && sg_vibeName.length) return sg_vibeName;
    if (pinnedVibe()) return SGString(SGKeyMixDJVibeName) ?: @"Your mix";
    return SGL(@"settings.mixdj.current_playlist", @"Current playlist");
}

NSString *SGMixDJSummary(void) {
    if (!SGMixDJOn()) return SGL(@"common.off", @"Off");
    if (SGMixDJSuggestionsOnly()) return SGL(@"settings.mixdj.suggestions_only", @"Suggestions only");
    return SGMixDJVibeName() ?: SGL(@"common.on", @"On");
}

static BOOL sg_reportedPlayingPick;
static void changed(void) {
    sg_reportedPlayingPick = SGMixDJPlayingPick();
    [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
}

static void keep(void (^write)(NSUserDefaults *defaults)) {
    SGPrefsWriteUnmemoized(^{ write(NSUserDefaults.standardUserDefaults); });
}

#pragma mark - the mixes

NSArray<NSDictionary *> *SGMixDJKnownMixes(void) {
    NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyMixDJMixes];
    NSMutableArray<NSDictionary *> *mixes = [NSMutableArray array];
    for (id mix in stored) {
        if ([mix isKindOfClass:NSDictionary.class] && [mix[@"uri"] isKindOfClass:NSString.class] && [mix[@"name"] isKindOfClass:NSString.class])
            [mixes addObject:mix];
    }
    return mixes;
}

// A mix with what its own page said filled in: the name when the hub gave none, the cover when it gave none.
static NSDictionary *withDetails(NSDictionary *mix) {
    NSDictionary *covers = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJCovers];
    NSDictionary *found = covers[mix[@"uri"]];
    if (![found isKindOfClass:NSDictionary.class]) return mix;
    NSMutableDictionary *filled = [mix mutableCopy];
    if ([mix[@"unnamed"] boolValue] && [found[@"name"] isKindOfClass:NSString.class] && [found[@"name"] length]) {
        filled[@"name"] = found[@"name"];
        [filled removeObjectForKey:@"unnamed"];
    }
    if (![mix[@"image"] length] && [found[@"image"] isKindOfClass:NSString.class] && [found[@"image"] length]) filled[@"image"] = found[@"image"];
    return filled;
}

// The hub's, then those played and not in it, newest first; 60 in all.
static void keepMixes(NSArray<NSDictionary *> *hub, NSDictionary *played) {
    NSMutableArray<NSDictionary *> *mixes = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSArray<NSDictionary *> *old = SGMixDJKnownMixes();
    void (^add)(NSDictionary *) = ^(NSDictionary *mix) {
        if (mixes.count >= 60 || [seen containsObject:mix[@"uri"]]) return;
        [seen addObject:mix[@"uri"]];
        [mixes addObject:withDetails(mix)];
    };
    if (hub) {
        for (NSDictionary *mix in hub) add(mix);
        for (NSDictionary *mix in old) if ([mix[@"played"] boolValue]) add(mix);
    } else {
        if (played) add(played);
        for (NSDictionary *mix in old) add(mix);
    }
    keep(^(NSUserDefaults *defaults) { [defaults setObject:mixes forKey:SGKeyMixDJMixes]; });
}

// The mixes without a cover or a name are asked their own pages, four at a time, once a session each; what they say
// is kept (SGKeyMixDJCovers) and the list redrawn as it comes.
static void fillDetails(void) {
    static NSMutableSet<NSString *> *asked;
    static NSUInteger running;
    if (!asked) asked = [NSMutableSet set];
    NSMutableArray<NSString *> *wanted = [NSMutableArray array];
    for (NSDictionary *mix in SGMixDJKnownMixes()) {
        if (([mix[@"image"] length] && ![mix[@"unnamed"] boolValue]) || [asked containsObject:mix[@"uri"]]) continue;
        [wanted addObject:mix[@"uri"]];
    }
    __block NSUInteger next = 0, found = 0;
    __block void (^one)(void);
    one = ^{
        if (next >= wanted.count) {
            if (running == 0) {
                if (wanted.count) SGMixDJNote([NSString stringWithFormat:@"mix covers: %lu of %lu found on their pages", (unsigned long)found, (unsigned long)wanted.count]);
                one = nil;
            }
            return;
        }
        NSString *uri = wanted[next++];
        [asked addObject:uri];
        running++;
        SGMixDJMixDetails(uri, ^(NSString *name, NSString *image) {
            running--;
            if (name.length || image.length) {
                found++;
                NSMutableDictionary *covers = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJCovers] mutableCopy] ?: [NSMutableDictionary dictionary];
                if (covers.count > 200) [covers removeAllObjects];
                NSMutableDictionary *entry = [NSMutableDictionary dictionary];
                if (name.length) entry[@"name"] = name;
                if (image.length) entry[@"image"] = image;
                covers[uri] = entry;
                NSMutableArray<NSDictionary *> *mixes = [NSMutableArray array];
                keep(^(NSUserDefaults *defaults) { [defaults setObject:covers forKey:SGKeyMixDJCovers]; });
                for (NSDictionary *mix in SGMixDJKnownMixes()) [mixes addObject:withDetails(mix)];
                keep(^(NSUserDefaults *defaults) {
                    [defaults setObject:mixes forKey:SGKeyMixDJMixes];
                    // A vibe picked while its tile had no name ("entity_card" in 9.2.4's hub) takes the page's.
                    if (name.length && [uri isEqualToString:[defaults stringForKey:SGKeyMixDJVibe]]) [defaults setObject:name forKey:SGKeyMixDJVibeName];
                });
                changed();
            }
            if (one) one();
        });
    };
    for (int i = 0; i < 4 && one; i++) one();
}

void SGMixDJLoadMixes(void (^done)(NSArray<NSDictionary *> *mixes, NSString *error)) {
    SGMixDJHubMixes(^(NSArray<NSDictionary *> *mixes, NSString *error) {
        if (mixes) {
            NSUInteger covered = 0, named = 0;
            for (NSDictionary *mix in mixes) {
                if ([mix[@"image"] length]) covered++;
                if (![mix[@"unnamed"] boolValue]) named++;
            }
            SGMixDJNote([NSString stringWithFormat:@"the hub's mixes: %lu named, %lu with covers, of %lu", (unsigned long)named,
                         (unsigned long)covered, (unsigned long)mixes.count]);
            keepMixes(mixes, nil);
        }
        done(SGMixDJKnownMixes(), mixes ? nil : error);
        changed();
        fillDetails();
    });
}

// A Made For You mix the user plays is one to offer, with the name its page gives it.
static void notePlayedMix(NSString *context) {
    if (![context hasPrefix:kMadeForYou] || [context isEqualToString:kSpotifyDJ]) return;
    for (NSDictionary *mix in SGMixDJKnownMixes()) if ([mix[@"uri"] isEqualToString:context]) return;
    static NSMutableSet<NSString *> *asked;
    if (!asked) asked = [NSMutableSet set];
    if ([asked containsObject:context]) return;
    [asked addObject:context];
    SGMixDJPlaylistTracks(context, 1, ^(NSArray<NSString *> *tracks, NSString *name) {
        if (!name.length) return;
        keepMixes(nil, @{@"uri": context, @"name": name, @"played": @YES});
        SGMixDJNote([NSString stringWithFormat:@"a mix played: %@", name]);
        changed();
        fillDetails();
    });
}

#pragma mark - what it is doing

static NSUInteger sg_generation;
static NSString *sg_for;             // the song playing the pick is for
static SGMixDJStage sg_stage;
static NSString *sg_status;
static NSDictionary *sg_pick;        // uri, title, artist, line, claude
// A set intro can copy sg_pick after the sheet has drawn it. Only a new selection changes this identity.
static NSObject *sg_pickIdentity;
static NSDictionary *sg_queued;      // the pick last put in the queue, for its line as it starts; "for" is the song it follows
static NSString *sg_queuedEntry;    // Spotify's entry of that copy (its UID), once the DJ has seen it among the songs to come
static SGAccountScope *sg_cooldownQueuedOwner, *sg_cooldownPendingOwner;
// Spotify's next song as the song playing last reported it (SGMixDJWatcher): a replaced copy that starts without having
// been next was tapped or moved by the listener (skipOwn). Nil until a report says.
static NSString *sg_nextBefore;
// The song the listener took the DJ's pick out of the queue during (lookAtPick): their queue as they left it stands.
static NSString *sg_takenOutFor;
static NSTimer *sg_timer;
// The pick queued, as Spotify has it: its place among the songs to come (0 next, -1 not there, -2 not looked at yet),
// whether Spotify has shown it at all, whether it has been next, whether the listener moved it down after that,
// whether Spotify acknowledged a send of it, whether the DJ said it acknowledged one it does not show, when it was last
// sent, how many times it was sent again, which send is the latest (a refusal of an earlier one is not this one's), and
// whether the DJ has skipped to it. Checked on player reports and at queue deadlines.
static NSInteger sg_place = -2;
static BOOL sg_placeSeen, sg_wasNext, sg_movedDown, sg_acked, sg_hiddenNoted, sg_skippedTo, sg_handAheadNoted;
static CFAbsoluteTime sg_sentAt;
static NSUInteger sg_resent, sg_sendSerial;
// The last reason the DJ held its pick back (not queued, not skipped to), so each is said once in the log.
static NSString *sg_heldNoted;
// When the DJ last skipped to its pick itself: the song it left is not one the listener skipped (noteSkip).
static CFAbsoluteTime sg_djSkippedAt;
static NSString *sg_pickingFor;     // the song pickFor last went to the network for
static NSMutableArray<NSArray<NSString *> *> *sg_recentArtists;   // artist ids of the songs played, newest first
static NSMutableArray<NSString *> *sg_recentTitles;               // "Title" by Artist, newest first

static void tick(void);

// Time left in the song at which the DJ skips to its pick itself when Spotify has it, but not next. AutoMix's transition,
// when it gathers, goes to the pick on its own (SGMixDJWantedNext).
static const NSTimeInterval kSkipToBefore = 2;
static double positionOf(SPTPlayerState *state);

// Reports handle queue edits immediately. Poll briefly for placement or a ready pick. Once Spotify shows
// the pick behind other songs, the next timed decision is the skip near the end of the current song.
static void keepTimer(void) {
    BOOL waiting = sg_stage == SGMixDJStageQueued &&
        (sg_place > 0 ? !SGMixDJSuggestionsOnly() && !sg_wasNext && !sg_skippedTo : sg_place < 0 && !sg_placeSeen && !sg_hiddenNoted);
    BOOL ready = sg_stage == SGMixDJStageReady && !SGMixDJSuggestionsOnly();
    SPTPlayerState *state = (ready || waiting) ? SGPlayerState() : nil;
    if (!state || state.isPaused || (ready && state.options.repeatingTrack)) {
        [sg_timer invalidate];
        sg_timer = nil;
        return;
    }

    NSTimeInterval delay = 1;
    if (waiting && sg_place > 0) {
        double speed = state.playbackSpeed > 0 ? state.playbackSpeed : 1;
        double untilSkip = (state.duration - positionOf(state) - kSkipToBefore) / speed;
        // Keep a slow fallback for players without regular reports. Never push a pending check back
        // as reports come in. A seek forward or a new speed can bring the deadline closer.
        if (state.duration <= 0) delay = 30;
        else if (untilSkip > 0) delay = MIN(30, MAX(0.1, untilSkip));
    }
    if (sg_timer) {
        if (sg_timer.fireDate.timeIntervalSinceNow > delay + 0.1)
            sg_timer.fireDate = [NSDate dateWithTimeIntervalSinceNow:delay];
        return;
    }
    sg_timer = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        if (timer != sg_timer) return;
        sg_timer = nil;
        tick();
        keepTimer();
    }];
    sg_timer.tolerance = 0.1;
}

static void setStage(SGMixDJStage stage, NSString *status) {
    sg_stage = stage;
    sg_status = status;
    keepTimer();
    changed();
}

void SGMixDJSuggestionsChanged(void) {
    // A pending pick changes mode immediately. Leave songs already in Spotify's queue alone.
    keepTimer();
    changed();
}

NSObject *SGMixDJSuggestion(void) {
    return SGMixDJOn() && SGMixDJSuggestionsOnly() && sg_stage == SGMixDJStageReady ? sg_pickIdentity : nil;
}

SGMixDJStage SGMixDJCurrent(NSString **title, NSString **artist, NSString **line, NSString **status, BOOL *byBrain) {
    if (title) *title = sg_pick[@"title"];
    if (artist) *artist = sg_pick[@"artist"];
    if (line) *line = sg_pick[@"line"];
    if (status) *status = SGMixDJOn() ? sg_status : SGL(@"settings.root.status.dj_off", @"The DJ is off.");
    if (status && SGMixDJSuggestion())
        *status = SGL(@"settings.mixdj.pending", @"Your playlist keeps playing unless you choose this song.");
    if (byBrain) *byBrain = [sg_pick[@"claude"] boolValue];
    return SGMixDJOn() ? sg_stage : SGMixDJStageIdle;
}

NSString *SGMixDJPickWhy(void) {
    NSString *why = sg_pick[@"why"];
    return [why isKindOfClass:NSString.class] && why.length ? why : nil;
}

NSString *SGMixDJPickDetails(void) {
    // A leftover queue entry can be adopted after a different song.
    return SGHidden(SGKeyMixDJTechnical) && [sg_for isEqualToString:sg_pick[@"detailsFor"]] ? sg_pick[@"details"] : nil;
}

NSString *SGMixDJPickedBy(void) {
    NSString *brain = sg_pick[@"brain"];
    return [brain isKindOfClass:NSString.class] && brain.length ? brain : nil;
}

NSString *SGMixDJMenuSubtitle(void) {
    if (!SGMixDJOn()) return SGL(@"common.off", @"Off");
    if (SGMixDJSuggestion()) return [NSString stringWithFormat:SGL(@"settings.mixdj.suggested_title", @"Suggestion: %@"), sg_pick[@"title"]];
    if ((sg_stage == SGMixDJStageQueued || sg_stage == SGMixDJStageReady) && sg_pick[@"title"])
        return [NSString stringWithFormat:@"Up next: %@", sg_pick[@"title"]];
    return SGMixDJVibeName() ? [@"Vibe: " stringByAppendingString:SGMixDJVibeName()] : @"Following the song";
}

#pragma mark - reading the player

static NSString *trackURIOf(SPTPlayerTrack *track) {
    return [track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] ? SGURIString(track.URI) : nil;
}

static double positionOf(SPTPlayerState *state) {
    double at = state.positionAsOfTimestamp;
    if (!state.isPaused && state.timestamp) at += MAX(0, -state.timestamp.timeIntervalSinceNow) * (state.playbackSpeed > 0 ? state.playbackSpeed : 1);
    return at;
}

static NSString *providerOf(SPTPlayerTrack *track) {
    return [track respondsToSelector:@selector(provider)] && [track.provider isKindOfClass:NSString.class] && track.provider.length ? track.provider : nil;
}

static NSString *queuedFlagOf(SPTPlayerTrack *track) {
    id flag = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata[@"is_queued"] : nil;
    return [flag isKindOfClass:NSString.class] ? flag : nil;
}

// In Spotify's queue rather than the context's songs. The provider says so when the track has one ("queue", or
// "context" and "autoplay" for a mix's own songs and what Spotify adds after them); a mix's song flagged is_queued
// with a provider of "context" is the mix's, and the DJ does not wait behind it.
static BOOL queuedByHand(SPTPlayerTrack *track) {
    NSString *provider = providerOf(track);
    if (provider) return [provider isEqualToString:@"queue"];
    return [queuedFlagOf(track) isEqualToString:@"true"];
}

static SPTPlayerTrack *nextOf(SPTPlayerState *state) {
    for (id track in SGPlayerFuture(state)) {
        if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
        NSString *uri = trackURIOf(track);
        if ([uri isEqualToString:@"spotify:delimiter"]) continue;
        return track;
    }
    return nil;
}

// The picks the DJ sent to Spotify's queue and that have not played, oldest first, kept across launches
// (SGKeyMixDJOurs): one still there when another song came (a song tapped in the mix, a skip back, the DJ switched off
// and on, a relaunch) is the DJ's own, not a song queued by hand, and becomes the next pick (adoptLeftover). A pick is
// forgotten only once no copy of it is left among the songs to come (forgetIfGone).
static const NSUInteger kOursMost = 20;
static NSMutableArray<NSString *> *sg_ours;
// The DJ's own picks left in Spotify's queue after a nudge put a new pick ahead of them (Play next, MixDJ.x's steering),
// kept across launches (SGKeyMixDJSuperseded) as {uri, uid: Spotify's entry of that copy when it was seen, ids: its
// artists, ban: replaced for a ban}: the DJ skips each as it comes up (skipOwn), as its own skip, never picks it again
// nor takes it back as its pick (adoptLeftover), and lets it go once it has left the songs to come (pruneSuperseded) or
// its ban is undone.
static NSMutableArray<NSDictionary *> *sg_superseded;

static NSMutableArray<NSDictionary *> *superseded(void) {
    if (!sg_superseded) {
        sg_superseded = [NSMutableArray array];
        NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyMixDJSuperseded];
        for (id entry in [stored isKindOfClass:NSArray.class] ? stored : @[]) {
            if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"uri"] isKindOfClass:NSString.class]) continue;
            NSMutableDictionary *clean = [NSMutableDictionary dictionaryWithObject:entry[@"uri"] forKey:@"uri"];
            if ([entry[@"uid"] isKindOfClass:NSString.class]) clean[@"uid"] = entry[@"uid"];
            clean[@"ids"] = [entry[@"ids"] isKindOfClass:NSArray.class] ? entry[@"ids"] : @[];
            clean[@"ban"] = @([entry[@"ban"] isKindOfClass:NSNumber.class] && [entry[@"ban"] boolValue]);
            [sg_superseded addObject:clean];
        }
    }
    return sg_superseded;
}

static void keepSuperseded(void) {
    NSArray<NSDictionary *> *list = [superseded() copy];
    keep(^(NSUserDefaults *defaults) { [defaults setObject:list forKey:SGKeyMixDJSuperseded]; });
}

static NSDictionary *supersededEntry(NSString *uri) {
    if (!uri.length) return nil;
    for (NSDictionary *entry in superseded()) if ([entry[@"uri"] isEqualToString:uri]) return entry;
    return nil;
}

static BOOL isSuperseded(NSString *uri) {
    return supersededEntry(uri) != nil;
}

static void dropSuperseded(NSString *uri) {
    NSUInteger before = superseded().count;
    [superseded() filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *entry, NSDictionary *bindings) {
        return ![entry[@"uri"] isEqualToString:uri];
    }]];
    if (superseded().count != before) keepSuperseded();
}

// The whole pick of each copy replaced, by uri, for this launch: a copy whose ban is undone is taken back as the pick it
// was, its artists and line with it (adoptLeftover), so a second ban still finds it. After a launch only the artists kept
// in the list are known.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_replacedPicks;

static void keepReplacedPick(NSDictionary *pick) {
    NSString *uri = [pick[@"uri"] isKindOfClass:NSString.class] ? pick[@"uri"] : nil;
    if (!uri.length) return;
    if (!sg_replacedPicks) sg_replacedPicks = [NSMutableDictionary dictionary];
    if (sg_replacedPicks.count >= 40) [sg_replacedPicks removeAllObjects];
    sg_replacedPicks[uri] = pick;
}

static void addSuperseded(NSString *uri, NSString *uid, NSArray *ids, BOOL ban) {
    if (!uri.length) return;
    dropSuperseded(uri);
    NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithObject:uri forKey:@"uri"];
    if (uid.length) entry[@"uid"] = uid;
    entry[@"ids"] = [ids isKindOfClass:NSArray.class] ? ids : @[];
    entry[@"ban"] = @(ban);
    [superseded() addObject:entry];
    // As many as the DJ's own copies kept at most (kOursMost), the oldest let go first.
    while (superseded().count > 20) [superseded() removeObjectAtIndex:0];
    keepSuperseded();
}

// Spotify's entry of a track in its queue ("q0", …): two copies of one song are told apart by it.
static NSString *entryOf(SPTPlayerTrack *track) {
    if (![track respondsToSelector:@selector(UID)]) return nil;
    id uid = track.UID;
    return [uid isKindOfClass:NSString.class] && [uid length] ? uid : nil;
}

static NSMutableArray<NSString *> *ours(void) {
    if (!sg_ours) {
        sg_ours = [NSMutableArray array];
        NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyMixDJOurs];
        for (id uri in [stored isKindOfClass:NSArray.class] ? stored : @[])
            if ([uri isKindOfClass:NSString.class]) [sg_ours addObject:uri];
    }
    return sg_ours;
}

static void keepOurs(void) {
    NSArray<NSString *> *list = [ours() copy];
    keep(^(NSUserDefaults *defaults) { [defaults setObject:list forKey:SGKeyMixDJOurs]; });
}

static void addOurs(NSString *uri) {
    if (!uri.length) return;
    NSMutableArray<NSString *> *list = ours();
    [list removeObject:uri];
    [list addObject:uri];
    if (list.count > kOursMost) [list removeObjectsInRange:NSMakeRange(0, list.count - kOursMost)];
    keepOurs();
}

static BOOL isOursURI(NSString *uri) {
    return uri.length && [ours() containsObject:uri];
}

static BOOL isOurs(SPTPlayerTrack *track) {
    return isOursURI(trackURIOf(track));
}

// How far into Spotify's songs to come the DJ looks for its pick (the core reports some 16).
static const NSUInteger kLookAhead = 30;

// Where `uri` is among the songs to come, 0 for next; NSNotFound when it is not in the first kLookAhead. `found` is
// Spotify's track of it.
static NSUInteger placeOf(SPTPlayerState *state, NSString *uri, SPTPlayerTrack **found) {
    NSUInteger place = 0, looked = 0;
    for (id track in SGPlayerFuture(state)) {
        if (++looked > kLookAhead) break;
        if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
        NSString *each = trackURIOf(track);
        if ([each isEqualToString:@"spotify:delimiter"]) continue;
        if (uri && [each isEqualToString:uri]) {
            if (found) *found = track;
            return place;
        }
        place++;
    }
    return NSNotFound;
}

// Forgets `uri` as the DJ's once no copy of it is left among the songs to come.
static void forgetIfGone(SPTPlayerState *state, NSString *uri) {
    if (!isOursURI(uri) || placeOf(state, uri, NULL) != NSNotFound) return;
    [ours() removeObject:uri];
    keepOurs();
}

// A replaced copy no longer among the songs to come (the listener took it out, cleared the queue, or it played) is let
// go, so a copy of the same song queued later, by the listener or the DJ, is never skipped for it. The song playing is
// skipOwn's, and a report with no songs to come at all (Spotify loading them again) says nothing.
static void pruneSuperseded(SPTPlayerState *state) {
    if (!superseded().count || !nextOf(state)) return;
    NSString *playing = trackURIOf(state.track);
    for (NSDictionary *entry in [superseded() copy]) {
        NSString *uri = entry[@"uri"];
        if ([uri isEqualToString:playing] || placeOf(state, uri, NULL) != NSNotFound) continue;
        SGMixDJNote([NSString stringWithFormat:@"queue: the replaced copy %@ has left the songs to come; it is let go", uri]);
        dropSuperseded(uri);
        forgetIfGone(state, uri);
    }
}

// The first song queued by hand (not one of the DJ's) among the songs to come before `uri`, or among the first
// kLookAhead when `uri` is nil or not there: a song the listener queued plays before the DJ's pick. It looks past the
// mix's own queued songs, since the listener's Add to queue lands behind them.
static SPTPlayerTrack *handQueuedAhead(SPTPlayerState *state, NSString *uri) {
    NSUInteger looked = 0;
    for (id track in SGPlayerFuture(state)) {
        if (++looked > kLookAhead) break;
        if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
        NSString *each = trackURIOf(track);
        if ([each isEqualToString:@"spotify:delimiter"]) continue;
        if (uri && [each isEqualToString:uri]) return nil;
        if (queuedByHand(track) && !isOursURI(each)) return track;
    }
    return nil;
}

// The first song before `uri` (not one of the DJ's) that Spotify says nothing of, no provider and no is_queued: it may
// be one the listener queued, so the DJ does not skip past it.
static SPTPlayerTrack *unsureAhead(SPTPlayerState *state, NSString *uri) {
    NSUInteger looked = 0;
    for (id track in SGPlayerFuture(state)) {
        if (++looked > kLookAhead) break;
        if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
        NSString *each = trackURIOf(track);
        if ([each isEqualToString:@"spotify:delimiter"]) continue;
        if (uri && [each isEqualToString:uri]) return nil;
        if (!isOursURI(each) && !providerOf(track) && !queuedFlagOf(track)) return track;
    }
    return nil;
}

// A song to come for the log: its title, where Spotify says it comes from, and whose it is.
static NSString *labelOf(SPTPlayerTrack *track) {
    NSString *uri = trackURIOf(track);
    NSString *title = [track respondsToSelector:@selector(trackTitle)] && track.trackTitle.length ? track.trackTitle : uri;
    NSString *whose = isOursURI(uri) ? @"the DJ's" : queuedByHand(track) ? @"queued by hand" : @"the context's";
    NSString *flag = queuedFlagOf(track);
    return [NSString stringWithFormat:@"\"%@\" (%@; provider %@%@)", title, whose, providerOf(track) ?: @"none",
            flag ? [@", is_queued " stringByAppendingString:flag] : @""];
}

// Spotify's next `most` songs, for the log.
static NSString *aheadText(SPTPlayerState *state, NSUInteger most) {
    NSMutableArray<NSString *> *said = [NSMutableArray array];
    for (id track in SGPlayerFuture(state)) {
        if (said.count >= most) break;
        if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
        if ([trackURIOf(track) isEqualToString:@"spotify:delimiter"]) continue;
        [said addObject:labelOf(track)];
    }
    return said.count ? [said componentsJoinedByString:@" → "] : @"nothing";
}

static BOOL spotifyDJPlaying(SPTPlayerState *state) {
    if ([SGURIString(state.contextURI) isEqualToString:kSpotifyDJ]) return YES;
    NSDictionary *metadata = [state.track respondsToSelector:@selector(metadata)] ? state.track.metadata : nil;
    return [metadata isKindOfClass:NSDictionary.class] && metadata[@"segment"] != nil;
}

// Why the DJ leaves this song alone, or nil.
static NSString *passOver(SPTPlayerState *state) {
    if (SGAlbumModeActive()) return SGL(@"settings.albummode.title", @"Album Mode");
    NSString *uri = trackURIOf(state.track);
    if (!SGMixDJIsTrackURI(uri)) return @"Waiting for a song.";
    if (spotifyDJPlaying(state)) return @"Spotify's own DJ is playing.";
    if (state.options.repeatingTrack) return @"This song is on repeat.";
    return nil;
}

#pragma mark - history

static NSArray<NSString *> *history(void) {
    NSArray *stored = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyMixDJHistory];
    return [stored isKindOfClass:NSArray.class] ? stored : @[];
}

static void remember(NSString *uri) {
    if (!SGMixDJIsTrackURI(uri)) return;
    NSMutableArray<NSString *> *songs = [history() mutableCopy];
    [songs removeObject:uri];
    [songs insertObject:uri atIndex:0];
    if (songs.count > kHistory) [songs removeObjectsInRange:NSMakeRange(kHistory, songs.count - kHistory)];
    keep(^(NSUserDefaults *defaults) { [defaults setObject:songs forKey:SGKeyMixDJHistory]; });
}

#pragma mark - tempo and key

static NSString *keyName(NSDictionary *sound) {
    static NSArray<NSString *> *names;
    if (!names) names = @[@"C", @"C♯", @"D", @"E♭", @"E", @"F", @"F♯", @"G", @"A♭", @"A", @"B♭", @"B"];
    NSInteger key = sound[@"key"] ? [sound[@"key"] integerValue] : -1;
    if (key < 0 || key > 11) return nil;
    return [NSString stringWithFormat:@"%@ %@", names[key], [sound[@"mode"] integerValue] == 1 ? @"major" : @"minor"];
}

// The Camelot wheel's number (1-12): a fifth up is one step round; a minor key shares its relative major's number.
// 0 for no key, or one the analysis is too unsure of (key_confidence under 0.2) to mix on.
static NSInteger camelot(NSDictionary *sound, BOOL *minor) {
    int key = sound[@"key"] ? [sound[@"key"] intValue] : -1;
    int mode = sound[@"mode"] ? [sound[@"mode"] intValue] : -1;
    *minor = mode == 0;
    return SGMixDJCamelot(key, mode, sound[@"key_confidence"] ? [sound[@"key_confidence"] doubleValue] : NAN);
}

static NSString *camelotName(NSDictionary *sound) {
    BOOL minor = NO;
    NSInteger number = camelot(sound, &minor);
    return number ? [NSString stringWithFormat:@"%ld%@", (long)number, minor ? @"A" : @"B"] : nil;
}

// Steps between two keys on the Camelot wheel, as Spotify's mixing counts them (same, one step, two steps): one per
// number round the wheel, one more to change letter (the relative major or minor). -1 when either key is unknown.
static NSInteger camelotSteps(NSDictionary *a, NSDictionary *b) {
    BOOL minorA = NO, minorB = NO;
    NSInteger x = camelot(a, &minorA), y = camelot(b, &minorB);
    if (!x || !y) return -1;
    NSInteger round = labs(x - y);
    return MIN(round, 12 - round) + (minorA != minorB ? 1 : 0);
}

// How much faster `to` is than `from`, after halving or doubling one (0.08 is 8% faster, -0.08 slower); NAN unknown.
static double tempoShift(NSDictionary *from, NSDictionary *to) {
    return SGMixDJTempoShift([from[@"tempo"] doubleValue], [to[@"tempo"] doubleValue]);
}

// How far apart two tempos are, after halving or doubling one: 0 is the same.
static double tempoGap(NSDictionary *a, NSDictionary *b) {
    return fabs(tempoShift(b, a));
}

#pragma mark - the vibe

static NSArray<NSString *> *sg_vibeTracks;
static NSSet<NSString *> *sg_vibeArtists;
static NSArray<NSString *> *sg_vibeSample;
static NSDate *sg_vibeAt;

static NSString *describe(NSDictionary *info) {
    NSArray *artists = info[@"artists"];
    NSString *by = artists.count ? [artists componentsJoinedByString:@", "] : @"unknown artist";
    return [NSString stringWithFormat:@"\"%@\" by %@", info[@"title"], by];
}

// A mix's songs, or those of a vibe Claude made (its seeds and their song mixes).
static void vibeTracks(NSString *uri, void (^got)(NSArray<NSString *> *tracks, NSString *name)) {
    if (SGMixDJIsMadeVibe(uri)) SGMixDJMadeVibeTracks(uri, got);
    else SGMixDJPlaylistTracks(uri, 100, got);
}

// The vibe's songs, their artists and a sample to show Claude; asked again after six hours (mixes change daily).
static void loadVibe(NSString *uri, NSUInteger generation, void (^done)(void)) {
    if (!uri || ([sg_vibeFor isEqualToString:uri] && sg_vibeTracks.count && -sg_vibeAt.timeIntervalSinceNow < 6 * 3600)) {
        done();
        return;
    }
    vibeTracks(uri, ^(NSArray<NSString *> *tracks, NSString *name) {
        if (!tracks.count || generation != sg_generation || ![uri isEqualToString:SGMixDJVibeURI()]) {
            done();
            return;
        }
        SGMixDJTrackInfo([tracks subarrayWithRange:NSMakeRange(0, MIN(tracks.count, (NSUInteger)50))], ^(NSDictionary<NSString *, NSDictionary *> *info) {
            if (generation != sg_generation || ![uri isEqualToString:SGMixDJVibeURI()]) {
                done();
                return;
            }
            NSMutableSet<NSString *> *artists = [NSMutableSet set];
            NSMutableArray<NSString *> *sample = [NSMutableArray array];
            for (NSString *track in tracks) {
                NSDictionary *each = info[track];
                if (!each) continue;
                [artists addObjectsFromArray:each[@"artistIDs"]];
                if (sample.count < 25) [sample addObject:describe(each)];
            }
            sg_vibeFor = uri;
            sg_vibeName = name;
            if (name.length && [uri isEqualToString:pinnedVibe()] && ![name isEqualToString:SGString(SGKeyMixDJVibeName)]) {
                // A manually pinned playlist may initially have only its placeholder.
                [NSUserDefaults.standardUserDefaults setObject:name forKey:SGKeyMixDJVibeName];
                SGPrefsChanged();
            }
            sg_vibeTracks = tracks;
            sg_vibeArtists = artists;
            sg_vibeSample = sample;
            sg_vibeAt = NSDate.date;
            SGMixDJNote([NSString stringWithFormat:@"vibe %@: %lu songs, %lu artists", name ?: uri, (unsigned long)tracks.count, (unsigned long)artists.count]);
            done();
        });
    });
}

static double median(NSMutableArray<NSNumber *> *values) {
    [values sortUsingSelector:@selector(compare:)];
    NSUInteger n = values.count;
    return n % 2 ? values[n / 2].doubleValue : (values[n / 2 - 1].doubleValue + values[n / 2].doubleValue) / 2;
}

NSDictionary *SGMixDJVibeSound(NSString *uri) {
    if (!uri || ![sg_vibeFor isEqualToString:uri]) return nil;
    NSMutableArray<NSNumber *> *tempos = [NSMutableArray array], *louds = [NSMutableArray array];
    for (NSString *track in sg_vibeTracks) {
        NSDictionary *sound = SGMixDJSoundKnown(track);
        if ([sound[@"tempo"] doubleValue] > 30) [tempos addObject:sound[@"tempo"]];
        if (sound[@"loudness"]) [louds addObject:sound[@"loudness"]];
    }
    if (tempos.count < 6 || louds.count < 6) return nil;
    return @{@"tempo": @(median(tempos)), @"loudness": @(median(louds))};
}

#pragma mark - the listener's lists and taste

// Where a candidate came from: SGMixDJFrom (MixDJLines.h).

// Songs Spotify picked for this listener rather than for the song playing, from the Made For You hub's mixes the DJ
// keeps already (SGMixDJKnownMixes): Discover Weekly, Release Radar and up to six Daily Mixes, each read with
// context-resolve as any mix is, once in six hours. One the hub does not have, or names in another language, is left out.
static NSDictionary<NSString *, NSArray<NSString *> *> *sg_lists;   // "discover", "releases" or a Daily Mix's URI: its songs
static NSDictionary<NSString *, NSString *> *sg_listNames, *sg_listURIs;
static NSDate *sg_listsAt;
static BOOL sg_listsLoading, sg_listsAskedHub;

static NSString *listOf(NSDictionary *mix) {
    NSString *uri = mix[@"uri"], *name = [mix[@"name"] lowercaseString];
    if ([name isEqualToString:@"discover weekly"] || [uri hasPrefix:@"spotify:playlist:37i9dQZEVXc"]) return @"discover";
    if ([name isEqualToString:@"release radar"] || [uri hasPrefix:@"spotify:playlist:37i9dQZEVXb"]) return @"releases";
    if ([name hasPrefix:@"daily mix"]) return uri;
    return nil;
}

static void loadLists(void (^done)(void)) {
    if (sg_listsLoading || (sg_listsAt && -sg_listsAt.timeIntervalSinceNow < 6 * 3600)) {
        done();
        return;
    }
    NSMutableDictionary<NSString *, NSString *> *uris = [NSMutableDictionary dictionary], *names = [NSMutableDictionary dictionary];
    NSUInteger daily = 0;
    for (NSDictionary *mix in SGMixDJKnownMixes()) {
        NSString *list = listOf(mix);
        if (!list || uris[list]) continue;
        if ([list hasPrefix:@"spotify:"] && daily++ >= 6) continue;
        uris[list] = mix[@"uri"];
        names[list] = mix[@"name"];
    }
    if (!uris.count) {
        // Before the DJ's sheet was ever opened the hub's mixes are not known: asked once a launch, for the next pick.
        if (!sg_listsAskedHub) {
            sg_listsAskedHub = YES;
            SGMixDJNote(@"the listener's lists: no Discover Weekly, Release Radar or Daily Mix among the mixes known; asking the hub");
            SGMixDJLoadMixes(^(NSArray<NSDictionary *> *mixes, NSString *error) {});
        }
        done();
        return;
    }
    sg_listsLoading = YES;
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *lists = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();
    [uris enumerateKeysAndObjectsUsingBlock:^(NSString *list, NSString *uri, BOOL *stop) {
        dispatch_group_enter(group);
        SGMixDJPlaylistTracks(uri, kListSongs, ^(NSArray<NSString *> *tracks, NSString *name) {
            if (tracks.count) lists[list] = tracks;
            dispatch_group_leave(group);
        });
    }];
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        sg_listsLoading = NO;
        sg_lists = lists;
        sg_listNames = names;
        sg_listURIs = uris;
        // None answering is asked again in half an hour, not six.
        sg_listsAt = lists.count ? NSDate.date : [NSDate dateWithTimeIntervalSinceNow:-5.5 * 3600];
        NSMutableArray<NSString *> *said = [NSMutableArray array];
        for (NSString *list in lists) [said addObject:[NSString stringWithFormat:@"%@ %lu", names[list], (unsigned long)lists[list].count]];
        SGMixDJNote([NSString stringWithFormat:@"the listener's lists: %@ (%lu asked)", said.count ? [said componentsJoinedByString:@", "] : @"none answered",
                     (unsigned long)uris.count]);
        done();
    });
}

// What the listener plays, from Listening stats' log of the last 90 days: the artists played 5 times or more (by
// lowercase name, the log's own key), the songs played 3 times or more, and the top artists by name. Counted again
// ten minutes later at most.
static NSDictionary<NSString *, NSNumber *> *sg_yourArtists, *sg_yourSongs;
static NSSet<NSString *> *sg_heardSongs;
static NSArray<NSString *> *sg_yourTop;
static NSDate *sg_tasteAt;

static void loadTaste(void) {
    if (sg_tasteAt && -sg_tasteAt.timeIntervalSinceNow < 600) return;
    sg_tasteAt = NSDate.date;
    int64_t since = (int64_t)NSDate.date.timeIntervalSince1970 - 90 * 86400;
    NSCountedSet<NSString *> *artists = [NSCountedSet set], *songs = [NSCountedSet set];
    for (SGPlay *play in SGListeningLog().plays) {
        if (play.end < since) continue;
        if (play.artist.length) [artists addObject:play.artist];
        if (SGMixDJIsTrackURI(play.uri)) [songs addObject:play.uri];
    }
    NSMutableDictionary<NSString *, NSNumber *> *byArtist = [NSMutableDictionary dictionary], *bySong = [NSMutableDictionary dictionary];
    for (NSString *name in artists) {
        NSUInteger plays = [artists countForObject:name];
        if (plays >= 5) byArtist[name.lowercaseString] = @(plays + [byArtist[name.lowercaseString] unsignedIntegerValue]);
    }
    for (NSString *uri in songs) if ([songs countForObject:uri] >= 3) bySong[uri] = @([songs countForObject:uri]);
    sg_yourArtists = byArtist;
    sg_yourSongs = bySong;
    sg_heardSongs = [NSSet setWithArray:songs.allObjects];
    sg_yourTop = [[artists.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSUInteger x = [artists countForObject:a], y = [artists countForObject:b];
        return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : [a compare:b];
    }] subarrayWithRange:NSMakeRange(0, MIN(artists.count, (NSUInteger)8))];
}

static BOOL playsArtist(NSDictionary *info) {
    for (NSString *name in info[@"artists"]) if (sg_yourArtists[name.lowercaseString]) return YES;
    return NO;
}

// The listener's plays of the song's artist they play most, over 90 days (0 under 5).
static NSUInteger artistPlaysOf(NSDictionary *info) {
    NSUInteger most = 0;
    for (NSString *name in info[@"artists"]) most = MAX(most, [sg_yourArtists[name.lowercaseString] unsignedIntegerValue]);
    return most;
}

#pragma mark - picking

// A candidate, as the DJ weighs it. `taste` is everything but tempo and key; `score` adds them. `tier` is how it
// stands with the song playing by Spotify's own matching rule (tempo within 10%, half or double counted the same, and
// a key at most two Camelot steps away): 0 both, 1 tempo only, 2 not known, 3 tempo too far.
typedef struct {
    double score, taste, gap;   // gap: tempo gap after halving or doubling, NAN unknown
    NSUInteger from, radioPlace;   // SGMixDJFrom; its place in the song's mix from 1, 0 when not in it
    NSInteger popularity, keySteps;   // keySteps: Camelot steps from the song playing, -1 unknown
    int tier;
    double memory;   // the taste memory's standing of its artists and of the song itself (MixDJTaste.h)
    double songMemory, discoveryBias;
    double steer;    // what the listener's steering adds (steerScore), taken out again when it is weighed afresh
    double liked;    // of that, what More like this adds
    double way;      // with More energy or Calmer in force: how far it moves the way asked, in steps of 2 dB or 4% of
                     // tempo (1 a real step, -1 a real step the other way); NAN unknown or no such nudge
    int baseTier;    // the tier before steering moved it
    BOOL inVibe, vibeArtist, sameArtist, recentArtist, linked, yourArtist, yourSong;
} SGMixDJScore;

// A pick of the DJ's the listener left within kSkipSeconds of its start was skipped: it counts against its artist and
// itself in the taste memory (MixDJTaste.h), which fades over weeks. When the last skips came (three within kSkipBurst
// and the DJ drops its set and says so), and how many picks the DJ has made (steering lasts a number of picks).
static const NSTimeInterval kSkipSeconds = 30, kSkipBurst = 180;
static NSMutableArray<NSNumber *> *sg_skipTimes;
static NSUInteger sg_picksMade;

static BOOL shares(NSArray<NSString *> *a, id b) {
    for (NSString *one in a) if ([b containsObject:one]) return YES;
    return NO;
}

static NSString *plainTitle(NSString *title) {
    // "Song - Remastered 2011", "Song (feat. X)": the song's own name, for telling versions apart.
    NSString *plain = title.lowercaseString;
    for (NSString *cut in @[@" - ", @" (", @" ["]) {
        NSRange at = [plain rangeOfString:cut];
        if (at.location != NSNotFound && at.location > 0) plain = [plain substringToIndex:at.location];
    }
    return [plain stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

// The set Opus or Sonnet chose, or the DJ chose on its own (planLocalSet), in the DJ's order: its songs in play order,
// the line for each (and its fixed sentence and why, for the DJ's own), what is known of them, the vibe it was planned
// for ("" for none) and who chose it (nil for the DJ). A song playing that is in it goes on to the one after it with no
// request.
static NSArray<NSString *> *sg_set;
// Only the exact plan confirmed in Preview may override one-at-a-time
// picking. A new ranking, vibe or steering decision releases that plan.
static __weak NSArray<NSString *> *sg_reviewedSet;
static NSDictionary<NSString *, NSString *> *sg_setLines, *sg_setSegues, *sg_setWhy;
static NSDictionary<NSString *, NSDictionary *> *sg_setInfo;
static NSString *sg_setVibe, *sg_setBrain;
// A set the cloud model could not plan is not asked for again for a while; the DJ plans its own meanwhile.
static NSDate *sg_cloudFailedAt;

// Leave the current song and any queued music alone. Plan the next set with the new brain.
void SGMixDJBrainChanged(void) {
    sg_set = nil;
    sg_cloudFailedAt = nil;
    changed();
}

// Where the set has got to: the place of its song made the pick last, when, and in which context. A song off the set
// that comes next (the listener skipped a song of it or its pick, or Spotify's own next played) goes on from there.
static NSUInteger sg_setAt = NSNotFound;
static CFAbsoluteTime sg_setUsedAt;
static NSString *sg_setContext;
// What the set was chosen from, for steering to choose its rest again (replanRest), and the songs steering put in a
// set Claude chose, which are the DJ's and not Claude's. The last gathered, for steering a single pick.
@class SGMixDJGathered;
static SGMixDJGathered *sg_setG, *sg_lastG;
static NSSet<NSString *> *sg_setOwn;
// The song (by its generation) a brain's answer is awaited for, 0 for none: steering does not start that pick again
// under it, so no request is wasted, but keeps the nudge for when it lands (applyPending). A slow answer for an earlier
// song does not hold up this one's.
static NSUInteger sg_askingFor;
// The song the last pick was counted for: a nudge lasts a number of picks, and picking again for the same song (a
// nudge, a brain's answer that came late) is not another.
static NSString *sg_countedFor;
static void applyPending(NSUInteger generation);
// How long a set waits to be gone on with: longer and the listener has moved on.
static const NSTimeInterval kSetKept = 30 * 60;

// Set-capable cloud models plan ahead unless the brain is On iPhone.
static BOOL cloudSets(void) {
    return SGMixDJHasKey() && SGMixDJPlansSets() && SGMixDJBrainSetting() != SGMixDJBrainDevice;
}

// Not while Claude is on hold (SGMixDJCloudPaused): the DJ plans its own sets until it is asked again.
static BOOL cloudSetsNow(void) {
    return cloudSets() && !SGMixDJCloudPaused() && (!sg_cloudFailedAt || -sg_cloudFailedAt.timeIntervalSinceNow > 600);
}

// The DJ plans its own sets when nothing else picks (no key, no Apple Intelligence), and in place of Claude's while it is
// on hold and for the ten minutes after Claude could not plan one. Haiku and Apple Intelligence pick one song at a time, as before.
static BOOL localSets(void) {
    return !SGMixDJHasBrain() || (cloudSets() && !cloudSetsNow());
}

static BOOL planningSets(void) {
    return cloudSetsNow() || localSets();
}

static BOOL echoMaySuggest(NSString *uri) {
    return SGEchoCooldownAllows(uri) && !SGSongSnoozed(uri);
}

// Record a slot only after a pick actually starts. A manual song, a paused
// queue entry or a discarded preview never changes the rotation.
static NSMutableArray<NSString *> *rotationHistory(void) {
    static SGAccountScope *owner;
    static NSMutableArray<NSString *> *artists;
    if (owner != SGAccountScope.current) {
        owner = SGAccountScope.current;
        artists = owner ? [NSMutableArray array] : nil;
    }
    return artists;
}

static BOOL rotationAllows(NSArray<NSString *> *recent, NSDictionary *info, NSUInteger gap) {
    if (!gap || !recent.count) return YES;
    NSString *artist = [info[@"artistIDs"] firstObject];
    return !artist.length || SGEchoRotationAllowed(gap, [recent indexOfObject:artist]);
}

static void advanceRotation(NSMutableArray<NSString *> *recent, NSString *artist) {
    [recent insertObject:artist ?: @"" atIndex:0];
    if (recent.count > SGEchoArtistLimit) [recent removeLastObject];
}

static NSString *echoWaitReason(void) {
    return SGL(@"settings.mixdj.cooldown_wait", @"Echo will leave this song out of its picks for now. Your queue will continue.");
}

NSArray<NSString *> *SGMixDJSetAhead(void) {
    NSUInteger at = sg_pick ? [sg_set indexOfObject:sg_pick[@"uri"]] : NSNotFound;
    if (at == NSNotFound || !SGMixDJOn()) return @[];
    NSMutableArray<NSString *> *ahead = [NSMutableArray array];
    NSMutableArray *rotation = [rotationHistory() mutableCopy];
    NSUInteger gap = SGEchoRotationGap();
    advanceRotation(rotation, [sg_pick[@"artistIDs"] firstObject]);
    for (NSUInteger i = at + 1; i < sg_set.count; i++) {
        if (!echoMaySuggest(sg_set[i])) continue;
        NSDictionary *info = sg_setInfo[sg_set[i]];
        if (!rotationAllows(rotation, info, gap)) continue;
        if (sg_set == sg_reviewedSet && !SGEchoPreviewAllowed(sg_set[i], info)) continue;
        advanceRotation(rotation, [info[@"artistIDs"] firstObject]);
        NSArray *artists = info[@"artists"];
        if (info) [ahead addObject:[NSString stringWithFormat:@"%@ · %@", info[@"title"], artists.firstObject ?: @""]];
    }
    return ahead;
}

// The mood: moved by each vibe chosen and by the DJ switched on, so the first pick after it is known (its line says so).
// sg_lineMood is the mood of the last pick made.
static NSUInteger sg_mood, sg_lineMood;
static NSString *pickDetails(SGMixDJGathered *g, NSString *uri, NSString *previous);
static NSDictionary *pickFacts(SGMixDJGathered *g, NSString *uri, NSString *previous);

// `brain` is who picked ("Apple Intelligence" or Claude's model), nil for the DJ's own ranking. `segue` is the line's
// fixed sentence for ElevenLabs (MixDJLines.h), `why` the tags the card shows, each nil when there is none.
static void finishPick(NSUInteger generation, SGMixDJGathered *g, NSDictionary *info, NSString *uri, NSString *line, NSString *segue, NSString *why,
                       NSString *brain, NSString *how, NSString *status) {
    if (generation != sg_generation) return;
    if (!echoMaySuggest(uri) || !rotationAllows(rotationHistory(), info, SGEchoRotationGap())) {
        sg_pick = nil;
        sg_pickIdentity = nil;
        setStage(SGMixDJStageWaiting, echoWaitReason());
        return;
    }
    NSArray *artists = info[@"artists"];
    sg_pickIdentity = [NSObject new];
    sg_pick = @{@"uri": uri, @"title": info[@"title"] ?: @"A song", @"artist": artists.firstObject ?: @"",
                @"artistIDs": [info[@"artistIDs"] isKindOfClass:NSArray.class] ? info[@"artistIDs"] : @[],
                @"artists": [artists isKindOfClass:NSArray.class] ? artists : @[],
                @"details": pickDetails(g, uri, sg_for) ?: @"", @"detailsFor": sg_for ?: @"",
                @"facts": pickFacts(g, uri, sg_for) ?: @{},
                @"line": line ?: @"", @"segue": segue ?: @"", @"why": why ?: @"", @"claude": @(brain != nil), @"brain": brain ?: @""};
    sg_lineMood = sg_mood;
    sg_heldNoted = nil;
    if (![sg_countedFor isEqualToString:sg_for]) {
        sg_countedFor = sg_for;
        sg_picksMade++;
    }
    NSUInteger inSet = [sg_set indexOfObject:uri];
    if (inSet != NSNotFound) {
        sg_setAt = inSet;
        sg_setUsedAt = CFAbsoluteTimeGetCurrent();
        sg_setContext = SGURIString(SGPlayerState().contextURI) ?: @"";
    }
    SGMixDJNote([NSString stringWithFormat:@"pick for %@: %@ (%@)%@", sg_for, describe(info), how,
                 line.length ? [@" — " stringByAppendingString:line] : @""]);
    setStage(SGMixDJStageReady, status ?: @"Picked. It goes in the queue in a moment.");
}

// What the DJ knows of its candidates once gathered: the song playing, their details, their scores best first, and
// tempo and key for those it could read.
@interface SGMixDJGathered : NSObject
@property (nonatomic, weak) SGAccountScope *previewOwner;
@property (nonatomic, copy) NSString *current;
@property (nonatomic, strong) NSDictionary *now, *nowSound, *info;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *sounds;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSValue *> *scores;
@property (nonatomic, strong) NSMutableArray<NSString *> *ranked;
@property (nonatomic) BOOL vibeLoaded;
@end
@implementation SGMixDJGathered
- (SGMixDJScore)scoreOf:(NSString *)uri {
    SGMixDJScore s = {0};
    [self.scores[uri] getValue:&s];
    return s;
}
- (void)setScore:(SGMixDJScore)s of:(NSString *)uri {
    self.scores[uri] = [NSValue valueWithBytes:&s objCType:@encode(SGMixDJScore)];
}
// Best first: by tier, then by score.
- (void)rank {
    [self.ranked sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        SGMixDJScore x = [self scoreOf:a], y = [self scoreOf:b];
        if (x.tier != y.tier) return x.tier < y.tier ? NSOrderedAscending : NSOrderedDescending;
        return x.score > y.score ? NSOrderedAscending : x.score < y.score ? NSOrderedDescending : NSOrderedSame;
    }];
}
@end

// Snapshot the actual ranking before a nudge can reorder it. The score belongs
// to the local pool even when a model chose the song. The two audio rows compare
// the actual pair, which can differ from the original seed later in a set.
static NSString *pickDetails(SGMixDJGathered *g, NSString *uri, NSString *previous) {
    if (!g.scores[uri] || !previous) return nil;
    NSUInteger rank = [g.ranked indexOfObject:uri];
    if (rank == NSNotFound) return nil;
    SGMixDJScore s = [g scoreOf:uri];
    NSString *unknown = SGL(@"settings.mixdj.pick_unknown", @"Unknown");
    NSMutableArray<NSString *> *rows = [NSMutableArray array];
    if (![previous isEqualToString:g.current])
        [rows addObject:[NSString stringWithFormat:SGL(@"settings.mixdj.pick_reference", @"Ranked against %@"), g.now[@"title"] ?: unknown]];
    [rows addObject:[NSString stringWithFormat:SGL(@"settings.mixdj.local_rank", @"Local rank %lu/%lu · score %.1f"),
                     (unsigned long)rank + 1, (unsigned long)g.ranked.count, s.score]];
    double audio = s.score - s.taste - s.steer;
    [rows addObject:[NSString stringWithFormat:SGL(@"settings.mixdj.pick_weights", @"Taste %.1f · audio %+.1f · steering %+.1f"),
                     s.taste, fabs(audio) < 0.05 ? 0 : audio, s.steer]];
    NSDictionary *a = [previous isEqualToString:g.current] ? g.nowSound : g.sounds[previous], *b = g.sounds[uri];
    double from = [a[@"tempo"] doubleValue], to = [b[@"tempo"] doubleValue], gap = tempoGap(b, a);
    NSString *before = from > 0 ? [NSString stringWithFormat:@"%.1f", from] : unknown;
    NSString *after = to > 0 ? [NSString stringWithFormat:@"%.1f", to] : unknown;
    NSString *tempo = [NSString stringWithFormat:@"BPM  %@ → %@", before, after];
    if (isfinite(gap)) tempo = [tempo stringByAppendingFormat:@" · %@", [NSString stringWithFormat:SGL(@"settings.mixdj.pick_gap", @"Beat gap %.1f%%"), gap * 100]];
    [rows addObject:tempo];
    NSString *keyA = camelotName(a), *keyB = camelotName(b);
    NSString *keys = [NSString stringWithFormat:@"Camelot  %@ → %@", keyA ?: unknown, keyB ?: unknown];
    if (keyA && keyB) keys = [keys stringByAppendingFormat:@" · %@", [NSString stringWithFormat:SGL(@"settings.mixdj.pick_steps", @"Key distance %ld"), (long)camelotSteps(a, b)]];
    [rows addObject:keys];
    return [rows componentsJoinedByString:@"\n"];
}

// Keep the ranking facts with the pick. The next ranking can arrive while
// this one is playing. A generated introduction is never treated as evidence.
static NSDictionary *pickFacts(SGMixDJGathered *g, NSString *uri, NSString *previous) {
    if (!previous || !g.previewOwner || !g.scores[uri]) return nil;
    SGMixDJScore s = [g scoreOf:uri];
    NSMutableArray<NSString *> *facts = [NSMutableArray array];
    if (s.from & SGMixDJFromVibe) [facts addObject:SGL(@"echo.why.vibe", @"It’s in your selected mix.")];
    if (s.from & SGMixDJFromRadio) [facts addObject:SGL(@"echo.why.radio", @"It’s in the song radio Echo used for this set.")];
    if (s.from & SGMixDJFromDiscover) [facts addObject:@"Discover Weekly"];
    if (s.from & SGMixDJFromReleases) [facts addObject:@"Release Radar"];
    if (s.from & SGMixDJFromDaily) [facts addObject:@"Daily Mix"];
    if (s.yourArtist) [facts addObject:SGL(@"echo.why.artist", @"You’ve listened to this artist before.")];
    if (s.memory > 0.05) [facts addObject:SGL(@"echo.why.taste", @"Your past reactions gave this song a boost.")];
    if (s.steer > 0.05) [facts addObject:SGL(@"echo.why.steer", @"Your steering settings raised its score.")];
    NSDictionary *from = [previous isEqual:g.current] ? g.nowSound : g.sounds[previous];
    double gap = tempoGap(g.sounds[uri], from);
    if (isfinite(gap) && gap <= 0.05)
        [facts addObject:SGL(@"echo.why.beat", @"Its beat closely matches the previous song.")];
    NSInteger keys = camelotSteps(g.sounds[uri], from);
    if (keys >= 0 && keys <= 1) [facts addObject:SGL(@"echo.why.key", @"The two songs have compatible keys.")];
    NSUInteger rank = [g.ranked indexOfObject:uri];
    if (rank != NSNotFound && !facts.count)
        [facts addObject:[NSString stringWithFormat:SGL(@"settings.mixdj.local_rank", @"Local rank %lu/%lu · score %.1f"),
            (unsigned long)rank + 1, (unsigned long)g.ranked.count, s.score]];
    if (!facts.count) return nil;
    return @{@"owner":g.previewOwner, @"text":[facts componentsJoinedByString:@"\n"]};
}

#pragma mark - steering, as it weighs

// The listener's nudges (MixDJ.h): energy -2 (much calmer) to 2 (much more), and the song "More like this" was asked
// over, with its details, sound and song mix; each until sg_picksMade reaches its Until.
static NSInteger sg_energy;
static NSUInteger sg_energyUntil, sg_likeUntil;
// When a new vibe ended the nudges in force, for the sheet to say so a moment (SGMixDJSteerJustReset).
static CFAbsoluteTime sg_steerResetAt;
static NSString *sg_likeSeed;
static NSDictionary *sg_likeInfo, *sg_likeSound;
static NSArray<NSString *> *sg_likeTracks;
static NSSet<NSString *> *sg_likeSet;
static const NSUInteger kEnergyPicks = 10, kLikePicks = 6;

static NSInteger energyNow(void) {
    return sg_picksMade < sg_energyUntil ? sg_energy : 0;
}

static BOOL likeNow(void) {
    return sg_likeSeed && sg_picksMade < sg_likeUntil;
}

// How far `to` moves from `from` the way `energy` asks (above 0 louder and faster, below quieter and slower), in steps:
// 2 dB of loudness or 4% of tempo (after halving or doubling) is one. NAN when neither is known or nothing is asked.
static double wayOf(NSDictionary *from, NSDictionary *to, NSInteger energy) {
    if (!energy || !from || !to) return NAN;
    BOOL loud = from[@"loudness"] && to[@"loudness"];
    double shift = tempoShift(from, to);
    if (!loud && isnan(shift)) return NAN;
    double rise = loud ? [to[@"loudness"] doubleValue] - [from[@"loudness"] doubleValue] : 0;
    double faster = isnan(shift) ? 0 : MAX(-0.25, MIN(0.25, shift));
    return (energy > 0 ? 1 : -1) * (MAX(-8.0, MIN(8.0, rise)) / 2 + faster / 0.04);
}

// What the nudges add to `uri`, weighed after `from` (the song it would follow). The last nudge's share is taken out
// first.
//
// More energy and Calmer rank by how well a song blends the way asked, not blend first: a song that moves that way by a
// real step (wayOf at least 1) and blends (tempo within 5%, or moving the asked way by up to 15%; a key at most two
// steps round, else a tier down) comes first; one that does not move comes after every song that does, and one that
// moves the other way by a real step after those. The score leans on loudness and tempo within each tier.
//
// More like this adds being in the seed's song mix, by its artist, near its tempo, key and loudness.
static void steerScore(SGMixDJGathered *g, NSString *uri, SGMixDJScore *s, NSDictionary *from) {
    s->score -= s->steer;
    s->tier = s->baseTier;
    s->steer = 0;
    s->liked = 0;
    s->way = NAN;
    NSDictionary *sound = g.sounds[uri];
    NSInteger energy = energyNow();
    double way = wayOf(from, sound, energy);
    if (!isnan(way)) {
        double rise = sound[@"loudness"] && from[@"loudness"] ? [sound[@"loudness"] doubleValue] - [from[@"loudness"] doubleValue] : 0;
        double shift = tempoShift(from, sound), faster = isnan(shift) ? 0 : MAX(-0.25, MIN(0.25, shift));
        s->steer += energy * (0.25 * MAX(-8.0, MIN(8.0, rise)) + 6 * faster);
        s->way = way;
        if (way >= 1) {
            double toward = (energy > 0 ? 1 : -1) * shift, gap = tempoGap(sound, from);
            NSInteger steps = camelotSteps(sound, from);
            // A song whose tempo was not read moves the way asked on loudness alone, and whether it blends is not known:
            // it keeps its own tier (2, below every song known to move that way), used only when none known does.
            if (isnan(shift)) s->tier = MAX(s->baseTier, 1);
            else if (gap <= 0.05 || (toward > 0 && toward <= 0.15)) s->tier = steps < 0 || steps <= 2 ? 0 : 1;
            else s->tier = !isnan(gap) && gap <= 0.10 ? 1 : 3;
        } else if (way <= -1) s->tier = MAX(s->baseTier, 2);
        else s->tier = MAX(s->baseTier, 1);
    }
    if (likeNow()) {
        if ([sg_likeSet containsObject:uri]) s->liked += 0.8;
        if (shares(g.info[uri][@"artistIDs"], sg_likeInfo[@"artistIDs"])) s->liked += 0.6;
        if (sound && sg_likeSound) {
            double gap = tempoGap(sound, sg_likeSound);
            if (!isnan(gap)) s->liked += gap <= 0.05 ? 0.6 : gap <= 0.10 ? 0.3 : -0.3;
            NSInteger steps = camelotSteps(sound, sg_likeSound);
            if (steps >= 0 && steps <= 1) s->liked += 0.3;
            if (sound[@"loudness"] && sg_likeSound[@"loudness"] && fabs([sound[@"loudness"] doubleValue] - [sg_likeSound[@"loudness"] doubleValue]) <= 2)
                s->liked += 0.3;
        }
        s->steer += s->liked;
    }
    s->steer += SGEchoJourneyScore(sound, 0);
    if (sound) s->steer += SGEchoMoodBias((int)SGEchoMoodEnergy(), (int)SGEchoMoodIntensity(),
        [sound[@"tempo"] doubleValue], sound[@"loudness"] ? [sound[@"loudness"] doubleValue] : NAN);
    s->score += s->steer;
}

// The nudges as a sentence for Claude; "" for none.
static NSString *steerSentence(void) {
    NSMutableArray<NSString *> *said = [NSMutableArray array];
    NSString *journey = SGEchoJourneyPrompt();
    if (journey.length) [said addObject:journey];
    NSInteger speed = SGEchoMoodEnergy(), intensity = SGEchoMoodIntensity();
    if (speed != 50) [said addObject:speed > 50 ? @"Prefer faster beats." : @"Prefer slower beats."];
    if (intensity != 50) [said addObject:intensity > 50 ? @"Prefer a louder sound." : @"Prefer softer music."];
    NSInteger energy = energyNow();
    if (energy > 0) [said addObject:energy > 1 ? @"The listener asked for a lot more energy: choose songs clearly louder and faster than the one playing."
                                               : @"The listener asked for more energy: lean toward songs louder and faster than the one playing."];
    else if (energy < 0) [said addObject:energy < -1 ? @"The listener asked for much calmer: choose songs clearly quieter and slower than the one playing."
                                                     : @"The listener asked for calmer: lean toward songs quieter and slower than the one playing."];
    if (likeNow() && sg_likeInfo)
        [said addObject:[NSString stringWithFormat:@"The listener asked for more like %@: lean toward songs close to it in sound and style.", describe(sg_likeInfo)]];
    return [said componentsJoinedByString:@" "];
}

// Why a candidate stands where it does, for the log.
static NSString *whyOf(SGMixDJGathered *g, NSString *uri) {
    SGMixDJScore s = [g scoreOf:uri];
    NSMutableArray<NSString *> *why = [NSMutableArray array];
    if (s.radioPlace) [why addObject:[NSString stringWithFormat:@"song mix #%lu", (unsigned long)s.radioPlace]];
    if (s.from & SGMixDJFromVibe) [why addObject:@"vibe"];
    else if (s.vibeArtist) [why addObject:@"vibe's artist"];
    if (s.from & SGMixDJFromDiscover) [why addObject:@"Discover Weekly"];
    if (s.from & SGMixDJFromReleases) [why addObject:@"Release Radar"];
    if (s.from & SGMixDJFromDaily) [why addObject:@"Daily Mix"];
    if (!s.linked) [why addObject:@"nothing ties it to this song"];
    if (s.yourArtist) [why addObject:@"an artist you play"];
    if (s.yourSong) [why addObject:@"a song you play"];
    if (s.sameArtist) [why addObject:@"same artist"];
    else if (s.recentArtist) [why addObject:@"artist played lately"];
    if (fabs(s.memory) >= 0.1) [why addObject:[NSString stringWithFormat:@"taste memory %+.1f", s.memory]];
    if (fabs(s.steer) >= 0.1) [why addObject:[NSString stringWithFormat:@"steering %+.1f", s.steer]];
    if (s.popularity) [why addObject:[NSString stringWithFormat:@"popularity %ld", (long)s.popularity]];
    NSDictionary *sound = g.sounds[uri];
    if (sound) {
        NSMutableString *fit = [NSMutableString stringWithFormat:@"%.0f BPM", [sound[@"tempo"] doubleValue]];
        if (!isnan(s.gap)) [fit appendFormat:@" (%.0f%% off)", s.gap * 100];
        [fit appendFormat:@" %@", camelotName(sound) ?: @"key ?"];
        if (s.keySteps >= 0) [fit appendFormat:@" (%ld step%@)", (long)s.keySteps, s.keySteps == 1 ? @"" : @"s"];
        [why addObject:fit];
    } else [why addObject:@"tempo and key unknown"];
    [why addObject:[NSString stringWithFormat:@"taste %.1f, all %.1f, tier %d", s.taste, s.score, s.tier]];
    return [why componentsJoinedByString:@", "];
}

// Every song's details, 100 to a request (most are known already from a pick before).
static void detailsOf(NSArray<NSString *> *uris, void (^done)(NSDictionary<NSString *, NSDictionary *> *info)) {
    NSMutableDictionary<NSString *, NSDictionary *> *all = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();
    for (NSUInteger at = 0; at < uris.count; at += 100) {
        dispatch_group_enter(group);
        SGMixDJTrackInfo([uris subarrayWithRange:NSMakeRange(at, MIN((NSUInteger)100, uris.count - at))], ^(NSDictionary<NSString *, NSDictionary *> *info) {
            [all addEntriesFromDictionary:info];
            dispatch_group_leave(group);
        });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{ done(all); });
}

// The candidates weighed, as Spotify's own mixing matches songs (tempo and key) but for this listener (taste, not
// fame): first on what is known of each (where it came from, its artists, its popularity, the listener's own plays),
// then on tempo and key, read for every one already known and asked for the best `soundCount` more.
static void gather(NSUInteger generation, NSString *current, NSArray<NSString *> *pool, NSDictionary<NSString *, NSNumber *> *from,
                   NSDictionary<NSString *, NSNumber *> *radioPlace, NSUInteger soundCount, NSTimeInterval soundWait,
                   void (^done)(SGMixDJGathered *gathered)) {
    NSMutableArray<NSString *> *asked = [[pool subarrayWithRange:NSMakeRange(0, MIN(pool.count, kPoolMost))] mutableCopy];
    SGAccountScope *previewOwner = SGAccountScope.current;
    [asked addObject:current];
    setStage(SGMixDJStagePicking, @"Reading the songs…");
    detailsOf(asked, ^(NSDictionary<NSString *, NSDictionary *> *info) {
        if (generation != sg_generation) return;
        SGMixDJGathered *g = [SGMixDJGathered new];
        g.previewOwner = previewOwner;
        g.current = current;
        g.info = info;
        g.now = info[current];
        g.sounds = [NSMutableDictionary dictionary];
        g.scores = [NSMutableDictionary dictionary];
        g.ranked = [NSMutableArray array];
        NSDictionary *now = g.now;
        if (now) {
            if (!sg_recentArtists) {
                sg_recentArtists = [NSMutableArray array];
                sg_recentTitles = [NSMutableArray array];
            }
            if (![sg_recentTitles.firstObject isEqualToString:describe(now)]) {
                [sg_recentArtists insertObject:now[@"artistIDs"] ?: @[] atIndex:0];
                [sg_recentTitles insertObject:describe(now) atIndex:0];
                if (sg_recentArtists.count > 6) {
                    [sg_recentArtists removeLastObject];
                    [sg_recentTitles removeLastObject];
                }
            }
        }
        loadTaste();
        NSString *nowTitle = now ? plainTitle(now[@"title"]) : nil;
        // The vibe's songs only while they are the chosen vibe's: one changed or cleared leaves the last one's kept.
        NSString *vibeURI = SGMixDJVibeURI();
        g.vibeLoaded = vibeURI && [sg_vibeFor isEqualToString:vibeURI];
        NSSet<NSString *> *vibeArtists = g.vibeLoaded ? sg_vibeArtists : nil;
        NSMutableArray<NSString *> *recentArtists = [NSMutableArray array];
        for (NSUInteger i = 1; i < sg_recentArtists.count && i < 4; i++) [recentArtists addObjectsFromArray:sg_recentArtists[i]];
        // The song mix's artists: a song of the listener's lists by one of them is in this song's lane.
        NSMutableSet<NSString *> *radioArtists = [NSMutableSet set];
        for (NSString *uri in asked) {
            if ([from[uri] unsignedIntegerValue] & SGMixDJFromRadio) [radioArtists addObjectsFromArray:info[uri][@"artistIDs"] ?: @[]];
        }
        NSInteger discovery = SGEchoDiscoveryLevel();
        NSUInteger rotation = SGEchoRotationGap();
        NSArray *recentPicks = rotationHistory();
        NSUInteger banned = 0;
        for (NSString *uri in asked) {
            NSDictionary *each = info[uri];
            if (!each || [uri isEqualToString:current]) continue;
            if (!rotationAllows(recentPicks, each, rotation)) continue;
            if (nowTitle && [plainTitle(each[@"title"]) isEqualToString:nowTitle]) continue;
            // An artist the listener said not to play ("Not this artist") is left out altogether.
            if (SGMixDJTasteBanned(each[@"artistIDs"])) {
                banned++;
                continue;
            }
            SGMixDJScore s = {0};
            s.gap = NAN;
            s.keySteps = -1;
            s.tier = 2;
            s.from = [from[uri] unsignedIntegerValue];
            s.radioPlace = [radioPlace[uri] unsignedIntegerValue];
            s.popularity = [each[@"popularity"] integerValue];
            s.inVibe = (s.from & SGMixDJFromVibe) != 0;
            s.vibeArtist = !s.inVibe && vibeArtists && shares(each[@"artistIDs"], vibeArtists);
            s.sameArtist = now && shares(each[@"artistIDs"], now[@"artistIDs"]);
            s.recentArtist = shares(each[@"artistIDs"], recentArtists);
            s.linked = (s.from & (SGMixDJFromRadio | SGMixDJFromVibe)) || s.vibeArtist || shares(each[@"artistIDs"], radioArtists)
                    || (likeNow() && [sg_likeSet containsObject:uri]);
            s.yourArtist = playsArtist(each);
            s.yourSong = sg_yourSongs[uri] != nil;
            double taste = 0;
            if (s.inVibe) taste += 1.5;
            else if (s.vibeArtist) taste += 1;
            // Two of Spotify's lists agreeing on a song says taste, not fame.
            NSUInteger lists = (NSUInteger)__builtin_popcountl(s.from);
            if (lists > 1) taste += 0.8 * (lists - 1);
            // A song of the listener's lists with nothing tying it to this song may be another genre altogether; one
            // that is, from Discover Weekly or Release Radar, is new to them and in this song's lane.
            if (!s.linked) taste -= 1.2;
            else if (s.from & (SGMixDJFromDiscover | SGMixDJFromReleases)) taste += 0.6;
            // The front of a song mix is its most familiar hits.
            if (s.radioPlace && s.radioPlace <= 10) taste -= 0.4;
            // Popularity weighs against above 70 (100 costs 1.5), and a little for in the middle.
            if (s.popularity > 70) taste -= 1.5 * (s.popularity - 70) / 30.0;
            else if (s.popularity >= 20) taste += 0.3;
            if (s.yourArtist) taste += 0.6;
            if (s.yourSong) taste -= 0.5;
            if (s.sameArtist) taste -= 2.5;
            if (s.recentArtist) taste -= 1;
            // How the listener took the DJ's picks of this artist and of this song, fading over weeks: a skip costs
            // about what a vibe's song gains, a song played to its end or again brings a little back.
            double artistMemory = SGMixDJTasteOfArtists(each[@"artistIDs"]), songMemory = SGMixDJTasteOfSong(uri);
            s.memory = MAX(-3.5, MIN(1.5, artistMemory)) + 0.6 * MAX(-3.0, MIN(1.5, songMemory));
            taste += s.memory;
            s.songMemory = songMemory;
            s.discoveryBias = SGEchoDiscoveryBias(discovery, sg_heardSongs.count > 0, [sg_heardSongs containsObject:uri], s.yourArtist, songMemory);
            taste += s.discoveryBias;
            taste += 0.4 * arc4random_uniform(1000) / 1000.0;
            s.taste = s.score = taste;
            [g setScore:s of:uri];
            [g.ranked addObject:uri];
        }
        if (banned) SGMixDJNote([NSString stringWithFormat:@"taste memory: %lu songs by artists you asked not to hear left out", (unsigned long)banned]);
        if (!g.ranked.count) {
            SGMixDJNote(@"nothing left to pick from after the songs played lately");
            setStage(SGMixDJStageFailed, @"Nothing new in this song's mix. Its own next song plays.");
            return;
        }
        [g rank];
        // Tempo and key: every one known already costs nothing; the best `soundCount` of the rest and the song playing
        // are asked, together.
        setStage(SGMixDJStagePicking, @"Matching tempo and key…");
        NSUInteger known = 0;
        NSMutableArray<NSString *> *sounded = [NSMutableArray array];
        for (NSString *uri in [g.ranked arrayByAddingObject:current]) {
            NSDictionary *sound = SGMixDJSoundKnown(uri);
            if (sound) {
                g.sounds[uri] = sound;
                known++;
            } else if (sounded.count < soundCount || [uri isEqualToString:current]) [sounded addObject:uri];
        }
        __block NSUInteger came = 0;
        NSDate *started = NSDate.date;
        dispatch_group_t group = dispatch_group_create();
        for (NSString *uri in sounded) {
            dispatch_group_enter(group);
            SGMixDJSoundOf(uri, soundWait, ^(NSDictionary *sound) {
                if (sound) {
                    g.sounds[uri] = sound;
                    came++;
                }
                dispatch_group_leave(group);
            });
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            if (generation != sg_generation) return;
            g.nowSound = g.sounds[current];
            NSUInteger tiers[4] = {0};
            for (NSString *uri in g.ranked) {
                SGMixDJScore s = [g scoreOf:uri];
                NSDictionary *sound = g.sounds[uri];
                if (sound && g.nowSound) {
                    s.gap = tempoGap(sound, g.nowSound);
                    s.keySteps = camelotSteps(sound, g.nowSound);
                    if (!isnan(s.gap)) s.score += s.gap <= 0.05 ? 1.5 : s.gap <= 0.10 ? 0.8 : -2;
                    if (s.keySteps >= 0) s.score += s.keySteps == 0 ? 1 : s.keySteps == 1 ? 0.7 : s.keySteps == 2 ? 0.2 : -1;
                    NSInteger meter = [sound[@"time_signature"] integerValue], nowMeter = [g.nowSound[@"time_signature"] integerValue];
                    if (meter >= 3 && nowMeter >= 3 && meter != nowMeter) s.score -= 0.5;
                    s.tier = isnan(s.gap) ? 2 : s.gap > 0.10 ? 3 : s.keySteps >= 0 && s.keySteps <= 2 ? 0 : 1;
                } else s.score -= 0.3;
                s.baseTier = s.tier;
                steerScore(g, uri, &s, g.nowSound);
                tiers[s.tier]++;
                [g setScore:s of:uri];
            }
            [g rank];
            if (g.nowSound)
                SGMixDJNote([NSString stringWithFormat:@"tempo and key: now %.0f BPM %@; %lu known before, %lu asked, %lu came in %.0f s; "
                             @"%lu blend (tempo and key), %lu tempo only, %lu unknown, %lu tempo too far",
                             [g.nowSound[@"tempo"] doubleValue], camelotName(g.nowSound) ?: @"key ?", (unsigned long)known,
                             (unsigned long)sounded.count, (unsigned long)came, -started.timeIntervalSinceNow, (unsigned long)tiers[0],
                             (unsigned long)tiers[1], (unsigned long)tiers[2], (unsigned long)tiers[3]]);
            else SGMixDJNote(@"tempo and key: the song playing's did not come; ranked on taste alone");
            NSMutableArray<NSString *> *best = [NSMutableArray array];
            for (NSUInteger i = 0; i < MIN(g.ranked.count, (NSUInteger)5); i++)
                [best addObject:[NSString stringWithFormat:@"%lu. %@ [%@]", (unsigned long)i + 1, describe(info[g.ranked[i]]), whyOf(g, g.ranked[i])]];
            SGMixDJNote([@"ranked: " stringByAppendingString:[best componentsJoinedByString:@"; "]]);
            sg_lastG = g;
            done(g);
        });
    });
}

// How a candidate stands with the song playing, in words, for Claude.
static NSString *fitOf(SGMixDJScore s) {
    if (isnan(s.gap)) return @"tempo unknown";
    NSString *tempo = s.gap <= 0.05 ? @"tempo within 5%" : s.gap <= 0.10 ? @"tempo within 10%" : @"tempo far off";
    NSString *key = s.keySteps < 0 ? @"key unknown" : s.keySteps == 0 ? @"same key" : s.keySteps == 1 ? @"key one step away"
                  : s.keySteps == 2 ? @"key two steps away" : @"keys clash";
    return [NSString stringWithFormat:@"%@, %@", tempo, key];
}

// What Claude is told: the song playing, the vibe, the listener's artists, the songs played lately, and the candidates
// numbered with their tempo, key, how they fit and where they came from. Never their popularity.
static NSString *promptFor(SGMixDJGathered *g, NSArray<NSString *> *shortlist) {
    NSMutableString *prompt = [NSMutableString string];
    NSString *nowKey = keyName(g.nowSound), *nowCamelot = camelotName(g.nowSound);
    [prompt appendFormat:@"Now playing: %@", g.now ? describe(g.now) : @"a song"];
    if (g.nowSound) [prompt appendFormat:@", %.0f BPM%@%@", [g.nowSound[@"tempo"] doubleValue], nowKey ? [@", " stringByAppendingString:nowKey] : @"",
                     nowCamelot ? [NSString stringWithFormat:@" (%@)", nowCamelot] : @""];
    [prompt appendString:@"\n\n"];
    NSString *vibe = SGMixDJVibeName();
    if (vibe && g.vibeLoaded && sg_vibeSample.count) {
        [prompt appendFormat:@"Vibe: the listener's \"%@\". Songs in it:\n", vibe];
        for (NSString *line in sg_vibeSample) [prompt appendFormat:@"- %@\n", line];
    } else [prompt appendString:@"Vibe: none chosen. Follow where the music is going.\n"];
    if (sg_yourTop.count) [prompt appendFormat:@"\nArtists the listener plays most: %@\n", [sg_yourTop componentsJoinedByString:@", "]];
    // How they take the DJ's picks, from the taste memory, in a line or two (MixDJTaste.h).
    NSString *memory = SGMixDJTasteHint();
    if (memory.length) [prompt appendFormat:@"\n%@", memory];
    // What the listener asked for just now (MixDJ.h's steering).
    NSString *steer = steerSentence();
    if (steer.length) [prompt appendFormat:@"\n%@\n", steer];
    if (sg_recentTitles.count > 1) {
        [prompt appendString:@"\nPlayed lately, newest first:\n"];
        for (NSUInteger i = 1; i < sg_recentTitles.count; i++) [prompt appendFormat:@"- %@\n", sg_recentTitles[i]];
    }
    [prompt appendString:@"\nCandidates:\n"];
    for (NSUInteger i = 0; i < shortlist.count; i++) {
        NSString *uri = shortlist[i];
        NSDictionary *sound = g.sounds[uri];
        SGMixDJScore s = [g scoreOf:uri];
        NSMutableArray<NSString *> *notes = [NSMutableArray array];
        if (sound) {
            NSString *camelotKey = camelotName(sound);
            [notes addObject:[NSString stringWithFormat:@"%.0f BPM%@", [sound[@"tempo"] doubleValue],
                              keyName(sound) && camelotKey ? [NSString stringWithFormat:@", %@ (%@)", keyName(sound), camelotKey] : @""]];
        }
        if (g.nowSound) [notes addObject:fitOf(s)];
        if (s.inVibe) [notes addObject:@"in the vibe"];
        else if (s.vibeArtist) [notes addObject:@"an artist from the vibe"];
        if (s.from & SGMixDJFromRadio) [notes addObject:@"from this song's radio"];
        if (s.from & SGMixDJFromDiscover) [notes addObject:@"from their Discover Weekly, new to them"];
        if (s.from & SGMixDJFromReleases) [notes addObject:@"from their Release Radar, a new release"];
        if (s.from & SGMixDJFromDaily) [notes addObject:@"from one of their Daily Mixes"];
        if (s.yourArtist) [notes addObject:@"an artist they play often"];
        if (s.yourSong) [notes addObject:@"a song they play often"];
        if (s.sameArtist) [notes addObject:@"same artist as now playing"];
        [prompt appendFormat:@"%lu. %@ (%@)\n", (unsigned long)i + 1, describe(g.info[uri]), [notes componentsJoinedByString:@"; "]];
    }
    return prompt;
}

// What the DJ knows about `uri` played after `prev` (the song playing when nil), for its line and the card's why.
// `first` is whether it is the first song after `prev` the DJ picks now (a set's first, or a single pick).
static SGMixDJLineFacts *factsFor(SGMixDJGathered *g, NSString *uri, NSString *prev, BOOL first) {
    SGMixDJScore s = [g scoreOf:uri];
    SGMixDJLineFacts *f = [SGMixDJLineFacts new];
    f.vibeName = SGMixDJVibeName();
    f.family = SGMixDJFamily();
    f.from = s.from;
    f.popularity = s.popularity;
    f.inVibe = s.inVibe;
    f.vibeArtist = s.vibeArtist;
    BOOL afterNow = !prev || [prev isEqualToString:g.current];
    NSDictionary *a = afterNow ? g.nowSound : g.sounds[prev], *b = g.sounds[uri];
    if (afterNow) {
        f.gap = s.gap;
        f.keySteps = s.keySteps;
    } else if (a && b) {
        f.gap = tempoGap(b, a);
        f.keySteps = camelotSteps(b, a);
    }
    if (a && b) f.tempoShift = tempoShift(a, b);
    if (a[@"loudness"] && b[@"loudness"]) f.loudnessDelta = [b[@"loudness"] doubleValue] - [a[@"loudness"] doubleValue];
    f.artistPlays = artistPlaysOf(g.info[uri]);
    f.songPlays = [sg_yourSongs[uri] unsignedIntegerValue];
    f.firstOfMood = first && sg_lineMood != sg_mood;
    NSDateComponents *now = [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitWeekday fromDate:NSDate.date];
    f.hour = now.hour;
    f.weekday = now.weekday;
    return f;
}

// The DJ's own line for `uri` (MixDJLines.h), and in `why` the card's tags.
static SGMixDJLine *localLineFor(SGMixDJGathered *g, NSString *uri, NSString *prev, BOOL first, NSString **why) {
    SGMixDJLineFacts *facts = factsFor(g, uri, prev, first);
    if (why) *why = SGMixDJWhyTags(facts);
    SGMixDJLine *line = SGMixDJLocalLine(facts);
    SGMixDJNote([NSString stringWithFormat:@"line for %@ (%@): %@%@", g.info[uri][@"title"] ?: uri, line.kind, line.text,
                 line.segue ? [NSString stringWithFormat:@" / for ElevenLabs: %@", line.segue] : @""]);
    return line;
}

// The DJ's own pick of `uri`, with its own line.
static void finishLocal(NSUInteger generation, SGMixDJGathered *g, NSString *uri, NSString *how, NSString *status) {
    if (generation != sg_generation) return;
    NSString *why;
    SGMixDJLine *line = localLineFor(g, uri, nil, YES, &why);
    finishPick(generation, g, g.info[uri], uri, line.text, line.segue, why, nil, how, status);
}

// The set's lines, fixed sentences and whys, the DJ's own, for songs `set` in play order; `missing` the songs to write
// for (nil: all of them). The song at `from` follows `after` (a re-planned rest follows the song playing, not the set's
// song before it); NSNotFound for none.
static void writeSetLines(SGMixDJGathered *g, NSArray<NSString *> *set, NSSet<NSString *> *missing, NSMutableDictionary *lines,
                          NSMutableDictionary *segues, NSMutableDictionary *whys, NSUInteger from, NSString *after) {
    for (NSUInteger i = 0; i < set.count; i++) {
        NSString *uri = set[i];
        NSString *prev = i == from && after ? after : i ? set[i - 1] : g.current;
        if (missing && ![missing containsObject:uri]) {
            NSString *why = SGMixDJWhyTags(factsFor(g, uri, prev, NO));
            if (why) whys[uri] = why;
            continue;
        }
        NSString *why;
        SGMixDJLine *line = localLineFor(g, uri, prev, i == 0, &why);
        if (line.text) lines[uri] = line.text;
        if (line.segue) segues[uri] = line.segue;
        if (why) whys[uri] = why;
    }
}

// One song: the brain's choice among the best kForBrain (Haiku's, or Apple Intelligence's on the iPhone), or the DJ's
// own best. With a key and Opus or Sonnet, a song their set left out gets the DJ's own, unless the brain is On iPhone.
static void pickOne(NSUInteger generation, SGMixDJGathered *g, NSString *status) {
    NSString *best = g.ranked.firstObject;
    BOOL setsInstead = cloudSets();
    // Claude alone would answer and it is on hold: the DJ's own ranking, with nothing said of it (the card says the hold).
    BOOL cloudOnly = SGMixDJCloudOnly() || SGMixDJOnDeviceUnavailable();
    if (!SGMixDJHasBrain() || setsInstead || (cloudOnly && SGMixDJHasKey() && SGMixDJCloudPaused())) {
        finishLocal(generation, g, best, [@"the DJ's ranking: " stringByAppendingString:whyOf(g, best)], status);
        return;
    }
    NSArray<NSString *> *shortlist = [g.ranked subarrayWithRange:NSMakeRange(0, MIN(g.ranked.count, kForBrain))];
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSString *uri in shortlist) [titles addObject:[g.info[uri][@"title"] isKindOfClass:NSString.class] ? g.info[uri][@"title"] : @""];
    setStage(SGMixDJStagePicking, [NSString stringWithFormat:@"Asking %@…", SGMixDJPickBrainName()]);
    // The pick's line is shown, and said only by the iPhone's voice (ElevenLabs says the DJ's segues instead), so the
    // phrasebook is not sent with it.
    NSString *prompt = [promptFor(g, shortlist) stringByAppendingFormat:@"\nYou are %@, the DJ.", SGMixDJPersonaName()];
    sg_askingFor = generation;
    SGMixDJAskPick(prompt, titles, ^(NSInteger pick, NSString *line, NSString *brain, NSString *error) {
        if (sg_askingFor == generation) sg_askingFor = 0;
        if (generation != sg_generation) return;
        if (pick < 0) {
            SGMixDJNote([NSString stringWithFormat:@"fallback: %@ did not pick (%@); the DJ's ranking picks and the DJ writes the line",
                         brain ?: @"no brain", error]);
            finishLocal(generation, g, best, [@"the DJ's ranking: " stringByAppendingString:whyOf(g, best)],
                        SGMixDJCloudHeldError(error) ? status
                            : [NSString stringWithFormat:@"%@ couldn't pick this time (%@), so the DJ did.", brain ?: @"The DJ's brain", error]);
            applyPending(generation);
            return;
        }
        NSString *chosen = shortlist[pick];
        NSString *segue, *why;
        if (!line.length) {
            // A pick with no line that will do: the DJ writes it.
            SGMixDJNote([NSString stringWithFormat:@"fallback: %@ picked with no line; the DJ writes it", brain]);
            SGMixDJLine *own = localLineFor(g, chosen, nil, YES, &why);
            line = own.text;
            segue = own.segue;
        } else why = SGMixDJWhyTags(factsFor(g, chosen, nil, NO));
        finishPick(generation, g, g.info[chosen], chosen, line, segue, why, brain,
                   [NSString stringWithFormat:@"%@, #%ld of %lu: %@", brain, (long)pick + 1, (unsigned long)shortlist.count, whyOf(g, chosen)], nil);
        applyPending(generation);
    });
}

// What it costs to play `to` right after `from` at `step` of a set `length` long: the tempo gap (1 for each 5%), the
// Camelot steps, an energy curve on the songs' loudness (rising gently for the first two thirds, easing after), the
// same artist twice, and a little of the listener's taste between near-equal fits. Steered with More energy or Calmer,
// the tempo is wanted to move too, about 2% a song for each step asked, so the set audibly builds or settles.
static double stepCost(SGMixDJGathered *g, NSString *from, NSString *to, NSUInteger step, NSUInteger length, double ahead) {
    NSDictionary *a = g.sounds[from], *b = g.sounds[to];
    NSInteger energy = energyNow();
    double gap = a && b ? tempoGap(a, b) : NAN, shift = a && b ? tempoShift(a, b) : NAN;
    NSInteger steps = a && b ? camelotSteps(a, b) : -1;
    double cost = isnan(gap) ? 1.5 : energy && !isnan(shift) ? fabs(shift - 0.02 * energy) / 0.05 : gap / 0.05;
    cost += steps < 0 ? 1 : steps;
    if (a[@"loudness"] && b[@"loudness"]) {
        // Steered, the curve climbs or falls the whole way: about a decibel a song for each step asked.
        double rise = [b[@"loudness"] doubleValue] - [a[@"loudness"] doubleValue];
        double wanted = energy ? 1.2 * energy : step * 3 < length * 2 ? 0.5 : -0.7;
        cost += 0.3 * fabs(rise - wanted);
    }
    NSDictionary *fromInfo = [from isEqualToString:g.current] ? g.now : g.info[from];
    if (shares(g.info[to][@"artistIDs"], fromInfo[@"artistIDs"])) cost += 3;
    SGMixDJScore s = [g scoreOf:to];
    return cost - 0.15 * s.taste - 0.2 * s.steer - SGEchoJourneyScore(b, ahead);
}

// The songs in play order, Smart Reorder's way but here: from `start` (the song playing), each next the one that costs
// least.
static NSArray<NSString *> *orderSetFrom(SGMixDJGathered *g, NSArray<NSString *> *songs, NSString *start) {
    NSMutableArray<NSString *> *left = [songs mutableCopy], *order = [NSMutableArray array];
    NSString *last = start ?: g.current;
    NSMutableArray *rotation = [rotationHistory() mutableCopy];
    NSUInteger gap = SGEchoRotationGap();
    if (![last isEqual:g.current]) advanceRotation(rotation, [g.info[last][@"artistIDs"] firstObject]);
    double ahead = 0;
    while (left.count) {
        NSString *best;
        double least = INFINITY;
        for (NSString *uri in left) {
            if (!rotationAllows(rotation, g.info[uri], gap)) continue;
            double cost = stepCost(g, last, uri, order.count, songs.count, ahead);
            if (cost < least) {
                least = cost;
                best = uri;
            }
        }
        if (!best) best = left.firstObject;
        // If no remaining song fits, preserve the order for later review.
        // The playback gate skips it until enough other artists have played.
        advanceRotation(rotation, [g.info[best][@"artistIDs"] firstObject]);
        [order addObject:best];
        double duration = [g.info[best][@"duration"] doubleValue];
        ahead += isfinite(duration) && duration > 0 ? duration : 180;
        [left removeObject:best];
        last = best;
    }
    return order;
}

static NSArray<NSString *> *orderSet(SGMixDJGathered *g, NSArray<NSString *> *songs) {
    return orderSetFrom(g, songs, g.current);
}

// The DJ's own set: how long it is with a vibe and while following the song (shorter, so a followed set does not hold
// on too long), how many songs whose tempo or key was not read may make it up to, and the fewest that make one.
static const NSUInteger kLocalSetVibe = 8, kLocalSetFollow = 6, kLocalSetUnread = 5, kLocalSetFewest = 3;

// A set the DJ chooses on its own: the best ranked that blend (tempo and key, then tempo only; songs not read only to
// make up the numbers; never one too far off in tempo), one song an artist (two of the vibe's own songs), no title
// twice, then put in play order by orderSet as Claude's are, each with the DJ's own line, and an intro by its arc.
// Too few for a set and the best one is picked alone. `status` says why when Claude's could not be planned.
static void planLocalSet(NSUInteger generation, SGMixDJGathered *g, NSString *status) {
    if (generation != sg_generation) return;
    NSUInteger length = g.vibeLoaded ? kLocalSetVibe : kLocalSetFollow;
    NSMutableArray<NSString *> *chosen = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSNumber *> *perArtist = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *titles = [NSMutableSet set];
    for (int pass = 0; pass < 2 && chosen.count < length; pass++) {
        for (NSString *uri in g.ranked) {
            if (chosen.count >= length) break;
            SGMixDJScore s = [g scoreOf:uri];
            // Tiers 0 and 1 first; tier 2 (tempo or key not read) only to make up the fewest.
            if (s.tier == 3 || s.taste < -1.5 || [chosen containsObject:uri]) continue;
            if (pass == 0 ? s.tier > 1 : (s.tier != 2 || chosen.count >= kLocalSetUnread)) continue;
            NSDictionary *info = g.info[uri];
            NSString *title = plainTitle(info[@"title"] ?: @"");
            if (title.length && [titles containsObject:title]) continue;
            NSString *artist = [info[@"artistIDs"] firstObject] ?: [info[@"artists"] firstObject] ?: uri;
            NSUInteger most = g.vibeLoaded && s.inVibe ? 2 : 1;
            if ([perArtist[artist] unsignedIntegerValue] >= most) continue;
            perArtist[artist] = @([perArtist[artist] unsignedIntegerValue] + 1);
            if (title.length) [titles addObject:title];
            [chosen addObject:uri];
        }
    }
    if (chosen.count < kLocalSetFewest) {
        SGMixDJNote([NSString stringWithFormat:@"set: only %lu of the ranked blend well enough for a set; the DJ picks one song", (unsigned long)chosen.count]);
        finishLocal(generation, g, g.ranked.firstObject, [@"the DJ's ranking: " stringByAppendingString:whyOf(g, g.ranked.firstObject)], status);
        return;
    }
    NSArray<NSString *> *set = orderSet(g, chosen);
    NSMutableDictionary<NSString *, NSString *> *lines = [NSMutableDictionary dictionary], *segues = [NSMutableDictionary dictionary],
                                                *whys = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSDictionary *> *setInfo = [NSMutableDictionary dictionary];
    writeSetLines(g, set, nil, lines, segues, whys, NSNotFound, nil);
    for (NSString *uri in set) if (g.info[uri]) setInfo[uri] = g.info[uri];
    // Its arc, from the first song's loudness to the one two thirds in: building, easing, or steady (or not known).
    NSDictionary *first = g.sounds[set.firstObject], *later = g.sounds[set[MIN(set.count - 1, set.count * 2 / 3)]];
    NSInteger arc = 0;
    if (first[@"loudness"] && later[@"loudness"]) {
        double rise = [later[@"loudness"] doubleValue] - [first[@"loudness"] doubleValue];
        arc = rise >= 1.5 ? 1 : rise <= -1.5 ? -1 : 0;
    }
    NSInteger hour = [NSCalendar.currentCalendar component:NSCalendarUnitHour fromDate:NSDate.date];
    NSString *intro = SGMixDJLocalIntro(SGMixDJFamily(), arc, hour);
    sg_set = set;
    sg_setLines = lines;
    sg_setSegues = segues;
    sg_setWhy = whys;
    sg_setInfo = setInfo;
    sg_setVibe = SGMixDJVibeURI() ?: @"";
    sg_setBrain = nil;
    sg_setG = g;
    sg_setOwn = nil;
    NSMutableArray<NSString *> *named = [NSMutableArray array];
    for (NSString *uri in set) {
        NSDictionary *sound = g.sounds[uri];
        [named addObject:sound ? [NSString stringWithFormat:@"%@ (%.0f %@%@)", describe(g.info[uri]), [sound[@"tempo"] doubleValue], camelotName(sound) ?: @"?",
                                  sound[@"loudness"] ? [NSString stringWithFormat:@", %.0f dB", [sound[@"loudness"] doubleValue]] : @""]
                               : describe(g.info[uri])];
    }
    SGMixDJNote([NSString stringWithFormat:@"set: the DJ chose %lu of %lu ranked; %@; in order by tempo, key and energy: %@", (unsigned long)set.count,
                 (unsigned long)g.ranked.count, arc > 0 ? @"building" : arc < 0 ? @"easing off" : @"steady", [named componentsJoinedByString:@" → "]]);
    finishPick(generation, g, g.info[set.firstObject], set.firstObject, lines[set.firstObject], segues[set.firstObject], whys[set.firstObject], nil,
               [NSString stringWithFormat:@"the set the DJ chose, 1 of %lu: %@", (unsigned long)set.count, whyOf(g, set.firstObject)],
               status ?: [NSString stringWithFormat:@"DJ %@ lined up the next %lu songs.", SGMixDJPersonaName(), (unsigned long)set.count]);
    if (generation == sg_generation && sg_pick) {
        NSMutableDictionary *pick = [sg_pick mutableCopy];
        pick[@"intro"] = intro;
        sg_pick = pick;
        SGMixDJNote([@"set intro: " stringByAppendingString:intro]);
    }
}

// A set: Opus or Sonnet chooses the songs from the best kForSet candidates and writes their lines; the DJ orders them
// (orderSet), and the first is the pick.
static void planSet(NSUInteger generation, SGMixDJGathered *g) {
    NSArray<NSString *> *shortlist = [g.ranked subarrayWithRange:NSMakeRange(0, MIN(g.ranked.count, kForSet))];
    NSUInteger length = MIN(kSetLength, shortlist.count);
    NSString *prompt = [promptFor(g, shortlist) stringByAppendingFormat:@"\nYou are %@, the DJ. Choose up to %lu songs for the set; the app puts them in order.%@",
                        SGMixDJPersonaName(), (unsigned long)length,
                        SGMixDJVoicePerformsTags() ? @"\nThe intro is spoken by a voice that performs the tags [excited] and [laughs]: "
                                                     @"use one in the intro where it fits, in square brackets; never in the lines. "
                                                     @"Here the app does not add the first song's name: the intro is about the mood "
                                                     @"and where the set goes, and names no song, artist or album." : @""];
    prompt = [prompt stringByAppendingString:SGMixDJPhrasebook()];
    setStage(SGMixDJStagePicking, [NSString stringWithFormat:@"%@ is planning a set…", SGMixDJModelName()]);
    NSString *vibe = SGMixDJVibeURI() ?: @"";
    sg_askingFor = generation;
    SGMixDJAskCloudSet(prompt, shortlist.count, ^(NSArray<NSNumber *> *picks, NSArray<NSString *> *lines, NSString *intro, NSString *error) {
        if (sg_askingFor == generation) sg_askingFor = 0;
        if (generation != sg_generation) return;
        if (!picks) {
            // Held, meanwhile or by this answer: the DJ plans its own until the hold ends (cloudSetsNow), not for ten
            // minutes, and the card says the hold once.
            if (SGMixDJCloudHeldError(error)) {
                SGMixDJNote([NSString stringWithFormat:@"fallback: the cloud model did not plan a set (%@); the DJ plans its own while it is on hold", error]);
                planLocalSet(generation, g, nil);
                applyPending(generation);
                return;
            }
            sg_cloudFailedAt = NSDate.date;
            SGMixDJNote([NSString stringWithFormat:@"fallback: the cloud model did not plan a set (%@); the DJ plans its own for ten minutes", error]);
            planLocalSet(generation, g, [NSString stringWithFormat:@"The cloud model couldn't plan a set (%@), so the DJ did.", error]);
            applyPending(generation);
            return;
        }
        NSMutableArray<NSString *> *chosen = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSString *> *setLines = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, NSDictionary *> *setInfo = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < picks.count && chosen.count < length; i++) {
            NSString *uri = shortlist[picks[i].unsignedIntegerValue];
            [chosen addObject:uri];
            setLines[uri] = lines[i];
            if (g.info[uri]) setInfo[uri] = g.info[uri];
        }
        NSArray<NSString *> *set = orderSet(g, chosen);
        // A song Claude gave no line that will do gets the DJ's own.
        NSMutableSet<NSString *> *lineless = [NSMutableSet set];
        for (NSString *uri in set) if (![setLines[uri] length]) [lineless addObject:uri];
        NSMutableDictionary<NSString *, NSString *> *setSegues = [NSMutableDictionary dictionary], *setWhy = [NSMutableDictionary dictionary];
        if (lineless.count) SGMixDJNote([NSString stringWithFormat:@"fallback: the cloud model's set left %lu of %lu songs without a line; the DJ writes them",
                                         (unsigned long)lineless.count, (unsigned long)set.count]);
        writeSetLines(g, set, lineless, setLines, setSegues, setWhy, NSNotFound, nil);
        sg_set = set;
        sg_setLines = setLines;
        sg_setSegues = setSegues;
        sg_setWhy = setWhy;
        sg_setInfo = setInfo;
        sg_setVibe = vibe;
        sg_setBrain = SGMixDJModelName();
        sg_setG = g;
        sg_setOwn = nil;
        NSMutableArray<NSString *> *named = [NSMutableArray array];
        for (NSString *uri in set) {
            NSDictionary *sound = g.sounds[uri];
            [named addObject:sound ? [NSString stringWithFormat:@"%@ (%.0f %@)", describe(g.info[uri]), [sound[@"tempo"] doubleValue], camelotName(sound) ?: @"?"]
                                   : describe(g.info[uri])];
        }
        SGMixDJNote([NSString stringWithFormat:@"set: the cloud model chose %lu of %lu; in the DJ's order by tempo, key and energy: %@", (unsigned long)set.count,
                     (unsigned long)shortlist.count, [named componentsJoinedByString:@" → "]]);
        finishPick(generation, g, g.info[set.firstObject], set.firstObject, setLines[set.firstObject], setSegues[set.firstObject],
                   setWhy[set.firstObject], SGMixDJModelName(),
                   [NSString stringWithFormat:@"the set, 1 of %lu: %@", (unsigned long)set.count, whyOf(g, set.firstObject)],
                   [NSString stringWithFormat:@"%@ chose the next %lu songs.", SGMixDJModelName(), (unsigned long)set.count]);
        // The DJ says where the set goes as its first song starts.
        if (intro && generation == sg_generation && sg_pick) {
            NSMutableDictionary *pick = [sg_pick mutableCopy];
            pick[@"intro"] = intro;
            sg_pick = pick;
            SGMixDJNote([@"set intro: " stringByAppendingString:intro]);
        }
        applyPending(generation);
    });
}

// The set's first song from place `from` on that was not heard lately, nor is by an artist the listener said not to
// play, is the pick; NO when none is left. `after` is added to the log's how.
static BOOL pickFromSet(NSUInteger generation, NSUInteger from, NSString *after) {
    NSArray<NSString *> *heard = history();
    for (NSUInteger i = from; i < sg_set.count; i++) {
        NSString *next = sg_set[i];
        if (!echoMaySuggest(next)) continue;
        if (!rotationAllows(rotationHistory(), sg_setInfo[next], SGEchoRotationGap())) continue;
        if (sg_set == sg_reviewedSet && !SGEchoPreviewAllowed(next, sg_setInfo[next])) continue;
        if ([heard containsObject:next] && [heard indexOfObject:next] < 30) continue;
        if (SGMixDJTasteBanned(sg_setInfo[next][@"artistIDs"]) || isSuperseded(next)) continue;
        // A song steering put in Claude's set is the DJ's own.
        NSString *brain = [sg_setOwn containsObject:next] ? nil : sg_setBrain;
        finishPick(generation, sg_setG, sg_setInfo[next], next, sg_setLines[next], sg_setSegues[next], sg_setWhy[next], brain,
                   [NSString stringWithFormat:@"the set%@, %lu of %lu%@", brain ? @"" : @" the DJ chose", (unsigned long)i + 1,
                    (unsigned long)sg_set.count, after ?: @""],
                   sg_setBrain ? [NSString stringWithFormat:@"Song %lu of the set.", (unsigned long)i + 1]
                               : [NSString stringWithFormat:@"Song %lu of DJ %@'s set.", (unsigned long)i + 1, SGMixDJPersonaName()]);
        return YES;
    }
    return NO;
}

static BOOL setForThisVibe(void) {
    return sg_set.count && [sg_setVibe isEqualToString:SGMixDJVibeURI() ?: @""];
}

// The song playing is in the set, for the vibe still chosen: its next song in the set, not heard lately, is the pick.
static BOOL goOnWithSet(NSUInteger generation, NSString *uri) {
    NSUInteger at = [sg_set indexOfObject:uri];
    if (at == NSNotFound || !setForThisVibe()) return NO;
    return pickFromSet(generation, at + 1, nil);
}

// A song off the set is playing: the listener skipped a song of the set or its pick, or Spotify's own next played
// (the pick refused, a song queued by hand). The set goes on from its song made the pick last (that one again when it
// was never heard) rather than a new one being planned, which for Opus or Sonnet is a request saved. A new one is
// planned only once the set is used up, the vibe changed, another context was started, the set waited kSetKept, or
// three skips close together dropped it (noteSkip).
static BOOL continueSet(NSUInteger generation, SPTPlayerState *state, NSString *uri) {
    if (!setForThisVibe() || sg_setAt == NSNotFound) return NO;
    NSString *context = SGURIString(state.contextURI) ?: @"";
    if (![context isEqualToString:sg_setContext ?: @""]) {
        SGMixDJNote(@"set: another context was started; a new set is planned for it");
        return NO;
    }
    if (CFAbsoluteTimeGetCurrent() - sg_setUsedAt > kSetKept) return NO;
    NSUInteger was = sg_setAt;
    if (!pickFromSet(generation, sg_setAt, @", gone on with after a song off the set")) {
        SGMixDJNote(@"set: used up; a new one is planned");
        return NO;
    }
    SGMixDJNote([NSString stringWithFormat:@"set: %@ is off the set (a skip, or Spotify's own next); the set goes on from song %lu of %lu, "
                 @"no new set planned%@", uri, (unsigned long)was + 1, (unsigned long)sg_set.count, sg_setBrain ? @" (a cloud request saved)" : @""]);
    return YES;
}

static void adoptLeftover(SPTPlayerState *state, SPTPlayerTrack *track);

// Leave the queue alone when Spotify may be preparing a transition.
static const NSTimeInterval kReplaceBefore = 20;
static NSTimer *sg_settleTimer;
static SGMixDJSettle sg_settle;
static NSDictionary *sg_retiredCopy;

static void cancelSettle(void) {
    [sg_settleTimer invalidate];
    sg_settleTimer = nil;
    sg_settle = SGMixDJSettleOff;
}

// Wait for the new queue to settle. Only the same automatic copy, still in first
// place and identified by its original UID, can be withdrawn. The queue helper also
// checks the current song, duplicate copies and the physical queue snapshot.
static void retireOldPick(SPTPlayerState *state) {
    NSDictionary *copy = sg_retiredCopy;
    sg_retiredCopy = nil;
    if (!copy || SGMixDJSuggestionsOnly()) return;
    SPTPlayerTrack *next = nextOf(state);
    NSString *uri = copy[@"uri"];
    if (![trackURIOf(next) isEqualToString:uri] || ![entryOf(next) isEqualToString:copy[@"uid"]] ||
        !queuedByHand(next) || [SGAutoMixGatheringInto() isEqualToString:uri] ||
        state.duration - positionOf(state) < kReplaceBefore) return;
    SGDJQueueRemoveCopies(@[copy]);
}

static void pickFor(SPTPlayerState *state) {
    cancelSettle();
    NSString *uri = trackURIOf(state.track);
    NSUInteger generation = ++sg_generation;
    sg_for = uri;
    sg_pick = nil;
    NSString *why = passOver(state);
    if (why) {
        sg_retiredCopy = nil;
        if (state.options.repeatingTrack && SGMixDJIsTrackURI(uri) && !spotifyDJPlaying(state))
            sg_settle = SGMixDJSettleRepeat;
        setStage(SGMixDJStageIdle, why);
        return;
    }
    if (sg_retiredCopy) {
        retireOldPick(state);
        if (generation != sg_generation) return;
        state = SGPlayerState();
        if (![trackURIOf(state.track) isEqualToString:uri]) return;
    }
    // A pick of the DJ's left in Spotify's queue is next (this song's own, with the DJ switched off and on, or one for
    // an earlier song): it stays the pick, rather than a second one put ahead of it.
    SPTPlayerTrack *next = nextOf(state);
    if (isOurs(next) && !isSuperseded(trackURIOf(next))) {
        adoptLeftover(state, next);
        return;
    }
    BOOL sets = planningSets();
    if (sg_set && sg_set == sg_reviewedSet) {
        // A manual queue, another song or an account switch ends this
        // approval. A reviewed set never resumes mid-way in another session.
        if (sg_setG.previewOwner && sg_setG.previewOwner == SGAccountScope.current &&
            sg_setAt < sg_set.count && [sg_set[sg_setAt] isEqual:uri] &&
            !handQueuedAhead(state, nil) && SGMixDJPlayingPick() && goOnWithSet(generation, uri)) return;
        sg_set = nil;
        sg_setAt = NSNotFound;
    }
    if (sets && (goOnWithSet(generation, uri) || continueSet(generation, state, uri))) return;
    sg_pickingFor = uri;
    setStage(SGMixDJStagePicking, SGL(@"settings.mixdj.opening", @"Opening this song's mix…"));
    NSString *vibe = SGMixDJVibeURI();
    __block NSArray<NSString *> *mix;
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_enter(group);
    SGMixDJSongMix(uri, ^(NSString *playlist) {
        if (!playlist) {
            dispatch_group_leave(group);
            return;
        }
        SGMixDJPlaylistTracks(playlist, kMixSongs, ^(NSArray<NSString *> *tracks, NSString *name) {
            mix = tracks;
            dispatch_group_leave(group);
        });
    });
    dispatch_group_enter(group);
    loadVibe(vibe, generation, ^{ dispatch_group_leave(group); });
    dispatch_group_enter(group);
    loadLists(^{ dispatch_group_leave(group); });
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (generation != sg_generation) return;
        BOOL vibeReady = vibe && [sg_vibeFor isEqualToString:vibe] && sg_vibeTracks.count;
        // The listener's lists only add to the song's mix or the vibe: alone they would not follow the music.
        if (!mix.count && !vibeReady) {
            setStage(SGMixDJStageFailed, @"Spotify did not open this song's mix. Its own next song plays.");
            return;
        }
        NSMutableArray<NSString *> *source = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSNumber *> *from = [NSMutableDictionary dictionary], *radioPlace = [NSMutableDictionary dictionary];
        void (^add)(NSArray<NSString *> *, SGMixDJFrom, NSUInteger) = ^(NSArray<NSString *> *tracks, SGMixDJFrom bit, NSUInteger most) {
            for (NSString *track in tracks.count > most ? [tracks subarrayWithRange:NSMakeRange(0, most)] : tracks) {
                NSNumber *had = from[track];
                if (!had) [source addObject:track];
                from[track] = @(had.unsignedIntegerValue | bit);
            }
        };
        for (NSUInteger i = 0; i < mix.count; i++) if (!radioPlace[mix[i]]) radioPlace[mix[i]] = @(i + 1);
        add(mix, SGMixDJFromRadio, kMixSongs);
        if (vibeReady) add(sg_vibeTracks, SGMixDJFromVibe, kVibeSongs);
        // "More like this" asked over an earlier song: that song's mix too, while the nudge lasts.
        if (likeNow() && ![sg_likeSeed isEqualToString:uri]) add(sg_likeTracks, (SGMixDJFrom)0, 40);
        // A list that is the vibe itself is there already.
        if (![sg_listURIs[@"discover"] isEqualToString:vibe]) add(sg_lists[@"discover"], SGMixDJFromDiscover, kListSongs);
        if (![sg_listURIs[@"releases"] isEqualToString:vibe]) add(sg_lists[@"releases"], SGMixDJFromReleases, kListSongs);
        // A Daily Mix only where it meets this song: it has the song playing, or a song of its mix or of the vibe.
        NSMutableSet<NSString *> *near = [NSMutableSet setWithArray:mix ?: @[]];
        if (vibeReady) [near addObjectsFromArray:sg_vibeTracks];
        [near addObject:uri];
        NSMutableArray<NSString *> *dailies = [NSMutableArray array];
        for (NSString *list in sg_lists) {
            if (![list hasPrefix:@"spotify:"] || [list isEqualToString:vibe] || dailies.count >= 2) continue;
            BOOL meets = NO;
            for (NSString *track in sg_lists[list]) if ((meets = [near containsObject:track])) break;
            if (!meets) continue;
            add(sg_lists[list], SGMixDJFromDaily, kDailySongs);
            [dailies addObject:sg_listNames[list] ?: @"a Daily Mix"];
        }
        NSMutableSet<NSString *> *played = [NSMutableSet setWithArray:history()];
        for (id track in state.reverse) if (trackURIOf(track)) [played addObject:trackURIOf(track)];
        [played addObject:uri];
        // A copy a nudge replaced is still in Spotify's queue for the DJ to skip: never picked again meanwhile.
        for (NSDictionary *entry in superseded()) [played addObject:entry[@"uri"]];
        // Read active snoozes once for the whole candidate pool. Eligibility
        // is checked again before accepting asynchronous picks and set entries.
        [played addObjectsFromArray:SGSnoozeList(NSUserDefaults.standardUserDefaults, SGAccountScope.current.key, NSDate.date).allKeys];
        for (NSString *track in source) if (!SGEchoCooldownAllows(track)) [played addObject:track];
        NSMutableArray<NSString *> *pool = [NSMutableArray array];
        for (NSString *track in source) if (![played containsObject:track]) [pool addObject:track];
        // How many each source gave, and how many of those were not played lately.
        NSArray<NSArray *> *sources = @[@[@(SGMixDJFromRadio), @"song mix"], @[@(SGMixDJFromVibe), @"vibe"], @[@(SGMixDJFromDiscover), @"Discover Weekly"],
                                        @[@(SGMixDJFromReleases), @"Release Radar"],
                                        @[@(SGMixDJFromDaily), dailies.count ? [dailies componentsJoinedByString:@" + "] : @"Daily Mix"]];
        NSMutableArray<NSString *> *counts = [NSMutableArray array];
        for (NSArray *each in sources) {
            NSUInteger bit = [each[0] unsignedIntegerValue], all = 0, fresh = 0;
            for (NSString *track in source) {
                if (!([from[track] unsignedIntegerValue] & bit)) continue;
                all++;
                if (![played containsObject:track]) fresh++;
            }
            if (all) [counts addObject:[NSString stringWithFormat:@"%@ %lu (%lu new)", each[1], (unsigned long)all, (unsigned long)fresh]];
        }
        SGMixDJNote([NSString stringWithFormat:@"%@: pools %@; %lu songs, %lu not played lately%@", uri, [counts componentsJoinedByString:@", "],
                     (unsigned long)source.count, (unsigned long)pool.count, pool.count > kPoolMost ? [NSString stringWithFormat:@", the first %lu weighed", (unsigned long)kPoolMost] : @""]);
        if (!pool.count) {
            setStage(SGMixDJStageFailed, @"You've heard all of this song's mix lately. Its own next song plays.");
            return;
        }
        gather(generation, uri, pool, from, radioPlace, sets ? kSoundedForSet : kSounded, sets ? kSoundWaitForSet : kSoundWait, ^(SGMixDJGathered *g) {
            if (!sets) pickOne(generation, g, nil);
            else if (cloudSetsNow()) planSet(generation, g);
            else planLocalSet(generation, g, nil);
        });
    });
}

#pragma mark - steering, as it acts

// Artists said not to play this session, newest last, for the sheet's words.
static NSMutableArray<NSDictionary *> *sg_bannedNow;
// What the last nudge did to the pick for the song playing, and the handover AutoMix plays into the pick queued: the
// card's status says both (queuedStatus) rather than one writing over the other. The nudge's is cleared as the next song
// starts, the handover's with each pick queued.
static NSString *sg_steerOutcome, *sg_handover;
// A nudge given while a brain's answer was awaited for the song playing, applied the moment it lands (applyPending);
// -1 for none. Every nudge in force is weighed whatever kind this is; the kind only words what changed.
static NSInteger sg_steerPending = -1;
static NSString *sg_steerPendingWhat;
// How many nudges have taken effect, for the sheet's tick (SGMixDJSteersApplied).
static NSUInteger sg_steersApplied;
// The last nudge and when: the same one again within kSteerAgain is a double tap and counts once. A second tap of the
// same one after that is deliberate, and More energy or Calmer then leans harder. The line said last, and when, so the
// same one is not said again within a minute.
static NSInteger sg_lastSteer = -1;
static CFAbsoluteTime sg_lastSteerAt, sg_lastSaidAt;
static NSString *sg_lastSaid;
// The ban given last, {id, name, at}, for Undo while it is offered (kUndoFor).
static NSDictionary *sg_lastBan;
static const NSTimeInterval kUndoFor = 90;
// Songs More like this was asked over this session: each counts for it in the taste memory once.
static NSMutableSet<NSString *> *sg_likedSongs;
static const NSTimeInterval kSteerAgain = 4;

static void queuePick(SPTPlayerState *state, NSObject *suggestion);
static UIWindow *appWindow(void);

NSUInteger SGMixDJSteersApplied(void) {
    return sg_steersApplied;
}

static NSString *queuedStatus(void) {
    NSMutableString *status = [NSMutableString stringWithString:SGL(@"settings.mixdj.queued", @"Added to the queue.")];
    if (sg_handover.length) [status appendFormat:@" %@", sg_handover];
    if (sg_steerOutcome.length) [status appendFormat:@" %@", sg_steerOutcome];
    return status;
}

// The songs Spotify has to come, as far as the DJ looks: steering never chooses one of them again.
static NSMutableSet<NSString *> *futureURIs(SPTPlayerState *state) {
    NSMutableSet<NSString *> *uris = [NSMutableSet set];
    NSUInteger looked = 0;
    for (id track in SGPlayerFuture(state)) {
        if (++looked > kLookAhead) break;
        NSString *uri = trackURIOf(track);
        if (uri) [uris addObject:uri];
    }
    return uris;
}

#import "EchoPreview.inc"

// A song's tempo and loudness, from what the set or the last pick read, else what is kept.
static NSDictionary *soundOf(NSString *uri) {
    if (!uri) return nil;
    return sg_setG.sounds[uri] ?: sg_lastG.sounds[uri] ?: SGMixDJSoundKnown(uri);
}

// How many of `songs` answer the nudge `kind`: for More energy or Calmer those that move that way by a real step, for
// More like this those it lifts; for Not this artist all of them (none by them is left).
static NSUInteger answering(SGMixDJGathered *g, NSArray<NSString *> *songs, SGMixDJSteer kind) {
    NSUInteger fit = 0;
    for (NSString *uri in songs) {
        SGMixDJScore s = [g scoreOf:uri];
        BOOL fits = kind == SGMixDJSteerMoreEnergy || kind == SGMixDJSteerCalmer ? !isnan(s.way) && s.way >= 1
                  : kind == SGMixDJSteerMoreLikeThis ? s.liked >= 0.6 : YES;
        if (fits) fit++;
    }
    return fit;
}

// The set's songs from place `keep` on chosen again, on this iPhone, from the songs the set was chosen from, with the
// nudges weighed after `start` (the song they will follow): the best ranked again, not heard lately, not in `exclude`,
// none by an artist said not to play, one song an artist, put in play order as any set is. Claude's lines stay with the
// songs it chose; every other song of the rest has the DJ's own line, written for the song it now follows. `answered`
// says whether enough of them answer the nudge `kind` for the DJ to say the set changed to suit; when too few do, the
// rest is still the best ranked for it, and the DJ says it leans that way. NO, with why in `why`, only when the songs at
// hand are gone or too few are left to make the rest: a new set is planned then.
static BOOL replanRest(NSUInteger keep, NSString *start, NSString *what, SGMixDJSteer kind, NSSet<NSString *> *exclude, BOOL *answered, NSString **why) {
    SGMixDJGathered *g = sg_setG;
    *answered = NO;
    if (!g || !sg_set.count || keep > sg_set.count) {
        *why = @"the songs the set was chosen from are gone";
        return NO;
    }
    if (start && !g.sounds[start]) {
        NSDictionary *known = SGMixDJSoundKnown(start);
        if (known) g.sounds[start] = known;
    }
    NSDictionary *from = start ? g.sounds[start] : g.nowSound;
    for (NSString *uri in g.ranked) {
        SGMixDJScore s = [g scoreOf:uri];
        steerScore(g, uri, &s, from);
        [g setScore:s of:uri];
    }
    [g rank];
    NSArray<NSString *> *head = [sg_set subarrayWithRange:NSMakeRange(0, keep)];
    NSUInteger length = MAX(sg_set.count - keep, kLocalSetFewest), needed = MIN((NSUInteger)3, length);
    NSArray<NSString *> *heard = history();
    NSString *playing = trackURIOf(SGPlayerState().track);
    NSMutableArray<NSString *> *chosen = [NSMutableArray array];
    NSMutableSet<NSString *> *artists = [NSMutableSet set], *titles = [NSMutableSet set];
    for (NSString *uri in head) {
        NSDictionary *info = sg_setInfo[uri];
        if ([info[@"artistIDs"] firstObject]) [artists addObject:[info[@"artistIDs"] firstObject]];
        if (info[@"title"]) [titles addObject:plainTitle(info[@"title"])];
    }
    // With only an artist said not to play, the rest keeps its own songs but theirs (and any heard since), and the gap
    // is filled from the best ranked.
    if (!energyNow() && !likeNow()) {
        for (NSUInteger i = keep; i < sg_set.count; i++) {
            NSString *uri = sg_set[i];
            if (!echoMaySuggest(uri)) continue;
            NSDictionary *info = sg_setInfo[uri];
            if (!rotationAllows(rotationHistory(), info, SGEchoRotationGap())) continue;
            if ([uri isEqualToString:playing] || [exclude containsObject:uri] || SGMixDJTasteBanned(info[@"artistIDs"])) continue;
            if ([heard containsObject:uri] && [heard indexOfObject:uri] < 30) continue;
            if ([info[@"artistIDs"] firstObject]) [artists addObject:[info[@"artistIDs"] firstObject]];
            if (info[@"title"]) [titles addObject:plainTitle(info[@"title"])];
            [chosen addObject:uri];
        }
    }
    for (NSString *uri in g.ranked) {
        if (chosen.count >= length) break;
        if (!echoMaySuggest(uri)) continue;
        if (!rotationAllows(rotationHistory(), g.info[uri], SGEchoRotationGap())) continue;
        SGMixDJScore s = [g scoreOf:uri];
        if (s.tier == 3 || s.taste < -1.5 || [head containsObject:uri] || [chosen containsObject:uri] || [uri isEqualToString:playing]
            || [exclude containsObject:uri]) continue;
        if ([heard containsObject:uri] && [heard indexOfObject:uri] < 30) continue;
        NSDictionary *info = g.info[uri];
        if (SGMixDJTasteBanned(info[@"artistIDs"])) continue;
        NSString *artist = [info[@"artistIDs"] firstObject] ?: uri, *title = plainTitle(info[@"title"] ?: @"");
        if ([artists containsObject:artist] || (title.length && [titles containsObject:title])) continue;
        [artists addObject:artist];
        if (title.length) [titles addObject:title];
        [chosen addObject:uri];
    }
    if (chosen.count < needed) {
        *why = [NSString stringWithFormat:@"only %lu of the %lu songs the set was chosen from would do", (unsigned long)chosen.count, (unsigned long)g.ranked.count];
        return NO;
    }
    NSArray<NSString *> *rest = orderSetFrom(g, chosen, start);
    NSUInteger fit = answering(g, rest, kind);
    *answered = fit >= needed;
    NSArray<NSString *> *set = [head arrayByAddingObjectsFromArray:rest];
    NSMutableDictionary<NSString *, NSString *> *lines = [sg_setLines mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *segues = [sg_setSegues mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *whys = [sg_setWhy mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSDictionary *> *setInfo = [sg_setInfo mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *own = [sg_setOwn mutableCopy] ?: [NSMutableSet set];
    NSMutableSet<NSString *> *missing = [NSMutableSet set];
    for (NSString *uri in rest) {
        BOOL hasModelLine = sg_setBrain && [sg_set containsObject:uri] && ![sg_setOwn containsObject:uri] && [lines[uri] length];
        if (hasModelLine) continue;
        [missing addObject:uri];
        [lines removeObjectForKey:uri];
        [segues removeObjectForKey:uri];
        if (sg_setBrain) [own addObject:uri];
        if (g.info[uri]) setInfo[uri] = g.info[uri];
    }
    writeSetLines(g, set, missing, lines, segues, whys, head.count, start);
    sg_set = set;
    sg_setLines = lines;
    sg_setSegues = segues;
    sg_setWhy = whys;
    sg_setInfo = setInfo;
    sg_setOwn = own;
    NSMutableArray<NSString *> *named = [NSMutableArray array];
    for (NSString *uri in rest) [named addObject:describe(g.info[uri])];
    SGMixDJNote([NSString stringWithFormat:@"steer: %@: the rest of the set chosen again on this iPhone from the %lu songs it was chosen from, "
                 @"no cloud request; %lu of %lu answer it%@: %@", what, (unsigned long)g.ranked.count, (unsigned long)fit, (unsigned long)rest.count,
                 *answered ? @"" : @" (too few to say it changed; it leans that way)", [named componentsJoinedByString:@" → "]]);
    return YES;
}

// No set to steer: the pick is picked again from the songs it was picked from, on this iPhone, never one in `exclude`.
// `answered` says whether the new pick answers the nudge `kind`. NO when those songs are gone, or every one is by an
// artist said not to play or excluded.
static BOOL repickOne(NSUInteger generation, NSString *what, SGMixDJSteer kind, NSSet<NSString *> *exclude, BOOL *answered, NSString **why) {
    SGMixDJGathered *g = sg_lastG;
    *answered = NO;
    if (!g || ![g.current isEqualToString:sg_for]) {
        *why = @"the songs the pick was chosen from are gone";
        return NO;
    }
    for (NSString *uri in g.ranked) {
        SGMixDJScore s = [g scoreOf:uri];
        steerScore(g, uri, &s, g.nowSound);
        [g setScore:s of:uri];
    }
    [g rank];
    NSString *best;
    for (NSString *uri in g.ranked) {
        if (!echoMaySuggest(uri)) continue;
        if (!rotationAllows(rotationHistory(), g.info[uri], SGEchoRotationGap())) continue;
        if (SGMixDJTasteBanned(g.info[uri][@"artistIDs"]) || [exclude containsObject:uri]) continue;
        best = uri;
        break;
    }
    if (!best) {
        *why = @"every song it was chosen from is by an artist said not to play, or coming up already";
        return NO;
    }
    *answered = answering(g, @[best], kind) > 0;
    if ([best isEqualToString:sg_pick[@"uri"]]) {
        SGMixDJNote([NSString stringWithFormat:@"steer: %@: the pick is still the best for it%@", what, *answered ? @" and answers it" : @""]);
        return YES;
    }
    finishLocal(generation, g, best, [NSString stringWithFormat:@"steered (%@), picked again on this iPhone, no request: %@", what, whyOf(g, best)], nil);
    return YES;
}

// A set's intro stays with its first song when steering chooses that song again.
static void keepIntro(NSString *intro) {
    if (!intro.length || !sg_pick) return;
    NSMutableDictionary *pick = [sg_pick mutableCopy];
    pick[@"intro"] = intro;
    sg_pick = pick;
}

// Why the DJ may not skip a song itself now, nil when it may: the rule for every skip of the DJ's own (to its pick as the
// song ends, skipToPick, and past a song of its own it should not play, skipOwn). Never while the song repeats, while
// Spotify's own Crossfade or Automix fades songs into each other, nor while AutoMix gathers, holds or mixes a song's end
// into the next: a cut there is what each of them is there to smooth over.
static NSString *djSkipBlocked(SPTPlayerState *state) {
    if (state.options.repeatingTrack) return @"the song is on repeat";
    SGTransitionSettings spotify;
    if (SGTransitionSettingsRead(&spotify) && (spotify.crossfade || spotify.automix)) return @"Spotify's own Crossfade or Automix is on";
    if (SGAutoMixEngineOn() && (SGAutoMixGatheringInto() || SGAutoMixEnginePhase() != SGAutoMixIdle)) return @"AutoMix is mixing";
    return nil;
}

// Why the pick in Spotify's queue cannot be replaced by one put ahead of it, nil when it can: only while it is next, with
// nothing of the listener's anywhere in the songs to come (their queue always wins, and a pick put ahead of it would
// jump it), AutoMix not mixing into it already, the song not on repeat and with time left for Spotify to take the new
// one.
static NSString *cannotReplace(SPTPlayerState *state) {
    NSString *uri = sg_pick[@"uri"];
    double left = state.duration > 0 ? state.duration - positionOf(state) : 0;
    if (state.options.repeatingTrack) return @"the song is on repeat";
    if (SGAutoMixGatheringInto()) return @"AutoMix is mixing into it already";
    if (left < kReplaceBefore) return @"the song is nearly over";
    if (sg_movedDown || placeOf(state, uri, NULL) != 0) return @"it is not next in Spotify's queue";
    SPTPlayerTrack *track = handQueuedAhead(state, nil);
    if (track) return [NSString stringWithFormat:@"%@ is in the queue, and the listener's queue comes first", labelOf(track)];
    return nil;
}

// Whether the pick goes against the nudges in force: by an artist said not to play (`banned`), or moving the other way
// than More energy or Calmer asks by a real step from the song playing.
static BOOL pickAgainst(NSString *playing, BOOL *banned) {
    NSArray *ids = [sg_pick[@"artistIDs"] isKindOfClass:NSArray.class] ? sg_pick[@"artistIDs"] : @[];
    *banned = ids.count && SGMixDJTasteBanned(ids);
    if (*banned) return YES;
    double way = wayOf(soundOf(playing), soundOf(sg_pick[@"uri"]), energyNow());
    return !isnan(way) && way <= -1;
}

// Whether the pick answers the energy asked: it moves that way by a real step from the song playing.
static BOOL pickRises(NSString *playing) {
    double way = wayOf(soundOf(playing), soundOf(sg_pick[@"uri"]), energyNow());
    return !isnan(way) && way >= 1;
}

// Whether the pick answers the nudge `kind`, checked rather than taken on trust: not by an artist said not to play;
// moving the way More energy or Calmer asks by a real step from the song playing; lifted by More like this, weighed now
// against the song it was asked over (from `g`, what the pick was chosen from). NO when it cannot be told.
static BOOL pickAnswers(SGMixDJSteer kind, NSString *playing, SGMixDJGathered *g) {
    NSString *uri = sg_pick[@"uri"];
    if (!uri) return NO;
    if (kind == SGMixDJSteerNotThisArtist) {
        NSArray *ids = [sg_pick[@"artistIDs"] isKindOfClass:NSArray.class] ? sg_pick[@"artistIDs"] : @[];
        return !SGMixDJTasteBanned(ids);
    }
    if (kind == SGMixDJSteerMoreEnergy || kind == SGMixDJSteerCalmer) return pickRises(playing);
    if (!g || !g.info[uri] || !g.scores[uri]) return NO;
    SGMixDJScore s = [g scoreOf:uri];
    steerScore(g, uri, &s, soundOf(playing));
    // As `answering` counts a song More like this lifts.
    return s.liked >= 0.6;
}

// Where a nudge that cannot change the next song starts, in words: after the next song, or, with songs the listener
// queued to come (the DJ picks again only after them), after those.
static NSString *afterNext(SPTPlayerState *state) {
    return handQueuedAhead(state, nil) ? @"after your queued songs" : @"after the next song";
}

// The pick queued is marked as one steered against, so a skip of it is not the listener's (noteSkip).
static void markAgainst(void) {
    NSMutableDictionary *pick = [sg_pick mutableCopy];
    pick[@"against"] = @YES;
    if ([sg_queued[@"uri"] isEqualToString:sg_pick[@"uri"]]) {
        NSMutableDictionary *queued = [sg_queued mutableCopy];
        queued[@"against"] = @YES;
        sg_queued = queued;
    }
    sg_pick = pick;
}

// A nudge is in: the next song follows it where it can. A pick not yet queued is picked again, and a set has its rest
// chosen again (replanRest), on this iPhone; a pick queued already that goes against it (by an artist said not to play,
// or the other way than the energy asked) is replaced by a new one put ahead of it with Play next while nothing of the
// listener's is in the way (cannotReplace), and the DJ skips the old copy when it comes up; else it stays, and the nudge
// starts after it. A pick a brain's answer is awaited for is chosen again as the answer lands (applyPending). Only when
// the songs at hand are used up is a new set or pick asked for (Claude's, told the nudge, with a key). With More energy
// or Calmer and the song playing's tempo and loudness not known, nothing at hand can be weighed against it: nothing is
// chosen again or asked for, and the nudge starts with the next pick.
//
// What changed, in words for the card, the note and VoiceOver. `reached` says whether the very next song answers it (the
// DJ says "coming up" only then), `waits` whether it waits on a brain's answer.
static NSString *applySteer(SGMixDJSteer kind, NSString *what, BOOL *reached, BOOL *waits) {
    *reached = NO;
    *waits = NO;
    SPTPlayerState *state = SGPlayerState();
    NSString *playing = trackURIOf(state.track);
    if (!SGMixDJOn() || ![playing isEqualToString:sg_for]) {
        changed();
        return [what stringByAppendingString:@", from the next pick."];
    }
    BOOL energy = kind == SGMixDJSteerMoreEnergy || kind == SGMixDJSteerCalmer;
    NSUInteger generation = sg_generation;
    NSUInteger at = sg_pick[@"uri"] ? [sg_set indexOfObject:sg_pick[@"uri"]] : NSNotFound;
    BOOL inSet = at != NSNotFound && setForThisVibe();
    BOOL blind = energy && !soundOf(playing);
    BOOL handAhead = handQueuedAhead(state, nil) != nil;
    BOOL answered = NO;
    NSString *why, *outcome;
    switch (sg_stage) {
        case SGMixDJStageReady: {
            if (blind) {
                SGMixDJNote([NSString stringWithFormat:@"steer: %@: the song playing's tempo and loudness are not known, so nothing at hand can be weighed "
                             @"against it; the pick stays, nothing is asked for, and the nudge starts with the next pick", what]);
                outcome = [NSString stringWithFormat:@"%@, %@.", what, afterNext(state)];
                break;
            }
            NSString *intro = at == 0 ? sg_pick[@"intro"] : nil;
            if (inSet ? replanRest(at, playing, what, kind, futureURIs(state), &answered, &why)
                      : repickOne(generation, what, kind, futureURIs(state), &answered, &why)) {
                if (inSet) pickFromSet(generation, at, [NSString stringWithFormat:@", steered (%@)", what]);
                keepIntro(intro);
                // "The next song changes" only when the pick now made is checked to answer it; the card and the DJ's
                // line say the same.
                BOOL next = pickAnswers(kind, playing, inSet ? sg_setG : sg_lastG);
                *reached = next && !handAhead;
                outcome = handAhead ? [what stringByAppendingString:@": after your queued songs, the next picks change to suit."]
                        : next ? [what stringByAppendingString:inSet ? @": the next songs change to suit." : @": the next song changes to suit."]
                        : answered ? [what stringByAppendingString:@", after the next song: the picks after it change to suit."]
                        : [what stringByAppendingString:@": little here fits it yet, so the DJ leans that way over the next picks."];
                sg_steerOutcome = outcome;
                setStage(SGMixDJStageReady, outcome);
                return outcome;
            }
            SGMixDJNote([NSString stringWithFormat:@"steer: %@: %@; %@", what, why,
                         cloudSetsNow() ? @"Echo will use this for the next set"
                         : SGMixDJHasBrain() && !planningSets() ? [NSString stringWithFormat:@"%@ picks again, told it", SGMixDJPickBrainName()]
                                                                : @"the DJ gathers songs afresh on this iPhone"]);
            sg_set = nil;
            *reached = !handAhead;
            outcome = [what stringByAppendingString:@": picking again to suit."];
            sg_steerOutcome = outcome;
            pickFor(state);
            return outcome;
        }
        case SGMixDJStageQueued: {
            // Steering a future suggestion never replaces a song already accepted by the listener.
            if (SGMixDJSuggestionsOnly()) {
                outcome = SGL(@"settings.mixdj.steer_later", @"Your queued song stays. The DJ will use this for the next suggestion.");
                sg_steerOutcome = outcome;
                setStage(SGMixDJStageQueued, queuedStatus());
                return outcome;
            }
            BOOL banned = NO;
            BOOL against = pickAgainst(playing, &banned);
            NSString *cannot = against ? cannotReplace(state) : nil;
            if (against && !cannot) {
                NSString *old = sg_pick[@"uri"], *intro = at == 0 ? sg_pick[@"intro"] : nil;
                NSArray *oldIDs = [sg_pick[@"artistIDs"] isKindOfClass:NSArray.class] ? sg_pick[@"artistIDs"] : @[];
                NSDictionary *oldPick = sg_pick;
                // Spotify's entry of the DJ's copy, so a copy the listener queues of the same song is never the one skipped.
                SPTPlayerTrack *oldTrack = nil;
                placeOf(state, old, &oldTrack);
                NSString *oldEntry = entryOf(oldTrack) ?: ([sg_queued[@"uri"] isEqualToString:old] ? sg_queuedEntry : nil);
                NSMutableSet<NSString *> *exclude = futureURIs(state);
                [exclude addObject:old];
                BOOL picked = inSet ? replanRest(at, playing, what, kind, exclude, &answered, &why)
                                          && pickFromSet(generation, at, [NSString stringWithFormat:@", steered (%@), in place of the one queued", what])
                                    : repickOne(generation, what, kind, exclude, &answered, &why);
                if (picked && sg_pick[@"uri"] && ![sg_pick[@"uri"] isEqualToString:old]) {
                    keepIntro(intro);
                    addSuperseded(old, oldEntry, oldIDs, banned);
                    keepReplacedPick(oldPick);
                    SGMixDJNote([NSString stringWithFormat:@"steer: %@: the pick in Spotify's queue (%@) goes against it%@; a new one goes ahead of it with "
                                 @"Play next, and the DJ skips the old copy itself when it comes up where its own skips are allowed (never with "
                                 @"AutoMix on)", what, old, banned ? @" (by an artist said not to play)" : @""]);
                    // Changed "to suit" only when the new pick is checked to answer the nudge asked (for a ban, it is never
                    // by them); otherwise it only no longer goes against it, and the nudge shows from the picks after it.
                    *reached = pickAnswers(kind, playing, inSet ? sg_setG : sg_lastG);
                    outcome = *reached ? [what stringByAppendingString:@": the next song changed to suit."]
                                       : [NSString stringWithFormat:@"%@, %@.", what, afterNext(state)];
                    sg_steerOutcome = outcome;
                    queuePick(state, nil);
                    return outcome;
                }
                SGMixDJNote([NSString stringWithFormat:@"steer: %@: the pick in Spotify's queue goes against it, but nothing at hand replaces it (%@)", what,
                             why ?: @"the set had nothing left"]);
                cannot = @"nothing at hand to put in its place";
            }
            if (against) {
                markAgainst();
                SGMixDJNote([NSString stringWithFormat:@"steer: %@: the pick in Spotify's queue goes against it and stays (%@)%@", what, cannot,
                             banned ? @"; by an artist said not to play, the DJ says nothing of it and skips it itself when it comes up, where "
                                      @"its own skips are allowed" : @""]);
            }
            BOOL rest = inSet && replanRest(at + 1, sg_pick[@"uri"], what, kind, futureURIs(state), &answered, &why);
            if (inSet && !rest) {
                SGMixDJNote([NSString stringWithFormat:@"steer: %@: %@; the pick in Spotify's queue stays, and as it starts a new set is planned", what, why]);
                sg_set = nil;
            } else if (!inSet) SGMixDJNote([NSString stringWithFormat:@"steer: %@: the pick in Spotify's queue stays; the nudge starts with the pick after it", what]);
            *reached = !against && pickAnswers(kind, playing, inSet ? sg_setG : sg_lastG);
            // The DJ skips it only where its own skips are allowed; with AutoMix the song is blended in, never cut.
            BOOL willSkip = !djSkipBlocked(state) && !SGAutoMixEngineOn();
            // With the listener's queued songs first, the next song is theirs: the DJ's pick after them is the one by them.
            NSString *whose = handAhead ? @": the DJ's pick after your queued songs is by them" : @": the next song is by them";
            outcome = banned ? [what stringByAppendingString:willSkip ? [whose stringByAppendingString:@" and in the queue already, so the DJ skips it when it comes."]
                                                                      : [whose stringByAppendingString:@" and in the queue already; they're left out after it."]]
                    : *reached ? [what stringByAppendingString:rest ? @": the next song fits it, and the songs after it change to suit." : @": the next song fits it."]
                    : rest && answered ? [NSString stringWithFormat:@"%@: %@, the songs change to suit.", what, afterNext(state)]
                    : [NSString stringWithFormat:@"%@, %@.", what, afterNext(state)];
            sg_steerOutcome = outcome;
            setStage(SGMixDJStageQueued, queuedStatus());
            return outcome;
        }
        case SGMixDJStagePicking:
            if (sg_askingFor && sg_askingFor == sg_generation) {
                // The brain's answer is let come, so no request is wasted; the nudge is applied to it as it lands.
                sg_steerPending = kind;
                sg_steerPendingWhat = what;
                SGMixDJNote([NSString stringWithFormat:@"steer: %@: a brain's answer is awaited for this song; the nudge is applied to it the moment it "
                             @"lands, with no new request", what]);
                *waits = YES;
                *reached = !handAhead;
                outcome = [what stringByAppendingString:@": the pick being made changes to suit as it comes."];
                break;
            }
            *reached = !handAhead;
            outcome = [what stringByAppendingString:@": the pick being made follows it."];
            // Picking from songs at hand costs nothing to start again.
            if ([sg_pickingFor isEqualToString:sg_for]) {
                SGMixDJNote([NSString stringWithFormat:@"steer: %@: the DJ was picking; it starts again with it", what]);
                pickFor(state);
                return outcome;
            }
            SGMixDJNote([NSString stringWithFormat:@"steer: %@: the pick for this song has not started; it follows the nudge", what]);
            break;
        default:
            SGMixDJNote([NSString stringWithFormat:@"steer: %@: the nudge starts with the next pick", what]);
            outcome = [what stringByAppendingString:@", from the next pick."];
            break;
    }
    // While picking, the pick made says for itself what it is; the card's status is the stage's.
    if (sg_stage != SGMixDJStagePicking) sg_steerOutcome = outcome;
    changed();
    return outcome;
}

// A nudge given while a brain's answer was awaited is applied as it lands, choosing again on the iPhone with no new
// request: a pick by an artist said not to play never goes in the queue after the DJ said "Got it".
static void applyPending(NSUInteger generation) {
    if (sg_steerPending < 0 || generation != sg_generation) return;
    SGMixDJSteer kind = (SGMixDJSteer)sg_steerPending;
    NSString *what = sg_steerPendingWhat ?: @"Steering";
    sg_steerPending = -1;
    sg_steerPendingWhat = nil;
    SGMixDJNote([NSString stringWithFormat:@"steer: %@: the brain's answer came; the nudge given while it was awaited is applied to it now", what]);
    BOOL reached, waits;
    applySteer(kind, what, &reached, &waits);
    sg_steersApplied++;
    changed();
}

// Every nudge is told the listener, whatever Talk is and whether the DJ speaks, once: in the sheet its card says it and
// VoiceOver hears it; elsewhere a note shows under the Dynamic Island, as the DJ's picks do, and VoiceOver hears the note
// (it announces itself). The note comes a moment after the player's menu has closed, so the menu going does not take
// VoiceOver's attention off it, and stays long enough to be read: longer for a longer one, and with VoiceOver at least
// as long as it takes to be heard.
// AutoMix's pill shows while it mixes: a steer's notice waits for it to go, as the pick's note does (a moment after the
// blend), for kSteerNoticeWait at most, then shows anyway; with VoiceOver it does not wait, since the pill is only seen
// and the announcement would come long after the change. A newer steer's notice takes the place of one still waiting.
static const NSTimeInterval kSteerNoticePoll = 0.25, kSteerNoticeAfterBlend = 0.9, kSteerNoticeWait = 20;
static NSUInteger sg_steerNotice;

static void showSteerNotice(NSString *title, NSString *detail, NSTimeInterval stay, NSUInteger generation, CFAbsoluteTime asked, BOOL held) {
    if (generation != sg_steerNotice) return;
    UIWindow *window = SGMixDJSheetShowing() ? nil : appWindow();
    if (!window) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, detail);
        return;
    }
    if (!UIAccessibilityIsVoiceOverRunning() && SGAutoMixEngineOn() && SGAutoMixEngineMixProgress() >= 0 &&
        CFAbsoluteTimeGetCurrent() - asked < kSteerNoticeWait) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSteerNoticePoll * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            showSteerNotice(title, detail, stay, generation, asked, YES);
        });
        return;
    }
    if (held) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSteerNoticeAfterBlend * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            showSteerNotice(title, detail, stay, generation, asked - kSteerNoticeWait, NO);
        });
        return;
    }
    [SGGlassNotice showIn:window title:title detail:detail image:SGMixDJBadge(YES, 20) symbol:@"circle.hexagongrid.fill" stay:stay];
}

static void steerFeedback(NSString *text) {
    if (!text.length) return;
    // VoiceOver hears that a ban just given can be taken back; the sheet and the menu both offer Undo.
    BOOL undo = sg_lastSteer == SGMixDJSteerNotThisArtist && SGMixDJUndoableBan() && CFAbsoluteTimeGetCurrent() - [sg_lastBan[@"at"] doubleValue] < 2;
    BOOL voiceOver = UIAccessibilityIsVoiceOverRunning();
    if (SGMixDJSheetShowing()) {
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, undo ? [text stringByAppendingString:@" Undo is available."] : text);
        return;
    }
    NSString *detail = undo && voiceOver ? [text stringByAppendingString:@" Undo is available."] : text;
    NSString *title = [@"DJ " stringByAppendingString:SGMixDJPersonaName() ?: @""];
    NSTimeInterval stay = MIN(7.0, 2.5 + 0.06 * detail.length);
    if (voiceOver) stay = MAX(stay, MIN(15.0, 2 + (title.length + detail.length) / 12.0));
    NSUInteger generation = ++sg_steerNotice;
    CFAbsoluteTime asked = CFAbsoluteTimeGetCurrent();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        showSteerNotice(title, detail, stay, generation, asked, NO);
    });
}

// A nudge given: applied, told the listener (steerFeedback), and said by the DJ in a short fixed line (so ElevenLabs
// records each once), unless it is talking already or said the same within a minute. `line` gets whether the very next
// song answers the nudge, so the DJ never says "coming up" of a song that does not.
static void steered(SGMixDJSteer kind, NSString *what, NSString *(^line)(BOOL reached)) {
    SGMixDJNote([NSString stringWithFormat:@"steer: %@ (in force: %@)", what, SGMixDJSteering() ?: @"nothing"]);
    BOOL reached, waits;
    NSString *outcome = applySteer(kind, what, &reached, &waits);
    if (!waits) sg_steersApplied++;
    NSString *said = line(reached && !SGMixDJSuggestionsOnly());
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    // With VoiceOver, its announcement of the nudge (steerFeedback) carries the same news, and the DJ's line would talk
    // over it. A line let go is not remembered as said, so a second tap can say it.
    if (said.length && UIAccessibilityIsVoiceOverRunning()) {
        SGMixDJNote([NSString stringWithFormat:@"steer: VoiceOver reads the nudge, so the DJ does not say \"%@\" too", said]);
    } else if (said.length && !SGMixDJSpeaking() && !([said isEqualToString:sg_lastSaid] && now - sg_lastSaidAt < 60)) {
        if (SGMixDJSayAside(said)) {
            sg_lastSaid = said;
            sg_lastSaidAt = now;
        }
    }
    steerFeedback(outcome);
    changed();
}

BOOL SGMixDJCanSteer(void) {
    return SGMixDJOn() && SGMixDJIsTrackURI(trackURIOf(SGPlayerState().track));
}

// The names of the artists of the pick playing now (songStarted).
static NSArray<NSString *> *sg_playingNames;

// The song's own artist, the one Not this artist leaves out (SGMixDJTasteBan takes the first): from the DJ's pick when it
// is one, else Spotify's first artist; the track's artistName may join several.
NSString *SGMixDJPlayingArtist(void) {
    SPTPlayerTrack *track = SGPlayerState().track;
    id first = SGMixDJPlayingPick() ? sg_playingNames.firstObject : nil;
    if ([first isKindOfClass:NSString.class] && [first length]) return first;
    id named = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata[@"artist_name"] : nil;
    if ([named isKindOfClass:NSString.class] && [named length]) return named;
    return [track respondsToSelector:@selector(artistName)] && track.artistName.length ? track.artistName : nil;
}

// How much longer the ban on `artistID` lasts, in words: "for about a month" while most of it is left, else the days.
static NSString *banLasts(NSString *artistID) {
    for (NSDictionary *ban in SGMixDJTasteBans()) {
        if (![ban[@"id"] isEqualToString:artistID]) continue;
        NSInteger days = [ban[@"days"] integerValue];
        return days >= 28 ? @"for about a month" : days <= 1 ? @"for one more day" : [NSString stringWithFormat:@"for %ld more days", (long)days];
    }
    return @"for about a month";
}

NSArray<NSDictionary *> *SGMixDJSteeringList(void) {
    if (!SGMixDJOn()) return @[];
    NSMutableArray<NSDictionary *> *list = [NSMutableArray array];
    // Each with how long it lasts: a nudge for the picks it has left, a ban for the days it has left.
    NSString *(^forPicks)(NSUInteger) = ^NSString *(NSUInteger until) {
        NSUInteger left = until > sg_picksMade ? until - sg_picksMade : 0;
        return left == 1 ? @"next song" : [NSString stringWithFormat:@"next %lu songs", (unsigned long)left];
    };
    NSInteger energy = energyNow();
    // Named as the buttons are, in sentence case.
    if (energy) [list addObject:@{@"name": energy > 1 ? @"Much more energy" : energy > 0 ? @"More energy" : energy < -1 ? @"Much calmer" : @"Calmer",
                                  @"lasts": forPicks(sg_energyUntil), @"kind": @(energy > 0 ? SGMixDJSteerMoreEnergy : SGMixDJSteerCalmer)}];
    if (likeNow()) [list addObject:@{@"name": [NSString stringWithFormat:@"More like %@", [sg_likeInfo[@"title"] isKindOfClass:NSString.class] ? sg_likeInfo[@"title"] : @"that song"],
                                     @"lasts": forPicks(sg_likeUntil), @"kind": @(SGMixDJSteerMoreLikeThis)}];
    for (NSDictionary *ban in sg_bannedNow) {
        NSString *artistID = [ban[@"ids"] firstObject];
        if (!artistID || !SGMixDJTasteBanned(ban[@"ids"])) continue;
        [list addObject:@{@"name": [NSString stringWithFormat:@"No %@", ban[@"name"] ?: @"that artist"], @"lasts": banLasts(artistID),
                          @"kind": @(SGMixDJSteerNotThisArtist)}];
    }
    return list;
}

NSString *SGMixDJSteering(void) {
    NSMutableArray<NSString *> *said = [NSMutableArray array];
    for (NSDictionary *nudge in SGMixDJSteeringList()) {
        BOOL ban = [nudge[@"kind"] integerValue] == SGMixDJSteerNotThisArtist;
        [said addObject:[NSString stringWithFormat:ban ? @"%@ %@" : @"%@, %@", nudge[@"name"], nudge[@"lasts"]]];
    }
    return said.count ? [said componentsJoinedByString:@". "] : nil;
}

NSString *SGMixDJUndoableBan(void) {
    if (!sg_lastBan || CFAbsoluteTimeGetCurrent() - [sg_lastBan[@"at"] doubleValue] > kUndoFor) return nil;
    return SGMixDJTasteBanned(@[sg_lastBan[@"id"]]) ? sg_lastBan[@"name"] : nil;
}

void SGMixDJLiftBan(NSString *artistID) {
    if (!artistID.length || !SGMixDJTasteBanned(@[artistID])) return;
    SGMixDJTasteUnban(artistID);
    NSMutableArray<NSDictionary *> *kept = [NSMutableArray array];
    for (NSDictionary *ban in sg_bannedNow) if (![[ban[@"ids"] firstObject] isEqualToString:artistID]) [kept addObject:ban];
    sg_bannedNow = kept;
    BOOL last = [sg_lastBan[@"id"] isEqualToString:artistID];
    if (last) sg_lastBan = nil;
    // The ban was the last nudge: what it did, said on the card, is no longer so, and the same ban may be given again at
    // once. One still waiting on a brain's answer is let go, so it never lands after it was taken back.
    if (last && sg_lastSteer == SGMixDJSteerNotThisArtist) {
        sg_steerOutcome = nil;
        sg_lastSteerAt = 0;
        if (sg_steerPending == SGMixDJSteerNotThisArtist) {
            sg_steerPending = -1;
            sg_steerPendingWhat = nil;
            sg_steersApplied++;
        }
        if (sg_stage == SGMixDJStageQueued) setStage(SGMixDJStageQueued, queuedStatus());
        else if (sg_stage == SGMixDJStageReady) setStage(SGMixDJStageReady, @"Picked. It goes in the queue in a moment.");
    }
    // A pick of theirs the ban replaced is no longer skipped as it comes: they can play again.
    for (NSDictionary *entry in [superseded() copy]) {
        if (![entry[@"ban"] boolValue] || ![entry[@"ids"] containsObject:artistID]) continue;
        dropSuperseded(entry[@"uri"]);
        // Taken back as the pick it was, with its artists, should it be next.
        if (!sg_replacedPicks[entry[@"uri"]]) keepReplacedPick(@{@"uri": entry[@"uri"], @"artistIDs": entry[@"ids"]});
        SGMixDJNote([NSString stringWithFormat:@"steer: %@, replaced for the ban, is no longer skipped as it comes", entry[@"uri"]]);
    }
    SGMixDJNote([NSString stringWithFormat:@"steer: the ban on %@ lifted; the DJ may pick them again", artistID]);
    changed();
}

void SGMixDJUndoBan(void) {
    NSString *name = SGMixDJUndoableBan();
    if (!name) return;
    SGMixDJLiftBan(sg_lastBan[@"id"]);
    [[UIImpactFeedbackGenerator new] impactOccurred];
    steerFeedback([NSString stringWithFormat:@"Undone. %@ can play again.", name]);
}

BOOL SGMixDJSteerTo(SGMixDJSteer steer) {
    if (!SGMixDJCanSteer()) return NO;
    [[UIImpactFeedbackGenerator new] impactOccurred];
    // A double tap counts once: the same nudge again within kSteerAgain is let go. Spaced out, a second tap of More
    // energy or Calmer is meant, and leans harder.
    CFAbsoluteTime at = CFAbsoluteTimeGetCurrent();
    if (steer == sg_lastSteer && at - sg_lastSteerAt < kSteerAgain) {
        SGMixDJNote(@"steer: the same nudge again within 4 s; counted once");
        return NO;
    }
    sg_lastSteer = steer;
    sg_lastSteerAt = at;
    NSString *now = trackURIOf(SGPlayerState().track);
    if (steer == SGMixDJSteerMoreEnergy || steer == SGMixDJSteerCalmer) {
        NSInteger way = steer == SGMixDJSteerMoreEnergy ? 1 : -1, was = energyNow();
        // The same way again leans harder; the other way starts from one step that way.
        sg_energy = was * way > 0 ? MAX(-2, MIN(2, was + way)) : way;
        sg_energyUntil = sg_picksMade + kEnergyPicks;
        NSString *what = sg_energy > 1 ? @"Much more energy" : sg_energy > 0 ? @"More energy" : sg_energy < -1 ? @"Much calmer" : @"Calmer";
        // Fixed lines, as the card says it: coming up, after the next song, or after the listener's queued songs.
        BOOL yours = handQueuedAhead(SGPlayerState(), nil) != nil;
        steered(steer, what, ^NSString *(BOOL reached) {
            if (way > 0) return reached ? @"More energy, coming up." : yours ? @"After your songs, I'll turn it up." : @"After this next one, I'll turn it up.";
            return reached ? @"Let's bring it down a little." : yours ? @"After your songs, I'll bring it down." : @"After this next one, I'll bring it down.";
        });
        return YES;
    }
    // The song playing's artists, known already from its pick (asked once a session), and for more like this its sound
    // and its song mix.
    SGMixDJTrackInfo(@[now], ^(NSDictionary<NSString *, NSDictionary *> *info) {
        NSDictionary *song = info[now];
        if (!SGMixDJOn()) return;
        if (![song[@"artistIDs"] isKindOfClass:NSArray.class] || ![song[@"artistIDs"] count]) {
            SGMixDJNote(@"steer: Spotify did not say who the song playing is by; nothing changed");
            sg_steersApplied++;
            steerFeedback(@"Spotify didn't say who this song is by, so nothing changed.");
            changed();
            return;
        }
        NSArray *names = [song[@"artists"] isKindOfClass:NSArray.class] ? song[@"artists"] : @[];
        if (steer == SGMixDJSteerNotThisArtist) {
            NSString *artistID = [song[@"artistIDs"] firstObject];
            NSString *name = [names.firstObject isKindOfClass:NSString.class] && [names.firstObject length] ? names.firstObject : @"that artist";
            // Left out already: nothing new is taken from them, and no other ban is pushed out; the note and Undo show
            // again.
            if (SGMixDJTasteBanned(@[artistID])) {
                SGMixDJNote([NSString stringWithFormat:@"steer: %@ is left out already; nothing new", artistID]);
                sg_lastBan = @{@"id": artistID, @"name": name, @"at": @(CFAbsoluteTimeGetCurrent())};
                sg_steersApplied++;
                // A ban from before (another session) shows in the steering note too while it lasts.
                BOOL listed = NO;
                for (NSDictionary *ban in sg_bannedNow) if ([[ban[@"ids"] firstObject] isEqualToString:artistID]) listed = YES;
                if (!listed) {
                    if (!sg_bannedNow) sg_bannedNow = [NSMutableArray array];
                    [sg_bannedNow addObject:@{@"ids": @[artistID], @"name": name}];
                    if (sg_bannedNow.count > 2) [sg_bannedNow removeObjectAtIndex:0];
                }
                steerFeedback([NSString stringWithFormat:@"Already leaving %@ out %@.", name, banLasts(artistID)]);
                changed();
                return;
            }
            SGMixDJTasteBan(song[@"artistIDs"], names);
            if (!sg_bannedNow) sg_bannedNow = [NSMutableArray array];
            for (NSDictionary *ban in [sg_bannedNow copy]) if ([[ban[@"ids"] firstObject] isEqualToString:artistID]) [sg_bannedNow removeObject:ban];
            [sg_bannedNow addObject:@{@"ids": @[artistID], @"name": name}];
            if (sg_bannedNow.count > 2) [sg_bannedNow removeObjectAtIndex:0];
            sg_lastBan = @{@"id": artistID, @"name": name, @"at": @(CFAbsoluteTimeGetCurrent())};
            // It is none of them for about a month, and says so. ElevenLabs says a fixed form, recorded once, never the
            // artist's name.
            NSString *line = SGMixDJSpeaksRecorded() ? @"Got it, I'll leave them out for about a month."
                                                     : [NSString stringWithFormat:@"Got it. No more %@ for about a month.", SGMixDJSpokenTitle(name)];
            steered(steer, [NSString stringWithFormat:@"No %@ for about a month", name], ^NSString *(BOOL reached) { return line; });
            return;
        }
        NSString *title = [song[@"title"] isKindOfClass:NSString.class] ? song[@"title"] : @"this";
        // Asked again over the same song while it is still leaned toward: nothing new to do.
        if (likeNow() && [sg_likeSeed isEqualToString:now]) {
            SGMixDJNote(@"steer: More like this again over the same song; it is leaned toward already");
            sg_steersApplied++;
            steerFeedback([NSString stringWithFormat:@"Already leaning toward %@.", title]);
            changed();
            return;
        }
        sg_likeSeed = now;
        sg_likeInfo = song;
        sg_likeSound = SGMixDJSoundKnown(now);
        sg_likeTracks = nil;
        sg_likeSet = nil;
        sg_likeUntil = sg_picksMade + kLikePicks;
        // It counts for the song in the taste memory once a session, however often it is asked.
        if (!sg_likedSongs) sg_likedSongs = [NSMutableSet set];
        if (![sg_likedSongs containsObject:now]) {
            [sg_likedSongs addObject:now];
            SGMixDJTasteNote(SGMixDJTasteMoreLike, now, song[@"artistIDs"], names);
        }
        dispatch_group_t group = dispatch_group_create();
        dispatch_group_enter(group);
        SGMixDJSongMix(now, ^(NSString *playlist) {
            if (!playlist) {
                dispatch_group_leave(group);
                return;
            }
            SGMixDJPlaylistTracks(playlist, 50, ^(NSArray<NSString *> *tracks, NSString *name) {
                if ([sg_likeSeed isEqualToString:now]) {
                    sg_likeTracks = tracks;
                    sg_likeSet = [NSSet setWithArray:tracks ?: @[]];
                }
                dispatch_group_leave(group);
            });
        });
        if (!sg_likeSound) {
            dispatch_group_enter(group);
            SGMixDJSoundOf(now, 4, ^(NSDictionary *sound) {
                if (sound && [sg_likeSeed isEqualToString:now]) sg_likeSound = sound;
                dispatch_group_leave(group);
            });
        }
        dispatch_group_notify(group, dispatch_get_main_queue(), ^{
            if (![sg_likeSeed isEqualToString:now] || !SGMixDJOn()) {
                sg_steersApplied++;
                changed();
                return;
            }
            steered(steer, [@"More like " stringByAppendingString:title], ^NSString *(BOOL reached) { return @"More like this. Got it."; });
        });
    });
    return YES;
}

#pragma mark - the queue

static SPTPlayerQueueWrapperImpl *sg_wrapper;

// Claude's handover from the song playing into the pick, for AutoMix (MixDJTransitions.h); once it is planned, the
// sheet says so under the pick while it is still the one up next.
static void planHandover(NSString *from, NSDictionary *pick) {
    NSUInteger generation = sg_generation;
    SGMixDJPlanTransition(from, pick[@"uri"], ^(NSString *line) {
        if (generation != sg_generation || sg_stage != SGMixDJStageQueued || ![sg_pick[@"uri"] isEqualToString:pick[@"uri"]]) return;
        sg_handover = line;
        setStage(SGMixDJStageQueued, queuedStatus());
    });
}

// Seconds Spotify has to show the pick among its songs to come before it is sent again, and the time left in the song
// below which it is not sent again.
static const NSTimeInterval kPlacedWait = 6, kResendBefore = 15;

static void pickMissing(SPTPlayerState *state, NSString *why);

// Sends the pick to Spotify's queue: with the queue's Play next (queueTrackPlayNext:, as DJQueue.x puts a track first in
// the core's queue), so it goes ahead of any pick of the DJ's left there; with Add to queue (queueMultipleTracks:, the
// command the queue's own Add to queue uses, after what is queued) when `playNext` is NO or there is no Play next. The
// way taken, or nil with why not in `missing`.
static NSString *sendPick(NSString *uri, BOOL playNext, NSString **missing) {
    if (!echoMaySuggest(uri)) {
        *missing = @"Echo repeat interval or snooze";
        return nil;
    }
    id player = SGPlayer();
    Class wrapper = NSClassFromString(@"SPTPlayerQueueWrapperImpl"), trackClass = NSClassFromString(@"SPTPlayerTrack");
    SEL first = NSSelectorFromString(@"queueTrackPlayNext:");
    BOOL canFirst = [wrapper instancesRespondToSelector:first], canAdd = [wrapper instancesRespondToSelector:@selector(queueMultipleTracks:loggingParams:)];
    *missing = !player ? @"no player yet"
        : ![wrapper instancesRespondToSelector:@selector(initWithPlayer:)] || (!canFirst && !canAdd) ? @"the queue wrapper's methods are gone"
        : ![trackClass instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)] ? @"the track class's init is gone" : nil;
    if (*missing) return nil;
    SPTPlayerTrack *track = [[trackClass alloc] initWithURI:[NSURL URLWithString:uri] albumURI:nil artistURI:nil andUID:nil];
    if (!track) {
        *missing = @"Spotify could not prepare the pick";
        return nil;
    }
    sg_wrapper = [[wrapper alloc] initWithPlayer:player];
    BOOL useFirst = canFirst && (playNext || !canAdd);
    NSString *how = useFirst ? @"Play next" : @"Add to queue";
    id result = nil;
    if (useFirst) {
        // Its result is read only when the runtime says it returns an object: a void one read as id would be released.
        Method method = class_getInstanceMethod(wrapper, first);
        const char *types = method ? method_getTypeEncoding(method) : NULL;
        if (types && types[0] == '@') result = ((id (*)(id, SEL, id))objc_msgSend)(sg_wrapper, first, track);
        else ((void (*)(id, SEL, id))objc_msgSend)(sg_wrapper, first, track);
    } else {
        result = [sg_wrapper queueMultipleTracks:@[track] loggingParams:nil];
    }
    NSUInteger generation = sg_generation, serial = ++sg_sendSerial;
    CFAbsoluteTime sent = CFAbsoluteTimeGetCurrent();
    if (![result respondsToSelector:@selector(addCallback:on:)] || ![result respondsToSelector:@selector(addErrorCallback:on:)]) {
        SGMixDJNote([NSString stringWithFormat:@"queue: %@ gave no result to follow for %@; the queue check looks for it", how, uri]);
        return how;
    }
    [(SPTask *)result addCallback:^(id value) {
        SGMixDJNote([NSString stringWithFormat:@"queue: Spotify acknowledged %@ (%@) after %.1f s", uri, how, CFAbsoluteTimeGetCurrent() - sent]);
        // A copy is in the queue now, from this send or an earlier one: the pick is not sent again, shown or not.
        if (generation == sg_generation && [sg_pick[@"uri"] isEqualToString:uri]) sg_acked = YES;
    } on:dispatch_get_main_queue()];
    [(SPTask *)result addErrorCallback:^(NSError *error) {
        // Only the latest send's refusal counts: a late one of an earlier send does not use up a try.
        BOOL latest = serial == sg_sendSerial;
        SGMixDJNote([NSString stringWithFormat:@"queue: Spotify refused %@ (%@): %@%@", uri, how, error.localizedDescription,
                     latest ? @"" : @"; an earlier send, so the latest stands"]);
        if (latest && generation == sg_generation && sg_stage == SGMixDJStageQueued && [sg_pick[@"uri"] isEqualToString:uri])
            pickMissing(SGPlayerState(), [NSString stringWithFormat:@"Spotify refused it (%@)", error.localizedDescription]);
    } on:dispatch_get_main_queue()];
    return how;
}

static void markSent(NSString *uri) {
    addOurs(uri);
    sg_sentAt = CFAbsoluteTimeGetCurrent();
    sg_place = -2;
    sg_placeSeen = NO;
    sg_wasNext = NO;
    sg_movedDown = NO;
    sg_acked = NO;
    sg_hiddenNoted = NO;
    sg_skippedTo = NO;
}

// Spotify does not have the pick: it refused the latest send, or never showed it and never acknowledged it. Sent
// again twice at most, the second time the other way, while the song has kResendBefore left; else the DJ gives up and
// the song's own next plays. A pick Spotify showed and that then left was taken out by the listener, and one Spotify
// acknowledged is in the queue somewhere: neither comes here (lookAtPick), so the DJ never puts back what the
// listener removed nor piles copies up.
static void pickMissing(SPTPlayerState *state, NSString *why) {
    NSString *uri = sg_pick[@"uri"];
    if (!uri || sg_stage != SGMixDJStageQueued) return;
    if (placeOf(state, uri, NULL) != NSNotFound) {
        SGMixDJNote([NSString stringWithFormat:@"queue check: %@, but a copy of the pick is among the songs to come; it is not sent again", why]);
        return;
    }
    double left = state.duration > 0 ? state.duration - positionOf(state) : 0;
    if (!SGMixDJSuggestionsOnly() && sg_resent < 2 && left > kResendBefore) {
        sg_resent++;
        NSString *missing;
        NSString *how = sendPick(uri, sg_resent != 1, &missing);
        SGMixDJNote([NSString stringWithFormat:@"queue check: %@; Spotify's next: %@; %@", why, aheadText(state, 3),
                     how ? [NSString stringWithFormat:@"sent again with %@ (try %lu)", how, (unsigned long)sg_resent + 1]
                         : [@"cannot send it again: " stringByAppendingString:missing]]);
        if (how) {
            markSent(uri);
            keepTimer();
            return;
        }
    } else {
        SGMixDJNote([NSString stringWithFormat:@"queue check: %@; gave up after %lu tries with %.0f s of the song left; Spotify's next: %@", why,
                     (unsigned long)sg_resent + 1, left, aheadText(state, 3)]);
    }
    setStage(SGMixDJStageFailed, @"Spotify did not keep the pick in the queue. Its own next song plays.");
}

// Check placement on player reports and timed decisions. Log only changes.
static void lookAtPick(SPTPlayerState *state) {
    if (!SGMixDJOn() || sg_stage != SGMixDJStageQueued || !sg_pick || ![trackURIOf(state.track) isEqualToString:sg_for]) return;
    NSString *uri = sg_pick[@"uri"];
    SPTPlayerTrack *copy = nil;
    NSUInteger found = placeOf(state, uri, &copy);
    NSInteger place = found == NSNotFound ? -1 : (NSInteger)found;
    // Once identified, keep Echo's UID even if a listener queues another copy ahead of it.
    if (!sg_queuedEntry && [sg_queued[@"uri"] isEqualToString:uri]) sg_queuedEntry = entryOf(copy);
    // A report with no songs to come at all (Spotify loading them again) does not say the listener took the pick out:
    // the next one does.
    if (place < 0 && sg_placeSeen && !nextOf(state)) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    SPTPlayerTrack *hand = place > 0 && (!sg_handAheadNoted || place != sg_place) ? handQueuedAhead(state, uri) : nil;
    if (hand && !sg_handAheadNoted) {
        sg_handAheadNoted = YES;
        SGMixDJNote([NSString stringWithFormat:@"queue check: %@ now comes before the pick; a song queued by hand plays first", labelOf(hand)]);
    }
    if (place == sg_place) {
        if (place == -1 && !sg_placeSeen && !sg_hiddenNoted && now - sg_sentAt > kPlacedWait) {
            if (sg_acked) {
                // Spotify has it, further on than it shows (behind the mix's own queued songs, say): another send would
                // only be a second copy.
                sg_hiddenNoted = YES;
                SGMixDJNote([NSString stringWithFormat:@"queue check: Spotify acknowledged the pick but has not shown it among its next %lu songs "
                             @"%.0f s after it was sent; it is not sent again. Spotify's next: %@", (unsigned long)kLookAhead, now - sg_sentAt,
                             aheadText(state, 3)]);
                keepTimer();
            } else {
                pickMissing(state, [NSString stringWithFormat:@"Spotify has not shown the pick among its next %lu songs %.0f s after it was sent",
                                    (unsigned long)kLookAhead, now - sg_sentAt]);
            }
        }
        return;
    }
    NSInteger was = sg_place;
    sg_place = place;
    if (place == 0) {
        SGMixDJNote(sg_placeSeen ? @"queue check: the pick is next again"
                                 : [NSString stringWithFormat:@"queue check: Spotify has \"%@\" next, %.1f s after it was sent", sg_pick[@"title"], now - sg_sentAt]);
        sg_placeSeen = YES;
        sg_wasNext = YES;
    } else if (place > 0 && sg_wasNext) {
        // It was next and is not now: the listener moved it down, or put songs before it. Their order stands.
        if (!sg_movedDown) SGMixDJNote([NSString stringWithFormat:@"queue check: the pick was next and is now #%ld of Spotify's songs to come; "
                                        @"ahead of it: %@; that is the listener's order, and the DJ does not skip to it", (long)place + 1,
                                        aheadText(state, (NSUInteger)place)]);
        sg_movedDown = YES;
    } else if (place > 0) {
        sg_placeSeen = YES;
        NSString *gathering = SGAutoMixGatheringInto();
        SGMixDJNote([NSString stringWithFormat:@"queue check: the pick is #%ld of Spotify's songs to come; ahead of it: %@; %@", (long)place + 1,
                     aheadText(state, (NSUInteger)place),
                     hand ? @"the song queued by hand goes first"
                          : gathering ? @"AutoMix's transition goes to the pick if nothing of the listener's is before it"
                                      : [NSString stringWithFormat:@"the DJ skips to it %.0f s before the song's end if nothing of the listener's is before it", kSkipToBefore]]);
    } else if (sg_placeSeen) {
        // Shown, then gone while the same song plays: the listener took it out of the queue, or cleared the queue. That
        // stands: the pick is not sent again, and the DJ picks afresh for the next song.
        SGMixDJNote([NSString stringWithFormat:@"queue check: the pick left Spotify's songs to come after it was %@ (context %@); the listener took it "
                     @"out, so it is not sent again. Spotify's next: %@", was >= 0 ? [NSString stringWithFormat:@"#%ld", (long)was + 1] : @"shown",
                     SGURIString(state.contextURI) ?: @"none", aheadText(state, 3)]);
        forgetIfGone(state, uri);
        sg_queued = nil;
        sg_pick = nil;
        sg_takenOutFor = sg_for;
        setStage(SGMixDJStageIdle, @"You took the pick out of the queue. The DJ picks again for the next song.");
        return;
    }
    keepTimer();
}

// Says `line` in the log once for `why`, while the same pick is held back for the same reason.
static void heldOnce(NSString *why, NSString *line) {
    if ([sg_heldNoted isEqualToString:why]) return;
    sg_heldNoted = why;
    SGMixDJNote(line);
}

// Whether the songs before the pick (Spotify has it further on than next) may be skipped past to it, by the DJ or by
// AutoMix's transition: not once the pick has been next (the listener moved it down, or put songs before it), not
// past a song queued by hand, nor past one Spotify says nothing of (it may be the listener's), and not while the song
// repeats. Why not in `why`.
static BOOL maySkipTo(SPTPlayerState *state, NSString *uri, NSString **why) {
    SPTPlayerTrack *track = nil;
    NSString *reason = nil;
    if (SGMixDJSuggestionsOnly()) reason = @"suggestions only keeps Spotify's order";
    else if (state.options.repeatingTrack) reason = @"the song is on repeat";
    else if (sg_wasNext) reason = @"it was next before, and the listener's order stands";
    else if ((track = handQueuedAhead(state, uri))) reason = [NSString stringWithFormat:@"%@ comes before it", labelOf(track)];
    else if ((track = unsureAhead(state, uri)))
        reason = [NSString stringWithFormat:@"Spotify does not say where %@ comes from, so it may be the listener's", labelOf(track)];
    if (why) *why = reason;
    return !reason;
}

// Spotify has the pick, but not next, and nothing of the listener's is before it: as the song ends the DJ skips to it,
// unless AutoMix is gathering into it (its own skip out of the song goes there) or Spotify's own Crossfade or Automix
// is fading its next song in already.
static void skipToPick(SPTPlayerState *state) {
    if (sg_stage != SGMixDJStageQueued || sg_place <= 0 || sg_skippedTo || state.isPaused || state.duration <= 0) return;
    if (state.duration - positionOf(state) > kSkipToBefore || SGAutoMixGatheringInto()) return;
    SPTPlayerTrack *target;
    NSString *uri = sg_pick[@"uri"], *why;
    if (placeOf(state, uri, &target) == NSNotFound) return;
    if (!maySkipTo(state, uri, &why)) {
        heldOnce(why, [NSString stringWithFormat:@"queue: the song ends with the pick #%ld of Spotify's songs to come; not skipping to it: %@. "
                       @"Spotify's next: %@", (long)sg_place + 1, why, aheadText(state, (NSUInteger)sg_place)]);
        return;
    }
    NSString *blocked = djSkipBlocked(state);
    if (blocked) {
        heldOnce(blocked, [NSString stringWithFormat:@"queue: %@; the DJ does not cut to its pick, which plays when Spotify comes to it", blocked]);
        return;
    }
    sg_skippedTo = YES;
    keepTimer();
    id player = SGPlayer();
    if (![player respondsToSelector:@selector(skipToNextTrackWithOptions:track:)]) {
        SGMixDJNote(@"queue: the player takes no skip to a track; the song's own next plays");
        return;
    }
    SGMixDJNote([NSString stringWithFormat:@"queue: the song ends with the pick #%ld of Spotify's songs to come; skipping to it past %@", (long)sg_place + 1,
                 aheadText(state, (NSUInteger)sg_place)]);
    sg_djSkippedAt = CFAbsoluteTimeGetCurrent();
    SGPlaybackCause(@"the DJ (to its pick)");
    [(id<SPTPlayer>)player skipToNextTrackWithOptions:nil track:target];
}

NSString *SGMixDJWantedNext(void) {
    if (!SGMixDJOn() || sg_stage != SGMixDJStageQueued || !sg_pick[@"uri"]) return nil;
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = sg_pick[@"uri"];
    if (![trackURIOf(state.track) isEqualToString:sg_for]) return nil;
    NSUInteger place = placeOf(state, uri, NULL);
    if (place == NSNotFound) return nil;
    return place == 0 || maySkipTo(state, uri, NULL) ? uri : nil;
}

// A pick of the DJ's left in Spotify's queue is next (a song tapped in the mix, a skip back, the DJ switched off and
// on, a relaunch): it becomes this song's pick, rather than a new one put ahead of it, where it would wait behind every
// pick after it and all of them play once the DJ stops.
static void adoptLeftover(SPTPlayerState *state, SPTPlayerTrack *track) {
    NSString *uri = trackURIOf(track);
    // A previous automatic pick and a listener's new copy can have the same URI.
    // Decline to claim it as a fresh recommendation, leaving the real queue alone.
    if (!echoMaySuggest(uri)) {
        if ([sg_queued[@"uri"] isEqual:uri]) sg_queued = nil;
        sg_pick = nil;
        sg_pickIdentity = nil;
        setStage(SGMixDJStageWaiting, echoWaitReason());
        return;
    }
    NSDictionary *pick = [sg_queued[@"uri"] isEqualToString:uri] ? sg_queued : nil;
    if (!pick) sg_cooldownQueuedOwner = nil;
    NSString *entry = pick && sg_queuedEntry ? sg_queuedEntry : entryOf(track);
    if (!pick) {
        NSString *title = [track respondsToSelector:@selector(trackTitle)] && track.trackTitle.length ? track.trackTitle : @"A song";
        NSString *artist = [track respondsToSelector:@selector(artistName)] && track.artistName.length ? track.artistName : @"";
        NSMutableDictionary *bare = [@{@"uri": uri, @"title": title, @"artist": artist, @"artistIDs": @[], @"line": @"", @"segue": @"", @"why": @"",
                                       @"claude": @NO, @"brain": @""} mutableCopy];
        // A copy a nudge replaced and that plays again (its ban undone, or left when the DJ was off) is the pick it was:
        // its artists, so a second ban finds it, and its line. Not what was steered against it, nor a set's intro.
        NSDictionary *was = uri ? sg_replacedPicks[uri] : nil;
        if (was) {
            [bare addEntriesFromDictionary:was];
            [bare removeObjectsForKeys:@[@"against", @"intro", @"for"]];
            if (![bare[@"artistIDs"] isKindOfClass:NSArray.class]) bare[@"artistIDs"] = @[];
            [sg_replacedPicks removeObjectForKey:uri];
        }
        pick = bare;
    }
    NSMutableDictionary *queued = [pick mutableCopy];
    queued[@"for"] = sg_for ?: @"";
    sg_pick = queued;
    sg_queued = queued;
    sg_queuedEntry = entry;
    sg_resent = 0;
    sg_handAheadNoted = NO;
    sg_heldNoted = nil;
    sg_place = 0;
    sg_placeSeen = YES;
    sg_wasNext = YES;
    sg_movedDown = NO;
    sg_acked = YES;
    sg_hiddenNoted = NO;
    sg_skippedTo = NO;
    sg_sentAt = CFAbsoluteTimeGetCurrent();
    sg_handover = nil;
    SGMixDJNote([NSString stringWithFormat:@"queue: a pick of the DJ's left in Spotify's queue, %@, is next; it is this song's pick, rather than a "
                 @"new one put ahead of it", labelOf(track)]);
    setStage(SGMixDJStageQueued, queuedStatus());
}

// Automatic callers pass nil. In Suggestions only the tap must match the exact pick displayed for this song.
static void queuePick(SPTPlayerState *state, NSObject *suggestion) {
    if (!SGMixDJOn() || sg_stage != SGMixDJStageReady || !sg_pick[@"uri"] ||
        ![trackURIOf(state.track) isEqualToString:sg_for]) return;
    if (SGMixDJSuggestionsOnly()) {
        if (!suggestion || suggestion != sg_pickIdentity) return;
    } else if (suggestion) return;
    NSDictionary *pick = sg_pick;
    NSString *uri = pick[@"uri"];
    if (sg_set && sg_set == sg_reviewedSet &&
        (!sg_setG.previewOwner || sg_setG.previewOwner != SGAccountScope.current ||
         !SGEchoPreviewAllowed(uri, sg_setInfo[uri]) || handQueuedAhead(state, nil))) {
        sg_set = nil;
        sg_setAt = NSNotFound;
        pickFor(state);
        return;
    }
    if (!echoMaySuggest(uri)) {
        pickFor(state);
        return;
    }
    NSMutableDictionary *queued = [pick mutableCopy];
    queued[@"for"] = sg_for ?: @"";
    SPTPlayerTrack *next = nextOf(state);
    NSString *gathering = SGAutoMixGatheringInto();
    sg_resent = 0;
    sg_handAheadNoted = NO;
    sg_handover = nil;
    if ([trackURIOf(next) isEqualToString:uri]) {
        // Already next in Spotify's queue: kept as the pick queued all the same, so its line is prepared now and said as
        // it starts (songStarted).
        SGMixDJNote([NSString stringWithFormat:@"queue: the pick is Spotify's next already, %@", labelOf(next)]);
        sg_place = 0;
        sg_placeSeen = YES;
        sg_wasNext = YES;
        sg_movedDown = NO;
        sg_acked = YES;
        sg_hiddenNoted = NO;
        sg_skippedTo = NO;
        sg_sentAt = CFAbsoluteTimeGetCurrent();
        setStage(SGMixDJStageQueued, queuedStatus());
        sg_queued = queued;
        sg_queuedEntry = entryOf(next);
        sg_cooldownQueuedOwner = queuedByHand(next) ? nil : SGAccountScope.current;
        SGMixDJPrepareTalk(pick);
        planHandover(trackURIOf(state.track), pick);
        return;
    }
    // A pick of the DJ's left from before came next since the pick was made: it plays, not a new one ahead of it. A copy a
    // nudge replaced is not one: the DJ skips it when it comes.
    if (isOurs(next) && !isSuperseded(trackURIOf(next))) {
        SGMixDJNote([NSString stringWithFormat:@"queue: the pick \"%@\" is let go", pick[@"title"]]);
        adoptLeftover(state, next);
        return;
    }
    SPTPlayerTrack *hand = handQueuedAhead(state, nil);
    if (hand) {
        SGMixDJNote([NSString stringWithFormat:@"queue: %@ plays first; the DJ waits and picks again after it. Spotify's next: %@", labelOf(hand),
                     aheadText(state, 3)]);
        setStage(SGMixDJStageWaiting, SGL(@"settings.mixdj.hand_queue", @"A song you queued plays next. The DJ picks again after it."));
        return;
    }
    NSString *before = aheadText(state, 3);
    NSString *missing;
    NSString *how = sendPick(uri, YES, &missing);
    if (!how) {
        SGMixDJNote([@"cannot queue: " stringByAppendingString:missing]);
        setStage(SGMixDJStageFailed, @"Spotify's queue is not ready.");
        return;
    }
    markSent(uri);
    SGMixDJNote([NSString stringWithFormat:@"queue: sent %@ with %@ %.0f s into %@ (%.0f s left); Spotify had next: %@%@", uri, how, positionOf(state), sg_for,
                 state.duration - positionOf(state), before,
                 gathering ? [NSString stringWithFormat:@"; AutoMix was gathering into %@ already and re-plans into the pick", gathering] : @""]);
    setStage(SGMixDJStageQueued, queuedStatus());
    queued[@"automatic"] = @(suggestion == nil);
    sg_queued = queued;
    sg_queuedEntry = nil;
    sg_cooldownQueuedOwner = SGAccountScope.current;
    SGMixDJPrepareTalk(pick);
    planHandover(trackURIOf(state.track), pick);
}

void SGMixDJPlayNext(NSObject *suggestion) {
    if (!suggestion || suggestion != SGMixDJSuggestion()) return;
    SPTPlayerState *state = SGPlayerState();
    if (![trackURIOf(state.track) isEqualToString:sg_for]) return;
    NSString *why = passOver(state);
    if (why) {
        setStage(SGMixDJStageIdle, why);
        return;
    }
    queuePick(state, suggestion);
}

BOOL SGMixDJSteerJustReset(void) {
    return sg_steerResetAt && CFAbsoluteTimeGetCurrent() - sg_steerResetAt < 60 && !SGMixDJSteering();
}

BOOL SGMixDJPickIsNext(NSString *uri) {
    SPTPlayerState *state = SGPlayerState();
    if (!uri || !SGMixDJOn() || sg_stage != SGMixDJStageQueued || sg_place != 0 || ![sg_queued[@"uri"] isEqualToString:uri] ||
        ![trackURIOf(state.track) isEqualToString:sg_for] || state.options.repeatingTrack)
        return NO;
    // A pick by an artist said not to play since it was queued is never talked up: the DJ skips it, or lets it play
    // without a word.
    NSArray *ids = [sg_queued[@"artistIDs"] isKindOfClass:NSArray.class] ? sg_queued[@"artistIDs"] : nil;
    return !(ids.count && SGMixDJTasteBanned(ids));
}

static void tick(void) {
    SPTPlayerState *state = SGPlayerState();
    if (!SGMixDJOn() || ![trackURIOf(state.track) isEqualToString:sg_for]) return;
    if (sg_stage == SGMixDJStageQueued) {
        lookAtPick(state);
        skipToPick(state);
        return;
    }
    if (sg_stage != SGMixDJStageReady || SGMixDJSuggestionsOnly()) return;
    // A song on repeat comes back, not the pick: it waits until repeat is off.
    if (state.options.repeatingTrack) {
        heldOnce(@"repeat", @"queue: the song is on repeat; the pick waits until it is not");
        return;
    }
    double at = positionOf(state), length = state.duration;
    // Once AutoMix gathers the song's end its transition is under way: the pick goes in at once, for it to re-plan.
    if (at >= kQueueAfter || (length > 0 && length - at < kQueueBefore) || SGAutoMixGatheringInto()) queuePick(state, nil);
}

#pragma mark - the note as a pick starts

static UIWindow *appWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.hidden && window.windowLevel == UIWindowLevelNormal && window.isKeyWindow) return window;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!window.hidden && window.windowLevel == UIWindowLevelNormal) return window;
        }
    }
    return nil;
}

// AutoMix's pill (AutoMixBadge.m) sits where the note does, under the Dynamic Island, in a window above the app's, and
// stays a moment after its blend. Spotify names the pick as the engine starts pulling it, before or during the blend,
// so the note waits while a blend into the pick is coming or playing, and shows kNoteAfterBlend after it ends. A pick
// skipped meanwhile drops it; kNoteMostWait is as long as it waits (a held end plus a long blend).
static const NSTimeInterval kNotePoll = 0.25, kNoteAfterBlend = 0.9, kNoteMostWait = 45;
static NSUInteger sg_noteGeneration;

static void showNote(NSDictionary *pick) {
    UIWindow *window = appWindow();
    if (!window) return;
    // The line, else why the DJ picked it, else who it is by.
    NSString *line = [pick[@"line"] length] ? pick[@"line"] : [pick[@"why"] length] ? pick[@"why"]
                   : [pick[@"artist"] length] ? [@"by " stringByAppendingString:pick[@"artist"]] : @"";
    NSString *title = [NSString stringWithFormat:@"DJ %@ picked %@", SGMixDJPersonaName(), pick[@"title"]];
    // The DJ's headphones, as on the player and in Mod Settings (MixDJBadge.h).
    [SGGlassNotice showIn:window title:title detail:line image:SGMixDJBadge(YES, 20) symbol:@"circle.hexagongrid.fill"];
    if (SGAutoMixEngineOn()) SGPlaybackTransition(@"DJ displayed the pick notice");
}

static BOOL blendingInto(NSDictionary *pick) {
    // Spotify can report the pick before the render thread has accepted the boundary, or while AutoMix is
    // still reading the intro. There is no scheduled blend yet in either case.
    if (SGAutoMixEngineOn()) {
        SGAutoMixPhase phase = SGAutoMixEnginePhase();
        if (phase == SGAutoMixLookahead || phase == SGAutoMixGathering) return YES;
    }
    if (SGAutoMixEngineMixProgress() >= 0) return YES;
    NSDate *start, *end;
    NSString *into;
    if (!SGAutoMixUpcoming(&start, &end, &into)) return NO;
    // A blend out of the pick into the song after it is not this one.
    return !into.length || ![pick[@"title"] length] || [into caseInsensitiveCompare:pick[@"title"]] == NSOrderedSame;
}

static void noteWhenClear(NSDictionary *pick, NSUInteger generation, CFAbsoluteTime asked, BOOL held) {
    if (generation != sg_noteGeneration || !SGEnabled(SGKeyMixDJSayWhy)) return;
    if (![trackURIOf(SGPlayerState().track) isEqualToString:pick[@"uri"]]) return;
    if (blendingInto(pick) && CFAbsoluteTimeGetCurrent() - asked < kNoteMostWait) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kNotePoll * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            noteWhenClear(pick, generation, asked, YES);
        });
        return;
    }
    if (!held) {
        showNote(pick);
        return;
    }
    // The pill goes a moment after its blend: the note comes once it has.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kNoteAfterBlend * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != sg_noteGeneration || !SGEnabled(SGKeyMixDJSayWhy)) return;
        if ([trackURIOf(SGPlayerState().track) isEqualToString:pick[@"uri"]]) showNote(pick);
    });
}

static void announce(NSDictionary *pick) {
    SGMixDJTalkOverPick(pick);
    NSUInteger generation = ++sg_noteGeneration;
    if (!SGEnabled(SGKeyMixDJSayWhy)) return;
    noteWhenClear(pick, generation, CFAbsoluteTimeGetCurrent(), NO);
}

#pragma mark - the switches

// What came after the song the DJ picked for, against what it meant to play, for the log.
static void notePlayed(SPTPlayerState *state, NSString *uri) {
    if (!SGMixDJOn() || !sg_for.length || [sg_for isEqualToString:uri]) return;
    double after = CFAbsoluteTimeGetCurrent() - sg_sentAt;
    if ([sg_queued[@"for"] isEqualToString:sg_for]) {
        if ([sg_queued[@"uri"] isEqualToString:uri]) {
            SGMixDJNote([NSString stringWithFormat:@"played: the DJ's pick \"%@\" came next, %@", sg_queued[@"title"], labelOf(state.track)]);
            return;
        }
        NSUInteger place = placeOf(state, sg_queued[@"uri"], NULL);
        SGMixDJNote([NSString stringWithFormat:@"played: %@ came after %@, not the DJ's pick \"%@\" (sent %.0f s before, %@seen in Spotify's queue, "
                     @"last at #%ld; it is %@)", labelOf(state.track), sg_for, sg_queued[@"title"], after, sg_placeSeen ? @"" : @"never ",
                     (long)sg_place + 1, place == NSNotFound ? @"not among the songs to come" : [NSString stringWithFormat:@"#%lu of the songs to come now", (unsigned long)place + 1]]);
    } else if (sg_stage == SGMixDJStageReady && sg_pick) {
        // An ignored suggestion is spent. Continuing a preplanned set from the same slot would offer it again.
        if (SGMixDJSuggestionsOnly() && sg_setAt < sg_set.count && [sg_set[sg_setAt] isEqualToString:sg_pick[@"uri"]])
            sg_setAt++;
        SGMixDJNote([NSString stringWithFormat:@"played: %@ came before the DJ's pick \"%@\" went in the queue", labelOf(state.track), sg_pick[@"title"]]);
    } else if (sg_stage == SGMixDJStagePicking && [sg_pickingFor isEqualToString:sg_for]) {
        SGMixDJNote([NSString stringWithFormat:@"played: %@ came while the DJ was still picking for %@ (%@)", labelOf(state.track), sg_for, sg_status ?: @""]);
    }
}

// The DJ's pick playing now, its artists and context, and how long it has played: before its last pause, and since it
// last started playing (0 while paused).
static NSString *sg_playingPick, *sg_playingContext, *sg_playingEntry;
static NSDictionary *sg_playingEvidence;
static NSArray<NSString *> *sg_playingArtists;
// Some reports omit the UID. Keep the last one seen for this URI, including a different copy.
static NSString *sg_reportedEntry;
// The pick playing went against a nudge given while it was queued already (markAgainst): its skip is the nudge's.
static BOOL sg_playingAgainst;
static NSTimeInterval sg_playingHeard;
static CFAbsoluteTime sg_playingSince;
// Spotify's last report of the pick playing, for where it was when the next song came.
static SPTPlayerState *sg_playingLast;
// A pick that left within this of its end played out (AutoMix's handover, Spotify's crossfade), not skipped.
static const NSTimeInterval kPlayedOut = 10;

BOOL SGMixDJPlayingPick(void) {
    if (!sg_playingPick) return NO;
    SPTPlayerState *state = SGPlayerState();
    SGMixDJPlaybackIdentity pick = {sg_playingPick, sg_playingEntry, sg_playingContext};
    SGMixDJPlaybackIdentity playing = {trackURIOf(state.track), entryOf(state.track) ?: sg_reportedEntry, SGURIString(state.contextURI)};
    return SGMixDJMatchesPlayingPick(SGMixDJOn(), spotifyDJPlaying(state), pick, playing);
}

NSDictionary *SGEchoPickFacts(BOOL playing) {
    NSDictionary *pick = playing ? sg_playingEvidence : sg_pick;
    if (!pick || !SGMixDJOn() || !SGAccountScope.current || pick[@"facts"][@"owner"] != SGAccountScope.current) return nil;
    if (playing) {
        if (!SGMixDJPlayingPick() || ![sg_playingPick isEqual:pick[@"uri"]]) return nil;
    } else if ((sg_stage != SGMixDJStageQueued && sg_stage != SGMixDJStageReady) ||
               ![pick[@"detailsFor"] isEqual:trackURIOf(SGPlayerState().track)]) return nil;
    NSString *text = pick[@"facts"][@"text"];
    if (SGHidden(SGKeyMixDJTechnical) && [pick[@"details"] length])
        text = [text stringByAppendingFormat:@"\n\n%@", pick[@"details"]];
    return @{@"title":pick[@"title"], @"artist":pick[@"artist"], @"reason":text};
}

// Pause and buffering reports can identify a queue entry before it starts.
// A matching URI with a different queue UID is a different playback.
static void recordEchoStart(SPTPlayerState *state) {
    if (!sg_cooldownPendingOwner || !state.isPlaying || state.isPaused || state.isLoading) return;
    if (sg_playingEntry.length && ![sg_playingEntry isEqual:entryOf(state.track)]) return;
    SGAccountScope *account = sg_cooldownPendingOwner;
    sg_cooldownPendingOwner = nil;
    if (account == SGAccountScope.current && SGMixDJPlayingPick()) {
        advanceRotation(rotationHistory(), sg_playingArtists.firstObject);
        SGEchoCooldownStarted(sg_playingPick);
    }
}

// Paused or playing again: the pick playing counts only the time it was heard.
static void notePlaying(SPTPlayerState *state) {
    if (!sg_playingPick) return;
    if (state.isPaused && sg_playingSince) {
        sg_playingHeard += CFAbsoluteTimeGetCurrent() - sg_playingSince;
        sg_playingSince = 0;
    } else if (!state.isPaused && !sg_playingSince) {
        sg_playingSince = CFAbsoluteTimeGetCurrent();
    }
}

// The DJ's picks that started playing this session, by URI, with their artists: one that comes again (skipped back to,
// or tapped) was played again, which the taste memory counts for it. Fifty at most.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_picksPlayed;

// Another song came while the DJ's pick was playing: heard under kSkipSeconds, in the same context (not a new playlist
// tapped), it was skipped, and it and its artists count against them in the taste memory (gather). One that played to
// its end counts a little for them. Three skips close together drop the set; YES then, and the caller has the DJ say it
// will switch it up unless it is about to talk over a pick anyway.
static BOOL noteSkip(SPTPlayerState *state, NSString *uri) {
    NSString *was = sg_playingPick;
    SPTPlayerState *last = sg_playingLast;
    NSArray<NSString *> *artists = sg_playingArtists ?: @[], *names = sg_playingNames ?: @[];
    BOOL against = sg_playingAgainst;
    sg_playingPick = nil;
    sg_playingEvidence = nil;
    sg_playingEntry = nil;
    sg_reportedEntry = nil;
    sg_playingLast = nil;
    sg_playingAgainst = NO;
    if (!was || [was isEqualToString:uri] || !SGMixDJOn()) return NO;
    // The DJ's own skip to its next pick as the song ends, AutoMix's transition out of it, or a pick that played to its
    // end: none is the listener's skip. AutoMix also blends out on a skip of the listener's, so its transition counts
    // as the pick played out only near the song's end.
    double left = last.duration > 0 ? last.duration - positionOf(last) : INFINITY;
    BOOL djSkipped = CFAbsoluteTimeGetCurrent() - sg_djSkippedAt < 5, blending = SGAutoMixEngineOn() && SGAutoMixEngineMixProgress() >= 0;
    // AutoMix may leave a song with a long outro well before its end: one heard for most of its length was played
    // through all the same.
    NSTimeInterval heardAll = sg_playingHeard + (sg_playingSince ? CFAbsoluteTimeGetCurrent() - sg_playingSince : 0);
    BOOL mostlyHeard = last.duration > 0 && heardAll >= last.duration * 0.6;
    if (djSkipped || blending || left < kPlayedOut) {
        if (djSkipped || left < (blending ? 60 : kPlayedOut) || (blending && mostlyHeard)) {
            SGMixDJTasteNote(SGMixDJTastePlayedOut, was, artists, names);
            SGMixDJNote([NSString stringWithFormat:@"played out: the DJ's pick %@; it counts a little for it and its artist in the taste memory", was]);
        }
        return NO;
    }
    NSTimeInterval heard = sg_playingHeard + (sg_playingSince ? CFAbsoluteTimeGetCurrent() - sg_playingSince : 0);
    if (heard >= kSkipSeconds || ![SGURIString(state.contextURI) ?: @"" isEqualToString:sg_playingContext ?: @""]) return NO;
    // A pick the listener steered against after it was queued (its artist said not to play, or the other way than the
    // energy asked): its skip is the nudge's, neither against it in the taste memory nor one of three in a row.
    if (against || SGMixDJTasteBanned(artists)) {
        SGMixDJNote([NSString stringWithFormat:@"skipped: the DJ's pick %@ after %.0f s, one the listener had steered against; not counted against it, "
                     @"nor toward three skips in a row", was, heard]);
        return NO;
    }
    SGMixDJTasteNote(SGMixDJTasteSkipped, was, artists, names);
    if (!sg_skipTimes) sg_skipTimes = [NSMutableArray array];
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    [sg_skipTimes addObject:@(now)];
    while (sg_skipTimes.count && now - sg_skipTimes.firstObject.doubleValue > kSkipBurst) [sg_skipTimes removeObjectAtIndex:0];
    SGMixDJNote([NSString stringWithFormat:@"skipped: the DJ's pick %@ after %.0f s; it and its artist count against them in the taste memory, "
                 @"fading over weeks (%lu skipped in the last %.0f min)", was, heard, (unsigned long)sg_skipTimes.count, kSkipBurst / 60]);
    if (sg_skipTimes.count >= 3) {
        [sg_skipTimes removeAllObjects];
        sg_set = nil;
        SGMixDJNote(@"skipped: three in a row; the set is dropped and the next one planned afresh");
        return YES;
    }
    return NO;
}

typedef NS_ENUM(NSInteger, SGMixDJOwnSkip) {
    SGMixDJOwnNone,      // not a song of the DJ's it means to skip
    SGMixDJOwnSkipped,   // skipped
    SGMixDJOwnLetPlay,   // one it would skip, let play: said nothing of, counted for nothing
};

static void pickAfterSettle(NSString *uri);

// A song of the DJ's own it should not play is skipped by the DJ as it starts, as its own skip (never the listener's, in
// the taste memory or toward three in a row): a copy a nudge replaced with a new pick (superseded), or its pick by an
// artist said not to play since it was queued. Only the very copy the DJ put in Spotify's queue (the only copy of the
// song left, or the one Spotify's entry says is the DJ's), only as it comes from the queue, and only
// where the DJ's own skips are allowed (djSkipBlocked), never with AutoMix on (the song is blended in, not cut): a song
// the listener tapped, queued or moved ahead of the DJ's pick is never skipped. A replaced copy is skipped only as it
// comes where the DJ left it, Spotify's next as the song before ended, with the DJ's pick for that song not passed over
// nor taken out by the listener; in any doubt it plays. Not allowed, the song simply plays, and the DJ says nothing of it.
static SGMixDJOwnSkip skipOwn(SPTPlayerState *state, NSString *uri) {
    NSDictionary *entry = supersededEntry(uri);
    BOOL pick = [sg_queued[@"uri"] isEqualToString:uri];
    NSArray *ids = pick && [sg_queued[@"artistIDs"] isKindOfClass:NSArray.class] ? sg_queued[@"artistIDs"] : nil;
    BOOL banned = ids.count && SGMixDJTasteBanned(ids);
    if (!entry && !banned) return SGMixDJOwnNone;
    if (entry) dropSuperseded(uri);
    if (!SGMixDJOn()) return SGMixDJOwnNone;
    if (SGMixDJSuggestionsOnly()) return SGMixDJOwnLetPlay;
    // With another copy of the song still to come, the one playing is the DJ's only when Spotify's entry says so.
    NSString *recorded = entry ? entry[@"uid"] : sg_queuedEntry, *playing = entryOf(state.track);
    BOOL another = placeOf(state, uri, NULL) != NSNotFound, same = recorded.length && [recorded isEqualToString:playing];
    NSString *why = nil;
    if (!queuedByHand(state.track)) why = @"it was not played from Spotify's queue, where the DJ put it";
    else if (another && !same) why = @"another copy of it is to come, and this one may be the listener's";
    // A replaced copy that was not Spotify's next as the song before ended: the listener tapped it in the queue (which
    // drops the songs above it) or moved it, and their choice stands. Not known, it plays too.
    else if (entry && ![uri isEqualToString:sg_nextBefore ?: @""]) why = @"it was not Spotify's next as the song before ended, so the listener chose it";
    // A replaced copy that came in place of the pick queued for the song before, once that pick was next: only the
    // listener can have put it first (a tap, a drag, a jump), and their order stands. (A pick Spotify never put next is
    // Spotify's order.)
    else if (entry && [sg_queued[@"for"] isEqualToString:sg_for ?: @""] && ![sg_queued[@"uri"] isEqualToString:uri] && sg_wasNext)
        why = @"the listener put it ahead of the DJ's pick";
    // The listener took the DJ's pick for the song before out of the queue: the queue as they left it stands.
    else if (entry && sg_for.length && [sg_takenOutFor isEqualToString:sg_for]) why = @"the listener took the DJ's pick out of the queue";
    else if (SGAutoMixEngineOn()) why = @"AutoMix is on, and the song is blended in, never cut";
    else why = djSkipBlocked(state);
    id player = SGPlayer();
    if (!why && ![player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) why = @"the player takes no skip";
    NSString *what = entry ? @"the copy of a pick a nudge replaced" : @"the DJ's pick, by an artist said not to play since it was queued";
    if (why) {
        SGMixDJNote([NSString stringWithFormat:@"queue: %@ is %@; not skipped (%@): it plays, and the DJ says nothing of it", labelOf(state.track), what, why]);
        return SGMixDJOwnLetPlay;
    }
    SGMixDJNote([NSString stringWithFormat:@"queue: %@ is %@; the DJ skips it itself", labelOf(state.track), what]);
    if (pick) sg_queued = nil;
    SGMixDJTalkOverPick(nil);
    sg_djSkippedAt = CFAbsoluteTimeGetCurrent();
    cancelSettle();
    NSUInteger generation = ++sg_generation;
    sg_pick = nil;
    setStage(SGMixDJStagePicking, @"Skipping a song the DJ queued before you steered…");
    SGPlaybackCause(@"the DJ (skipping a song it queued)");
    [(id<SPTPlayer>)player skipToNextTrackWithOptions:nil];
    // A skip that changed nothing (no song after it): the song plays after all, and the DJ picks for it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != sg_generation || !SGMixDJOn() || ![trackURIOf(SGPlayerState().track) isEqualToString:uri]) return;
        SGMixDJNote([NSString stringWithFormat:@"queue: the skip past %@ changed nothing; it plays, and the DJ picks for it", uri]);
        pickAfterSettle(uri);
    });
    return SGMixDJOwnSkipped;
}

static void followEarlyJump(SPTPlayerState *previous, SPTPlayerState *state, NSString *uri) {
    if (!SGMixDJOn() || !SGMixDJIsTrackURI(uri) || spotifyDJPlaying(state) ||
        ![trackURIOf(previous.track) isEqualToString:sg_for] || previous.duration <= 0) return;
    BOOL reached = [sg_pick[@"uri"] isEqualToString:uri] || [sg_queued[@"uri"] isEqualToString:uri];
    BOOL ownSkip = CFAbsoluteTimeGetCurrent() - sg_djSkippedAt < 5;
    BOOL blending = SGAutoMixEngineOn() && SGAutoMixEngineMixProgress() >= 0;
    if (!SGMixDJNeedsNewSeed(previous.duration - positionOf(previous), reached, ownSkip, blending)) return;

    // Without this, continueSet would offer the same unheard song again on the new track.
    sg_set = nil;
    sg_setAt = NSNotFound;
    sg_setG = sg_lastG = nil;
    sg_handover = nil;
    sg_noteGeneration++;
    NSString *old = sg_queued[@"uri"];
    if (!old.length || ![sg_queued[@"for"] isEqualToString:sg_for] || ![sg_queued[@"automatic"] boolValue]) return;
    if (sg_queuedEntry.length && sg_place == 0 && !sg_movedDown && [sg_nextBefore isEqualToString:old])
        sg_retiredCopy = @{@"uri": old, @"uid": sg_queuedEntry};
    // With no proof of ownership keep the physical queue intact, but never adopt
    // the old song as a fresh recommendation or announce it over the new one.
    [ours() removeObject:old];
    keepOurs();
    sg_queued = nil;
    sg_queuedEntry = nil;
}

static void songStarted(SPTPlayerState *state, SPTPlayerState *previous) {
    sg_cooldownPendingOwner = nil;
    NSString *uri = trackURIOf(state.track);
    remember(uri);
    notePlayed(state, uri);
    BOOL fedUp = noteSkip(state, uri);
    // A pick of the DJ's that plays is forgotten as its own once no other copy of it is left to come.
    forgetIfGone(state, uri);
    // What the last nudge did was about the last song; one still waiting on a brain's answer for it is let go (the nudge
    // itself stays in force for the picks to come).
    sg_steerOutcome = nil;
    sg_countedFor = nil;
    if (sg_steerPending >= 0) {
        sg_steerPending = -1;
        sg_steerPendingWhat = nil;
        sg_steersApplied++;
    }
    if (sg_retiredCopy && ([uri isEqualToString:sg_retiredCopy[@"uri"]] || !SGMixDJIsTrackURI(uri) || spotifyDJPlaying(state)))
        sg_retiredCopy = nil;
    SGMixDJOwnSkip own = skipOwn(state, uri);
    if (own == SGMixDJOwnSkipped) return;
    followEarlyJump(previous, state, uri);
    // One it would have skipped and could not: not the DJ's pick as it plays, so nothing is said of it and nothing counts.
    if (own == SGMixDJOwnLetPlay && [sg_queued[@"uri"] isEqualToString:uri]) sg_queued = nil;
    // A pick of the DJ's played earlier this session, come again: the listener went back to it.
    NSDictionary *again = SGMixDJOn() && own == SGMixDJOwnNone && ![sg_queued[@"uri"] isEqualToString:uri] ? sg_picksPlayed[uri] : nil;
    if (again) {
        [sg_picksPlayed removeObjectForKey:uri];
        SGMixDJTasteNote(SGMixDJTasteReplayed, uri, again[@"artistIDs"], again[@"artists"]);
        SGMixDJNote([NSString stringWithFormat:@"played again: the DJ's pick %@; it and its artist count for them in the taste memory", uri]);
    }
    if ([sg_queued[@"uri"] isEqualToString:uri]) {
        NSDictionary *pick = sg_queued;
        sg_queued = nil;
        sg_playingPick = uri;
        sg_playingEvidence = [pick[@"detailsFor"] isEqual:trackURIOf(previous.track)] ? pick : nil;
        sg_reportedEntry = entryOf(state.track);
        sg_playingEntry = sg_queuedEntry ?: sg_reportedEntry;
        sg_playingContext = SGURIString(state.contextURI);
        sg_playingArtists = [pick[@"artistIDs"] isKindOfClass:NSArray.class] ? pick[@"artistIDs"] : @[];
        sg_playingNames = [pick[@"artists"] isKindOfClass:NSArray.class] ? pick[@"artists"] : @[];
        if (!sg_picksPlayed) sg_picksPlayed = [NSMutableDictionary dictionary];
        if (sg_picksPlayed.count >= 50) [sg_picksPlayed removeAllObjects];
        sg_picksPlayed[uri] = @{@"artistIDs": sg_playingArtists, @"artists": sg_playingNames};
        sg_playingAgainst = [pick[@"against"] boolValue];
        sg_playingHeard = 0;
        sg_playingSince = state.isPaused ? 0 : CFAbsoluteTimeGetCurrent();
        sg_playingLast = state;
        sg_cooldownPendingOwner = sg_cooldownQueuedOwner;
        sg_cooldownQueuedOwner = nil;
        recordEchoStart(state);
        announce(pick);
    } else {
        SGMixDJTalkOverPick(nil);
        // Not one of the DJ's, so nothing else is said over it.
        if (fedUp) SGMixDJSayAside(@"Not feeling it? Let me switch it up.");
    }
    if (!SGMixDJOn()) return;
    pickAfterSettle(uri);
}

// Require one uninterrupted listening interval. Reports and the deadline
// use the same live player checks, including a pause just as the timer fires.
static void updateSettle(SPTPlayerState *state, BOOL timerFired) {
    if (sg_settle == SGMixDJSettleOff) return;
    if (!SGMixDJOn()) { cancelSettle(); return; }
    NSString *track = trackURIOf(state.track);
    BOOL loading = [state respondsToSelector:@selector(isLoading)] && state.isLoading;
    SGMixDJSettle next = SGMixDJSettleNext(sg_settle, track.length > 0, [sg_for isEqualToString:track],
        state.options.repeatingTrack, state.isPlaying, state.isPaused, loading, timerFired);
    if (next == sg_settle) return;
    SGMixDJSettle previous = sg_settle;
    cancelSettle();
    if (next == SGMixDJSettleOff) return;
    if (next == SGMixDJSettlePick) { pickFor(state); return; }
    sg_settle = next;
    if (next == SGMixDJSettleRepeat) {
        sg_retiredCopy = nil;
        setStage(SGMixDJStageIdle, passOver(state));
        return;
    }
    if (next == SGMixDJSettleListening) {
        NSUInteger generation = sg_generation;
        sg_settleTimer = [NSTimer scheduledTimerWithTimeInterval:kSettle repeats:NO block:^(NSTimer *timer) {
            if (timer != sg_settleTimer || generation != sg_generation) return;
            updateSettle(SGPlayerState(), YES);
        }];
    }
    if (previous == SGMixDJSettleRepeat)
        setStage(SGMixDJStagePicking, SGL(@"settings.mixdj.listening_now", @"Listening…"));
}

// What was picked for the last song is gone with it.
static void pickAfterSettle(NSString *uri) {
    cancelSettle();
    NSUInteger generation = ++sg_generation;
    sg_for = uri;
    sg_takenOutFor = nil;
    sg_pick = nil;
    sg_pickIdentity = nil;
    sg_handover = nil;
    sg_settle = SGMixDJSettleWaiting;
    setStage(SGMixDJStagePicking, SGL(@"settings.mixdj.listening_now", @"Listening…"));
    if (generation == sg_generation) updateSettle(SGPlayerState(), NO);
}

void SGEchoCooldownChanged(void) {
    // Only reconsider a pending suggestion. Never withdraw music from Spotify's queue.
    if (SGMixDJOn() && sg_stage == SGMixDJStageReady && !echoMaySuggest(sg_pick[@"uri"]))
        pickAfterSettle(trackURIOf(SGPlayerState().track));
    else changed();
}

// Whether the DJ was on before the last switch, from launch: Settings' row stores the key before it calls SGMixDJSetOn,
// so the key cannot say whether this is a switch on.
static BOOL sg_wasOn;

// The DJ switched off: nothing skips the copies a nudge replaced any more, so they are taken out of Spotify's queue,
// each only as surely the DJ's own (SGDJQueueRemoveCopies, matched as skipOwn matches them). One that is next with the
// song nearly over, or that AutoMix is mixing into, is left, as is any in doubt: it plays, and nothing is skipped. The
// list goes either way.
static void takeOutReplaced(SPTPlayerState *state) {
    if (!superseded().count) return;
    double left = state.duration > 0 ? state.duration - positionOf(state) : 0;
    NSString *gathering = SGAutoMixGatheringInto();
    NSMutableArray<NSDictionary *> *copies = [NSMutableArray array];
    for (NSDictionary *entry in superseded()) {
        NSString *uri = entry[@"uri"];
        NSUInteger place = state ? placeOf(state, uri, NULL) : NSNotFound;
        if (place == NSNotFound) continue;
        if ([gathering isEqualToString:uri] || (place == 0 && left < kReplaceBefore)) {
            SGMixDJNote([NSString stringWithFormat:@"off: the replaced copy %@ is next and may be fading in already; it stays and plays", uri]);
            continue;
        }
        NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithObject:uri forKey:@"uri"];
        if ([entry[@"uid"] isKindOfClass:NSString.class]) copy[@"uid"] = entry[@"uid"];
        [copies addObject:copy];
    }
    NSArray<NSString *> *taken = copies.count ? SGDJQueueRemoveCopies(copies) : @[];
    // Taken out, so no copy of it is the DJ's any more; one of the same song left is the listener's.
    for (NSString *uri in taken) [ours() removeObject:uri];
    if (taken.count) keepOurs();
    SGMixDJNote([NSString stringWithFormat:@"off: %lu of %lu replaced copies taken out of Spotify's queue; any left play", (unsigned long)taken.count,
                 (unsigned long)superseded().count]);
    [superseded() removeAllObjects];
    keepSuperseded();
}

// An old set and any pending steering request belong to the previous vibe.
// Keep the physical queue and long-lived artist bans intact.
static BOOL resetVibe(void) {
    sg_set = nil;
    sg_setAt = NSNotFound;
    sg_setG = sg_lastG = nil;
    sg_mood++;
    BOOL steered = energyNow() || likeNow();
    sg_energy = 0;
    sg_likeSeed = nil;
    if (sg_steerPending >= 0) {
        sg_steerPending = -1;
        sg_steerPendingWhat = nil;
        sg_steersApplied++;
    }
    sg_steerOutcome = nil;
    sg_steerResetAt = steered ? CFAbsoluteTimeGetCurrent() : 0;
    return steered;
}

// Check only on playback changes and activation. A playlist switch can leave the
// song URI unchanged, and a queued pick can temporarily lose the original context.
static BOOL observePlaylist(SPTPlayerState *state) {
    NSString *track = trackURIOf(state.track), *context = SGURIString(state.contextURI);
    SGMixDJPlaybackIdentity queued = {sg_queued[@"uri"], sg_queuedEntry, nil};
    SGMixDJPlaybackIdentity playing = {track, entryOf(state.track), context};
    BOOL echoPick = SGMixDJMatchesPlayingPick(SGMixDJOn(), NO, queued, playing) || SGMixDJPlayingPick();
    SGMixDJPlaylistAction action = SGMixDJPlaylistForTrack(context.UTF8String, SGMixDJIsTrackURI(track), spotifyDJPlaying(state), echoPick);
    if (action == SGMixDJKeepPlaylist) return NO;
    NSString *next = action == SGMixDJUsePlaylist ? context : nil;
    if (next == sg_playingPlaylist || [next isEqualToString:sg_playingPlaylist]) return NO;
    sg_playingPlaylist = [next copy];
    if (!SGMixDJFollowsPlaylist()) return NO;
    resetVibe();
    return YES;
}

void SGMixDJSetOn(BOOL on) {
    cancelSettle();
    sg_retiredCopy = nil;
    BOOL switchedOn = on && !sg_wasOn;
    sg_wasOn = on;
    SGSetEnabled(SGKeyMixDJ, on);
    if (!on) SGEchoJourneyStop();
    if (on) observePlaylist(SGPlayerState());
    SGEchoStagePlayback(SGPlayerState());
    SGMixDJNote(on ? @"on" : @"off");
    sg_generation++;
    sg_pick = nil;
    sg_steerOutcome = nil;
    sg_handover = nil;
    sg_steerPending = -1;
    sg_steerPendingWhat = nil;
    if (!on) {
        SGMixDJHush();
        sg_energy = 0;
        sg_likeSeed = nil;
        // AutoMix with the DJ off chooses as it always has: none of the DJ's handover hints lean it.
        SGAutoMixHintsClear();
        takeOutReplaced(SGPlayerState());
    }
    if (on) SGMixDJPrewarmBrain();
    // What the DJ's own fixed sentences cost, once a session: each is recorded once per voice, then free.
    static BOOL costNoted;
    if (on && SGMixDJElevenHasKey() && !costNoted) {
        costNoted = YES;
        NSUInteger letters = 0;
        NSArray<NSString *> *fixed = SGMixDJFixedSentences();
        for (NSString *sentence in fixed) letters += sentence.length;
        SGMixDJNote([NSString stringWithFormat:@"lines: the DJ's own %lu fixed sentences cost about %lu ElevenLabs credits per voice, "
                     @"once each as they come up", (unsigned long)fixed.count, (unsigned long)letters]);
    }
    // The ElevenLabs voices are listed now, so the first line has its voice rather than the iPhone's.
    if (on && SGMixDJElevenHasKey() && !SGMixDJElevenVoices().count) SGMixDJElevenLoadVoices(^(NSArray<NSDictionary *> *voices, NSString *error) {
        SGMixDJNote(voices.count ? [NSString stringWithFormat:@"ElevenLabs: %lu voices listed ahead of the first line", (unsigned long)voices.count]
                                 : [NSString stringWithFormat:@"ElevenLabs: the voices did not list (%@)", error ?: @"none"]);
    });
    if (switchedOn && !SGAlbumModeActive()) {
        SGMixDJNote([@"taste memory: " stringByAppendingString:SGMixDJTasteSummary()]);
        sg_mood++;
        SGMixDJGreet();
        // The vibes made on this iPhone, for Mix it up from the player's menu before the sheet was ever opened.
        SGMixDJMakeLocalVibes();
    }
    if (on && SGPlayerState() && !SGAlbumModeActive()) pickFor(SGPlayerState());
    else setStage(SGMixDJStageIdle, nil);
}

static void selectVibe(NSString *uri, NSString *name, BOOL automatic) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *previous = SGMixDJVibeURI();
    BOOL pin = SGMixDJPlaylistContext(uri.UTF8String) || SGMixDJIsMadeVibe(uri);
    if (pin) {
        [defaults setObject:uri forKey:SGKeyMixDJVibe];
        [defaults setObject:name.length ? name : @"Your mix" forKey:SGKeyMixDJVibeName];
    } else {
        [defaults removeObjectForKey:SGKeyMixDJVibe];
        [defaults removeObjectForKey:SGKeyMixDJVibeName];
    }
    if (pin || automatic) [defaults removeObjectForKey:SGKeyMixDJFollowSong];
    else [defaults setBool:YES forKey:SGKeyMixDJFollowSong];
    SGPrefsChanged();
    NSString *current = SGMixDJVibeURI();
    if (previous == current || [previous isEqualToString:current]) {
        // Pinning what is already playing changes future behaviour only.
        changed();
        return;
    }
    BOOL steered = resetVibe();
    SGMixDJNote([NSString stringWithFormat:@"vibe: %@", SGMixDJVibeName() ?: @"follow the song"]);
    SGMixDJMoodChanged(SGMixDJVibeURI(), SGMixDJVibeName());
    // What the last nudge did is about the old vibe's picks, whatever the stage. That steering starts over is said once:
    // by the sheet's note while no ban is left in force (SGMixDJSteerJustReset), else here on the card.
    BOOL noteSays = steered && !SGMixDJSteering();
    sg_steerOutcome = steered && !noteSays ? @"New vibe, so steering starts over." : nil;
    if (!SGMixDJOn() || !SGPlayerState()) {
        changed();
        return;
    }
    if (sg_stage == SGMixDJStageQueued) {
        sg_steerOutcome = steered && !noteSays ? @"Your new vibe starts with the pick after it, and steering starts over."
                                               : @"Your new vibe starts with the pick after it.";
        setStage(SGMixDJStageQueued, queuedStatus());
        return;
    }
    pickFor(SGPlayerState());
}

void SGMixDJSetVibe(NSString *uri, NSString *name) {
    selectVibe(uri, name, NO);
}

void SGMixDJFollowPlaylist(void) {
    selectVibe(nil, nil, YES);
}

// The mixes and made vibes Mix it up can switch to: all but the vibe chosen now.
static NSArray<NSDictionary *> *mixItUpChoices(void) {
    NSString *vibe = SGMixDJVibeURI();
    NSMutableArray<NSDictionary *> *others = [NSMutableArray array];
    for (NSDictionary *mix in [SGMixDJKnownMixes() arrayByAddingObjectsFromArray:SGMixDJMadeVibes()]) {
        NSString *uri = mix[@"uri"];
        if ([uri isKindOfClass:NSString.class] && uri.length && ![uri isEqualToString:vibe]) [others addObject:mix];
    }
    return others;
}

BOOL SGMixDJCanMixItUp(void) {
    return mixItUpChoices().count > 0;
}

NSString *SGMixDJMixItUp(void) {
    NSArray<NSDictionary *> *others = mixItUpChoices();
    if (!others.count) return nil;
    NSDictionary *mix = others[arc4random_uniform((uint32_t)others.count)];
    SGMixDJSetVibe(mix[@"uri"], mix[@"name"]);
    if (!SGMixDJOn()) SGMixDJSetOn(YES);
    return mix[@"uri"];
}

@interface SGMixDJWatcher : NSObject <SGPlayerStateObserver>
@property (nonatomic, copy) NSString *track, *context;
@property (nonatomic, strong) SPTPlayerState *lastSong;
@end

// Spotify's next song as the song playing reports it, for skipOwn as the following one starts. A report with no songs
// to come (Spotify loading them again) says nothing.
static void noteNextBefore(SPTPlayerState *state) {
    NSString *next = trackURIOf(nextOf(state));
    if (next.length) sg_nextBefore = next;
}

// Re-rank only uncommitted recommendations. A song in the physical queue
// stays there, including a listener's manually accepted suggestion.
static void refreshEchoRanking(void) {
    sg_set = nil;
    sg_setAt = NSNotFound;
    sg_setG = sg_lastG = nil;
    NSString *track = trackURIOf(SGPlayerState().track);
    if (SGMixDJOn() && sg_stage != SGMixDJStageQueued && SGMixDJIsTrackURI(track))
        pickAfterSettle(track);
    else changed();
}

void SGEchoJourneyDidChange(void) { refreshEchoRanking(); }
void SGEchoDiscoveryChanged(void) { refreshEchoRanking(); }
void SGEchoRotationChanged(void) { refreshEchoRanking(); }

void SGEchoMoodChanged(void) {
    // Leave explicitly reviewed picks and the player's live queue alone.
    // Re-score the current shortlist locally. Moving a slider must not make
    // another cloud request, cancel a pending queue command or use credits.
    if (!SGMixDJOn() || (sg_set && sg_set == sg_reviewedSet)) return;
    if (sg_stage == SGMixDJStageQueued) {
        sg_set = nil;
        sg_setAt = NSNotFound;
        sg_setG = nil;
        changed();
        return;
    }
    if (sg_stage != SGMixDJStageReady || !sg_pickIdentity) return;
    SGEchoPreview *available = SGEchoPreviewSnapshot();
    SGMixDJGathered *g = previewRanking();
    if (!available || !g || g.previewOwner != SGAccountScope.current) return;
    NSSet *eligible = [NSSet setWithArray:available.pool];
    NSInteger discovery = SGEchoDiscoveryLevel();
    NSDictionary *sound = soundOf(sg_for);
    for (NSString *uri in g.ranked) {
        SGMixDJScore s = [g scoreOf:uri];
        double bias = SGEchoDiscoveryBias(discovery, sg_heardSongs.count > 0, [sg_heardSongs containsObject:uri], s.yourArtist, s.songMemory);
        s.taste += bias - s.discoveryBias;
        s.score += bias - s.discoveryBias;
        s.discoveryBias = bias;
        steerScore(g, uri, &s, sound);
        [g setScore:s of:uri];
    }
    [g rank];
    for (NSString *uri in g.ranked) {
        if (![eligible containsObject:uri] || !SGEchoPreviewFitsRotation(@[uri], g.info)) continue;
        sg_set = nil;
        sg_setAt = NSNotFound;
        sg_setG = nil;
        sg_lastG = g;
        finishLocal(sg_generation, g, uri, @"live mood steering", nil);
        if ([sg_pick[@"uri"] isEqual:uri]) sg_moodRankingIdentity = sg_pickIdentity;
        return;
    }
}

// A temporary pause is not the DJ switch. Cancel pending work and speech,
// preserve the user's settings and only withdraw a verified automatic copy.
void SGMixDJAlbumModeChanged(void) {
    static BOOL paused;
    BOOL active = SGAlbumModeActive();
    if (active == paused) return;
    paused = active;
    SPTPlayerState *state = SGPlayerState();
    SGEchoJourneyObserve(state);
    if (!active) {
        if (SGMixDJOn() && SGMixDJIsTrackURI(trackURIOf(state.track))) pickAfterSettle(trackURIOf(state.track));
        return;
    }
    if (!SGHidden(SGKeyMixDJ)) return;
    sg_generation++;
    sg_noteGeneration++;
    cancelSettle();
    SGMixDJHush();
    sg_pick = nil;
    sg_pickIdentity = nil;
    sg_handover = nil;
    sg_retiredCopy = nil;
    sg_set = nil;
    sg_setAt = NSNotFound;
    sg_setG = sg_lastG = nil;
    if (sg_queuedEntry.length && [sg_queued[@"automatic"] boolValue] && !sg_movedDown &&
        [sg_queued[@"uri"] isEqual:trackURIOf(nextOf(state))] && [sg_queuedEntry isEqual:entryOf(nextOf(state))] &&
        !SGPlayerPlaybackIsRemote()) {
        sg_retiredCopy = @{@"uri":sg_queued[@"uri"], @"uid":sg_queuedEntry};
        retireOldPick(state);
    }
    sg_queued = nil;
    sg_queuedEntry = nil;
    setStage(SGMixDJStageIdle, nil);
}

@implementation SGMixDJWatcher
// Every report: Spotify changes its songs to come (the pick going in, a mix refreshed, another context) without a
// change of track.
- (void)playerStateDidReport:(SPTPlayerState *)state {
    SGMixDJAlbumModeChanged();
    SGEchoJourneyObserve(state);
    if (SGAlbumModeActive()) return;
    NSString *track = trackURIOf(state.track);
    if (sg_playingPick && [track isEqualToString:sg_playingPick]) {
        sg_playingLast = state;
        sg_reportedEntry = entryOf(state.track) ?: sg_reportedEntry;
        if (!sg_playingEntry) sg_playingEntry = sg_reportedEntry;
        recordEchoStart(state);
    }
    // songStarted posts through setStage. A missing track or changed UID/metadata on the same URI bypasses it.
    if (sg_playingPick && (!track || [track isEqualToString:self.track]) && sg_reportedPlayingPick != SGMixDJPlayingPick())
        changed();
    // Only while the song the watcher knows plays: a report of the next one ahead of its change is not "before".
    if ([track isEqualToString:self.track]) {
        self.lastSong = state;
        // Respect a queue edit during the settling period, even if the pick later returns to first place.
        if (sg_retiredCopy && nextOf(state) && ![entryOf(nextOf(state)) isEqualToString:sg_retiredCopy[@"uid"]])
            sg_retiredCopy = nil;
        noteNextBefore(state);
    }
    updateSettle(state, NO);
    pruneSuperseded(state);
    if (sg_stage == SGMixDJStageQueued) lookAtPick(state);
    // Repeat, speed and seeks can change without a track or play/pause event.
    if (sg_stage == SGMixDJStageReady || (sg_stage == SGMixDJStageQueued && sg_place > 0 && sg_timer)) keepTimer();
    if (SGMixDJPickIsNext(sg_queued[@"uri"])) SGMixDJTalkBeforePick(sg_queued);
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (state.isPaused) SGMixDJHush();
    SGEchoStagePlayback(state);
    notePlaying(state);
    // Stop or restart the queue check on pause and resume.
    keepTimer();
    NSString *context = SGURIString(state.contextURI);
    if (context && ![context isEqualToString:self.context]) {
        self.context = context;
        notePlayedMix(context);
    }
    NSString *track = trackURIOf(state.track);
    if (!track) return;
    BOOL playlistChanged = observePlaylist(state);
    if ([track isEqualToString:self.track]) {
        noteNextBefore(state);
        // Give the new context the same settling window as a track change.
        // Preserve anything already in the listener's queue.
        if (playlistChanged && SGMixDJOn() && sg_stage != SGMixDJStageQueued) pickAfterSettle(track);
        else if (playlistChanged) changed();
        return;
    }
    SPTPlayerState *previous = self.lastSong;
    self.track = track;
    self.lastSong = state;
    songStarted(state, previous);
    if (playlistChanged && !SGMixDJOn()) changed();
    // What was next before this song is used up: from now on it is this one's next.
    sg_nextBefore = nil;
    noteNextBefore(state);
}
@end

%ctor {
    static SGMixDJWatcher *watcher;
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_wasOn = SGMixDJOn();
        SGEchoStageStart();
        observePlaylist(SGPlayerState());
        watcher = [SGMixDJWatcher new];
        SGAddPlayerStateObserver(watcher);
    });
}
