#import "EchoSixJob.h"
#import "EchoSixAudio.h"
#import "Core/SGFileHash.h"
#import "Core/SGLog.h"
#import "Shared/LocalFiles/LocalMusicCache.h"
#import "Shared/Player/PlaybackLog.h"
#import "Shared/Player/PlayerState.h"
#import <AudioToolbox/AudioToolbox.h>
#import <os/proc.h>

#if defined(SG_ECHO_ORT_REQUIRED) || __has_include(<onnxruntime_c_api.h>)
#import "EchoSixModel.h"
#define ECHO_ORT 1
#else
#define ECHO_ORT 0
#endif

NSNotificationName const SGEchoSixChanged = @"SGEchoSixChanged";
BOOL SGEchoSixAvailable(void) { return ECHO_ORT; }

static NSString *const modelSource = @"https://huggingface.co/StemSplitio/htdemucs-6s-onnx/resolve/"
    @"49df9b6989cf2150840ea65b0bef77a2e471b678/htdemucs_6s_fp16weights.onnx";
static NSString *const modelDigest = @"7ce55792e2231c93fbf92de95f5fd5b3a5e6c89f7db690dfd693e8f1dce56869";
static const uint64_t modelBytes = 136428532;

static NSURL *sixRoot(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"Spotifix/EchoSix" isDirectory:YES];
}

static NSURL *modelURL(void) { return [sixRoot() URLByAppendingPathComponent:@"six-49df9b6.onnx"]; }
static NSURL *pendingURL(void) { return [sixRoot() URLByAppendingPathComponent:@".working" isDirectory:YES]; }

static BOOL hasSpace(uint64_t bytes) {
    NSNumber *available = nil;
    [sixRoot() getResourceValue:&available forKey:NSURLVolumeAvailableCapacityForImportantUsageKey error:nil];
    return !available || available.unsignedLongLongValue > bytes + 128000000;
}

NSArray<NSURL *> *SGEchoSixFiles(NSURL *project) {
    NSMutableArray *urls = [NSMutableArray array];
    for (int i = 0; i < SixCount; i++)
        [urls addObject:[project URLByAppendingPathComponent:[NSString stringWithUTF8String:SixFiles[i]]]];
    return urls;
}

NSDictionary *SGEchoSixInfo(NSURL *project) {
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfURL:[project URLByAppendingPathComponent:@"info.plist"] error:nil];
    if (![info[@"title"] isKindOfClass:NSString.class] || ![info[@"frames"] isKindOfClass:NSNumber.class] ||
        ![info[@"date"] isKindOfClass:NSDate.class]) return nil;
    int64_t count = [info[@"frames"] longLongValue];
    if (count <= 0 || count > (UINT32_MAX - 36) / 4) return nil;
    for (NSURL *url in SGEchoSixFiles(project)) {
        NSNumber *size;
        if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || size.longLongValue != 44 + 4 * count) return nil;
    }
    return info;
}

NSArray<NSURL *> *SGEchoSixProjects(void) {
    NSMutableDictionary *dates = [NSMutableDictionary dictionary];
    for (NSURL *url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:sixRoot() includingPropertiesForKeys:nil
                                                                     options:NSDirectoryEnumerationSkipsHiddenFiles error:nil]) {
        if (![[NSUUID alloc] initWithUUIDString:url.lastPathComponent]) continue;
        NSDate *date = SGEchoSixInfo(url)[@"date"];
        if (date) dates[url] = date;
    }
    return [dates keysSortedByValueUsingComparator:^NSComparisonResult(NSDate *a, NSDate *b) { return [b compare:a]; }];
}

@interface SGEchoSixJob () <SGPlayerStateObserver>
@property (atomic) double fraction;
@end

@implementation SGEchoSixJob {
    NSCondition *_gate;
    BOOL _cancelled, _memoryWarning, _inactive, _monitoring, _interrupted;
    EchoSixState _hold;
    NSURLSessionDownloadTask *_task;
    dispatch_queue_t _queue;
#if ECHO_ORT
    EchoSixModel *_running;
    BOOL _loading;
#endif
}

+ (instancetype)shared {
    static SGEchoSixJob *job;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ job = [self new]; });
    return job;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _gate = [NSCondition new];
    _queue = dispatch_queue_create("spotifix.echo.six", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:sixRoot() withIntermediateDirectories:YES attributes:nil error:nil];
    [sixRoot() setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    dispatch_async(_queue, ^{ [fm removeItemAtURL:pendingURL() error:nil]; });
    _inactive = UIApplication.sharedApplication.applicationState != UIApplicationStateActive;
    // Connect can move the same track without a player state change.
    for (NSNotificationName name in @[NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification,
             UIDeviceBatteryStateDidChangeNotification, SGPlayerPlaybackLocationDidChangeNotification,
             UIApplicationWillResignActiveNotification, UIApplicationDidBecomeActiveNotification,
             UIApplicationDidReceiveMemoryWarningNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) { [self environment:note.name]; }];
    }
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)show:(EchoSixState)state {
    _state = state;
    [NSNotificationCenter.defaultCenter postNotificationName:SGEchoSixChanged object:self];
}

- (BOOL)busy { return _state >= SixDownload && _state <= SixCancelling; }
- (double)progress {
    if (_task) return fmin(1, (double)_task.countOfBytesReceived / modelBytes);
    return self.fraction;
}

- (BOOL)hasModel {
    NSNumber *size;
    return [modelURL() getResourceValue:&size forKey:NSURLFileSizeKey error:nil] && size.unsignedLongLongValue == modelBytes;
}

- (void)removeModel {
    if (self.busy) return;
    [NSFileManager.defaultManager removeItemAtURL:modelURL() error:nil];
    [self show:SixIdle];
}

- (void)downloadAttempt:(unsigned)attempt resume:(NSData *)resume {
    NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.timeoutIntervalForResource = 1800;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];
    void (^finish)(NSURL *, NSURLResponse *, NSError *) = ^(NSURL *temp, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
        NSNumber *size = nil;
        [temp getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
        // A resumed task can return 206. Only install a complete, pinned file.
        BOOL verified = !error && (status == 200 || status == 206) && size.unsignedLongLongValue == modelBytes &&
            [SGFileSHA256(temp) isEqual:modelDigest];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *staging = [sixRoot() URLByAppendingPathComponent:@".model-download"];
        [fm removeItemAtURL:staging error:nil];
        BOOL staged = verified && [fm moveItemAtURL:temp toURL:staging error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL cancelled = self->_state == SixCancelling;
            self->_task = nil;
            if (cancelled) {
                [fm removeItemAtURL:staging error:nil];
                [self show:SixIdle];
                return;
            }
            if (verified) {
                if (!staged) { [self show:SixNoSpace]; return; }
                [fm removeItemAtURL:modelURL() error:nil];
                BOOL installed = [fm moveItemAtURL:staging toURL:modelURL() error:nil];
                if (!installed) [fm removeItemAtURL:staging error:nil];
                [self show:installed ? SixIdle : SixNoSpace];
                return;
            }
            SGPlaybackNote([NSString stringWithFormat:@"Echo Six: model attempt %u, HTTP %ld, error %ld, %llu bytes",
                attempt, (long)status, (long)error.code, size.unsignedLongLongValue]);
            // Retry one dropped transfer. A stale resume URL gets one fresh
            // request to the pinned revision, never another resume loop.
            BOOL interrupted = [error.domain isEqual:NSURLErrorDomain] &&
                (error.code == NSURLErrorNetworkConnectionLost || error.code == NSURLErrorTimedOut);
            if (attempt == 1 && interrupted)
                [self downloadAttempt:2 resume:error.userInfo[NSURLSessionDownloadTaskResumeData]];
            else if (resume.length)
                [self downloadAttempt:3 resume:nil];
            else [self show:SixFailedDownload];
        });
    };
    _task = resume.length ? [session downloadTaskWithResumeData:resume completionHandler:finish]
                          : [session downloadTaskWithURL:[NSURL URLWithString:modelSource] completionHandler:finish];
    [_task resume];
    [session finishTasksAndInvalidate];
}

- (void)download {
    if (self.busy || !SGEchoSixAvailable() || self.hasModel) return;
    if (!hasSpace(2 * modelBytes)) { [self show:SixNoSpace]; return; }
    self.fraction = 0;
    [self downloadAttempt:1 resume:nil];
    [self show:SixDownload];
}

- (void)cancel {
    if (!self.busy || _state == SixCancelling) return;
    [self show:SixCancelling];
    if (_task) { [_task cancel]; return; }
    [_gate lock];
    _cancelled = YES;
#if ECHO_ORT
    if (_running) SixInterrupt(_running, _loading);
#endif
    [_gate broadcast];
    [_gate unlock];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (self.busy) [self environment:nil];
}

- (void)setAllowBattery:(BOOL)allow {
    _allowBattery = allow;
    [self environment:nil];
}

- (void)environment:(NSNotificationName)name {
    if ([name isEqual:UIApplicationWillResignActiveNotification]) _inactive = YES;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) _inactive = NO;
    if (!self.busy || _task || _state == SixCancelling) return;
    if ([name isEqual:UIApplicationDidReceiveMemoryWarningNotification]) {
        _memoryWarning = YES;
        [self cancel];
        return;
    }
    NSProcessInfo *process = NSProcessInfo.processInfo;
    UIDeviceBatteryState battery = UIDevice.currentDevice.batteryState;
    BOOL powered = battery == UIDeviceBatteryStateCharging || battery == UIDeviceBatteryStateFull;
    SPTPlayerState *player = SGPlayerState();
    EchoSixState hold = _inactive ? SixWaitActive :
        process.thermalState >= NSProcessInfoThermalStateSerious ? SixWaitHeat :
        (process.lowPowerModeEnabled || (!powered && !_allowBattery)) ? SixWaitPower :
        (player.isPlaying && !player.isPaused && !SGPlayerPlaybackIsRemote()) ? SixWaitPlayback : SixIdle;
    [_gate lock];
    _hold = hold;
#if ECHO_ORT
    if (_running && hold) { _interrupted = YES; SixInterrupt(_running, _loading); }
#endif
    [_gate broadcast];
    [_gate unlock];
    if (_state != (hold ?: SixSplitting)) [self show:hold ?: SixSplitting];
}

#if ECHO_ORT
// Do not start the model checksum or first decode while waiting for power,
// foreground, local playback or temperature. Cancellation wakes this wait.
- (BOOL)waitForSeparation {
    [_gate lock];
    while (_hold && !_cancelled) [_gate wait];
    BOOL ready = !_cancelled;
    [_gate unlock];
    return ready;
}

// Called on the worker. An interruption retries the same window, so the
// previously written audio and the crossfade are independent of pause timing.
- (EchoSixState)predict:(EchoSixAudio *)audio model:(EchoSixModel *)model {
    for (;;) {
        [_gate lock];
        if (_hold || _cancelled) {
            [_gate unlock];
            if (!SixClose(model)) return SixFailedInference;
            [_gate lock];
            while (_hold && !_cancelled) [_gate wait];
        }
        BOOL cancelled = _cancelled;
        [_gate unlock];
        if (cancelled) return SixIdle;
        BOOL loading = !model->api;
        if (loading) {
            if (!SixHasHeadroom(os_proc_available_memory())) return SixNoMemory;
            if (!SixConfigure(model)) return SixFailedInference;
        }
        [_gate lock];
        if (_cancelled || _hold) {
            [_gate unlock];
            if (!SixClose(model)) return SixFailedInference;
            continue;
        }
        _interrupted = NO;
        _loading = loading;
        _running = model;
        [_gate unlock];
        BOOL ok = loading ? SixLoad(model, modelURL().fileSystemRepresentation, audio) : SixPredict(model);
        [_gate lock];
        _running = NULL;
        BOOL retry = _hold || _cancelled || _interrupted;
        [_gate unlock];
        if (retry) {
            if (!SixClose(model)) return SixFailedInference;
            continue;
        }
        if (!ok) return SixFailedInference;
        if (!loading) return SixReady;
    }
}

- (EchoSixState)writeAudio:(ExtAudioFileRef)source total:(double)total channels:(int)channels
                      into:(FILE **)files frames:(uint64_t *)frames {
    EchoSixModel model = {0};
    EchoSixAudio *audio = calloc(1, sizeof *audio);
    float *samples = malloc(SixWindow * channels * sizeof(float));
    EchoSixState result = audio && samples ? SixReady : SixNoMemory;
    while (result == SixReady) {
        UInt32 capacity = audio->pending ? SixHop : SixWindow, count = 0;
        while (count < capacity) {
            UInt32 n = capacity - count;
            AudioBufferList buffers = {.mNumberBuffers = 1, .mBuffers = {{
                .mNumberChannels = channels, .mDataByteSize = (UInt32)(n * channels * sizeof(float)), .mData = samples + count * channels}}};
            OSStatus status = ExtAudioFileRead(source, &n, &buffers);
            if (status != noErr) { result = SixBadFile; break; }
            if (!n) break;
            count += n;
        }
        if (result != SixReady) break;
        if (!count && !audio->pending) { result = SixBadFile; break; }
        if (count) {
            SixPrepare(audio, samples, count, channels);
            result = [self predict:audio model:&model];
            if (result != SixReady) break;
        }
        if (!SixWrite(audio, count, files)) {
            result = SixFailedInference;
            for (int i = 0; i < SixCount; i++) if (ferror(files[i])) result = SixNoSpace;
            break;
        }
        self.fraction = fmin(0.999, audio->written / total);
        if (!audio->pending) break;
    }
    if (!SixClose(&model)) result = SixFailedInference;
    if (result == SixFailedInference) SGLog(@"echo: six-stem inference failed: %s", model.error);
    if (result == SixReady) *frames = audio->written;
    free(audio);
    free(samples);
    return result;
}

- (EchoSixState)decode:(ExtAudioFileRef)source title:(NSString *)title {
    AudioStreamBasicDescription format = {0};
    UInt32 size = sizeof format;
    SInt64 length = 0;
    if (ExtAudioFileGetProperty(source, kExtAudioFileProperty_FileDataFormat, &size, &format) != noErr ||
        !(format.mSampleRate >= 8000 && format.mSampleRate <= 384000) ||
        (format.mChannelsPerFrame != 1 && format.mChannelsPerFrame != 2)) return SixBadFile;
    size = sizeof length;
    if (ExtAudioFileGetProperty(source, kExtAudioFileProperty_FileLengthFrames, &size, &length) != noErr || length <= 0) return SixBadFile;
    double total = ceil((double)length * SixRate / format.mSampleRate);
    if (total > (UINT32_MAX - 36) / 4) return SixBadFile;
    if (!hasSpace((uint64_t)total * 4 * SixCount)) return SixNoSpace;
    UInt32 channels = format.mChannelsPerFrame, stride = channels * sizeof(float);
    AudioStreamBasicDescription client = {.mSampleRate = SixRate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mFramesPerPacket = 1, .mChannelsPerFrame = channels,
        .mBytesPerFrame = stride, .mBytesPerPacket = stride, .mBitsPerChannel = 32};
    if (ExtAudioFileSetProperty(source, kExtAudioFileProperty_ClientDataFormat, sizeof client, &client) != noErr) return SixBadFile;
    if (![self waitForSeparation]) return SixIdle;
    NSString *digest = SGFileSHA256(modelURL());
    if (!digest) {
        // A temporary read error does not establish corruption.
        SGPlaybackNote(@"Echo Six: installed model unreadable");
        return SixFailedInference;
    }
    if (![digest isEqual:modelDigest]) {
        SGPlaybackNote(@"Echo Six: installed model checksum mismatch");
        [NSFileManager.defaultManager removeItemAtURL:modelURL() error:nil];
        return SixFailedDownload;
    }
    if (![self waitForSeparation]) return SixIdle;
    FILE *files[SixCount] = {0};
    NSArray<NSURL *> *urls = SGEchoSixFiles(pendingURL());
    uint64_t frames = 0;
    EchoSixState result = SixReady;
    for (int i = 0; i < SixCount; i++) {
        files[i] = fopen(urls[i].fileSystemRepresentation, "wb");
        if (!files[i] || !SixHeader(files[i], 0)) { result = SixNoSpace; break; }
    }
    if (result == SixReady) result = [self writeAudio:source total:total channels:channels into:files frames:&frames];
    for (int i = 0; i < SixCount; i++) if (files[i]) {
        if (result == SixReady && !SixHeader(files[i], frames)) result = SixNoSpace;
        if (fclose(files[i]) != 0) result = SixNoSpace;
    }
    if (result != SixReady) return result;
    NSDictionary *info = @{@"title":title, @"frames":@(frames), @"date":[NSDate date]};
    NSURL *manifest = [pendingURL() URLByAppendingPathComponent:@"info.plist"];
    return [info writeToURL:manifest error:nil] && SGEchoSixInfo(pendingURL()) ? SixReady : SixNoSpace;
}
#endif

- (void)separate:(NSURL *)url identity:(NSArray *)identity {
#if ECHO_ORT
    if (self.busy) return;
    if (!url.isFileURL) { [self show:SixBadFile]; return; }
    if (!self.hasModel) { [self show:SixFailedDownload]; return; }
    _cancelled = _memoryWarning = NO;
    _latest = nil;
    self.fraction = 0;
    _monitoring = UIDevice.currentDevice.batteryMonitoringEnabled;
    UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    [self show:SixSplitting];
    [self environment:nil];
    dispatch_async(_queue, ^{ @autoreleasepool {
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm removeItemAtURL:pendingURL() error:nil];
        EchoSixState result = SixBadFile;
        ExtAudioFileRef file = NULL;
        if (![fm createDirectoryAtURL:pendingURL() withIntermediateDirectories:NO attributes:nil error:nil]) result = SixNoSpace;
        else if ((!identity || [identity isEqual:SGLocalMusicFileIdentity(url)]) &&
                 ExtAudioFileOpenURL((__bridge CFURLRef)url, &file) == noErr) {
            result = [self decode:file title:url.lastPathComponent.stringByDeletingPathExtension];
            ExtAudioFileDispose(file);
        }
        if (scoped) [url stopAccessingSecurityScopedResource];
        if (result != SixReady) [fm removeItemAtURL:pendingURL() error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            EchoSixState final = self->_cancelled ? (self->_memoryWarning ? SixNoMemory : SixIdle) : result;
            if (final == SixReady) {
                NSURL *destination = [sixRoot() URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
                if ([fm moveItemAtURL:pendingURL() toURL:destination error:nil]) self->_latest = destination;
                else final = SixNoSpace;
            }
            if (final != SixReady) dispatch_async(self->_queue, ^{ [fm removeItemAtURL:pendingURL() error:nil]; });
            if (!self->_monitoring) UIDevice.currentDevice.batteryMonitoringEnabled = NO;
            [self show:final];
        });
    }});
#endif
}
@end
