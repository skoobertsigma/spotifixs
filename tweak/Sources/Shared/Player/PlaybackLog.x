// Mod Settings > AutoMix > Copy playback log (PlaybackLog.h): the player's state reports and commands, in a ring of
// lines on the main thread. The hooks only note what was asked and pass the command on as it is.
#import "Core/SGCore.h"
#import "Core/SGOptionalWork.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGAutoMixEngine.h"
#import "PlaybackLog.h"
#import "PlayerEvents.h"
#import "PlayerState.h"

enum { kLines = 200 };
// A command is put down to a cause named this long before it, and a change of state to a command this long before it.
static const CFTimeInterval kCauseFor = 1.5, kCommandFor = 3;
static NSString *const kNobody = @"the listener or Spotify's app";

typedef enum { kPause, kResume, kSkip, kSeek, kKinds } Kind;

// Main thread, all of them.
static NSMutableArray<NSString *> *sg_lines;
static NSString *sg_cause;
static CFAbsoluteTime sg_causeAt;
static CFAbsoluteTime sg_askedAt[kKinds];
static NSString *sg_askedBy[kKinds];

static void onMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

static NSString *keep(NSString *line, NSDate *at) {
    static NSDateFormatter *clock;
    if (!clock) {
        clock = [NSDateFormatter new];
        clock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        clock.dateFormat = @"HH:mm:ss.S";
    }
    if (!sg_lines) sg_lines = [NSMutableArray arrayWithCapacity:kLines + 1];
    [sg_lines addObject:[NSString stringWithFormat:@"%@ %@", [clock stringFromDate:at], line]];
    if (sg_lines.count > kLines) [sg_lines removeObjectsInRange:NSMakeRange(0, sg_lines.count - kLines)];
    return sg_lines.lastObject;
}

// Only fixed AutoMix/DJ steps go to disk. The serial queue reads the previous launch before its first write.
static NSString *sg_previousMix;
static dispatch_queue_t mixLogQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotifix.playback.transitions", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

static void mixLog(NSString *step) {
    static NSURL *file;
    static NSMutableArray<NSString *> *steps;
    if (!steps) {
        steps = [NSMutableArray array];
        NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        file = [base URLByAppendingPathComponent:@"spotifix-transition.log"];
        NSString *previous = file ? [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil] : nil;
        if (previous.length && previous.length <= 2048) dispatch_async(dispatch_get_main_queue(), ^{ sg_previousMix = previous; });
    }
    if (!step || !file) return;
    [steps addObject:step];
    if (steps.count > 12) [steps removeObjectAtIndex:0];
    NSData *data = [[steps componentsJoinedByString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding];
    [data writeToURL:file options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
}

void SGPlaybackTransition(NSString *step) {
    onMain(^{
        NSString *line = keep(step, NSDate.date);
        dispatch_async(mixLogQueue(), ^{ mixLog(line); });
    });
}

void SGPlaybackNote(NSString *line) {
    if (!line.length) return;
    NSDate *at = NSDate.date;
    onMain(^{ keep(line, at); });
}

void SGPlaybackCause(NSString *who) {
    CFAbsoluteTime at = CFAbsoluteTimeGetCurrent();
    onMain(^{
        sg_cause = who;
        sg_causeAt = at;
    });
}

static NSString *titleOf(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return nil;
    NSString *title = ((SPTPlayerTrack *)track).trackTitle;
    return [title isKindOfClass:NSString.class] && title.length ? [NSString stringWithFormat:@"\"%@\"", title] : SGURIString(((SPTPlayerTrack *)track).URI);
}

// A command sent to the player, and who sent it: a cause named just before (SGPlaybackCause), else the listener (or
// Spotify's own app, which sends through the same player).
static void asked(Kind kind, NSString *what, id track) {
    CFAbsoluteTime at = CFAbsoluteTimeGetCurrent();
    NSDate *date = NSDate.date;
    onMain(^{
        NSString *who = sg_cause && fabs(at - sg_causeAt) < kCauseFor ? [@"Spotifix: " stringByAppendingString:sg_cause] : kNobody;
        if (who != kNobody) sg_cause = nil;
        sg_askedAt[kind] = at;
        sg_askedBy[kind] = who;
        NSString *to = titleOf(track);
        keep([NSString stringWithFormat:@"%@%@, asked by %@", what, to ? [@" to " stringByAppendingString:to] : @"", who], date);
    });
}

// The last command of `kind` when it came within kCommandFor, for a change of state that follows it.
static NSString *askedText(Kind kind, CFAbsoluteTime now) {
    if (!sg_askedBy[kind] || now - sg_askedAt[kind] > kCommandFor) return nil;
    return [NSString stringWithFormat:@"%.1f s after %@ asked", now - sg_askedAt[kind], sg_askedBy[kind]];
}

static NSString *networkText(void) {
    SGNetworkPath path = SGOptionalWorkPath();
    if (!path.known) return @"not known yet";
    if (!path.satisfied) return @"none";
    return path.constrained ? @"Low Data Mode" : path.expensive ? @"cellular or a hotspot" : @"unmetered (Wi-Fi)";
}

@interface SGPlaybackLogObserver : NSObject <SGPlayerStateObserver>
@end

@implementation SGPlaybackLogObserver {
    SPTPlayerState *_last;
    NSString *_track;
    BOOL _paused, _playing, _loading, _buffering;
    SGAutoMixPhase _phase;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    if (phase != _phase) {
        if (phase == SGAutoMixMixing) SGPlaybackTransition(@"AutoMix is blending");
        if (_phase == SGAutoMixMixing) SGPlaybackTransition(@"AutoMix left the blend");
        _phase = phase;
    }
    NSString *track = SGURIString(state.track.URI);
    BOOL buffering = [state respondsToSelector:@selector(isBuffering)] && state.isBuffering;
    NSDate *date = NSDate.date;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!_last) {
        keep([NSString stringWithFormat:@"first report: %@ %@ at %.1f s%@%@", state.isPaused ? @"paused on" : state.isPlaying ? @"playing" : @"stopped at",
              titleOf(state.track) ?: @"nothing", state.position, state.isLoading ? @", loading" : @"", buffering ? @", buffering" : @""], date);
    } else {
        if (track && ![track isEqualToString:_track ?: @""]) {
            // Spotify's clock of the song before when the next came: what the listener heard of it, less what AutoMix
            // still holds of its end (the engine's lead, 0 while it passes the sound as it is).
            double held = SGAutoMixEngineLeadSeconds();
            double left = _last.duration - _last.position - held;
            NSString *skip = askedText(kSkip, now), *why;
            if (skip) why = [@"a skip, " stringByAppendingString:skip];
            else if (left < 3) why = @"the song ended";
            else why = [NSString stringWithFormat:@"nothing asked for it: Spotify's player moved on by itself with %.0f s of the song left", left];
            keep([NSString stringWithFormat:@"next: %@ after %@ (%@)%@", titleOf(state.track) ?: track, titleOf(_last.track) ?: @"nothing", why,
                  held >= 0.5 ? [NSString stringWithFormat:@"; AutoMix plays the %.1f s it holds of the song before first", held] : @""], date);
        }
        if (state.isPaused != _paused) {
            NSString *by = askedText(state.isPaused ? kPause : kResume, now)
                ?: [NSString stringWithFormat:@"nothing asked for it: Spotify's player %@ by itself", state.isPaused ? @"paused" : @"went on"];
            keep([NSString stringWithFormat:@"Spotify %@ at %.1f s (%@)", state.isPaused ? @"paused" : @"plays again", state.position, by], date);
        }
        if (state.isPlaying != _playing) keep(state.isPlaying ? @"Spotify has something to play" : @"Spotify stopped: nothing to play", date);
        if (state.isLoading != _loading) keep(state.isLoading ? @"Spotify loading (waiting for the song's audio)" : @"Spotify done loading", date);
        if (buffering != _buffering) keep(buffering ? @"Spotify buffering (its audio ran out)" : @"Spotify done buffering", date);
    }
    _last = state;
    _track = track;
    _paused = state.isPaused;
    _playing = state.isPlaying;
    _loading = state.isLoading;
    _buffering = buffering;
}

@end

NSString *SGPlaybackLog(void) {
    SPTPlayerState *state = SGPlayerState();
    NSString *now = state ? [NSString stringWithFormat:@"%@ %@ at %.1f s", state.isPaused ? @"paused on" : @"playing", titleOf(state.track) ?: @"nothing",
                                                       state.position]
                          : @"no report from the player yet";
    NSString *head = [NSString stringWithFormat:@"Spotifix playback log: the last %d events this session. Now %@; AutoMix %@. A pause "
                      "or skip with \"nothing asked for it\" was Spotify's own; \"asked by the listener or Spotify's app\" came through "
                      "Spotify's player; \"Spotifix: …\" names the mod's feature.\n", kLines, now, SGAutoMixEngineOn() ? @"on" : @"off"];
    NSString *report = [head stringByAppendingString:sg_lines.count ? [sg_lines componentsJoinedByString:@"\n"] : @"(nothing yet)"];
    if (sg_previousMix.length)
        report = [report stringByAppendingFormat:@"\n\nLast saved transition steps from an earlier launch (times from that launch)\n%@", sg_previousMix];
    return report;
}

// The commands, as they come in: passed on as they are.
%hook SPTEsperantoPlayer
- (id)pause:(id)options {
    asked(kPause, @"pause", nil);
    return %orig;
}
- (id)resume:(id)options {
    asked(kResume, @"resume", nil);
    return %orig;
}
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    asked(kSkip, @"skip ahead", track);
    return %orig;
}
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    asked(kSkip, @"skip back", track);
    return %orig;
}
// Every seek reaches one of these once (PlayerEvents.h).
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator {
    if (!SGPlayerSeeksThroughIngested()) asked(kSeek, [NSString stringWithFormat:@"seek %@ %.1f s", relative ? @"by" : @"to", position], nil);
    return %orig;
}
- (id)seekTo:(double)position relative:(long long)relative options:(id)options creatorTimestampPositionMs:(double)creator ingestedTimestampPositionMs:(double)ingested {
    asked(kSeek, [NSString stringWithFormat:@"seek %@ %.1f s", relative ? @"by" : @"to", position], nil);
    return %orig;
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTEsperantoPlayer"]);
    dispatch_async(mixLogQueue(), ^{ mixLog(nil); });
    dispatch_async(dispatch_get_main_queue(), ^{
        static SGPlaybackLogObserver *observer;
        observer = [SGPlaybackLogObserver new];
        SGAddPlayerStateObserver(observer);
        // The network as Core's path monitor reports it, once something has started it (AutoMix, lyrics, artwork): only
        // the changes, never starting it from here.
        // Posted from the path monitor's queue: never queue:mainQueue (AGENTS.md), so it hops to main itself.
        [NSNotificationCenter.defaultCenter addObserverForName:SGOptionalWorkPathChanged object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                static NSString *last;
                NSString *network = networkText();
                if ([network isEqualToString:last ?: @""]) return;
                last = network;
                keep([@"network: " stringByAppendingString:network], NSDate.date);
            });
        }];
    });
}
