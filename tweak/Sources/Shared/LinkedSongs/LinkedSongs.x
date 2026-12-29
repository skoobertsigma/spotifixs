#import "LinkedSongs.h"
#import "LinkedOrder.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AutoMix/SGAutoMixPairs.h"
#import "Shared/ListeningTools/ListeningTools.h"
#import "Shared/Player/PlayerState.h"

typedef NSDictionary<NSString *, NSString *> SGLinkSong;
typedef NSArray<SGLinkSong *> SGLinkGroup;

static BOOL songURI(NSString *uri) {
    return [uri isKindOfClass:NSString.class] &&
        ([uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"]);
}

// A song belongs to only one group so there can be no conflicting ordering requests.
// Validate again after settings import, before using a stored URI as a dictionary key.
static NSArray<SGLinkGroup *> *groupsFor(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return @[];
    id saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyLinkedSongs][account.key];
    if (![saved isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *groups = [NSMutableArray array];
    NSMutableSet *used = [NSMutableSet set];
    for (SGLinkGroup *group in saved) {
        if (![group isKindOfClass:NSArray.class] || group.count < 2) continue;
        NSMutableSet *members = [NSMutableSet set];
        for (SGLinkSong *song in group) {
            if (![song isKindOfClass:NSDictionary.class] || !songURI(song[@"uri"]) ||
                ![song[@"title"] isKindOfClass:NSString.class] || ![song[@"artist"] isKindOfClass:NSString.class] ||
                [used containsObject:song[@"uri"]]) break;
            [members addObject:song[@"uri"]];
        }
        if (members.count == group.count) {
            [used unionSet:members];
            [groups addObject:group];
        }
    }
    return groups;
}

static NSDictionary<NSString *, NSIndexPath *> *membership(NSArray<SGLinkGroup *> *groups) {
    NSMutableDictionary *members = [NSMutableDictionary dictionary];
    NSUInteger section = 0;
    for (SGLinkGroup *group in groups) {
        ++section;
        NSUInteger rank = 0;
        for (SGLinkSong *song in group)
            members[song[@"uri"]] = [NSIndexPath indexPathForRow:rank++ inSection:section];
    }
    return members;
}

static void arrange(NSArray<NSString *> *uris, NSMutableArray *out, NSRange span,
                    NSDictionary<NSString *, NSIndexPath *> *members, NSString *current) {
    if (span.length < 2) return;
    NSMutableData *storage = [NSMutableData dataWithLength:span.length * sizeof(SGLinkedRow)];
    SGLinkedRow *rows = storage.mutableBytes;
    BOOL found = NO;
    for (NSUInteger i = 0; i < span.length; ++i) {
        NSIndexPath *position = members[uris[i + span.location]];
        if (!position) continue;
        rows[i].group = position.section;
        rows[i].rank = position.row;
        found = YES;
    }
    if (!found) return;
    NSIndexPath *playing = !span.location && current ? members[current] : nil;
    SGLinkOrder(rows, span.length, playing.section, playing.row);
    for (NSUInteger i = 0; i < span.length; ++i)
        out[i + span.location] = uris[rows[i].source + span.location];
}

NSArray<NSString *> *SGLinkedSongsOrder(NSArray<NSString *> *uris) {
    NSArray *groups = groupsFor(SGAccountScope.current);
    if (!groups.count || uris.count < 2) return uris;
    NSDictionary *members = membership(groups);
    NSMutableArray *out = uris.mutableCopy;
    NSString *current = SGURIString(SGPlayerState().track.URI);
    NSUInteger start = 0;
    for (NSUInteger i = 0; i <= uris.count; ++i) {
        if (i < uris.count && songURI(uris[i])) continue;
        arrange(uris, out, NSMakeRange(start, i - start), members, current);
        start = i + 1;
    }
    return out.copy;
}

static BOOL inContext(SPTPlayerTrack *track) {
    NSString *provider = [track respondsToSelector:@selector(provider)] ? track.provider : nil;
    if ([provider isEqual:@"queue"] || [provider isEqual:@"autoplay"]) return NO;
    NSDictionary *meta = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    return ![meta isKindOfClass:NSDictionary.class] ||
        (![[meta[@"is_queued"] description] isEqual:@"true"] && ![[meta[@"autoplay.is_autoplay"] description] isEqual:@"true"]);
}

@interface SGLinkedPlayback : NSObject <SGPlayerStateObserver>
- (void)schedule;
@end
static SGLinkedPlayback *playback;

@implementation SGLinkedPlayback {
    NSUInteger _generation, _lastCount;
    BOOL _applying, _pending;
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self schedule]; }
- (void)playerUpNextDidChange:(SPTPlayerState *)state { [self schedule]; }
- (void)playerStateDidReport:(SPTPlayerState *)state {
    // A later page of the queue can arrive without changing the first song.
    NSUInteger count = SGPlayerFuture(state).count;
    if (_lastCount == count) return;
    _lastCount = count;
    if (count >= 2) [self schedule];
}
- (void)environmentChanged:(NSNotification *)note { [self schedule]; }

// Shuffle and its queue may arrive in separate publications. Read a settled queue,
// and never submit a second move while the first queue revision is outstanding.
- (void)schedule {
    NSUInteger generation = ++_generation;
    if (_applying) { _pending = YES; return; }
    SGAccountScope *account = SGAccountScope.current;
    if (!account || !SGPlayerState().options.shufflingContext || SGPlayerPlaybackIsRemote() ||
        ![NSUserDefaults.standardUserDefaults objectForKey:SGKeyLinkedSongs]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation != self->_generation || account != SGAccountScope.current || SGPlayerPlaybackIsRemote()) return;
        SPTPlayerState *state = SGPlayerState();
        if (!state.options.shufflingContext || state.isLoading) return;
        NSArray *future = SGPlayerFuture(state);
        NSArray *groups = groupsFor(account);
        if (future.count < 2 || !groups.count) return;
        NSDictionary *members = membership(groups);
        NSMutableArray *before = [NSMutableArray array], *after = [NSMutableArray array];
        NSString *current = inContext(state.track) ? SGURIString(state.track.URI) : nil;
        NSUInteger start = 0;
        NSString *previousProvider = nil;
        for (SPTPlayerTrack *track in future) {
            NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString(track.URI) : nil;
            NSString *provider = [track respondsToSelector:@selector(provider)] ? track.provider ?: @"" : @"";
            if (previousProvider && ![previousProvider isEqual:provider]) {
                arrange(before, after, NSMakeRange(start, before.count - start), members, current);
                start = before.count;
            }
            previousProvider = provider;
            [before addObject:uri ?: @""];
            [after addObject:uri ?: @""];
            // Never jump a song queued by hand, an ad or a context delimiter.
            if (songURI(uri) && inContext(track)) continue;
            arrange(before, after, NSMakeRange(start, before.count - start - 1), members, current);
            start = before.count;
        }
        arrange(before, after, NSMakeRange(start, before.count - start), members, current);
        if ([before isEqual:after] || account != SGAccountScope.current) return;
        self->_applying = YES;
        SGListeningApplyOrder(before, after, ^(BOOL success) {
            self->_applying = NO;
            if (self->_pending) {
                self->_pending = NO;
                [self schedule];
            }
        });
    });
}
@end

%ctor {
    playback = [SGLinkedPlayback new];
    SGAddPlayerStateObserver(playback);
    for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:playback selector:@selector(environmentChanged:) name:name object:nil];
}

#include "LinkedSongsPage.inc"
