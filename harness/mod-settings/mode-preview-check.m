// Run the simulator's draft and preview checks without Spotify or the settings root.
#import "App/ModePicker.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Settings/SGPageStyle.h"
#import "../shared/mode-color.h"
#import "../harness-fail.h"
#import "mode-preview-check.inc"

SPTPlayerState *SGPlayerState(void) { return nil; }
NSString *SGURIString(id uri) { return nil; }
UIImage *SGRNowPlayingArtwork(NSString **trackURI, NSString **identity) { return nil; }
void SGOfferRestart(NSString *message) { HARNESS_FAIL(@"Preview offered a restart: %@", message); }

@interface ModePreviewScene : UIResponder <UIWindowSceneDelegate>
@end

@implementation ModePreviewScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    NSMutableArray *names = [NSMutableArray array];
    for (SGVisualMode mode = SGModeNormal; mode < SGModeCount; ++mode)
        [names addObject:SGModePhotoKey(mode) ?: @"Normal"];
    __block NSUInteger checks = 0, failures = 0;
    checkModeDraft(^{
        return SGModePicker(names, names);
    }, ^(BOOL ok, NSString *what) {
        if (!ok) {
            fprintf(stderr, "Mode preview check %lu: %s\n", (unsigned long)checks + 1, what.UTF8String);
            ++failures;
        }
        ++checks;
    });
    if (failures) HARNESS_FAIL(@"%lu of %lu mode preview checks failed", (unsigned long)failures, (unsigned long)checks);
    printf("PASS mode preview: %ld modes, %lu checks\n", (long)SGModeCount, (unsigned long)checks);
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
