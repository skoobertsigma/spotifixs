// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "Core/SGCore.h"
#import "Core/SGFileHash.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SGPlayerClock.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "SGShaderPort.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "SGPortNativeCard.h"
#import "SGPortCinemaCard.h"
#import "SGPortCards.h"
#import "SGPortCardMotion.h"
#import "SGPortTrace.h"
#import "SGPortCue.h"
#import "SGPortPerformance.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import <MediaPlayer/MediaPlayer.h>

static NSString *const owner = @"clover";
static SGPortShader *selected;
static NSString *trackURI, *published;
static SGPortNativeCard *nativeCards;
static SGPortCinemaCard *cinemaCard;
static UIImage *webImage;
static SGPortCueClock cueClock, cardClock;
static NSInteger cueDelay;
static NSUInteger timeline;
static NSString *cardNamespace;
static NSArray *nativeKey;
static NSString *readingTag, *translatedTrack, *translatedLanguage;
static __weak NSArray *translatedLines;
static NSUInteger translatedRevision;
static BOOL automaticTranslation;
static UIImage *fallbackCover;
static SGShaderPortFeed *movieFeed;
static BOOL movieReducedMotion;
static BOOL waitingForMovie, readingPoster, resigned;
static NSUInteger generation;
static NSUInteger artworkChecks;
static dispatch_source_t cue;
static dispatch_queue_t previewQueue;

@interface SGPortArtworkDelivery : NSObject
@property (nonatomic, copy) SGPortCardImageRequest request;
@property (nonatomic, copy) BOOL (^current)(void);
@property (nonatomic) NSURL *movie;
@property (nonatomic) UIImage *preview;
@property (nonatomic) CGSize previewSize;
@property (nonatomic, copy) SGLyricsCardOverlay overlay;
@property (nonatomic) SGPortTrace *trace;
@end
@implementation SGPortArtworkDelivery
@end
static SGPortArtworkDelivery *delivery;
static NSProgress *offerToken;

static void update(void) API_AVAILABLE(ios(26.0));

static BOOL canAnimate(SPTPlayerState *state);

BOOL SGShaderPortNeedsLockLyrics(void) {
    if (cinemaCard || webImage)
        return !SGCloverPaused() && selected == SGShaderPortLockPick() &&
            canAnimate(SGPlayerState()) && SGFlag(SGKeyShaderPortCardTrace, NO);
    if (!nativeCards || nativeCards.coverOnly || SGCloverPaused() ||
        selected != SGShaderPortLockPick()) return NO;
    return SGPlayerClockRate(SGPlayerState()) > 0;
}

static void stopCue(void) {
    if (cue) dispatch_source_cancel(cue);
    cue = nil;
}

static void wakeAfter(NSTimeInterval seconds) API_AVAILABLE(ios(26.0)) {
    if (!cue) {
        cue = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(cue, ^{ update(); });
        dispatch_activate(cue);
    }
    dispatch_source_set_timer(cue, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)),
                              DISPATCH_TIME_FOREVER, NSEC_PER_MSEC * 25);
}

static void retireOffer(void) {
    [offerToken cancel];
    offerToken = nil;
    delivery = nil;
    nativeKey = nil;
    published = nil;
}

static void clearOffer(void) {
    SGNowPlayingSetExtras(owner, nil, nil);
#if SG_DRIVER
    if (published) SGLog(@"shader port: cleared 3:4 artwork offer");
#endif
    retireOffer();
    SGShaderPortSetLockOverride(NO);
}

static UIImage *previewImage(UIImage *image, CGSize size) {
    if (!isfinite(size.width) || !isfinite(size.height) ||
        size.width < 1 || size.height < 1 || size.width > 2048 || size.height > 2048 ||
        CGSizeEqualToSize(image.size, size)) return image;
    CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
    CGSize filled = CGSizeMake(image.size.width * scale, image.size.height * scale);
    CGRect rect = CGRectMake((size.width - filled.width) * .5, (size.height - filled.height) * .5, filled.width, filled.height);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) { [image drawInRect:rect]; }];
}

static void requestPreview(SGPortArtworkDelivery *job, CGSize size, void (^done)(UIImage *)) {
    if (!job || !job.current()) { done(nil); return; }
    dispatch_async(previewQueue, ^{
        if (!job.current()) { done(nil); return; }
        if (job.preview && CGSizeEqualToSize(job.previewSize, size)) { done(job.preview); return; }
        job.request(job.current, ^(UIImage *image) {
            if (!image || !job.current()) { done(nil); return; }
            dispatch_async(previewQueue, ^{
                if (!job.current()) { done(nil); return; }
                UIImage *preview = CGSizeEqualToSize(job.previewSize, size) ? job.preview : nil;
                if (!preview) {
                    preview = previewImage(image, size);
                    if (size.width >= 1 && size.height >= 1 && size.width * size.height <= 1024 * 1024) {
                        job.preview = preview;
                        job.previewSize = size;
                    }
                }
                done(job.current() ? preview : nil);
            });
        });
    });
}

static void requestCardMovie(SGPortArtworkDelivery *job, void (^done)(NSURL *)) {
    if (!job || !job.current()) { done(nil); return; }
    job.request(job.current, ^(UIImage *image) {
        if (!image.CGImage || !job.current()) { done(nil); return; }
        SGMotionMakeFile(job.movie, NO, ^BOOL(NSURL *stage) {
            if (!job.current()) return NO;
            if (job.trace && [job.trace writeFile:stage artwork:image.CGImage motion:job.overlay current:job.current]) return YES;
            if (job.overlay && job.current() && SGLyricsClipWriteCardLoop(stage, image.CGImage, job.overlay, job.current)) return YES;
            return job.current() && SGLyricsClipWriteWithLayout(stage, image.CGImage, NULL, nil, nil, nil, nil,
                SGPortCardCanvas(), SGLyricsClipStill, SGLyricsClipLeft, job.current);
        }, ^(BOOL ready) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (job.current()) selected.clipStatus = ready ? SGL(@"clover.lock.card", @"Card ready")
                    : SGL(@"clover.lock.encoding", @"Card encoding failed");
            });
            done(ready && job.current() ? job.movie : nil);
        });
    });
}

static SGPortCardImageRequest readyImage(UIImage *image) {
    return ^(BOOL (^current)(void), void (^reply)(UIImage *)) { reply(current() ? image : nil); };
}

static void offerCard(NSURL *file, SGPortCardImageRequest request, NSString *identifier, NSUInteger round,
                      SGLyricsCardOverlay overlay, SGPortTrace *trace) API_AVAILABLE(ios(26.0)) {
    if (SGCloverPaused() || !request || round != generation || selected != SGShaderPortLockPick() ||
        [published isEqualToString:identifier] || ![trackURI isEqual:SGURIString(SGPlayerState().track.URI)]) return;
    NSString *title = SGPlayerState().track.trackTitle;
    if (!title.length) return;
    retireOffer();
    NSProgress *token = offerToken = [NSProgress discreteProgressWithTotalUnitCount:1];
    SGPortArtworkDelivery *job = delivery = [SGPortArtworkDelivery new];
    job.current = ^BOOL{ return !token.cancelled && !SGCloverPaused(); };
    job.request = request;
    job.overlay = overlay;
    job.trace = trace;
    job.movie = file ?: SGMotionCardFile(identifier);
    __weak SGPortArtworkDelivery *weak = job;
    BOOL card = selected.lockStyle != nil;
    SGShaderPortSetLockOverride(YES);
    MPMediaItemAnimatedArtwork *art = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:identifier
        previewImageRequestHandler:^(CGSize size, void (^done)(UIImage *)) {
            requestPreview(weak, size, done);
        } videoAssetFileURLRequestHandler:^(CGSize size, void (^done)(NSURL *)) {
            SGPortArtworkDelivery *active = weak;
            if (card) requestCardMovie(active, done);
            else done(active && active.current() ? active.movie : nil);
        }];
    SGNowPlayingSetExtras(owner, @{MPNowPlayingInfoProperty3x4AnimatedArtwork: art}, title);
    published = identifier;
#if SG_DRIVER
    SGLog(@"shader port: offered 3:4 artwork for %@", selected.identifier);
#endif
    selected.clipStatus = selected.lockStyle ? SGL(@"clover.lock.card", @"Card ready") : SGL(@"clover.lock.clip", @"Clip ready");
}

static void offer(NSURL *file, SGPortCardImageRequest request, NSString *identifier, NSUInteger round) API_AVAILABLE(ios(26.0)) {
    offerCard(file, request, identifier, round, nil, nil);
}

static void cancelWork(void) {
    generation++;
    stopCue();
    SGShaderPortCancelLockClip();
    if (waitingForMovie) movieFeed = nil;
    waitingForMovie = readingPoster = NO;
}

static void resetTrack(SGPortShader *pick, NSString *uri) {
    cancelWork();
    nativeCards = nil;
    cinemaCard = nil;
    webImage = nil;
    SGPortCardsReset();
    cueClock = (SGPortCueClock){0};
    cardNamespace = nil;
    translatedLines = nil;
    translatedTrack = translatedLanguage = readingTag = nil;
    if (pick && SGShaderPortLockOverride()) {
        retireOffer();
        SGNowPlayingClearExtrasForTrack(owner, SGPlayerState().track.trackTitle);
    } else clearOffer();
    selected.clipStatus = nil;
    selected = pick;
    trackURI = uri;
    artworkChecks = 0;
    fallbackCover = nil;
    movieFeed = nil;
}

static void updateMovie(SPTPlayerTrack *track, BOOL foreground) API_AVAILABLE(ios(26.0)) {
    if (selected.builtInPrism && movieFeed) return;
    SGShaderPortFeed *snapshot = selected.builtInPrism ? [SGShaderPortFeed new] :
        [SGShaderPortCurrentFeed() movieSnapshotForURI:trackURI
        labels:[SGShaderPortFeed labelsForTrack:track] replacing:movieFeed];
    if (!snapshot) return;
    movieFeed = snapshot;
    movieReducedMotion = UIAccessibilityIsReduceMotionEnabled();
    waitingForMovie = YES;
    NSUInteger round = ++generation;
    SGShaderPortLockClip(selected, snapshot, foreground, ^(NSURL *file) {
        if (round != generation) return;
        if (!file) {
            waitingForMovie = NO;
            clearOffer();
            return;
        }
        readingPoster = YES;
        selected.clipStatus = SGL(@"clover.lock.preview", @"Preparing preview…");
        SGMotionPoster(file, ^(UIImage *image) {
            if (round != generation) return;
            waitingForMovie = readingPoster = NO;
            if (!image) {
                selected.clipStatus = SGL(@"clover.lock.preview_failed", @"Preview failed");
                clearOffer();
                return;
            }
            offer(file, readyImage(image), [@"shaders-" stringByAppendingString:file.lastPathComponent], round);
        });
    });
}

static UIImage *coverFor(SPTPlayerTrack *track) {
    SGShaderPortFeed *feed = SGShaderPortCurrentFeed();
    UIImage *cover = [trackURI isEqual:feed.trackURI] ? feed.artwork : nil;
    if (cover) return cover;
    if (fallbackCover) return fallbackCover;
    NSDictionary *info = MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo;
    MPMediaItemArtwork *art = info[MPMediaItemPropertyArtwork];
    if ([track.trackTitle isEqual:info[MPMediaItemPropertyTitle]] &&
        [track.artistName isEqual:info[MPMediaItemPropertyArtist]] && [art isKindOfClass:MPMediaItemArtwork.class])
        fallbackCover = [art imageWithSize:CGSizeMake(480, 480)];
    return fallbackCover;
}

static void syncTranslation(NSString *track, NSArray *lines, BOOL reload) API_AVAILABLE(ios(26.0)) {
    if (!lines.count) {
        translatedLines = nil;
        return;
    }
    NSString *language = SGLyricsGeminiLanguage();
    BOOL automatic = SGRAutoTranslationEnabled();
    BOOL fresh = translatedLines != lines || ![translatedLanguage isEqual:language] || ![translatedTrack isEqual:track] ||
                 automatic != automaticTranslation;
    if (!fresh && !reload) return;
    NSUInteger revision = SGRAutoTranslationRevision();
    fresh = fresh || translatedRevision != revision;
    translatedRevision = revision;
    automaticTranslation = automatic;
    translatedTrack = track;
    translatedLanguage = language;
    translatedLines = lines;
    NSUInteger round = generation;
    BOOL (^current)(void) = ^BOOL{
        return round == generation && translatedLines == lines && [track isEqual:SGKaraokePlayingTrack()] &&
            lines == SGKaraokeLinesForTrack(track) && [language isEqual:SGLyricsGeminiLanguage()] &&
            revision == translatedRevision && automatic == SGRAutoTranslationEnabled() &&
            selected == SGShaderPortLockPick() && !SGCloverPaused();
    };
    void (^loaded)(void) = ^{ if (current()) update(); };
    if (fresh && automatic) SGRAutoTranslateWithoutView(track, lines, current, loaded);
    else SGLyricsLoadTranslation(track, language, lines, current, loaded);
}

static void offerNativeCard(SPTPlayerTrack *track, NSString *song, NSArray<SGKaraokeLine *> *lines,
                            NSInteger index, BOOL resting) API_AVAILABLE(ios(26.0)) {
    SGKaraokeLine *under = nil;
    SGKaraokeLine *line = resting ? nil : SGLyricsShownLine(song, lines, index, &under);
    SGKaraokeLine *next = SGLyricsShownLine(song, lines, index + 1, NULL);
    SGKaraokeLine *previous = SGLyricsShownLine(song, lines, resting ? index : index - 1, NULL);
    NSString *words = line ? SGKaraokeLineText(line) : nil;
    NSString *translation = line ? SGLyricsShownTranslation(lines[index]) : nil;
    if (!translation.length && under) translation = SGKaraokeLineText(under);
    NSString *following = next ? SGKaraokeLineText(next) : nil;
    if (!words.length && !following.length) {
        words = track.trackTitle;
        translation = track.artistName;
    }
    SGPortCardCueText *text = [[SGPortCardCueText alloc] initWithLine:words translation:translation next:following
        previous:previous ? SGKaraokeLineText(previous) : nil index:index + 1 count:lines.count
        timeMs:line ? lines[index].start : -1 nextTimeMs:next ? lines[index + 1].start : -1];
    NSArray *key = nativeCards.coverOnly ? @[cardNamespace] :
        @[cardNamespace, readingTag, text.line, text.translation, text.next, text.previous, @(text.index), @(text.count), @(text.timeMs), @(text.nextTimeMs)];
    if ([nativeKey isEqualToArray:key]) return;
    NSData *bytes = [NSJSONSerialization dataWithJSONObject:key options:0 error:nil];
    if (!bytes) return;
    NSString *identifier = [@"clover-native-" stringByAppendingString:SGDataSHA256(bytes)];
    if ([published isEqual:identifier]) return;
    offer(nil, [nativeCards requestForIdentifier:identifier cue:text], identifier, generation);
    if ([published isEqual:identifier]) nativeKey = key;
}

static SGPortCueClock sampleCardClock(SPTPlayerState *state) {
    return (SGPortCueClock){SGPlayerClockPositionMs(state), CACurrentMediaTime(), SGPlayerClockRate(state)};
}

static void updateCard(SPTPlayerState *state, SGPortCueClock clock) API_AVAILABLE(ios(26.0)) {
    BOOL playing = clock.rate > 0;
    BOOL foreground = !resigned && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    UIImage *cover = coverFor(state.track);
    BOOL dim = SGFlag(SGKeyLockScreenDimArtwork, NO);
    if (!nativeCards || nativeCards.cover != cover || nativeCards.dimArtwork != dim) {
        nativeCards = [[SGPortNativeCard alloc] initWithStyle:selected.lockStyle cover:cover dimArtwork:dim
            title:state.track.trackTitle artist:state.track.artistName album:[state.track.metadata[@"album_title"] description]];
        cardNamespace = NSUUID.UUID.UUIDString;
    }
    if (nativeCards.coverOnly) {
        stopCue();
        offerNativeCard(state.track, nil, nil, -1, YES);
        return;
    }
    readingTag = SGLyricsShownLineTag();
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (track && !lines && !SGKaraokeLooking(track)) {
        if (foreground) SGKaraokeRequestLyrics(track);
        else if (playing) {
            // All player observers must finish changing the lyric visit before it owns a request.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (SGShaderPortNeedsLockLyrics() && [track isEqual:SGKaraokePlayingTrack()] &&
                    !SGKaraokeLooking(track) && !SGKaraokeLinesForTrack(track)) SGKaraokeRequestLyrics(track);
            });
        }
    }
    if (SGKaraokePublishedTiming(lines) == SGKaraokeTimingNone) {
        translatedLines = nil;
        stopCue();
        offerNativeCard(state.track, nil, nil, -1, YES);
        return;
    }
    // An unknown sample has no deadline. A valid sample can still precede
    // the first line after the lyric offset is applied.
    if (clock.positionMs < 0) {
        stopCue();
        if (!published) offerNativeCard(state.track, nil, nil, -1, YES);
        return;
    }
    syncTranslation(track, lines, NO);
    NSInteger position = clock.positionMs - SGKaraokeDelayMs();
    NSInteger index = SGKaraokePublishedInterval(lines, position).index;
    SGKaraokeLine *line = index >= 0 ? lines[index] : nil;
    SGKaraokeLine *next = index + 1 < (NSInteger)lines.count ? lines[index + 1] : nil;
    SGPortCue timing = SGPortCueAt(position, line != nil, line ? SGKaraokeSungEnd(line) : 0, next != nil, next.start, SGKaraokeBreakMs);
    if (playing && timing.delayMs > 0)
        wakeAfter(MAX(.05, (timing.delayMs + 5.) / (1000. * clock.rate)));
    else stopCue();
    offerNativeCard(state.track, track, lines, index, timing.resting);
}

static BOOL canAnimate(SPTPlayerState *state) {
    return SGPlayerClockRate(state) > 0 && SGEnabled(SGKeyShaderPortCardMotion) &&
           !UIAccessibilityIsReduceMotionEnabled() &&
           NSProcessInfo.processInfo.thermalState == NSProcessInfoThermalStateNominal;
}

// Only schedule changes of artwork, never a timer or Now Playing update per
// word. Sampling the clock again on every wake handles seeks and late timers.
static SGPortTrace *traceForState(SPTPlayerState *state, BOOL enabled) API_AVAILABLE(ios(26.0)) {
    if (!enabled) {
        cueClock = (SGPortCueClock){0};
        stopCue();
        return nil;
    }
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (track && !lines && !SGKaraokeLooking(track)) {
        // The source can be later in this same playback notification.
        NSUInteger round = generation;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (round != generation || !selected || selected != SGShaderPortLockPick() || SGCloverPaused() ||
                !canAnimate(SGPlayerState()) || !SGFlag(SGKeyShaderPortCardTrace, NO) ||
                ![track isEqual:SGKaraokePlayingTrack()] ||
                SGKaraokeLooking(track) || SGKaraokeLinesForTrack(track)) return;
            SGKaraokeRequestLyrics(track);
        });
    }
    BOOL estimates = SGFlag(SGKeyLyricsSimulateWords, NO);
    SGKaraokeTiming timing = SGKaraokePublishedTiming(lines);
    if (!lines.count || timing == SGKaraokeTimingNone || (timing == SGKaraokeTimingLine && !estimates)) {
        cueClock = (SGPortCueClock){0};
        stopCue();
        return nil;
    }

    NSInteger position = SGKaraokePositionMs(), delay = SGKaraokeDelayMs();
    double now = CACurrentMediaTime(), rate = SGPlayerClockRate(state);
    if (!cueClock.sampledAt || rate != cueClock.rate || delay != cueDelay ||
        SGPortCueMoved(cueClock, now, position)) {
        // A seek within this very line needs a different movie, even when
        // returning to the same words or resuming after a pause.
        timeline++;
    }
    cueClock = (SGPortCueClock){position, now, rate};
    cueDelay = delay;
    if (position < 0) { stopCue(); return nil; }
    position -= delay;
    NSInteger index = SGKaraokePublishedInterval(lines, position).index;
    SGKaraokeLine *line = index >= 0 ? lines[index] : nil;
    SGKaraokeLine *next = index + 1 < (NSInteger)lines.count ? lines[index + 1] : nil;
    // A backing voice can keep the current lead through the next start.
    NSInteger handoff = next ? MAX(next.start, line ? SGKaraokeSungEnd(line) : 0) : -1;
    SGPortTrace *trace = [[SGPortTrace alloc] initWithLine:line nextLead:handoff
        clock:(SGPortCueClock){position, now, rate} estimates:estimates];
    double seconds = SGPortTraceWake(position, rate, handoff, trace ? trace.sliceEndMs : -1);
    if (seconds > 0) wakeAfter(MAX(.03, seconds + .005));
    else stopCue();
    return trace;
}

static void updateCinemaCard(SPTPlayerState *state) API_AVAILABLE(ios(26.0)) {
    BOOL web = SGPortUsesWebLayout(selected);
    UIImage *cover = selected.cinemaPoster ? nil : coverFor(state.track);
    SGPortCardImageRequest request;
    NSString *theme = nil;
    if (web) {
        UIImage *image = SGPortCardFor(selected, cover, ^{ update(); });
        if (image && image != webImage) {
            webImage = image;
            cardNamespace = NSUUID.UUID.UUIDString;
        }
        if (!webImage) {
            stopCue();
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
                selected.clipStatus = @"Waiting for foreground";
            return;
        }
        request = readyImage(webImage);
    } else {
        if (!cinemaCard || cinemaCard.cover != cover) {
            cinemaCard = [[SGPortCinemaCard alloc] initWithStyle:selected.lockStyle cover:cover];
            cardNamespace = NSUUID.UUID.UUIDString;
        }
        theme = cinemaCard.motionTheme;
        request = cinemaCard.artworkRequest;
    }

    BOOL animate = canAnimate(state);
    SGPortTrace *trace = traceForState(state, animate && SGFlag(SGKeyShaderPortCardTrace, NO));
    BOOL moving = animate && theme.length;
    // Every instrumental break reuses one clean background for this track.
    NSString *identifier = [NSString stringWithFormat:@"clover-card-%@-%d-%lu-%@", cardNamespace,
        moving, (unsigned long)(trace ? timeline : 0), trace.identity ?: @"art"];
    if ([published isEqual:identifier]) return;
    SGLyricsCardOverlay overlay = nil;
    if (moving) {
        CGFloat offset = trace ? (MAX(0, cueClock.positionMs) % SGLyricsCardLoopMs) / (CGFloat)SGLyricsCardLoopMs : 0;
        overlay = ^(CGContextRef context, CGFloat phase) {
            CGFloat t = phase + offset;
            SGPortDrawCardMotion(context, theme.UTF8String, t - floor(t));
        };
    }
    offerCard(nil, request, identifier, generation, overlay, trace);
}

static void update(void) {
    SGPortShader *pick = SGShaderPortLockPick();
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    if (!pick || SGCloverPaused() || !uri.length || !state.track.trackTitle.length) {
        if (selected) resetTrack(nil, nil);
        return;
    }
    BOOL cinema = pick.cinemaCard || SGPortUsesWebLayout(pick);
    // Imported movies include Reduce Motion in their cache key. Retire a stale clip even
    // while paused or in the background, before the same-track feed can skip the lookup.
    BOOL motionChanged = !cinema && !pick.lockStyle && !pick.builtInPrism && (movieFeed || published) &&
        movieReducedMotion != UIAccessibilityIsReduceMotionEnabled();
    if (pick != selected || ![uri isEqual:trackURI] || motionChanged || (cinema && nativeCards) || (!cinema && webImage))
        resetTrack(pick, uri);
    BOOL foreground = !resigned && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!foreground && !pick.lockStyle && !pick.builtInPrism) {
        if (!published) clearOffer();
        return;
    }
    if (pick.lockStyle) cardClock = sampleCardClock(state);
    if (![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork]) {
        if (waitingForMovie || nativeCards || cinemaCard || webImage || published || SGShaderPortLockOverride()) {
            resetTrack(pick, uri);
            clearOffer();
        }
        pick.clipStatus = SGL(@"clover.lock.support", @"Waiting for 3:4 artwork support");
        if (foreground && artworkChecks++ < 6) wakeAfter(1);
        else stopCue();
        return;
    }
    if (cinema) updateCinemaCard(state);
    else if (pick.lockStyle) updateCard(state, cardClock);
    else {
        stopCue();
        if (!state.isPlaying || state.isPaused) {
            if (waitingForMovie && !readingPoster) cancelWork();
            if (!published && !waitingForMovie) {
                clearOffer();
                pick.clipStatus = SGL(@"clover.lock.playback", @"Waiting for playback");
            }
            return;
        }
        updateMovie(state.track, foreground);
    }
}

API_AVAILABLE(ios(26.0))
@interface SGShaderLockObserver : NSObject <SGPlayerStateObserver>
@end
@implementation SGShaderLockObserver
- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!selected.lockStyle || ![SGURIString(state.track.URI) isEqual:trackURI]) return;
    // Losing or recovering a position overrides the seek tolerance, even
    // when playback stays at the same rate and returns at time zero.
    SGPortCueClock sample = sampleCardClock(state);
    if (sample.rate != cardClock.rate || SGPortCueMoved(cardClock, sample.sampledAt, sample.positionMs)) update();
    else cardClock = sample;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (selected || SGShaderPortOn()) {
        update();
    }
}
@end


__attribute__((constructor)) static void installLockScreen(void) {
    if (@available(iOS 26.0, *)) {
        // Older Spotifix builds used Retrine's built-in ID for the Sleeve card.
        // Migrate once so choosing the original synced lyrics later stays sticky.
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *migrated = @"spotifyglass.shaderport.lockscreen.sleeveMigrated";
        if (![defaults boolForKey:migrated]) {
            if ([[defaults stringForKey:SGKeyShaderPortLockScreen] isEqual:@"builtin:lyrics"])
                [defaults setObject:@"album:Sleeve" forKey:SGKeyShaderPortLockScreen];
            [defaults setBool:YES forKey:migrated];
        }
        previewQueue = dispatch_queue_create("spotifyglass.clover.preview",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
        static SGShaderLockObserver *observer;
        observer = [SGShaderLockObserver new];
        SGAddPlayerStateObserver(observer);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification]) {
            [center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (resigned) return;
                resigned = YES;
                if (!selected || selected.lockStyle) return;
                cancelWork();
                if (selected.builtInPrism && !published) { update(); return; }
                if (!published) {
                    clearOffer();
                    selected.clipStatus = SGL(@"clover.lock.foreground", @"Waiting for foreground");
                }
            }];
        }
        for (NSString *name in @[NSUserDefaultsDidChangeNotification, SGLyricsReadingsDidChangeNotification,
                                 SGLyricsAIResultDidChangeNotification, SGLyricsLanguageDidChangeNotification,
                                 SGLyricsTranslationSavedNotification, SGLyricsTranslationsDidChangeNotification,
                                 SGRAutoTranslationDidChangeNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!nativeCards) return;
                    if ([name isEqual:NSUserDefaultsDidChangeNotification]) {
                        SGPrefsChanged();
                        if (nativeCards.dimArtwork == SGFlag(SGKeyLockScreenDimArtwork, NO) &&
                            (nativeCards.coverOnly || ([readingTag isEqual:SGLyricsShownLineTag()] &&
                             (!translatedLines || (automaticTranslation == SGRAutoTranslationEnabled() &&
                              [translatedLanguage isEqual:SGLyricsGeminiLanguage()]))))) return;
                    } else if (nativeCards.coverOnly) return;
                    if ([name isEqual:SGRAutoTranslationDidChangeNotification] &&
                        translatedRevision != SGRAutoTranslationRevision()) translatedLines = nil;
                    BOOL saved = [name isEqual:SGLyricsTranslationSavedNotification];
                    if (saved || [name isEqual:SGLyricsTranslationsDidChangeNotification]) {
                        NSString *track = SGKaraokePlayingTrack();
                        if (!track ||
                            (saved && (![note.object isEqual:track] || ![note.userInfo[@"language"] isEqual:SGLyricsGeminiLanguage()]))) return;
                        syncTranslation(track, SGKaraokeLinesForTrack(track), YES);
                    }
                    update();
                });
            }];
        }
        for (NSString *name in @[SGShaderPortDidChangeNotification, SGShaderPortPaletteReadyNotification,
                                 SGKaraokeLinesKeptNotification, SGPlayerSpeedDidChangeNotification, UIApplicationDidBecomeActiveNotification,
                                 UIAccessibilityReduceMotionStatusDidChangeNotification,
                                 SGLyricsOffsetsDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
                                 NSProcessInfoPowerStateDidChangeNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                if (NSThread.isMainThread && ![name isEqual:UIApplicationDidBecomeActiveNotification] && !SGShaderPortOn()) {
                    if (selected) resetTrack(nil, nil);
                    return;
                }
                dispatch_async(dispatch_get_main_queue(), ^{
                    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) {
                        if (resigned && selected.builtInPrism && waitingForMovie && !readingPoster) cancelWork();
                        resigned = NO;
                    }
                    if ([name isEqual:UIApplicationDidBecomeActiveNotification] ||
                        ([name isEqual:SGShaderPortDidChangeNotification] &&
                         [note.object isEqual:@(SGShaderPortSpotLockScreen)])) {
                        artworkChecks = 0;
                        if (!waitingForMovie && !published) movieFeed = nil;
                    }
                    update();
                });
            }];
        }
        [center addObserverForName:SGNowPlayingInfoDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (!SGShaderPortOn()) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (SGShaderPortLockPick()) update();
            });
        }];
        if (SGShaderPortOn()) dispatch_async(dispatch_get_main_queue(), ^{ update(); });
    }
}
