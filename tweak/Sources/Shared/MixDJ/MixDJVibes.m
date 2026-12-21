// MixDJVibes.h says what a made vibe is. What Claude is sent: the names and artists of the listener's most played songs
// of the last 90 days (all time when that is under 25 songs), with how often each was played, the songs the DJ played
// lately, the top artists, the names of the Made For You mixes and the song playing now. Nothing else leaves the phone.
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Headers/SPTPlayer.h"
#import "MixDJ.h"
#import "MixDJSources.h"
#import "MixDJClaude.h"
#import "MixDJVibes.h"

static NSString *const kPrefix = @"spotifix:vibe:";
static const NSUInteger kTopSongs = 60, kLately = 25, kTopArtists = 15, kFewest = 8, kSeedMixes = 3, kSeedMixSongs = 40, kVibeSongs = 100;

BOOL SGMixDJIsMadeVibe(NSString *uri) {
    return [uri isKindOfClass:NSString.class] && [uri hasPrefix:kPrefix] && uri.length > kPrefix.length;
}

static NSString *slugOf(NSString *name, NSUInteger *dropped) {
    NSMutableString *slug = [NSMutableString string];
    NSString *lower = name.lowercaseString;
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar c = [lower characterAtIndex:i];
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
            if (slug.length < 40) [slug appendFormat:@"%C", c];
        } else if (dropped && [NSCharacterSet.alphanumericCharacterSet characterIsMember:c]) (*dropped)++;
    }
    return slug;
}

// A name's URI: its Latin letters and digits, as before. A name mostly in another script (방탄소년단 & Co., 宇多田ヒカル & Co.)
// would keep only a few of them and share a URI with every other such name, so it is spelled in Latin letters first
// and its own hash added, which keeps it apart and the same each time.
static NSString *uriFor(NSString *name) {
    NSUInteger dropped = 0;
    NSString *slug = slugOf(name, &dropped);
    if (slug.length < 3 || dropped > slug.length) {
        NSString *latin = [[name stringByApplyingTransform:NSStringTransformToLatin reverse:NO] ?: name
                           stringByApplyingTransform:NSStringTransformStripDiacritics reverse:NO] ?: name;
        NSString *spelled = slugOf(latin, NULL);
        uint32_t hash = 2166136261u;
        for (NSUInteger i = 0; i < name.length; i++) hash = (hash ^ [name characterAtIndex:i]) * 16777619u;
        NSString *tail = [NSString stringWithFormat:@"%08x", hash];
        slug = [(spelled.length > 32 ? [spelled substringToIndex:32] : spelled) stringByAppendingString:tail];
    }
    return slug.length ? [kPrefix stringByAppendingString:slug] : nil;
}

static NSDictionary *stored(void) {
    id kept = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJMadeVibes];
    return [kept isKindOfClass:NSDictionary.class] ? kept : nil;
}

NSArray<NSDictionary *> *SGMixDJMadeVibes(void) {
    id list = stored()[@"vibes"];
    NSMutableArray<NSDictionary *> *vibes = [NSMutableArray array];
    for (id vibe in [list isKindOfClass:NSArray.class] ? list : @[]) {
        if (![vibe isKindOfClass:NSDictionary.class] || !SGMixDJIsMadeVibe(vibe[@"uri"]) || ![vibe[@"name"] isKindOfClass:NSString.class]) continue;
        if (![vibe[@"seeds"] isKindOfClass:NSArray.class] || ![vibe[@"seeds"] count]) continue;
        [vibes addObject:vibe];
    }
    return vibes;
}

NSDate *SGMixDJMadeVibesAt(void) {
    id at = stored()[@"at"];
    return [at isKindOfClass:NSNumber.class] ? [NSDate dateWithTimeIntervalSince1970:[at doubleValue]] : nil;
}

static NSDictionary *vibeFor(NSString *uri) {
    for (NSDictionary *vibe in SGMixDJMadeVibes()) if ([vibe[@"uri"] isEqualToString:uri]) return vibe;
    return nil;
}

#pragma mark - making them

static BOOL sg_making;

BOOL SGMixDJMakingVibes(void) {
    return sg_making;
}

// One song of the listener's as Claude sees it, with how it came.
@interface SGMixDJHeard : NSObject
@property (nonatomic, copy) NSString *uri, *title, *artist;
@property (nonatomic) NSUInteger plays;
@property (nonatomic) BOOL playing, lately;
@end
@implementation SGMixDJHeard
@end

// The log's songs with track URIs, most played first, and its top artists, over the last 90 days, or all time when
// those are too few to tell much.
static void fromLog(NSMutableArray<SGMixDJHeard *> *songs, NSMutableArray<NSString *> *artists) {
    NSArray<SGPlay *> *plays = SGListeningLog().plays;
    int64_t recent = (int64_t)NSDate.date.timeIntervalSince1970 - 90 * 86400;
    for (int pass = 0; pass < 2; pass++) {
        NSMutableDictionary<NSString *, SGMixDJHeard *> *byURI = [NSMutableDictionary dictionary];
        NSCountedSet<NSString *> *byArtist = [NSCountedSet set];
        for (SGPlay *play in plays) {
            if (pass == 0 && play.end < recent) continue;
            if (play.artist.length) [byArtist addObject:play.artist];
            if (!SGMixDJIsTrackURI(play.uri) || !play.title.length) continue;
            SGMixDJHeard *heard = byURI[play.uri];
            if (!heard) {
                heard = [SGMixDJHeard new];
                heard.uri = play.uri;
                heard.title = play.title;
                heard.artist = play.artist;
                byURI[play.uri] = heard;
            }
            heard.plays++;
        }
        if (pass == 0 && byURI.count < 25) continue;
        NSArray<SGMixDJHeard *> *ranked = [byURI.allValues sortedArrayUsingComparator:^NSComparisonResult(SGMixDJHeard *a, SGMixDJHeard *b) {
            return a.plays > b.plays ? NSOrderedAscending : a.plays < b.plays ? NSOrderedDescending : [a.title compare:b.title];
        }];
        [songs addObjectsFromArray:[ranked subarrayWithRange:NSMakeRange(0, MIN(ranked.count, kTopSongs))]];
        NSArray<NSString *> *names = [byArtist.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            NSUInteger x = [byArtist countForObject:a], y = [byArtist countForObject:b];
            return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : [a compare:b];
        }];
        for (NSString *name in [names subarrayWithRange:NSMakeRange(0, MIN(names.count, kTopArtists))])
            [artists addObject:[NSString stringWithFormat:@"%@ (%lu plays)", name, (unsigned long)[byArtist countForObject:name]]];
        return;
    }
}

static NSString *quoted(NSString *text) {
    return [text stringByReplacingOccurrencesOfString:@"\"" withString:@"'"];
}

void SGMixDJMakeVibes(void (^done)(NSString *error)) {
    if (sg_making) {
        done(@"Echo is already making them.");
        return;
    }
    if (!SGMixDJHasKey()) {
        done(@"Add a DJ API key first.");
        return;
    }
    sg_making = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
    void (^finish)(NSString *) = ^(NSString *error) {
        sg_making = NO;
        if (error) SGMixDJNote([@"vibes not made: " stringByAppendingString:error]);
        done(error);
        [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
    };

    NSMutableArray<SGMixDJHeard *> *songs = [NSMutableArray array];
    NSMutableArray<NSString *> *artists = [NSMutableArray array];
    fromLog(songs, artists);
    NSMutableSet<NSString *> *listed = [NSMutableSet set];
    for (SGMixDJHeard *heard in songs) [listed addObject:heard.uri];
    // The song playing leads, since the first vibe is made around it.
    NSString *now = SGURIString(SGPlayerState().track.URI);
    if (SGMixDJIsTrackURI(now)) {
        SGMixDJHeard *playing;
        for (SGMixDJHeard *heard in songs) if ([heard.uri isEqualToString:now]) playing = heard;
        if (playing) [songs removeObject:playing];
        else {
            playing = [SGMixDJHeard new];
            playing.uri = now;
            [listed addObject:now];
        }
        playing.playing = YES;
        [songs insertObject:playing atIndex:0];
    }
    // The DJ's own history, for a phone whose log is new.
    NSUInteger lately = 0;
    for (id uri in [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyMixDJHistory]) {
        if (lately >= kLately) break;
        if (!SGMixDJIsTrackURI(uri) || [listed containsObject:uri]) continue;
        SGMixDJHeard *heard = [SGMixDJHeard new];
        heard.uri = uri;
        heard.lately = YES;
        [listed addObject:uri];
        [songs addObject:heard];
        lately++;
    }
    NSMutableArray<NSString *> *unnamed = [NSMutableArray array];
    for (SGMixDJHeard *heard in songs) if (!heard.title.length) [unnamed addObject:heard.uri];

    SGMixDJTrackInfo(unnamed, ^(NSDictionary<NSString *, NSDictionary *> *info) {
        NSMutableArray<SGMixDJHeard *> *named = [NSMutableArray array];
        for (SGMixDJHeard *heard in songs) {
            NSDictionary *details = info[heard.uri];
            if (!heard.title.length && [details[@"title"] isKindOfClass:NSString.class]) {
                heard.title = details[@"title"];
                NSArray *by = details[@"artists"];
                heard.artist = [by isKindOfClass:NSArray.class] && by.count ? [by componentsJoinedByString:@", "] : nil;
            }
            if (heard.title.length) [named addObject:heard];
        }
        if (named.count < kFewest) {
            finish(@"Play a few more songs first: Echo needs about a dozen of yours to make vibes from. Listening stats, in Spotifix settings, keeps them.");
            return;
        }
        NSMutableString *prompt = [NSMutableString string];
        SGMixDJHeard *first = named.firstObject;
        if (first.playing) [prompt appendFormat:@"Song playing now: number 1, \"%@\"%@.\n", quoted(first.title),
                                                first.artist.length ? [@" by " stringByAppendingString:quoted(first.artist)] : @""];
        else [prompt appendString:@"Nothing is playing now.\n"];
        NSMutableArray<NSString *> *mixNames = [NSMutableArray array];
        for (NSDictionary *mix in SGMixDJKnownMixes()) {
            if (![mix[@"unnamed"] boolValue] && mixNames.count < 20) [mixNames addObject:quoted(mix[@"name"])];
        }
        if (mixNames.count) [prompt appendFormat:@"Their Spotify mixes already: %@.\n", [mixNames componentsJoinedByString:@", "]];
        if (artists.count) [prompt appendFormat:@"Their top artists: %@.\n", [artists componentsJoinedByString:@", "]];
        [prompt appendString:@"Their songs:\n"];
        [named enumerateObjectsUsingBlock:^(SGMixDJHeard *heard, NSUInteger i, BOOL *stop) {
            NSString *how = heard.playing ? @"playing now" : heard.lately ? @"played lately" :
                            [NSString stringWithFormat:@"played %lu time%@", (unsigned long)heard.plays, heard.plays == 1 ? @"" : @"s"];
            [prompt appendFormat:@"%lu. \"%@\" by %@ (%@)\n", (unsigned long)i + 1, quoted(heard.title),
                                 heard.artist.length ? quoted(heard.artist) : @"unknown artist", how];
        }];
        SGMixDJNote([NSString stringWithFormat:@"making vibes from %lu songs, %lu artists", (unsigned long)named.count, (unsigned long)artists.count]);
        SGMixDJAskCloudVibes(prompt, named.count, ^(NSArray<NSDictionary *> *answer, NSString *error) {
            if (!answer) {
                finish(error ?: @"Echo didn't answer. Try again in a moment.");
                return;
            }
            NSMutableArray<NSDictionary *> *vibes = [NSMutableArray array];
            NSMutableSet<NSString *> *uris = [NSMutableSet set];
            for (NSDictionary *vibe in answer) {
                NSString *uri = uriFor(vibe[@"name"]);
                if (!uri || [uris containsObject:uri]) continue;
                [uris addObject:uri];
                NSMutableArray<NSString *> *seeds = [NSMutableArray array];
                for (NSNumber *index in vibe[@"seeds"]) [seeds addObject:named[index.unsignedIntegerValue].uri];
                [vibes addObject:@{@"uri": uri, @"name": vibe[@"name"], @"detail": vibe[@"detail"], @"seeds": seeds}];
            }
            if (!vibes.count) {
                finish(@"Echo's answer had no vibes in it. Try again in a moment.");
                return;
            }
            // The vibe playing stays offered, so its tile is still there to see and change.
            NSString *chosen = SGMixDJVibeURI();
            NSDictionary *playing = SGMixDJIsMadeVibe(chosen) && ![uris containsObject:chosen] ? vibeFor(chosen) : nil;
            if (playing) [vibes addObject:playing];
            SGPrefsWriteUnmemoized(^{
                [NSUserDefaults.standardUserDefaults setObject:@{@"at": @(NSDate.date.timeIntervalSince1970), @"vibes": vibes} forKey:SGKeyMixDJMadeVibes];
            });
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            for (NSDictionary *vibe in vibes) [names addObject:vibe[@"name"]];
            SGMixDJNote([@"vibes made: " stringByAppendingString:[names componentsJoinedByString:@", "]]);
            finish(nil);
        });
    });
}

#pragma mark - made on the iPhone

BOOL SGMixDJMadeVibesLocal(void) {
    return [stored()[@"local"] boolValue];
}

// One song of the log, as the iPhone's vibes count it.
@interface SGMixDJLocalSong : NSObject
@property (nonatomic, copy) NSString *uri, *artist;
@property (nonatomic) NSUInteger plays, lately, before, lastMonth, late, morning;   // 90 days; 21 days; 30 to 90 days ago; 30 days
@end
@implementation SGMixDJLocalSong
@end

static const NSUInteger kLocalSeeds = 25, kLocalFewest = 4;
// Local vibes kept at most, and of them grouped by sound; the log's most played songs whose sound is not kept yet, asked
// for once a launch so the next vibes can group them.
static const NSUInteger kLocalMost = 7, kSoundVibes = 3, kSoundAsks = 24;

#pragma mark - by sound

static double soundNumber(NSDictionary *sound, NSString *field) {
    id value = sound[field];
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) ? [value doubleValue] : NAN;
}

// A tempo as it feels: one tracked at double time (over 180) halved. One under 70 is left as it is: a ballad read at
// half its pulse is still a ballad, and doubled it would land among the up-tempo songs.
static double feltTempo(NSDictionary *sound) {
    double tempo = soundNumber(sound, @"tempo");
    if (!(tempo > 30)) return NAN;
    while (tempo > 180) tempo /= 2;
    return tempo;
}

// How loud a song is next to what the listener usually plays (`usual`, the median of their songs; NAN when none is known,
// then -8 dB, a typical master), in dB: today's loud masters would put nothing under an absolute "soft".
static double relativeLoudness(double loudness, double usual) {
    return loudness - (isnan(usual) ? -8 : usual);
}

// The sound group of a song from its tempo and its loudness next to the listener's usual: uptempo (over 120 BPM and not
// quieter than usual), soft (3 dB or more under it), slowburn (under 95 BPM), else groove; nil when its sound is not
// known. Major or minor alone is no sign of a mood, so it does not split a group.
static NSString *soundGroupOf(NSDictionary *sound, double usual) {
    double tempo = feltTempo(sound), loudness = soundNumber(sound, @"loudness");
    if (isnan(tempo) || isnan(loudness)) return nil;
    double level = relativeLoudness(loudness, usual);
    if (tempo > 120 && level > -1.5) return @"uptempo";
    if (level < -3) return @"soft";
    if (tempo < 95) return @"slowburn";
    return @"groove";
}

static double median(NSMutableArray<NSNumber *> *values) {
    if (!values.count) return NAN;
    [values sortUsingSelector:@selector(compare:)];
    return values[values.count / 2].doubleValue;
}

// What a group of songs sounds like, from those whose sound is kept: the median felt tempo and loudness, the share in a
// minor key, and the share of their plays late at night (22-3 h) and in the morning (5-10 h). NO under kLocalFewest known.
typedef struct { double tempo, loudness, minor, late, morning; } SGMixDJGroupSound;

static BOOL groupSound(NSArray<SGMixDJLocalSong *> *group, SGMixDJGroupSound *out) {
    NSMutableArray<NSNumber *> *tempos = [NSMutableArray array], *levels = [NSMutableArray array];
    NSUInteger minor = 0, plays = 0, late = 0, morning = 0;
    for (SGMixDJLocalSong *song in group) {
        plays += song.plays;
        late += song.late;
        morning += song.morning;
        NSDictionary *sound = SGMixDJSoundKnown(song.uri);
        double tempo = feltTempo(sound), loudness = soundNumber(sound, @"loudness");
        if (isnan(tempo) || isnan(loudness)) continue;
        [tempos addObject:@(tempo)];
        [levels addObject:@(loudness)];
        if (soundNumber(sound, @"mode") == 0) minor++;
    }
    if (tempos.count < kLocalFewest) return NO;
    *out = (SGMixDJGroupSound){median(tempos), median(levels), (double)minor / tempos.count,
                               plays ? (double)late / plays : 0, plays ? (double)morning / plays : 0};
    return YES;
}

// The DJ's mood family for a group's sound (MixDJVoice.h's families), set as the vibe is made so its DJ, segues and pace
// fit from the first line and follow the songs when the vibe is made again.
static NSString *familyForSound(SGMixDJGroupSound g) {
    BOOL night = g.late >= 0.5;
    if (g.tempo > 118 && g.loudness > -8) return @"dance";
    if (g.loudness < -11 || (g.tempo < 92 && g.loudness < -8)) return night ? @"night" : @"chill";
    if (g.minor >= 0.6 && g.tempo < 100) return night ? @"night" : @"sad";
    if (night) return @"night";
    return g.loudness > -7 ? @"pop" : @"generic";
}

// A group's name by its sound and when it is played (most of its plays late at night, or in the morning), and its line.
static NSString *soundName(NSString *group, SGMixDJGroupSound g) {
    NSDictionary<NSString *, NSArray<NSString *> *> *names = @{
        @"uptempo": @[@"Up Tempo", @"Late Night Rush", @"Morning Rush"],
        @"groove": @[@"In the Groove", @"After Dark Groove", @"Morning Groove"],
        @"slowburn": @[@"Slow Burn", @"Slow Burn Nights", @"Slow Mornings"],
        @"soft": @[@"Soft Focus", @"Quiet Hours", @"Soft Mornings"],
    };
    NSArray<NSString *> *choices = names[group] ?: names[@"groove"];
    return choices[g.late >= 0.5 ? 1 : g.morning >= 0.5 ? 2 : 0];
}

static NSString *soundDetail(SGMixDJGroupSound g, double usual) {
    double relative = relativeLoudness(g.loudness, usual);
    NSString *level = relative > 1.5 ? @"loud" : relative < -3 ? @"soft" : @"mellow";
    NSString *mode = g.minor >= 0.6 ? @" and dark" : g.minor <= 0.4 ? @" and bright" : @"";
    NSString *when = g.late >= 0.5 ? @", at night" : g.morning >= 0.5 ? @", mornings" : @"";
    return [NSString stringWithFormat:@"About %.0f BPM, %@%@%@", g.tempo, level, mode, when];
}

// Asks for the sound of the log's most played songs not known yet, one after another, once a launch; when some came, the
// vibes are made again so they can be grouped.
static void askSounds(NSArray<NSString *> *uris, NSUInteger at, NSUInteger came) {
    if (at >= uris.count) {
        if (came) {
            SGMixDJNote([NSString stringWithFormat:@"vibes: the sound of %lu more of your songs is known; made again by sound", (unsigned long)came]);
            SGMixDJMakeLocalVibesAgain();
        }
        return;
    }
    SGMixDJSoundOf(uris[at], 15, ^(NSDictionary *sound) {
        askSounds(uris, at + 1, came + (sound ? 1 : 0));
    });
}

static void askSoundsOnce(NSArray<SGMixDJLocalSong *> *songs) {
    static BOOL asked;
    if (asked) return;
    NSMutableArray<NSString *> *unknown = [NSMutableArray array];
    for (SGMixDJLocalSong *song in songs) {
        if (unknown.count >= kSoundAsks) break;
        if (song.plays >= 2 && !SGMixDJSoundKnown(song.uri)) [unknown addObject:song.uri];
    }
    if (!unknown.count) return;
    asked = YES;
    askSounds(unknown, 0, 0);
}

// The songs most played with `anchors` (plays ending within half an hour of one of theirs), most first, not `except`.
static NSArray<NSString *> *playedWith(NSArray<SGPlay *> *timeline, NSArray<NSNumber *> *anchors, NSSet<NSString *> *except) {
    NSCountedSet<NSString *> *near = [NSCountedSet set];
    NSUInteger from = 0;
    for (NSNumber *anchor in anchors) {
        int64_t at = anchor.longLongValue;
        while (from < timeline.count && timeline[from].end < at - 1800) from++;
        for (NSUInteger i = from; i < timeline.count && timeline[i].end <= at + 1800; i++) {
            NSString *uri = timeline[i].uri;
            if (SGMixDJIsTrackURI(uri) && ![except containsObject:uri]) [near addObject:uri];
        }
    }
    return [near.allObjects sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSUInteger x = [near countForObject:a], y = [near countForObject:b];
        return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : [a compare:b];
    }];
}

static void makeLocal(BOOL again);

void SGMixDJMakeLocalVibes(void) {
    makeLocal(NO);
}

void SGMixDJMakeLocalVibesAgain(void) {
    makeLocal(YES);
}

static void makeLocal(BOOL again) {
    if (sg_making) return;
    // With a key, Claude makes the vibes; the phone's are made only while there are none (Claude never made them, or
    // failed: out of credits), and Claude's replace them when it does. Made again only when they are local.
    if (SGMixDJHasKey() && SGMixDJMadeVibes().count && !(again && SGMixDJMadeVibesLocal())) return;
    NSDate *at = SGMixDJMadeVibesAt();
    if (!again && SGMixDJMadeVibes().count && at && -at.timeIntervalSinceNow < 86400) return;
    int64_t now = (int64_t)NSDate.date.timeIntervalSince1970;
    NSInteger offset = NSTimeZone.localTimeZone.secondsFromGMT;
    // The last 90 days in time order (an import can add older plays after newer ones).
    NSMutableArray<SGPlay *> *timeline = [NSMutableArray array];
    for (SGPlay *play in SGListeningLog().plays) if (play.end >= now - 90 * 86400 && SGMixDJIsTrackURI(play.uri)) [timeline addObject:play];
    [timeline sortUsingComparator:^NSComparisonResult(SGPlay *a, SGPlay *b) {
        return a.end < b.end ? NSOrderedAscending : a.end > b.end ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableDictionary<NSString *, SGMixDJLocalSong *> *songs = [NSMutableDictionary dictionary];
    NSCountedSet<NSString *> *artists = [NSCountedSet set];
    for (SGPlay *play in timeline) {
        SGMixDJLocalSong *song = songs[play.uri];
        if (!song) {
            song = [SGMixDJLocalSong new];
            song.uri = play.uri;
            song.artist = play.artist;
            songs[play.uri] = song;
        }
        song.plays++;
        int64_t age = now - play.end;
        if (age < 21 * 86400) song.lately++;
        if (age < 30 * 86400) song.lastMonth++;
        else song.before++;
        NSInteger hour = (NSInteger)(((play.end + offset) % 86400 + 86400) % 86400 / 3600);
        if (hour >= 22 || hour < 3) song.late++;
        if (hour >= 5 && hour < 10) song.morning++;
        if (play.artist.length) [artists addObject:play.artist];
    }
    // The songs that pass, best first, as seeds: kLocalSeeds at most, none when fewer than kLocalFewest.
    NSArray<NSString *> *(^pick)(BOOL (^)(SGMixDJLocalSong *), NSUInteger (^)(SGMixDJLocalSong *)) =
        ^NSArray<NSString *> *(BOOL (^passes)(SGMixDJLocalSong *), NSUInteger (^weight)(SGMixDJLocalSong *)) {
        NSMutableArray<SGMixDJLocalSong *> *passed = [NSMutableArray array];
        for (SGMixDJLocalSong *song in songs.allValues) if (passes(song)) [passed addObject:song];
        [passed sortUsingComparator:^NSComparisonResult(SGMixDJLocalSong *a, SGMixDJLocalSong *b) {
            NSUInteger x = weight(a), y = weight(b);
            return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : [a.uri compare:b.uri];
        }];
        if (passed.count < kLocalFewest) return @[];
        NSMutableArray<NSString *> *seeds = [NSMutableArray array];
        for (SGMixDJLocalSong *song in passed) {
            if (seeds.count >= kLocalSeeds) break;
            [seeds addObject:song.uri];
        }
        return seeds;
    };
    NSMutableArray<NSDictionary *> *vibes = [NSMutableArray array];
    // Each vibe with its family from its seeds' sound when enough of it is known (else MixDJVoice.m decides it from the
    // name, then the songs as they are read). `uri` nil: from the name.
    void (^addAs)(NSString *, NSString *, NSString *, NSArray<NSString *> *, NSString *) =
        ^(NSString *uri, NSString *name, NSString *detail, NSArray<NSString *> *seeds, NSString *family) {
        uri = uri ?: uriFor(name);
        if (!uri || seeds.count < kLocalFewest) return;
        for (NSDictionary *vibe in vibes) if ([vibe[@"uri"] isEqualToString:uri]) return;
        if (!family) {
            NSMutableArray<SGMixDJLocalSong *> *group = [NSMutableArray array];
            for (NSString *seed in seeds) if (songs[seed]) [group addObject:songs[seed]];
            SGMixDJGroupSound g;
            if (groupSound(group, &g)) family = familyForSound(g);
        }
        NSMutableDictionary *vibe = [@{@"uri": uri, @"name": name, @"detail": detail, @"seeds": seeds} mutableCopy];
        if (family) vibe[@"family"] = family;
        [vibes addObject:vibe];
    };
    void (^add)(NSString *, NSString *, NSArray<NSString *> *) = ^(NSString *name, NSString *detail, NSArray<NSString *> *seeds) {
        addAs(nil, name, detail, seeds, nil);
    };
    // Played most, best first, for the groups and the sound asked for.
    NSArray<SGMixDJLocalSong *> *byPlays = [songs.allValues sortedArrayUsingComparator:^NSComparisonResult(SGMixDJLocalSong *a, SGMixDJLocalSong *b) {
        return a.plays > b.plays ? NSOrderedAscending : a.plays < b.plays ? NSOrderedDescending : [a.uri compare:b.uri];
    }];
    // Grouped by sound: each song with a kept sound in one group, the biggest groups (by plays) first, each a vibe named
    // from its sound and when it is played, under a URI of its group's that stays the same as its songs change.
    NSMutableDictionary<NSString *, NSMutableArray<SGMixDJLocalSong *> *> *groups = [NSMutableDictionary dictionary];
    NSUInteger known = 0;
    // How loud the listener's songs usually are, for soft and loud next to it.
    NSMutableArray<NSNumber *> *levels = [NSMutableArray array];
    for (SGMixDJLocalSong *song in byPlays) {
        double loudness = soundNumber(SGMixDJSoundKnown(song.uri), @"loudness");
        if (!isnan(loudness)) [levels addObject:@(loudness)];
    }
    double usual = median(levels);
    for (SGMixDJLocalSong *song in byPlays) {
        NSString *group = soundGroupOf(SGMixDJSoundKnown(song.uri), usual);
        if (!group) continue;
        known++;
        if (!groups[group]) groups[group] = [NSMutableArray array];
        [groups[group] addObject:song];
    }
    NSArray<NSString *> *biggest = [groups keysSortedByValueUsingComparator:^NSComparisonResult(NSArray<SGMixDJLocalSong *> *x, NSArray<SGMixDJLocalSong *> *y) {
        NSUInteger a = [[x valueForKeyPath:@"@sum.plays"] unsignedIntegerValue], b = [[y valueForKeyPath:@"@sum.plays"] unsignedIntegerValue];
        return a > b ? NSOrderedAscending : a < b ? NSOrderedDescending : NSOrderedSame;
    }];
    NSUInteger bySound = 0;
    NSMutableArray<NSString *> *soundNotes = [NSMutableArray array];
    for (NSString *group in biggest) {
        if (bySound >= kSoundVibes) break;
        NSArray<SGMixDJLocalSong *> *members = groups[group];
        SGMixDJGroupSound g;
        if (members.count < kLocalFewest || !groupSound(members, &g)) continue;
        NSMutableArray<NSString *> *seeds = [NSMutableArray array];
        for (SGMixDJLocalSong *song in members) if (seeds.count < kLocalSeeds) [seeds addObject:song.uri];
        NSString *family = familyForSound(g);
        addAs([kPrefix stringByAppendingFormat:@"sound%@", group], soundName(group, g), soundDetail(g, usual), seeds, family);
        [soundNotes addObject:[NSString stringWithFormat:@"%@ %.0f BPM %.1f dB (usual %.1f), %@", group, g.tempo, g.loudness, usual, family]];
        bySound++;
    }
    if (soundNotes.count || known)
        SGMixDJNote([NSString stringWithFormat:@"vibes by sound: %lu of %lu songs' sound known; %@", (unsigned long)known, (unsigned long)songs.count,
                     soundNotes.count ? [soundNotes componentsJoinedByString:@"; "] : @"no group big enough"]);
    askSoundsOnce(byPlays);
    add(@"On Repeat Lately", @"Your most played, the last three weeks",
        pick(^BOOL(SGMixDJLocalSong *s) { return s.lately >= 2; }, ^NSUInteger(SGMixDJLocalSong *s) { return s.lately; }));
    add(@"Late Nights", @"What you play after ten at night",
        pick(^BOOL(SGMixDJLocalSong *s) { return s.plays >= 2 && s.late * 10 >= s.plays * 6; }, ^NSUInteger(SGMixDJLocalSong *s) { return s.late; }));
    add(@"Mornings", @"What you play before ten in the morning",
        pick(^BOOL(SGMixDJLocalSong *s) { return s.plays >= 2 && s.morning * 10 >= s.plays * 6; }, ^NSUInteger(SGMixDJLocalSong *s) { return s.morning; }));
    add(@"Rediscover", @"Songs you played a lot, then stopped",
        pick(^BOOL(SGMixDJLocalSong *s) { return s.before >= 3 && s.lastMonth == 0; }, ^NSUInteger(SGMixDJLocalSong *s) { return s.before; }));
    // The song playing's artist, and what is played around them.
    NSString *playing = SGURIString(SGPlayerState().track.URI);
    NSString *playingArtist = songs[playing].artist;
    if (playingArtist.length) {
        NSMutableArray<NSNumber *> *anchors = [NSMutableArray array];
        NSMutableArray<NSString *> *seeds = [NSMutableArray arrayWithObject:playing];
        for (SGPlay *play in timeline) {
            if (![play.artist isEqualToString:playingArtist]) continue;
            [anchors addObject:@(play.end)];
            if (![seeds containsObject:play.uri] && seeds.count < 4) [seeds addObject:play.uri];
        }
        for (NSString *uri in playedWith(timeline, anchors, [NSSet setWithArray:seeds])) {
            if (seeds.count >= kLocalSeeds) break;
            [seeds addObject:uri];
        }
        add(@"More Like Now", [NSString stringWithFormat:@"%@ and what you play with them", playingArtist], seeds);
    }
    // The top artist's two most played songs and what is played around them.
    NSString *top;
    for (NSString *name in artists) if (!top || [artists countForObject:name] > [artists countForObject:top]) top = name;
    if (top.length && ![top isEqualToString:playingArtist]) {
        NSMutableArray<SGMixDJLocalSong *> *theirs = [NSMutableArray array];
        for (SGMixDJLocalSong *song in songs.allValues) if ([song.artist isEqualToString:top]) [theirs addObject:song];
        [theirs sortUsingComparator:^NSComparisonResult(SGMixDJLocalSong *a, SGMixDJLocalSong *b) {
            return a.plays > b.plays ? NSOrderedAscending : a.plays < b.plays ? NSOrderedDescending : [a.uri compare:b.uri];
        }];
        NSMutableArray<NSString *> *seeds = [NSMutableArray array];
        for (SGMixDJLocalSong *song in theirs) if (seeds.count < 2) [seeds addObject:song.uri];
        NSMutableArray<NSNumber *> *anchors = [NSMutableArray array];
        for (SGPlay *play in timeline) if ([seeds containsObject:play.uri]) [anchors addObject:@(play.end)];
        for (NSString *uri in playedWith(timeline, anchors, [NSSet setWithArray:seeds])) {
            if (seeds.count >= kLocalSeeds) break;
            [seeds addObject:uri];
        }
        add([NSString stringWithFormat:@"%@ & Co.", top], [NSString stringWithFormat:@"%@ and what you play with them", top], seeds);
    }
    // kLocalMost kept, in this order: the song playing's, the groups by sound, then the rest as made, the times of day
    // last (the groups say when they are played already).
    NSInteger (^rank)(NSDictionary *) = ^NSInteger(NSDictionary *vibe) {
        NSString *name = vibe[@"name"];
        if ([name isEqualToString:@"More Like Now"]) return 0;
        if ([vibe[@"uri"] hasPrefix:[kPrefix stringByAppendingString:@"sound"]]) return 1;
        if ([name isEqualToString:@"Late Nights"] || [name isEqualToString:@"Mornings"]) return 3;
        return 2;
    };
    NSArray<NSDictionary *> *ordered = [vibes sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *x, NSDictionary *y) {
        NSInteger a = rank(x), b = rank(y);
        return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
    }];
    vibes = [[ordered subarrayWithRange:NSMakeRange(0, MIN(ordered.count, kLocalMost))] mutableCopy];
    if (!vibes.count) {
        static BOOL noted;
        if (!noted) SGMixDJNote([NSString stringWithFormat:@"vibes: too little in Listening stats' log to make any on this iPhone (%lu plays in 90 days)",
                                 (unsigned long)timeline.count]);
        noted = YES;
        return;
    }
    // The vibe playing stays offered, so its tile is still there to see and change.
    NSString *chosen = SGMixDJVibeURI();
    BOOL kept = NO;
    for (NSDictionary *vibe in vibes) if ([vibe[@"uri"] isEqualToString:chosen]) kept = YES;
    NSDictionary *playingVibe = SGMixDJIsMadeVibe(chosen) && !kept ? vibeFor(chosen) : nil;
    if (playingVibe) [vibes addObject:playingVibe];
    SGPrefsWriteUnmemoized(^{
        [NSUserDefaults.standardUserDefaults setObject:@{@"at": @(NSDate.date.timeIntervalSince1970), @"vibes": vibes, @"local": @YES}
                                                forKey:SGKeyMixDJMadeVibes];
    });
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSDictionary *vibe in vibes) [names addObject:[NSString stringWithFormat:@"%@ (%lu)", vibe[@"name"], (unsigned long)[vibe[@"seeds"] count]]];
    SGMixDJNote([NSString stringWithFormat:@"vibes made on this iPhone from %lu plays: %@", (unsigned long)timeline.count, [names componentsJoinedByString:@", "]]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGMixDJChangedNotification object:nil];
}

#pragma mark - playing one

void SGMixDJMadeVibeTracks(NSString *uri, void (^done)(NSArray<NSString *> *tracks, NSString *name)) {
    NSDictionary *vibe = vibeFor(uri);
    if (!vibe) {
        done(nil, nil);
        return;
    }
    NSMutableArray<NSString *> *seeds = [NSMutableArray array];
    for (id seed in vibe[@"seeds"]) if (SGMixDJIsTrackURI(seed) && ![seeds containsObject:seed]) [seeds addObject:seed];
    NSUInteger asked = MIN(seeds.count, kSeedMixes);
    NSMutableArray<NSArray<NSString *> *> *mixes = [NSMutableArray array];
    for (NSUInteger i = 0; i < asked; i++) [mixes addObject:@[]];
    dispatch_group_t group = dispatch_group_create();
    for (NSUInteger i = 0; i < asked; i++) {
        dispatch_group_enter(group);
        SGMixDJSongMix(seeds[i], ^(NSString *playlist) {
            if (!playlist) {
                dispatch_group_leave(group);
                return;
            }
            SGMixDJPlaylistTracks(playlist, kSeedMixSongs, ^(NSArray<NSString *> *tracks, NSString *name) {
                if (tracks) mixes[i] = tracks;
                dispatch_group_leave(group);
            });
        });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        // The seeds, then a song from each seed's mix in turn, so no one seed's mix fills the vibe.
        NSMutableArray<NSString *> *tracks = [seeds mutableCopy];
        NSMutableSet<NSString *> *seen = [NSMutableSet setWithArray:seeds];
        for (NSUInteger at = 0; tracks.count < kVibeSongs; at++) {
            BOOL any = NO;
            for (NSArray<NSString *> *mix in mixes) {
                if (at >= mix.count) continue;
                any = YES;
                if ([seen containsObject:mix[at]] || tracks.count >= kVibeSongs) continue;
                [seen addObject:mix[at]];
                [tracks addObject:mix[at]];
            }
            if (!any) break;
        }
        done(tracks, vibe[@"name"]);
    });
}
