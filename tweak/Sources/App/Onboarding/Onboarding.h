// A fresh install offers App layout when Home first appears after login.
// The full welcome tour and What's new remain available from Mod Settings.
#import <UIKit/UIKit.h>

#define SGKeyOnboardingSeen @"spotifyglass.onboarding.seen"
#define SGKeyWhatsNewSeen @"spotifyglass.whatsnew.seen"

// Install-local like the tour marker. Keep it across launches until the chooser reaches the screen.
#define SGKeyLayoutChoicePending @"spotifyglass.onboarding.layoutPending"
BOOL SGShowLayoutChoice(UIViewController *home);
// Both entry points share the layout order and preview. Only first launch may restart.
NSArray<NSString *> *SGLayoutChoiceNames(void);
UIViewController *SGLayoutChoicePage(BOOL firstLaunch);
static inline void SGFinishLayoutChoice(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyLayoutChoicePending];
}

// Presents the tour over the top of the app; does nothing while it is already up.
void SGShowOnboarding(void);
// Other sheets wait while the layout chooser, tour or What's new holds the screen.
BOOL SGOnboardingShowing(void);

// WhatsNew.m: this build's section of CHANGELOG.md, read through App/About/Update.m's parser; empty for a
// build with no section of its own, which then has no sheet and no row.
@class SGUpdateChange;
NSArray<SGUpdateChange *> *SGWhatsNewChanges(void);
void SGShowWhatsNew(void);
BOOL SGWhatsNewShowing(void);

// Environment.m: what about the install can work against the mod. Said once per install state, a few
// seconds after Spotify comes up and behind the tour, What's new and the signing sheet, and kept as
// warning rows at the top of Mod Settings while it lasts.
// MadeFor is the release base. The IPA build reads flags from its actual input.
// Supported and likely-working versions skip the install warning; About distinguishes the latter.
#define SGSpotifyMadeFor @"9.2.6"
#define SGSpotifySupportedVersions @[@"9.1.90", @"9.2.0", @"9.2.2", @"9.2.4", SGSpotifyMadeFor, @"9.2.10"]
#define SGSpotifyLikelyWorksVersions @[]
@class SGModRow;
// SGEeveeSpotifyInjected() is Shared/Lyrics/Lyrics.h's.
NSString *SGSpotifyVersion(void);
NSArray<SGModRow *> *SGEnvironmentWarningRows(void);
void SGCheckEnvironmentOnce(void);

// The tour's prominent glass button, also What's new's Continue.
UIButton *SGOnboardingButton(NSString *title);
