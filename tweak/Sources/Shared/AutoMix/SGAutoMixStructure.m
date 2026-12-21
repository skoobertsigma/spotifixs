// SGAutoMixStructure.h: spclient's audio analysis asked with the headers of Spotify's own requests, kept and logged.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "AutoMix.h"
#import "SGAutoMixStructure.h"

// What is kept of each analysis once its map is made: the track's numbers and the sections (MixDJTransitions.m's prompt
// reads no more). A whole answer, with every segment's pitches and timbre and the track's fingerprint strings, runs to
// megabytes once parsed, and one came for every song played.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_kept;

// A map's arrays, kept with it.
@interface SGAutoMixMapHolder : NSObject
@property (nonatomic) SGAutoMixSongMap map;
@property (nonatomic, strong) NSArray<NSMutableData *> *arrays;
@end
@implementation SGAutoMixMapHolder
@end
static NSMutableDictionary<NSString *, SGAutoMixMapHolder *> *sg_maps;

NSString *SGAutoMixTrackID(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] && uri.length > 14 ? [uri substringFromIndex:14] : nil;
}

static double number(id value) {
    return [value isKindOfClass:NSNumber.class] ? [value doubleValue] : NAN;
}

// `key`'s list from the analysis, each of `fields` of each item into its own array; items missing one are left out.
static int readList(NSDictionary *json, NSString *key, NSArray<NSString *> *fields, NSMutableArray<NSMutableData *> *into) {
    NSArray *list = [json[key] isKindOfClass:NSArray.class] ? json[key] : nil;
    NSMutableArray<NSMutableData *> *columns = [NSMutableArray array];
    for (NSUInteger f = 0; f < fields.count; f++) [columns addObject:[NSMutableData dataWithCapacity:sizeof(double) * list.count]];
    int count = 0;
    for (NSDictionary *item in list) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        double values[8];
        BOOL whole = YES;
        for (NSUInteger f = 0; f < fields.count && f < 8; f++) {
            values[f] = number(item[fields[f]]);
            if (isnan(values[f])) whole = NO;
        }
        if (!whole) continue;
        for (NSUInteger f = 0; f < fields.count; f++) [columns[f] appendBytes:&values[f] length:sizeof(double)];
        count++;
    }
    [into addObjectsFromArray:columns];
    return count;
}

// A whole answer's map, kept for the track id; nothing when it has no tempo, beats or bars.
// Build independent, immutable map storage on the URL session's callback queue.
// Only the main queue publishes it or reads the track dictionaries.
static SGAutoMixMapHolder *makeMap(NSDictionary *json) {
    NSDictionary *track = [json[@"track"] isKindOfClass:NSDictionary.class] ? json[@"track"] : nil;
    if (!track) return nil;
    NSMutableArray<NSMutableData *> *arrays = [NSMutableArray array];
    SGAutoMixSongMap m = {0};
    m.tempo = number(track[@"tempo"]);
    m.duration = number(track[@"duration"]);
    m.beats = readList(json, @"beats", @[@"start"], arrays);
    m.bars = readList(json, @"bars", @[@"start"], arrays);
    m.sections = readList(json, @"sections", @[@"start", @"loudness"], arrays);
    m.segments = readList(json, @"segments", @[@"start", @"loudness_start", @"loudness_max", @"loudness_max_time"], arrays);
    m.beat = arrays[0].bytes;
    m.bar = arrays[1].bytes;
    m.sectionStart = arrays[2].bytes;
    m.sectionLoudness = arrays[3].bytes;
    m.segmentStart = arrays[4].bytes;
    m.segmentLoudness = arrays[5].bytes;
    m.segmentPeak = arrays[6].bytes;
    m.segmentPeakAt = arrays[7].bytes;
    // What the chooser weighs (SGAutoMixChoose): the key and how sure of it and the tempo the analysis is, the track's
    // loudness, where its fade-in ends and its fade-out starts (-1 each when missing), and how sure it is of each bar
    // (read apart, so a bar without one still counts; used only when every bar has one).
    double (^known)(NSString *) = ^double(NSString *key) {
        double value = number(track[key]);
        return isnan(value) ? -1 : value;
    };
    m.key = known(@"key");
    m.mode = known(@"mode");
    m.keyConfidence = known(@"key_confidence");
    m.loudness = isnan(number(track[@"loudness"])) ? -12 : number(track[@"loudness"]);
    m.tempoConfidence = known(@"tempo_confidence");
    m.endOfFadeIn = known(@"end_of_fade_in");
    m.startOfFadeOut = known(@"start_of_fade_out");
    if (readList(json, @"bars", @[@"start", @"confidence"], arrays) == m.bars) m.barConfidence = arrays[9].bytes;
    if (!(m.tempo > 0) || !(m.duration > 0) || m.beats < 8 || m.bars < 2) return nil;
    SGAutoMixMapHolder *holder = [SGAutoMixMapHolder new];
    holder.map = m;
    holder.arrays = arrays;
    return holder;
}

// The part of an answer kept after its map is made: the track's numbers (not its fingerprint strings) and the sections.
static NSDictionary *slim(NSDictionary *json) {
    NSMutableDictionary *kept = [NSMutableDictionary dictionary];
    NSDictionary *track = [json[@"track"] isKindOfClass:NSDictionary.class] ? json[@"track"] : nil;
    if (track) {
        NSMutableDictionary *numbers = [NSMutableDictionary dictionary];
        [track enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
            if ([value isKindOfClass:NSNumber.class]) numbers[key] = value;
        }];
        kept[@"track"] = numbers;
    }
    if ([json[@"sections"] isKindOfClass:NSArray.class]) kept[@"sections"] = json[@"sections"];
    return kept;
}

BOOL SGAutoMixStructureMap(NSString *trackID, SGAutoMixSongMap *map) {
    SGAutoMixMapHolder *holder = trackID ? sg_maps[trackID] : nil;
    if (!holder) return NO;
    *map = holder.map;
    return YES;
}
// Zero means in flight or already handled. A positive time allows a later player
// report to retry a transient failure. No wake or further requests after a skip.
static NSMutableDictionary<NSString *, NSNumber *> *sg_asked;
NSNotificationName const SGAutoMixMapsArrivedNotification = @"SGAutoMixMapsArrivedNotification";

NSDictionary *SGAutoMixStructureFor(NSString *trackID) {
    return trackID ? sg_kept[trackID] : nil;
}

static NSString *hexStart(NSData *body) {
    NSMutableString *hex = [NSMutableString string];
    const unsigned char *bytes = body.bytes;
    for (NSUInteger i = 0; i < MIN(body.length, (NSUInteger)48); i++) [hex appendFormat:@"%02x", bytes[i]];
    return hex;
}

// What the answer holds, in a line: its keys, how many sections, bars, beats and segments, the track's tempo and length,
// and the first sections (start, length, loudness).
static NSString *summary(NSDictionary *json) {
    NSMutableString *line = [NSMutableString stringWithFormat:@"keys %@", [json.allKeys componentsJoinedByString:@","]];
    for (NSString *key in @[@"sections", @"bars", @"beats", @"segments", @"tatums"]) {
        id list = json[key];
        if ([list isKindOfClass:NSArray.class]) [line appendFormat:@"; %@ %lu", key, (unsigned long)[list count]];
    }
    NSDictionary *track = [json[@"track"] isKindOfClass:NSDictionary.class] ? json[@"track"] : nil;
    if (track) [line appendFormat:@"; tempo %@, duration %@", track[@"tempo"], track[@"duration"]];
    NSArray *sections = [json[@"sections"] isKindOfClass:NSArray.class] ? json[@"sections"] : nil;
    for (NSUInteger i = 0; i < MIN(sections.count, (NSUInteger)8); i++) {
        NSDictionary *section = sections[i];
        if (![section isKindOfClass:NSDictionary.class]) continue;
        [line appendFormat:@" | %.1f+%.1f s %.1f dB", [section[@"start"] doubleValue], [section[@"duration"] doubleValue],
                           [section[@"loudness"] doubleValue]];
    }
    return line;
}

void SGAutoMixAskStructure(NSString *trackID) {
    if (!trackID.length) return;
    NSNumber *retry = sg_asked[trackID];
    if (retry && (!retry.doubleValue || NSProcessInfo.processInfo.systemUptime < retry.doubleValue)) return;
    if (!sg_asked) sg_asked = [NSMutableDictionary dictionary];
    sg_asked[trackID] = @0;
    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
        NSString *address = [NSString stringWithFormat:@"https://spclient.wg.spotify.com/audio-attributes/v1/audio-analysis/%@?format=json", trackID];
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:address]];
        [headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
            [request setValue:value forHTTPHeaderField:name];
        }];
        [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        // The mod's own request: the lyrics hook leaves it alone.
        [NSURLProtocol setProperty:@YES forKey:SGLyricsOwnRequestKey inRequest:request];
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *body, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            NSString *type = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).allHeaderFields[@"Content-Type"] : nil;
            BOOL ok = !error && status >= 200 && status < 300;
            id json = ok && body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
            NSDictionary *analysis = [json isKindOfClass:NSDictionary.class] ? json : nil;
            SGAutoMixMapHolder *holder = analysis ? makeMap(analysis) : nil;
            NSDictionary *compact = analysis ? slim(analysis) : nil;
            NSString *message = analysis
                ? [NSString stringWithFormat:@"structure of %@: status %ld, %lu bytes, %@", trackID, (long)status,
                   (unsigned long)body.length, summary(analysis)]
                : [NSString stringWithFormat:@"structure of %@: status %ld, %@, %lu bytes, starts %@%@", trackID,
                   (long)status, type ?: @"no type", (unsigned long)body.length, hexStart(body),
                   error ? [@", " stringByAppendingString:error.localizedDescription] : @""];
            BOOL transient = error || status == 401 || status == 403;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (compact) {
                    if (holder) {
                        if (!sg_maps) sg_maps = [NSMutableDictionary dictionary];
                        sg_maps[trackID] = holder;
                    }
                    if (!sg_kept) sg_kept = [NSMutableDictionary dictionary];
                    sg_kept[trackID] = compact;
                    SGAutoMixMapsArrived();
                    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixMapsArrivedNotification object:trackID];
                } else if (transient) {
                    // A connection failure used to make every position report eligible to fetch again.
                    sg_asked[trackID] = @(NSProcessInfo.processInfo.systemUptime + (retry ? 300 : 30));
                }
                SGAutoMixNote(message);
            });
        }] resume];
    });
}
