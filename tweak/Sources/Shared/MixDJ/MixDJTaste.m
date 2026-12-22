// MixDJTaste.h says what the taste memory is. Each entry keeps its score as of its time (`s` at `t`), so reading it
// now is s × ½^(age / half-life), and a new signal first brings the score up to now and then adds to it.
#import "Core/SGCore.h"
#import "MixDJ.h"
#import "MixDJTaste.h"
#import "MixDJTasteBackup.h"

static const NSTimeInterval kHalfLife = 14 * 86400, kBanFor = 30 * 86400;
// What a ban takes from the artist's standing.
static const double kBanCost = 3;
static const NSUInteger kMostArtists = 300, kMostSongs = 300;
// Below this, an entry is as good as forgotten and is let go at the next write.
static const double kFaint = 0.05;
// A skip is a small nudge on its own; one more of the same artist's picks within kSkipWindow makes it a pattern, and
// that one costs the full amount. Each entry keeps its recent skips' times (`k`, kSkipsKept at most).
static const double kSkipOnce = -0.4, kSkipAgain = -1.2, kSongSkip = -1;
static const NSTimeInterval kSkipWindow = 14 * 86400;
static const NSUInteger kSkipsKept = 5;

static NSMutableDictionary<NSString *, NSMutableDictionary *> *sg_artists, *sg_songs;

static void load(void) {
    if (sg_artists) return;
    sg_artists = [NSMutableDictionary dictionary];
    sg_songs = [NSMutableDictionary dictionary];
    NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJTaste];
    NSDictionary *artists = [stored[@"artists"] isKindOfClass:NSDictionary.class] ? stored[@"artists"] : nil;
    NSDictionary *songs = [stored[@"songs"] isKindOfClass:NSDictionary.class] ? stored[@"songs"] : nil;
    [artists enumerateKeysAndObjectsUsingBlock:^(id key, id entry, BOOL *stop) {
        if ([key isKindOfClass:NSString.class] && [entry isKindOfClass:NSDictionary.class] && [entry[@"t"] isKindOfClass:NSNumber.class] &&
            [entry[@"s"] isKindOfClass:NSNumber.class])
            sg_artists[key] = [entry mutableCopy];
    }];
    [songs enumerateKeysAndObjectsUsingBlock:^(id key, id entry, BOOL *stop) {
        if ([key isKindOfClass:NSString.class] && [entry isKindOfClass:NSDictionary.class] && [entry[@"t"] isKindOfClass:NSNumber.class] &&
            [entry[@"s"] isKindOfClass:NSNumber.class])
            sg_songs[key] = [entry mutableCopy];
    }];
    SGMixDJTasteBackupResume();
}

static double scoreNow(NSDictionary *entry, NSTimeInterval now) {
    double s = [entry[@"s"] doubleValue], age = MAX(0, now - [entry[@"t"] doubleValue]);
    return s * pow(0.5, age / kHalfLife);
}

static BOOL bannedNow(NSDictionary *entry, NSTimeInterval now) {
    NSNumber *ban = entry[@"ban"];
    return [ban isKindOfClass:NSNumber.class] && now - ban.doubleValue < kBanFor;
}

// The faint let go; over the cap, the faintest (a ban in force is never let go).
static void trim(NSMutableDictionary<NSString *, NSMutableDictionary *> *entries, NSUInteger most, NSTimeInterval now) {
    for (NSString *key in entries.allKeys) {
        NSDictionary *entry = entries[key];
        if (fabs(scoreNow(entry, now)) < kFaint && !bannedNow(entry, now)) [entries removeObjectForKey:key];
    }
    if (entries.count <= most) return;
    NSArray<NSString *> *faintest = [entries.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        double x = bannedNow(entries[a], now) ? INFINITY : fabs(scoreNow(entries[a], now));
        double y = bannedNow(entries[b], now) ? INFINITY : fabs(scoreNow(entries[b], now));
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    for (NSUInteger i = 0; i < faintest.count - most; i++) [entries removeObjectForKey:faintest[i]];
}

static void store(void) {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    trim(sg_artists, kMostArtists, now);
    trim(sg_songs, kMostSongs, now);
    NSDictionary *all = @{@"artists": [sg_artists copy], @"songs": [sg_songs copy]};
    SGPrefsWriteUnmemoized(^{ [NSUserDefaults.standardUserDefaults setObject:all forKey:SGKeyMixDJTaste]; });
    SGMixDJTasteBackupChanged();
}

// Brings `key`'s score up to now and adds `by` to it, capped either way so one artist never runs away.
static void add(NSMutableDictionary<NSString *, NSMutableDictionary *> *entries, NSString *key, double by, NSString *name, NSTimeInterval now) {
    if (!key.length) return;
    NSMutableDictionary *entry = entries[key] ?: [NSMutableDictionary dictionary];
    double s = entries[key] ? scoreNow(entry, now) : 0;
    entry[@"s"] = @(MAX(-6.0, MIN(4.0, s + by)));
    entry[@"t"] = @(now);
    if (name.length) entry[@"n"] = name;
    entries[key] = entry;
}

// The artist's skips within kSkipWindow before now, and (when `now` is not 0) this one noted.
static NSUInteger skipsOf(NSString *key, NSTimeInterval now, BOOL note) {
    NSMutableDictionary *entry = sg_artists[key];
    NSMutableArray<NSNumber *> *times = [NSMutableArray array];
    for (id at in [entry[@"k"] isKindOfClass:NSArray.class] ? entry[@"k"] : @[])
        if ([at isKindOfClass:NSNumber.class] && now - [at doubleValue] < kSkipWindow) [times addObject:at];
    NSUInteger before = times.count;
    if (note && entry) {
        [times addObject:@(now)];
        while (times.count > kSkipsKept) [times removeObjectAtIndex:0];
        entry[@"k"] = times;
    }
    return before;
}

void SGMixDJTasteNote(SGMixDJTasteSignal signal, NSString *trackURI, NSArray<NSString *> *artistIDs, NSArray<NSString *> *artistNames) {
    load();
    double artist = 0, song = 0;
    switch (signal) {
        case SGMixDJTasteSkipped: artist = kSkipOnce; song = kSongSkip; break;
        case SGMixDJTastePlayedOut: artist = 0.3; song = 0.5; break;
        case SGMixDJTasteReplayed: artist = 1; song = 1.5; break;
        case SGMixDJTasteMoreLike: artist = 1.2; song = 1; break;
    }
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (NSUInteger i = 0; i < artistIDs.count; i++) {
        if (![artistIDs[i] isKindOfClass:NSString.class]) continue;
        NSString *name = i < artistNames.count && [artistNames[i] isKindOfClass:NSString.class] ? artistNames[i] : nil;
        // A skip is a pattern once the artist's picks were skipped before, lately: then it costs the full amount.
        double by = artist;
        if (signal == SGMixDJTasteSkipped && skipsOf(artistIDs[i], now, NO) > 0) by = kSkipAgain;
        // A song's first artist is its own; a featured one takes half.
        add(sg_artists, artistIDs[i], i == 0 ? by : by / 2, name, now);
        if (signal == SGMixDJTasteSkipped) skipsOf(artistIDs[i], now, YES);
    }
    if ([trackURI isKindOfClass:NSString.class]) add(sg_songs, trackURI, song, nil, now);
    store();
}

double SGMixDJTasteOfArtists(NSArray<NSString *> *artistIDs) {
    load();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    double sum = 0;
    for (NSString *artist in artistIDs) {
        NSDictionary *entry = [artist isKindOfClass:NSString.class] ? sg_artists[artist] : nil;
        if (entry) sum += scoreNow(entry, now);
    }
    return sum;
}

double SGMixDJTasteOfSong(NSString *trackURI) {
    load();
    NSDictionary *entry = [trackURI isKindOfClass:NSString.class] ? sg_songs[trackURI] : nil;
    return entry ? scoreNow(entry, NSDate.date.timeIntervalSince1970) : 0;
}

void SGMixDJTasteBan(NSArray<NSString *> *artistIDs, NSArray<NSString *> *artistNames) {
    load();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (NSUInteger i = 0; i < artistIDs.count; i++) {
        if (![artistIDs[i] isKindOfClass:NSString.class]) continue;
        // Only the song's own artist: one featured on it is not who the listener meant.
        if (i > 0) break;
        // Banned already: nothing more is taken.
        if (bannedNow(sg_artists[artistIDs[i]], now)) break;
        NSString *name = i < artistNames.count && [artistNames[i] isKindOfClass:NSString.class] ? artistNames[i] : nil;
        double before = sg_artists[artistIDs[i]] ? scoreNow(sg_artists[artistIDs[i]], now) : 0;
        add(sg_artists, artistIDs[i], -kBanCost, name, now);
        // What the ban really took (the score is capped), so taking it back gives back no more than that.
        sg_artists[artistIDs[i]][@"bc"] = @(before - [sg_artists[artistIDs[i]][@"s"] doubleValue]);
        sg_artists[artistIDs[i]][@"ban"] = @(now);
    }
    store();
}

BOOL SGMixDJTasteBanned(NSArray<NSString *> *artistIDs) {
    load();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    for (NSString *artist in artistIDs) {
        if ([artist isKindOfClass:NSString.class] && bannedNow(sg_artists[artist], now)) return YES;
    }
    return NO;
}

NSArray<NSDictionary *> *SGMixDJTasteBans(void) {
    load();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSMutableArray<NSDictionary *> *bans = [NSMutableArray array];
    [sg_artists enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSMutableDictionary *entry, BOOL *stop) {
        if (!bannedNow(entry, now)) return;
        NSTimeInterval left = kBanFor - (now - [entry[@"ban"] doubleValue]);
        NSString *name = [entry[@"n"] isKindOfClass:NSString.class] && [entry[@"n"] length] ? entry[@"n"] : @"An artist";
        [bans addObject:@{@"id": key, @"name": name, @"days": @(MAX(1, (NSInteger)ceil(left / 86400))), @"at": entry[@"ban"]}];
    }];
    [bans sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"at"] compare:a[@"at"]]; }];
    return bans;
}

void SGMixDJTasteUnban(NSString *artistID) {
    load();
    NSMutableDictionary *entry = [artistID isKindOfClass:NSString.class] ? sg_artists[artistID] : nil;
    NSNumber *ban = entry[@"ban"];
    if (![ban isKindOfClass:NSNumber.class]) return;
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSNumber *took = entry[@"bc"];
    double cost = [took isKindOfClass:NSNumber.class] ? MAX(0, took.doubleValue) : kBanCost;
    [entry removeObjectForKey:@"ban"];
    [entry removeObjectForKey:@"bc"];
    add(sg_artists, artistID, cost * pow(0.5, MAX(0, now - ban.doubleValue) / kHalfLife), nil, now);
    store();
}

// The named artists over `floor` (or under it, for a negative floor), strongest first, five at most.
static NSArray<NSString *> *strongest(double floor, BOOL banned) {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    [sg_artists enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSMutableDictionary *entry, BOOL *stop) {
        if (![entry[@"n"] isKindOfClass:NSString.class] || ![entry[@"n"] length]) return;
        if (banned != bannedNow(entry, now)) return;
        double s = scoreNow(entry, now);
        // Against: only a pattern of skips (two lately), never one.
        if (!banned && floor < 0 && skipsOf(key, now, NO) < 2) return;
        if (banned || (floor < 0 ? s <= floor : s >= floor)) [keys addObject:key];
    }];
    [keys sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        double x = fabs(scoreNow(sg_artists[a], now)), y = fabs(scoreNow(sg_artists[b], now));
        return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *key in keys) {
        if (names.count >= 5) break;
        [names addObject:sg_artists[key][@"n"]];
    }
    return names;
}

NSString *SGMixDJTasteHint(void) {
    load();
    NSMutableString *hint = [NSMutableString string];
    NSArray<NSString *> *skip = strongest(-1, NO), *love = strongest(0.8, NO), *never = strongest(0, YES);
    if (love.count) [hint appendFormat:@"They let play or replay the DJ's picks by: %@.\n", [love componentsJoinedByString:@", "]];
    if (skip.count) [hint appendFormat:@"They skip the DJ's picks by: %@. Choose them only if nothing else fits.\n", [skip componentsJoinedByString:@", "]];
    if (never.count) [hint appendFormat:@"They asked not to hear: %@. Never choose them.\n", [never componentsJoinedByString:@", "]];
    return hint;
}

NSString *SGMixDJTasteLearned(void) {
    load();
    NSArray<NSString *> *skip = strongest(-1, NO), *love = strongest(0.8, NO);
    if (!skip.count && !love.count) return @"Nothing stands out yet.";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (love.count) [parts addObject:[NSString stringWithFormat:@"Leans toward %@.", [love componentsJoinedByString:@", "]]];
    if (skip.count) [parts addObject:[NSString stringWithFormat:@"Plays less of %@.", [skip componentsJoinedByString:@", "]]];
    return [parts componentsJoinedByString:@" "];
}

NSUInteger SGMixDJTasteRemembered(void) {
    load();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSUInteger count = sg_songs.count;
    for (NSDictionary *entry in sg_artists.allValues) if (!bannedNow(entry, now)) count++;
    return count;
}

void SGMixDJTasteReset(void) {
    SGMixDJTasteBackupStop();
    load();
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    // Bans stay until their time is up (DJ Settings' Not for now lets one go): each keeps only what the ban took.
    NSMutableDictionary<NSString *, NSMutableDictionary *> *kept = [NSMutableDictionary dictionary];
    [sg_artists enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSMutableDictionary *entry, BOOL *stop) {
        if (!bannedNow(entry, now)) return;
        NSMutableDictionary *ban = [NSMutableDictionary dictionaryWithDictionary:@{@"s": @(-kBanCost), @"t": entry[@"ban"], @"ban": entry[@"ban"], @"bc": @(kBanCost)}];
        if ([entry[@"n"] isKindOfClass:NSString.class]) ban[@"n"] = entry[@"n"];
        kept[key] = ban;
    }];
    sg_artists = kept;
    [sg_songs removeAllObjects];
    store();
}

void SGMixDJTasteRestore(NSDictionary *memory) {
    SGMixDJTasteBackupStop();
    SGPrefsWriteUnmemoized(^{ [NSUserDefaults.standardUserDefaults setObject:memory forKey:SGKeyMixDJTaste]; });
    // Rebuild mutable entries as on a fresh launch. The next pick sees the restored scores and bans immediately.
    sg_artists = nil;
    sg_songs = nil;
    load();
}

NSString *SGMixDJTasteSummary(void) {
    load();
    NSArray<NSString *> *skip = strongest(-1, NO), *love = strongest(0.8, NO), *never = strongest(0, YES);
    return [NSString stringWithFormat:@"%lu artists and %lu songs remembered; for: %@; against: %@; not for now: %@", (unsigned long)sg_artists.count,
            (unsigned long)sg_songs.count, love.count ? [love componentsJoinedByString:@", "] : @"none",
            skip.count ? [skip componentsJoinedByString:@", "] : @"none", never.count ? [never componentsJoinedByString:@", "] : @"none"];
}
