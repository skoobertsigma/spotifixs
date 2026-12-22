#import "EchoStemPower.h"
#import "Core/SGCore.h"
#import "Shared/Player/PlaybackLog.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Sing/SGSingStems.h"
#import <BackgroundTasks/BackgroundTasks.h>
#import <dlfcn.h>

// Main queue only. A permitted identifier in Info.plist is not a grant.
// The device, final signature and scheduler must each allow background GPU use.
typedef enum { NoDevice, NoPermission, CanRequest } EchoAccess;

#if TARGET_OS_IOS && !TARGET_OS_MACCATALYST && __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
static NSString *jobPrefix(void) {
    return [NSBundle.mainBundle.bundleIdentifier stringByAppendingString:@".echo.stems."];
}

static BOOL signedForGPU(void) {
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
    if (!security) return NO;
    CFTypeRef (*create)(CFAllocatorRef) = dlsym(security, "SecTaskCreateFromSelf");
    CFTypeRef (*read)(CFTypeRef, CFStringRef, CFErrorRef *) = dlsym(security, "SecTaskCopyValueForEntitlement");
    CFTypeRef task = create && read ? create(NULL) : NULL;
    CFTypeRef value = task ? read(task, CFSTR("com.apple.developer.background-tasks.continued-processing.gpu"), NULL) : NULL;
    BOOL allowed = value && CFEqual(value, kCFBooleanTrue);
    if (value) CFRelease(value);
    if (task) CFRelease(task);
    dlclose(security);
    return allowed;
}

static EchoAccess accessForJob(void) {
    if (@available(iOS 26.0, *)) {
        if (!(BGTaskScheduler.supportedResources & BGContinuedProcessingTaskRequestResourcesGPU)) return NoDevice;
        static BOOL permitted;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSArray *ids = [NSBundle.mainBundle objectForInfoDictionaryKey:@"BGTaskSchedulerPermittedIdentifiers"];
            NSString *prefix = jobPrefix();
            permitted = prefix && [ids isKindOfClass:NSArray.class] &&
                [ids containsObject:[prefix stringByAppendingString:@"*"]] && signedForGPU();
        });
        return permitted ? CanRequest : NoPermission;
    }
    return NoDevice;
}

// The job begins only after the requested live model is warm. No timer, no
// resubmission on expiry and no automatic extension to another song.
API_AVAILABLE(ios(26.0))
@interface SGEchoStemJob : NSObject
@property (nonatomic, copy) NSString *song, *identifier;
@property (nonatomic, strong) BGContinuedProcessingTask *task;
@property (nonatomic) void (*refresh)(void);
@property (nonatomic) double start, end, deadline;
- (void)submit;
- (BOOL)update;
- (void)finish:(BOOL)success;
@end

static SGEchoStemJob *job API_AVAILABLE(ios(26.0));

@implementation SGEchoStemJob
- (void)finish:(BOOL)success {
    if (job != self) return;
    BGContinuedProcessingTask *task = _task;
    NSString *identifier = _identifier;
    void (*refresh)(void) = _refresh;
    job = nil;
    // Stop new GPU windows before handing the resource back to the system.
    SGSingSetStemGPUGrant(NO);
    if (task) {
        task.expirationHandler = nil;
        if (success) task.progress.completedUnitCount = 1000;
        [task setTaskCompletedWithSuccess:success];
    } else if (identifier) {
        [BGTaskScheduler.sharedScheduler cancelTaskRequestWithIdentifier:identifier];
    }
    dispatch_async(dispatch_get_main_queue(), ^{ refresh(); });
}

- (BOOL)update {
    if (job != self) return NO;
    SPTPlayerState *player = SGPlayerState();
    NSProcessInfo *info = NSProcessInfo.processInfo;
    BOOL same = [_song isEqualToString:SGURIString(player.track.URI)];
    if (!same || !player.isPlaying || player.isPaused || SGPlayerPlaybackIsRemote() ||
        !SGSingGPUStems() || info.lowPowerModeEnabled || info.thermalState >= NSProcessInfoThermalStateFair ||
        info.systemUptime >= _deadline) {
        [self finish:!same && _task.progress.fractionCompleted >= .98];
        return NO;
    }
    int before = (int)_task.progress.completedUnitCount;
    int value = SGEchoSongProgress(_start, _end, player.position, before);
    if (value < 0 || value >= 1000) {
        [self finish:value >= 1000];
        return NO;
    }
    if (_task && value > before) _task.progress.completedUnitCount = value;
    return YES;
}

- (void)submit {
    if (_identifier || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *identifier = [jobPrefix() stringByAppendingString:NSUUID.UUID.UUIDString];
    BGTaskScheduler *scheduler = BGTaskScheduler.sharedScheduler;
    __weak typeof(self) weak = self;
    BOOL registered = [scheduler registerForTaskWithIdentifier:identifier usingQueue:dispatch_get_main_queue()
        launchHandler:^(__kindof BGTask *incoming) {
            SGEchoStemJob *current = weak;
            if (!current || current != job || ![incoming isKindOfClass:BGContinuedProcessingTask.class] ||
                ![current update] || !SGSingSetStemGPUGrant(YES)) {
                [incoming setTaskCompletedWithSuccess:NO];
                [current finish:NO];
                return;
            }
            current.task = (BGContinuedProcessingTask *)incoming;
            current.task.progress.totalUnitCount = 1000;
            current.task.expirationHandler = ^{
                void (^stop)(void) = ^{ [weak finish:NO]; };
                if (NSThread.isMainThread) stop();
                else dispatch_async(dispatch_get_main_queue(), stop);
            };
            if ([current update]) SGPlaybackNote(@"Echo Stage: iOS granted background GPU for this song");
        }];
    if (!registered) { [self finish:NO]; return; }
    _identifier = identifier;
    BGContinuedProcessingTaskRequest *request = [[BGContinuedProcessingTaskRequest alloc]
        initWithIdentifier:identifier title:SGL(@"settings.echostage.title", @"Echo Stage")
        subtitle:SGL(@"settings.echostage.stem_mode", @"AI stems")];
    request.requiredResources = BGContinuedProcessingTaskRequestResourcesGPU;
    request.strategy = BGContinuedProcessingTaskRequestSubmissionStrategyFail;
    NSError *error = nil;
    if (![scheduler submitTaskRequest:request error:&error]) {
        SGPlaybackNote([NSString stringWithFormat:@"Echo Stage: background GPU declined (%ld)", (long)error.code]);
        [self finish:NO];
    }
}
@end

void SGEchoArmStemJob(void (*refresh)(void)) {
    if (@available(iOS 26.0, *)) {
        if (job || !SGSingGPUStems() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        EchoAccess access = accessForJob();
        if (access != CanRequest) {
            SGPlaybackNote(access == NoDevice ? @"Echo Stage: background GPU not offered by iOS" :
                                              @"Echo Stage: background GPU permission unavailable");
            return;
        }
        SPTPlayerState *player = SGPlayerState();
        double start = player.position, end = player.duration;
        NSString *song = SGURIString(player.track.URI);
        if (![song hasPrefix:@"spotify:track:"] || SGEchoSongProgress(start, end, start, 0) != 0) return;
        job = [SGEchoStemJob new];
        job.song = song;
        job.start = start;
        job.end = end;
        job.deadline = NSProcessInfo.processInfo.systemUptime + (end - start) / MAX(.5, player.playbackSpeed) + 5;
        job.refresh = refresh;
    }
}

BOOL SGEchoUpdateStemJob(BOOL eligible, BOOL ready) {
    if (@available(iOS 26.0, *)) {
        if (!job) return NO;
        if (!eligible) { [job finish:NO]; return NO; }
        if (![job update]) return NO;
        if (ready && !job.identifier) [job submit];
        return job.task != nil;
    }
    return NO;
}

void SGEchoStemJobProgress(void) {
    if (@available(iOS 26.0, *)) [job update];
}
#else
static EchoAccess accessForJob(void) { return NoDevice; }
void SGEchoArmStemJob(void (*refresh)(void)) {}
BOOL SGEchoUpdateStemJob(BOOL eligible, BOOL ready) { return NO; }
void SGEchoStemJobProgress(void) {}
#endif

NSString *SGEchoLockHelp(void) {
    switch (accessForJob()) {
        case NoDevice: return SGL(@"settings.echostage.lock_device", @"iOS doesn’t offer background GPU access on this device.");
        case NoPermission: return SGL(@"settings.echostage.lock_permission", @"This installation doesn’t have background GPU permission.");
        case CanRequest: return SGL(@"settings.echostage.lock_ready", @"Select AI stems during playback to request background GPU access for this song. iOS can end it early.");
    }
}
