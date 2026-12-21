#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Shared/SponsorBlock/SponsorBlock.h"
#import "Onboarding.h"

// Login can take more than one launch. An update, a switch to Native, or a choice in
// Mod Settings while we wait retires the offer without changing the user's settings.
static BOOL layoutChoicePending(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id version = [defaults objectForKey:SGKeyLayoutChoicePending];
    if (!version) return NO;
    if ([version isEqual:@(SG_VERSION)] && SGRedesignAvailable() && SGRedesignedUI() &&
        SGRedesignedUIStored() && ![defaults objectForKey:SGRKeyHomeLayout]) return YES;
    SGFinishLayoutChoice();
    return NO;
}

static BOOL homeReady(UIViewController *home) {
    UIWindow *window = home.viewIfLoaded.window;
    if (!window.isKeyWindow || window.windowScene.activationState != UISceneActivationStateForegroundActive ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !SGViewShown(home.viewIfLoaded) || SGOnboardingShowing()) return NO;
    // Home can stay in the window behind another tab, a player, or a login or signing sheet.
    UIViewController *front = SGTopControllerInWindow(window, nil, nil);
    while (front && front != home) front = front.parentViewController;
    return front && !home.presentedViewController && !home.isBeingDismissed && !home.transitionCoordinator;
}

static NSUInteger sg_homeAppearance;

// Let Home draw, then wait up to a minute for startup dialogs. A later appearance takes
// over from this one and can try again if we never reached the screen.
static void offerLayoutChoice(UIViewController *home, NSUInteger tries) {
    __weak UIViewController *weakHome = home;
    NSUInteger appearance = sg_homeAppearance;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *visibleHome = weakHome;
        if (!visibleHome || appearance != sg_homeAppearance || SGRestartPending() || !layoutChoicePending()) return;
        if (homeReady(visibleHome) && SGShowLayoutChoice(visibleHome)) return;
        if (tries > 1) offerLayoutChoice(visibleHome, tries - 1);
    });
}

%hook _TtC19Home_FunkisPageImpl20FunkisViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!layoutChoicePending()) return;
    sg_homeAppearance++;
    offerLayoutChoice((UIViewController *)self, 75);
}
%end

%ctor {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id previous = [defaults objectForKey:SGKeyWhatsNewSeen];
    // Earlier releases already set the tour and version markers. Reset all removes
    // both but leaves the stock flag, so it must not restore the fresh-install defaults.
    if (!previous && ![defaults objectForKey:SGKeyOnboardingSeen] && ![defaults boolForKey:SGKeyStock]) {
        if (SGRedesignAvailable() && ![defaults objectForKey:SGKeyRedesign]) SGSetEnabled(SGKeyRedesign, YES);
        if (![defaults objectForKey:SGKeySponsorBlock]) SGSetEnabled(SGKeySponsorBlock, YES);
        if (SGRedesignAvailable() && SGRedesignedUIStored() && ![defaults objectForKey:SGRKeyHomeLayout])
            [defaults setObject:@(SG_VERSION) forKey:SGKeyLayoutChoicePending];
    }
    if (![defaults boolForKey:SGKeyOnboardingSeen]) SGSetEnabled(SGKeyOnboardingSeen, YES);
    if (![previous isEqual:@(SG_VERSION)]) [defaults setObject:@(SG_VERSION) forKey:SGKeyWhatsNewSeen];

    SGCheckEnvironmentOnce();
    if (!layoutChoicePending()) return;
    %init;
    SGRequireClasses(@[@"_TtC19Home_FunkisPageImpl20FunkisViewController"]);
}
