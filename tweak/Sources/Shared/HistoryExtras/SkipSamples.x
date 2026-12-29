#import "SkipSamples.h"
#import "HistoryRules.h"
#import "Core/SGDataRoot.h"
#import "Core/SGPrefs.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/PlaybackTools/Schedule.h"
#import "Shared/SongSnooze/SnoozeStore.h"
#import "Shared/SongSnooze/SongSnooze.h"
#import <mach/mach_time.h>
#import <objc/runtime.h>

NSNotificationName const SGSkipSamplesDidChange = @"SGSkipSamplesDidChange";

// The six newest outcomes for each of the last 512 songs across accounts.
// The ledger is separate from settings backups and the exportable play log.
enum { SkipSongLimit = 512 };
static dispatch_queue_t sampleQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifix.history.skips", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSURL *sampleFile(void) {
    return [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"SkipSamples.plist"];
}

static NSArray *samples;
static BOOL eraseFailed, installed;
static NSArray *readSamples(void) {
    if (eraseFailed) return nil;
    if (samples) return samples;
    NSURL *file = sampleFile();
    if (!file) return nil;
    NSError *error;
    NSArray *rows = [NSArray arrayWithContentsOfURL:file error:&error];
    if (!rows && [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError) rows = @[];
    if (rows.count > SkipSongLimit) return nil;
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class] || row.count != 6) return nil;
        for (NSString *field in @[@"key", @"uri", @"title", @"artist"])
            if (![row[field] isKindOfClass:NSString.class] || [row[field] length] > 512) return nil;
        if (!SGSnoozeSongURI(row[@"uri"]) || ![row[@"count"] isKindOfClass:NSNumber.class] ||
            ![row[@"bits"] isKindOfClass:NSNumber.class] || [row[@"count"] unsignedIntegerValue] > 6 ||
            [row[@"bits"] unsignedIntegerValue] > 63) return nil;
    }
    samples = rows;
    return rows;
}

NSArray<NSDictionary *> *SGHistorySkipSamples(NSString *accountKey) {
    if (!accountKey.length) return @[];
    if (!installed) return nil;
    __block NSArray *rows;
    dispatch_sync(sampleQueue(), ^{ rows = readSamples(); });
    if (!rows) return nil;
    NSMutableArray *matches = [NSMutableArray array];
    for (NSDictionary *row in rows) if ([row[@"key"] isEqual:accountKey]) [matches addObject:row];
    return matches;
}

static void recordSample(NSString *key, NSString *uri, NSString *title, NSString *artist, BOOL skipped) {
    if (!key.length || !title.length || title.length > 512 || artist.length > 512 || uri.length > 512) return;
    dispatch_async(sampleQueue(), ^{
        NSMutableArray *rows = [readSamples() mutableCopy];
        if (!rows) return;
        SGSkipWindow window = {0};
        for (NSUInteger i = 0; i < rows.count; i++) {
            NSDictionary *row = rows[i];
            if (![row[@"uri"] isEqual:uri] || ![row[@"key"] isEqual:key]) continue;
            window = (SGSkipWindow){[row[@"count"] unsignedIntValue], [row[@"bits"] unsignedIntValue]};
            [rows removeObjectAtIndex:i];
            break;
        }
        window = SGSkipAppend(window, skipped);
        [rows insertObject:@{@"key":key, @"uri":uri, @"title":title, @"artist":artist ?: @"",
                             @"count":@(window.count), @"bits":@(window.bits)} atIndex:0];
        if (rows.count > SkipSongLimit) [rows removeLastObject];
        NSURL *file = sampleFile();
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:rows format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        if (![NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil] ||
            ![data writeToURL:file options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]) return;
        samples = rows.copy;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:SGSkipSamplesDidChange object:nil];
        });
    });
}

static NSString *playbackID(SPTPlayerState *state) {
    id value = [state respondsToSelector:@selector(playbackId)] ? [state valueForKey:@"playbackId"] : nil;
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static double elapsed(void) {
    static mach_timebase_info_data_t timebase;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ mach_timebase_info(&timebase); });
    return (double)mach_continuous_time() * timebase.numer / timebase.denom / NSEC_PER_SEC;
}

static BOOL hidden(SPTPlayerTrack *track, NSString *uri) {
    if (SGSongBlocked(uri) || SGSongSnoozed(uri) ||
        SGSnoozeEntry(NSUserDefaults.standardUserDefaults, SGAccountScope.current.key, uri, NSDate.date)) return YES;
    if (SGFlag(SGKeyArtistBlock, NO)) {
        for (NSDictionary *artist in SGArtistsOfTrack(track)) {
            if (SGArtistBlocked(artist[SGArtistURI])) return YES;
            if (!SGFlag(SGKeyArtistBlockFeatured, NO)) break;
        }
    }
    return NO;
}

@interface SGHistorySampler : NSObject <SGPlayerStateObserver>
- (void)next:(id)player state:(SPTPlayerState *)state at:(double)command;
@end
static SGHistorySampler *sampler;

@implementation SGHistorySampler {
    SGAccountScope *_owner;
    uint64_t _epoch;
    NSString *_uri, *_playback, *_title, *_artist;
    SGPlayClock *_clock;
    double _duration, _command;
}

- (void)reset {
    _owner = nil;
    _uri = _playback = _title = _artist = nil;
    _epoch = 0;
    _duration = _command = 0;
    _clock = nil;
}

- (void)erase {
    [self reset];
    dispatch_async(sampleQueue(), ^{
        samples = nil;
        NSURL *file = sampleFile();
        NSError *error;
        eraseFailed = file && ![NSFileManager.defaultManager removeItemAtURL:file error:&error] &&
            !([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileNoSuchFileError);
    });
}

- (void)next:(id)player state:(SPTPlayerState *)state at:(double)command {
    if (!_clock || player != SGPublishedPlayer() || _owner != SGAccountScope.current ||
        _epoch != SGPlayerPublishedSourceEpoch() || SGPlayerPlaybackIsRemote() || !SGEnabled(SGKeyListeningStats) ||
        ![_uri isEqual:SGPresetTrackURI(state.track)] || SGPlayerClockRate(state) <= 0 || SGIsDJSession(state)) return;
    NSString *instance = playbackID(state);
    if ((_playback && instance && ![_playback isEqual:instance]) || hidden(state.track, _uri)) return;
    double position = SGPlayerClockPositionMs(state) / 1000.0;
    double outro = SGTrimForURI(_uri).lastObject.doubleValue;
    if (SGEarlyNext(position, state.duration, outro)) _command = command;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    id<SPTPlayer> source = nil;
    if (!SGCurrentPlayerPublication(state, &source)) return;
    SGAccountScope *account = SGAccountScope.current;
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    if (!account || !epoch || !source || SGPlayerPlaybackIsRemote() || !SGEnabled(SGKeyListeningStats)) {
        [self reset];
        return;
    }
    if (_owner != account || _epoch != epoch) [self reset];
    NSString *uri = SGPresetTrackURI(state.track);
    NSString *instance = playbackID(state);
    double at = elapsed(), wall = NSDate.date.timeIntervalSince1970;
    [_clock setPlaying:NO elapsed:at at:wall];
    BOOL changed = uri.length && (![_uri isEqual:uri] || (_playback && instance && ![_playback isEqual:instance]));
    if (changed) {
        if (_clock) {
            BOOL counted = SGPlayCounts(_clock.listenedSeconds, _duration);
            BOOL skipped = !counted && SGConfirmedNext(_command, at);
            if (counted || skipped) recordSample(account.key, _uri, _title, _artist, skipped);
        }
        [self reset];
        _owner = account;
        _epoch = epoch;
        _uri = [uri copy];
        if (!SGSnoozeSongURI(uri) || SGIsDJSession(state)) return;
        _clock = [SGPlayClock new];
    }
    if (!uri.length || !_clock) return;
    if (!_playback) _playback = [instance copy];
    if (state.duration > 0) _duration = state.duration;
    if (!_title.length) _title = [state.track.trackTitle copy];
    if (!_artist.length) _artist = [state.track.artistName copy];
    [_clock setPlaying:SGPlayerClockRate(state) > 0 elapsed:at at:wall];
}
@end

// Observe the same final Next command as PlaybackLog. A command alone is
// insufficient. The current player must publish a new occurrence within 5 s.
%hook SPTEsperantoPlayer
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    id<SPTPlayer> player = (id)self;
    SPTPlayerState *state = [player respondsToSelector:@selector(state)] ? player.state : nil;
    if (state) {
        double command = elapsed();
        dispatch_block_t note = ^{ [sampler next:player state:state at:command]; };
        if (NSThread.isMainThread) note();
        else dispatch_async(dispatch_get_main_queue(), note);
    }
    return %orig;
}
%end

%ctor {
    Class cls = objc_getClass("SPTEsperantoPlayer");
    if (class_getInstanceMethod(cls, NSSelectorFromString(@"skipToNextTrackWithOptions:track:loggingParams:"))) {
        %init;
        installed = YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        sampler = [SGHistorySampler new];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:sampler selector:@selector(erase) name:SGPlayLogDidEraseNotification object:nil];
        if (!installed) return;
        SGAddPlayerStateObserver(sampler);
        for (NSString *name in @[SGAccountDidChange, SGPlayerPlaybackLocationDidChangeNotification])
            [center addObserver:sampler selector:@selector(reset) name:name object:nil];
        [center addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            SGPrefsChanged();
            if (!SGEnabled(SGKeyListeningStats)) {
                if (NSThread.isMainThread) [sampler reset];
                else dispatch_async(dispatch_get_main_queue(), ^{ [sampler reset]; });
            }
        }];
    });
}
