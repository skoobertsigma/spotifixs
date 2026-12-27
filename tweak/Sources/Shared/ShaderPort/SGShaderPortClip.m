// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
// iOS asks for artwork while the app is backgrounded. Prepare an opaque local movie while active;
// no MediaPlayer request handler ever starts Metal. Serialize jobs and publish only complete files.
#import "SGPortRenderer.h"
#import "SGPortPerformance.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import <AVFoundation/AVFoundation.h>
#import "Core/SGFileHash.h"

enum { kWidth = 480, kHeight = 640, kFPS = 15, kSeconds = 6 };
static NSProgress *sg_current;

void SGShaderPortCancelLockClip(void) {
    SGPortCancelPreparation(sg_current);
    sg_current = nil;
}

// A failed writer or a cancelled job may never receive another readiness
// callback. Wake the store worker in either case, including during finalisation.
@interface SGPortMovieStatus : NSObject
@property (nonatomic, strong) dispatch_semaphore_t wake;
@end
@implementation SGPortMovieStatus
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context {
    if ([key isEqual:@"cancelled"]) {
        if ([object isCancelled]) dispatch_semaphore_signal(_wake);
        return;
    }
    AVAssetWriterStatus status = [(AVAssetWriter *)object status];
    if (status == AVAssetWriterStatusFailed || status == AVAssetWriterStatusCancelled)
        dispatch_semaphore_signal(_wake);
}
@end

static BOOL appendFrame(AVAssetWriterInputPixelBufferAdaptor *adaptor, CVMetalTextureCacheRef cache,
                        NSProgress *job, SGPortRenderer *renderer, SGPortFrame frame, int index) {
    frame.index = index;
    frame.delta = 1.f / kFPS;
    frame.time = (float)index / kFPS;
    frame.motion = frame.sinceTrackChange = frame.time;
    CVPixelBufferRef pixels = NULL;
    CVPixelBufferPoolRef pool = adaptor.pixelBufferPool;
    if (!pool || CVPixelBufferPoolCreatePixelBuffer(NULL, pool, &pixels) != kCVReturnSuccess) return NO;
    CVMetalTextureRef surface = NULL;
    BOOL ok = CVMetalTextureCacheCreateTextureFromImage(NULL, cache, pixels, NULL,
        MTLPixelFormatBGRA8Unorm, kWidth, kHeight, 0, &surface) == kCVReturnSuccess;
    if (ok) {
        id<MTLCommandBuffer> command = job.cancelled ? nil : [renderer draw:frame into:CVMetalTextureGetTexture(surface) opaque:YES];
        ok = command != nil;
        if (ok) {
            [command commit];
            [command waitUntilCompleted];
            ok = command.status == MTLCommandBufferStatusCompleted;
            if (!ok) SGLog(@"shader port: movie GPU error: %@", command.error);
        }
        CFRelease(surface);
        if (ok) ok = !job.cancelled && [adaptor appendPixelBuffer:pixels withPresentationTime:CMTimeMake(index, kFPS)];
    }
    CVPixelBufferRelease(pixels);
    return ok;
}

static BOOL writeMovie(NSURL *url, NSProgress *job, SGPortRenderer *renderer, SGPortFrame frame) {
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(kWidth), AVVideoHeightKey: @(kHeight),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @2000000, AVVideoMaxKeyFrameIntervalKey: @(kFPS)}
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferMetalCompatibilityKey: @YES,
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
            (id)kCVPixelBufferWidthKey: @(kWidth), (id)kCVPixelBufferHeightKey: @(kHeight)
        }];
    if (![writer canAddInput:input]) return NO;
    [writer addInput:input];
    if (![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];
    CVMetalTextureCacheRef cache = NULL;
    NSDictionary *attributes = @{(id)kCVMetalTextureUsage: @(MTLTextureUsageRenderTarget)};
    if (!adaptor.pixelBufferPool || CVMetalTextureCacheCreate(NULL, NULL, renderer.device,
        (__bridge CFDictionaryRef)attributes, &cache) != kCVReturnSuccess) {
        [writer cancelWriting];
        return NO;
    }

    // SGMotionMakeFile owns the serial encoder until this stage is complete.
    // Let AVFoundation drive a separate serial queue when it has capacity.
    dispatch_queue_t queue = dispatch_queue_create("retrine.shader.movie",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    dispatch_semaphore_t wake = dispatch_semaphore_create(0);
    SGPortMovieStatus *observer = [SGPortMovieStatus new];
    observer.wake = wake;
    [writer addObserver:observer forKeyPath:@"status" options:NSKeyValueObservingOptionInitial context:NULL];
    [job addObserver:observer forKeyPath:@"cancelled" options:NSKeyValueObservingOptionInitial context:NULL];
    __block BOOL stopped = NO;
    __block int count = 0;
    double deadline = CACurrentMediaTime() + 30;
    [input requestMediaDataWhenReadyOnQueue:queue usingBlock:^{
        while (!stopped && input.readyForMoreMediaData) @autoreleasepool {
            if (job.cancelled || SGCloverPaused() || writer.status != AVAssetWriterStatusWriting ||
                CACurrentMediaTime() >= deadline ||
                !appendFrame(adaptor, cache, job, renderer, frame, count)) {
                stopped = YES;
            } else if (++count == kFPS * kSeconds) {
                stopped = YES;
                [input markAsFinished];
            }
            if (stopped) dispatch_semaphore_signal(wake);
        }
    }];
    BOOL timedOut = dispatch_semaphore_wait(wake, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC)) != 0;
    // A cancellation can race a frame already in Metal. Drain it before
    // releasing the texture cache, and make late readiness callbacks inert.
    dispatch_sync(queue, ^{ stopped = YES; });
    CFRelease(cache);
    if (!timedOut && count == kFPS * kSeconds && !job.cancelled && !SGCloverPaused() &&
        writer.status == AVAssetWriterStatusWriting) {
        [writer endSessionAtSourceTime:CMTimeMake(kSeconds, 1)];
        [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(wake); }];
        timedOut = dispatch_semaphore_wait(wake, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)) != 0;
    }
    [job removeObserver:observer forKeyPath:@"cancelled"];
    [writer removeObserver:observer forKeyPath:@"status"];
    if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
    return !timedOut && !job.cancelled && writer.status == AVAssetWriterStatusCompleted;
}

void SGShaderPortLockClip(SGPortShader *shader, SGShaderPortFeed *feed, BOOL allowRender, void (^done)(NSURL *file)) {
    SGShaderPortCancelLockClip();
    SGPortFrame frame = SGPortSnapshot(CGSizeMake(kWidth, kHeight), 1);
    // A repeatable loop, not a second playback clock. Cache by track, shader and visual inputs.
    frame.position = 0;
    frame.playing = YES;
    frame.rate = 1;
    BOOL active = allowRender && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                  !SGCloverPaused();
    shader.clipStatus = active ? SGL(@"clover.lock.preparing_clip", @"Preparing clip…") : SGL(@"clover.lock.cache", @"Checking cache…");
    NSProgress *work = sg_current = [NSProgress discreteProgressWithTotalUnitCount:1];
    NSMutableString *key = [NSMutableString stringWithFormat:@"shader-v3:%dx%d:%d:%d\n", kWidth, kHeight, kFPS, kSeconds];
    if (shader.builtInPrism) {
        [key appendFormat:@"%@\n", shader.identifier];
    } else {
        [key appendFormat:@"%@\n%@\n%@\n%g:%d\n%@:%@:%@:%@:%d:%@\n",
            feed.trackURI, feed.labels, shader.identifier, frame.duration, frame.reduceMotion,
            feed.accent, feed.color0, feed.color1, feed.color2, feed.artwork != nil, feed.artworkID];
        for (SGPortShaderParam *param in shader.params) [key appendFormat:@"%lu:%a\n", (unsigned long)param.slot, param.value];
    }
    void (^finish)(NSURL *, NSString *) = ^(NSURL *file, NSString *problem) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (work != sg_current || work.cancelled) return;
            sg_current = nil;
            if (problem) shader.problem = problem;
            shader.clipStatus = file ? SGL(@"clover.lock.clip", @"Clip ready") : active ? SGL(@"clover.lock.clip_failed", @"Clip failed") : SGL(@"clover.lock.foreground", @"Waiting for foreground");
            SGLog(@"shader port: lock %@: %@", shader.identifier,
                  file ? @"clip ready" : problem ?: (active ? @"movie failed" : @"waiting for foreground"));
            done(file);
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (NSNumber *slot in [shader.imageFiles.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            if (work.cancelled) return;
            NSString *digest = SGFileSHA256(shader.imageFiles[slot]);
            if (!digest) { finish(nil, nil); return; }
            [key appendFormat:@"asset:%@:%@\n", slot, digest];
        }
        if (work.cancelled) return;
        [key appendString:shader.source];
        NSURL *file = SGMotionMadeFile(key);
        __block NSString *problem;
        SGMotionMakeFile(file, NO, ^BOOL(NSURL *stage) {
            if (work.cancelled) return NO;
            if (!active || SGCloverPaused()) { SGPortSkipPreparation(); return NO; }
            SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader job:work];
            if (!renderer || work.cancelled) return NO;
            if (renderer.problem) {
                if (renderer.failure == SGPortFailurePermanent) problem = renderer.problem;
                return NO;
            }
            if (!shader.builtInPrism) [renderer takeFeed:feed];
            return writeMovie(stage, work, renderer, frame) && !work.cancelled;
        }, ^(BOOL ready) { finish(ready ? file : nil, problem); });
    });
}
