// Silent, local footage for interactive Player scenes. The shader sees a
// texture, never a file path. Only a user pick can replace an existing clip.
#import "SGShaderPort.h"
#import "Core/SGCore.h"
#import "Core/SGFileHash.h"
#import "Settings/SGPageStyle.h"
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

NSNotificationName const SGPortSceneVideoChanged = @"SGPortSceneVideoChanged";

static NSURL *destination(SGPortShader *shader) {
    if (!shader.usesSceneVideo) return nil;
    NSURL *root = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *key = SGDataSHA256([shader.identifier dataUsingEncoding:NSUTF8StringEncoding]);
    return [[root URLByAppendingPathComponent:@"CloverMovies" isDirectory:YES]
        URLByAppendingPathComponent:[key stringByAppendingPathExtension:@"mov"]];
}

NSURL *SGPortSceneVideoURL(SGPortShader *shader) {
    NSURL *url = destination(shader);
    return [url checkResourceIsReachableAndReturnError:nil] ? url : nil;
}

static void changed(SGPortShader *shader) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGPortSceneVideoChanged object:shader];
}

// Keep the original frame timing and quality of ready-to-play loops. Both
// export paths use the video-only composition, so neither copies source audio.
static BOOL canPassThrough(AVAssetTrack *video) {
    CGSize size = video.naturalSize;
    float fps = video.nominalFrameRate;
    NSArray *formats = video.formatDescriptions;
    if (formats.count != 1) return NO;
    CMFormatDescriptionRef format = (__bridge CMFormatDescriptionRef)formats.firstObject;
    return video.playable && CGAffineTransformIsIdentity(video.preferredTransform) &&
        size.width > 0 && size.width <= 1280 && size.height > 0 && size.height <= 720 &&
        fps > 0 && fps <= 30 && CMFormatDescriptionGetMediaSubType(format) == kCMVideoCodecType_H264;
}

static void problem(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.clover.video", @"Choose scene video")
        message:SGL(@"settings.clover.video_error", @"Couldn’t save the clip. Choose a playable MP4 or MOV up to 30 seconds and 100 MB.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleDefault handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

@interface SGScenePicker : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, strong) SGPortShader *shader;
@end
static SGScenePicker *activePicker;

@implementation SGScenePicker
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    activePicker = nil;
}

- (void)finish:(BOOL)ok {
    dispatch_async(dispatch_get_main_queue(), ^{
        activePicker = nil;
        if (ok) changed(self.shader);
        else problem();
    });
}

// Never replace the working clip with an export that cannot produce a frame.
// AVFoundation calls the export completion on a worker queue.
static BOOL usableClip(NSURL *url) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (!track || !asset.playable || !CMTIME_IS_NUMERIC(asset.duration) ||
        CMTimeGetSeconds(asset.duration) <= 0 || track.nominalFrameRate > 30.05 ||
        [asset tracksWithMediaType:AVMediaTypeAudio].count) return NO;
    AVAssetImageGenerator *probe = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
    probe.maximumSize = CGSizeMake(96, 96);
    CGImageRef frame = [probe copyCGImageAtTime:kCMTimeZero actualTime:nil error:nil];
    if (!frame) return NO;
    CGImageRelease(frame);
    return YES;
}

- (void)exportMovie:(AVComposition *)movie track:(AVAssetTrack *)track output:(NSURL *)output passthrough:(BOOL)copy {
    NSString *preset = copy ? AVAssetExportPresetPassthrough : AVAssetExportPreset1280x720;
    AVAssetExportSession *exporter = [[AVAssetExportSession alloc] initWithAsset:movie presetName:preset];
    if (![exporter.supportedFileTypes containsObject:AVFileTypeQuickTimeMovie]) {
        if (copy) [self exportMovie:movie track:track output:output passthrough:NO];
        else [self finish:NO];
        return;
    }
    NSURL *stage = [output.URLByDeletingLastPathComponent URLByAppendingPathComponent:
        [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"mov"]];
    exporter.outputURL = stage;
    exporter.outputFileType = AVFileTypeQuickTimeMovie;
    if (!copy) {
        AVMutableVideoComposition *composition = [[AVVideoComposition videoCompositionWithPropertiesOfAsset:movie] mutableCopy];
        if (track.nominalFrameRate > 30 || track.nominalFrameRate <= 0 ||
            CMTimeGetSeconds(composition.frameDuration) < 1.0 / 30)
            composition.frameDuration = CMTimeMake(1, 30);
        exporter.videoComposition = composition;
    }
    [exporter exportAsynchronouslyWithCompletionHandler:^{
        BOOL usable = exporter.status == AVAssetExportSessionStatusCompleted && usableClip(stage);
        BOOL saved = usable && rename(stage.fileSystemRepresentation, output.fileSystemRepresentation) == 0;
        if (!saved) [NSFileManager.defaultManager removeItemAtURL:stage error:nil];
        if (copy && !usable) [self exportMovie:movie track:track output:output passthrough:NO];
        else [self finish:saved];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *input = urls.firstObject, *output = destination(self.shader);
    NSNumber *bytes = nil;
    if (!input.isFileURL || !output || ![input getResourceValue:&bytes forKey:NSURLFileSizeKey error:nil] ||
        !bytes.unsignedLongLongValue || bytes.unsignedLongLongValue > 100000000) { [self finish:NO]; return; }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:input options:nil];
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
        AVAssetTrack *video = tracks.firstObject;
        if (!video) { [self finish:NO]; return; }
        double duration = CMTimeGetSeconds(video.timeRange.duration);
        AVMutableComposition *movie = [AVMutableComposition composition];
        AVMutableCompositionTrack *track = [movie addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
        if (!isfinite(duration) || duration < .1 || duration > 30.05 ||
            ![track insertTimeRange:video.timeRange ofTrack:video atTime:kCMTimeZero error:nil]) { [self finish:NO]; return; }
        track.preferredTransform = video.preferredTransform;
        NSFileManager *files = NSFileManager.defaultManager;
        NSURL *dir = output.URLByDeletingLastPathComponent;
        if (![files createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]) { [self finish:NO]; return; }
        [dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
        [self exportMovie:movie track:video output:output passthrough:canPassThrough(video)];
    }];
}
@end

void SGPortChooseSceneVideo(SGPortShader *shader) {
    if (activePicker || !shader.usesSceneVideo) return;
    UIViewController *host = SGTopController();
    if (!host || host.presentedViewController) return;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeMPEG4Movie, UTTypeQuickTimeMovie] asCopy:YES];
    activePicker = [SGScenePicker new];
    activePicker.shader = shader;
    picker.delegate = activePicker;
    [host presentViewController:picker animated:YES completion:nil];
}

void SGPortRemoveSceneVideo(SGPortShader *shader) {
    NSURL *url = SGPortSceneVideoURL(shader);
    if (!url || activePicker) return;
    if ([NSFileManager.defaultManager removeItemAtURL:url error:nil]) changed(shader);
    else problem();
}
