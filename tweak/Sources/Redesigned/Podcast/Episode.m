#import "Episode.h"
#import "Core/SGLocalize.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/SGBoundedRequest.h"
#import "Shared/WireGuard/SGWGABI.h"

NSString *SGREpisodeTime(double seconds) {
    if (!isfinite(seconds) || seconds < 0 || seconds >= (double)NSIntegerMax) return @"–:––";
    NSInteger total = (NSInteger)seconds;
    if (total < 3600) return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
    return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(total / 3600), (long)(total / 60 % 60), (long)(total % 60)];
}

NSString *SGREpisodeStatus(double position, double duration) {
    if (!isfinite(duration) || duration <= 0) return nil;
    if (!isfinite(position) || position <= 0) return SGREpisodeTime(duration);
    if (position >= duration) return SGL(@"podcast.played", @"Played");
    return [NSString stringWithFormat:SGL(@"podcast.remaining", @"%@ left"), SGREpisodeTime(ceil(duration - position))];
}

@implementation SGREpisodeCue
- (instancetype)initWithText:(NSString *)text seconds:(double)seconds {
    if (!(self = [super init])) return nil;
    _text = [text copy];
    _seconds = seconds;
    return self;
}
@end

static NSDictionary *object(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static void addCue(NSMutableArray *cues, id text, double seconds) {
    if (![text isKindOfClass:NSString.class]) return;
    NSString *line = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (line.length) [cues addObject:[[SGREpisodeCue alloc] initWithText:line seconds:seconds]];
}

@implementation SGREpisodeTimeline
- (instancetype)initWithData:(NSData *)data {
    if (!(self = [super init])) return nil;
    NSDictionary *root = data.length ? object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
    NSArray *sections = root[@"section"];
    NSMutableArray *lines = [NSMutableArray array], *chapters = [NSMutableArray array];
    for (id item in [sections isKindOfClass:NSArray.class] ? sections : @[]) {
        NSDictionary *section = object(item);
        id start = section[@"startMs"];
        if ([start isKindOfClass:NSString.class]) {
            NSScanner *scanner = [NSScanner scannerWithString:start];
            long long ms;
            if (![scanner scanLongLong:&ms] || !scanner.isAtEnd) continue;
            start = @(ms);
        }
        if (![start isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)start) == CFBooleanGetTypeID()) continue;
        double seconds = [start doubleValue] / 1000.;
        if (!isfinite(seconds) || seconds < 0) continue;
        addCue(chapters, object(section[@"title"])[@"title"], seconds);
        addCue(lines, object(object(section[@"text"])[@"sentence"])[@"text"], seconds);
    }
    NSSortDescriptor *order = [NSSortDescriptor sortDescriptorWithKey:@"seconds" ascending:YES];
    _transcript = [lines sortedArrayUsingDescriptors:@[order]];
    _chapters = [chapters sortedArrayUsingDescriptors:@[order]];
    return self;
}

+ (NSUInteger)nextIndexIn:(NSArray<SGREpisodeCue *> *)cues position:(double)position {
    if (!isfinite(position)) return 0;
    NSUInteger first = 0, last = cues.count;
    while (first < last) {
        NSUInteger mid = first + (last - first) / 2;
        if (cues[mid].seconds <= position) first = mid + 1;
        else last = mid;
    }
    return first;
}
@end

@interface SPTPlayerOptionOverrides (Podcast)
- (void)setPlaybackSpeed:(NSNumber *)speed;
@end

// The first player may outlive a handoff. Once a report exists, never fall back
// to that first player if the weak publisher has gone away.
static id<SPTPlayer> episodePlayer(void) {
    return SGPlayerPublicationSerial() ? SGPublishedPlayer() : SGPlayer();
}

static SPTPlayerState *episodeState(id<SPTPlayer> player) {
    if (![player respondsToSelector:@selector(state)]) return nil;
    SPTPlayerState *state = player.state;
    if (player != episodePlayer() || ![state respondsToSelector:@selector(track)] ||
        ![state.track respondsToSelector:@selector(URI)]) return nil;
    SPTPlayerState *reported = SGPlayerState();
    if (reported && ![SGURIString(reported.track.URI) isEqual:SGURIString(state.track.URI)]) return nil;
    return state;
}

@implementation SGREpisode {
    __weak id<SPTPlayer> _player;
}
+ (instancetype)current {
    id<SPTPlayer> player = episodePlayer();
    NSString *uri = SGURIString(episodeState(player).track.URI);
    if (!SGSpotifyValidURI(uri, @"episode")) return nil;
    SGREpisode *episode = [self new];
    episode->_uri = [uri copy];
    episode->_player = player;
    return episode;
}

- (BOOL)hasCurrentPlayer {
    id<SPTPlayer> player = _player;
    return player && player == episodePlayer();
}

- (SPTPlayerState *)live {
    if (!self.hasCurrentPlayer) return nil;
    SPTPlayerState *state = episodeState(_player);
    return [_uri isEqual:SGURIString(state.track.URI)] ? state : nil;
}

- (void)seekPosition:(double)seconds duration:(double)duration {
    if (!isfinite(seconds) || !isfinite(duration) || duration <= 0) return;
    id<SPTPlayer> player = _player;
    if (self.hasCurrentPlayer && [player respondsToSelector:@selector(seekTo:)])
        [player seekTo:MIN(duration, MAX(0, seconds))];
}

- (void)skipForward:(BOOL)forward {
    SPTPlayerState *state = self.live;
    double position = state.position, duration = state.duration;
    if (!isfinite(position)) return;
    static const double skipSeconds = 15;
    [self seekPosition:MIN(duration, MAX(0, position)) + (forward ? skipSeconds : -skipSeconds) duration:duration];
}

- (void)seek:(SGREpisodeCue *)cue {
    if (cue) [self seekPosition:cue.seconds duration:self.live.duration];
}

- (NSArray<NSNumber *> *)speeds {
    Class overrides = NSClassFromString(@"SPTPlayerOptionOverrides");
    if (!self.live || !SGWGMethodMatches(class_getInstanceMethod(overrides, @selector(setPlaybackSpeed:)), "v", @[@"@"]) ||
        (![_player respondsToSelector:@selector(setOptions:loggingParams:)] && ![_player respondsToSelector:@selector(setOptions:)])) return @[];
    return @[@0.5, @0.75, @1, @1.25, @1.5, @1.75, @2, @2.5, @3];
}

- (void)selectSpeed:(NSNumber *)speed {
    if (![self.speeds containsObject:speed]) return;
    SPTPlayerOptionOverrides *options = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
    [options setPlaybackSpeed:speed];
    id<SPTPlayer> player = _player;
    if (!self.hasCurrentPlayer) return;
    if ([player respondsToSelector:@selector(setOptions:loggingParams:)]) [player setOptions:options loggingParams:nil];
    else if ([player respondsToSelector:@selector(setOptions:)]) [player setOptions:options];
}

- (NSURLSessionDataTask *)loadTimeline:(void (^)(SGREpisodeTimeline *))ready {
    if (!self.live) return nil;
    NSDictionary *headers = SGSpclientCurrentHeaders();
    if (!headers.count) { ready(nil); return nil; }
    NSString *address = [NSString stringWithFormat:@"https://spclient.wg.spotify.com/transcript-read-along/v2/episode/%@?format=json",
                         [_uri componentsSeparatedByString:@":"].lastObject];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:address]];
    request.allHTTPHeaderFields = headers;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    NSURLSessionDataTask *task = SGBoundedRequestTask(request, 0, ^(NSData *data, NSURLResponse *response, NSError *error) {
        BOOL ok = !error && [response isKindOfClass:NSHTTPURLResponse.class] && [(NSHTTPURLResponse *)response statusCode] == 200;
        SGREpisodeTimeline *timeline = ok ? [[SGREpisodeTimeline alloc] initWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ if (self.live) ready(timeline); });
    });
    [task resume];
    return task;
}
@end
