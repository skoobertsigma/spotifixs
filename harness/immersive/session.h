#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Redesigned/Player/PlayerImmersive.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"

static void SGCheckImmersiveSession(UIViewController *root, UIViewController *player) {
    if (!player.parentViewController) {
        [root addChildViewController:player];
        [player didMoveToParentViewController:root];
    }
    UIButton *button = [UIButton new];
    [player.view addSubview:button];
    BOOL open = SGRPlayerLyricsOpen();
    SGRLyricsHide mode = SGRLyricsHideMode();
    UIAction *action = SGRImmersiveAction(button);
    HARNESS_CHECK([action.identifier isEqual:@"immersive"]);
    [button sendAction:action];
    HarnessWhen(@"immersive player is presented", ^BOOL{
        UIViewController *screen = root.presentedViewController ?: player.presentedViewController;
        return screen.viewIfLoaded.window && !screen.isBeingPresented && [screen isKindOfClass:NSClassFromString(@"SGRImmersiveController")];
    }, ^{
        UIViewController *screen = root.presentedViewController ?: player.presentedViewController;
        SGRKaraokeView *lines = [screen valueForKey:@"lines"];
        UILabel *status = [screen valueForKey:@"status"];
        HARNESS_CHECK(screen.view.accessibilityViewIsModal && lines && lines.extrasHidden && !lines.renderingSuspended);
        HARNESS_CHECK(lines.tapYieldsToHost && lines.tapYieldsToHost(nil));
        HARNESS_CHECK([screen valueForKey:@"exit"] && status.hidden);
        NSString *track = SGKaraokePlayingTrack();
        NSArray *original = SGKaraokeLinesForTrack(track);
        for (NSArray *missing in @[@[], SGKaraokeStaticLines(@[@"Untimed"])]) {
            SGKaraokeKeepLines(track, missing);
            [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
            HARNESS_CHECK(!status.hidden && status.text.length && lines.renderingSuspended);
        }
        SGKaraokeKeepLines(track, original);
        [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:track];
        HARNESS_CHECK(status.hidden && !lines.renderingSuspended);
        HARNESS_CHECK([screen accessibilityPerformEscape]);
        HarnessWhen(@"immersive player returned to Now Playing", ^BOOL{
            return !root.presentedViewController && !player.presentedViewController;
        }, ^{
            HARNESS_CHECK(lines.renderingSuspended && open == SGRPlayerLyricsOpen() && mode == SGRLyricsHideMode());
            NSLog(@"[harness] immersive-mode passed");
            exit(0);
        });
    });
}
