#import "TrueShuffle.h"
#import "TrueShuffleRules.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"

@interface SGShuffleHistory : NSObject
@property (nonatomic) NSUInteger plays;
@property (nonatomic) int64_t last;
@end
@implementation SGShuffleHistory
@end

static NSString *shuffleText(id value) {
    return [value isKindOfClass:NSString.class] ? value : @"";
}

// Basic Spotify history lacks URIs. Match only those records by the same
// case-insensitive title/artist key as the charts, keeping exact editions apart.
static NSString *shuffleKey(NSDictionary *track) {
    NSString *title = shuffleText(track[@"title"]), *artist = shuffleText(track[@"artist"]);
    if (!title.length || !artist.length) return nil;
    return [NSString stringWithFormat:@"%@\x1f%@", title.lowercaseString, artist.lowercaseString];
}

static BOOL appendSection(NSArray<NSDictionary *> *tracks, NSRange section,
                          NSDictionary<NSString *, SGShuffleHistory *> *byURI,
                          NSDictionary<NSString *, SGShuffleHistory *> *byName,
                          NSMutableArray<NSString *> *result) {
    NSUInteger count = section.length;
    if (count == 1) { [result addObject:tracks[section.location][@"uri"]]; return YES; }
    SGShuffleCandidate *songs = calloc(count, sizeof(*songs));
    size_t *order = calloc(count, sizeof(*order));
    if (!songs || !order) { free(songs); free(order); return NO; }
    int64_t now = (int64_t)NSDate.date.timeIntervalSince1970;
    NSMutableDictionary<NSString *, NSNumber *> *artists = [NSMutableDictionary dictionary];
    NSCountedSet *copies = [NSCountedSet set];
    for (NSUInteger i = 0; i < count; ++i) {
        NSDictionary *track = tracks[section.location + i];
        NSString *uri = track[@"uri"], *key = shuffleKey(track);
        NSString *artist = [shuffleText(track[@"artist"]) stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (!artist.length) artist = uri; // unrelated unknown artists may play back to back
        if (!artists[artist]) artists[artist] = @(artists.count);
        SGShuffleHistory *exact = byURI[uri], *basic = key ? byName[key] : nil;
        songs[i] = SGShuffleMake(i, artists[artist].unsignedIntegerValue, [copies countForObject:uri], exact.plays + basic.plays,
                                 MAX(exact.last, basic.last), now, arc4random());
        [copies addObject:uri];
    }
    BOOL arranged = SGShuffleArrange(songs, count, artists.count, order);
    if (arranged) {
        for (NSUInteger i = 0; i < count; ++i) [result addObject:tracks[section.location + order[i]][@"uri"]];
    }
    free(order);
    free(songs);
    return arranged;
}

static NSArray<NSString *> *shuffleOrder(NSArray<NSDictionary *> *tracks, NSArray<SGPlay *> *snapshot) {
    NSUInteger count = tracks.count;
    if (!count) return @[];
    NSMutableDictionary<NSString *, SGShuffleHistory *> *byURI = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, SGShuffleHistory *> *byName = [NSMutableDictionary dictionary];
    for (NSDictionary *track in tracks) {
        NSString *uri = shuffleText(track[@"uri"]);
        if (!uri.length) return @[];
        byURI[uri] = [SGShuffleHistory new];
        NSString *key = shuffleKey(track);
        if (key) byName[key] = [SGShuffleHistory new];
    }
    if (count == 1) return @[tracks[0][@"uri"]];
    // Imported rows are not necessarily chronological. Retain aggregates for
    // queued songs only and release decoded pages as we pass through them.
    for (NSUInteger start = 0; start < snapshot.count; start += 512) @autoreleasepool {
        NSUInteger stop = MIN(snapshot.count, start + 512);
        for (NSUInteger i = start; i < stop; ++i) {
            SGPlay *play = snapshot[i];
            SGShuffleHistory *history = play.uri.length ? byURI[play.uri] : byName[SGTrackKey(play)];
            if (!history) continue;
            history.plays++;
            history.last = MAX(history.last, play.end);
        }
    }
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger start = 0; start < count;) {
        id section = tracks[start][@"section"];
        NSUInteger end = start + 1;
        while (end < count) {
            id next = tracks[end][@"section"];
            if (section != next && ![section isEqual:next]) break;
            ++end;
        }
        if (!appendSection(tracks, NSMakeRange(start, end - start), byURI, byName, result)) return @[];
        start = end;
    }
    return [result copy];
}

NSArray<NSString *> *SGTrueShuffleOrder(NSArray<NSDictionary *> *tracks) {
    SGPlayLog *log = SGListeningLog();
    NSUInteger count = log.plays.count;
    return shuffleOrder(tracks, [log playsFromIndex:count > 1024 ? count - 1024 : 0]);
}

void SGTrueShuffleOrderAsync(NSArray<NSDictionary *> *tracks, void (^completion)(NSArray<NSString *> *order)) {
    SGPlayLog *log = SGListeningLog();
    NSArray *items = [tracks copy];
    dispatch_block_t ready = ^{
        NSArray *snapshot = log.plays;
        NSUInteger generation = log.playsGeneration;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray *order = shuffleOrder(items, snapshot);
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(log.playsGeneration == generation ? order : @[]);
            });
        });
    };
    if (log) [log loadWithCompletion:ready];
    else ready();
}
