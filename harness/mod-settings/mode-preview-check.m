// Run the simulator's draft and preview checks without Spotify or the settings root.
#import "App/ModePicker.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Settings/SGPageStyle.h"
#import "../shared/mode-color.h"
#import "../harness-fail.h"
#import "mode-preview-check.inc"

@interface PreviewTrack : NSObject
@end
@implementation PreviewTrack
- (NSString *)URI { return @"spotify:track:fixture"; }
- (NSString *)trackTitle { return @"Current track"; }
- (NSString *)artistName { return @"Current artist"; }
- (SPTPlayerTrack *)track { return (id)self; }
- (BOOL)isPaused { return NO; }
- (double)position { return 30; }
- (double)duration { return 120; }
@end

static PreviewTrack *playing;
static UIImage *cover;
static NSUInteger coverReads;
SPTPlayerState *SGPlayerState(void) { return (id)playing; }
NSString *SGURIString(id uri) { return uri; }
UIImage *SGRNowPlayingArtwork(NSString **trackURI, NSString **identity) {
    ++coverReads;
    if (trackURI) *trackURI = playing.URI;
    return cover;
}
void SGOfferRestart(NSString *message) { HARNESS_FAIL(@"Preview offered a restart: %@", message); }

// This app has an isolated defaults domain. Switch the background choice
// while keeping the same live track to catch stale poster and artwork reuse.
static void checkPlayingCover(NSArray *names, void (^check)(BOOL, NSString *)) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id saved = [defaults objectForKey:SGKeyModePlayerBackground];
    SGSetInt(SGKeyModePlayerBackground, SGRPlayerBackgroundAnimated);
    playing = [PreviewTrack new];
    cover = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [UIColor.systemIndigoColor setFill];
            UIRectFill(CGRectMake(0, 0, 64, 64));
        }];
    coverReads = 0;
    UIViewController *picker = SGModePicker(names, names);
    picker.view.frame = CGRectMake(0, 0, 390, 568);
    NSOperationQueue *photos = [picker valueForKey:@"images"];
    photos.suspended = YES;
    UISegmentedControl *collection = [picker valueForKey:@"collection"];
    collection.selectedSegmentIndex = 1;
    [collection sendActionsForControlEvents:UIControlEventValueChanged];
    NSArray<UIButton *> *chips = [picker valueForKey:@"chips"];
    [chips[SGModeArrakis] sendActionsForControlEvents:UIControlEventTouchUpInside];
    UIView *sample = [picker valueForKey:@"sample"];
    UISegmentedControl *frame = [sample valueForKey:@"frameChoice"];
    frame.selectedSegmentIndex = 1;
    void (^refresh)(void) = ^{
        [frame sendActionsForControlEvents:UIControlEventValueChanged];
        [picker.view layoutIfNeeded];
        [sample layoutIfNeeded];
    };
    refresh();
    UIImageView *art = [sample valueForKey:@"art"], *scene = [sample valueForKey:@"scene"];
    UILabel *title = [sample valueForKey:@"track"], *artist = [sample valueForKey:@"artist"];
    CALayer *rail = [sample valueForKey:@"rail"];
    UIButton *play = [sample valueForKey:@"play"];
    check(art.image == cover && [title.text isEqual:playing.trackTitle] && [artist.text isEqual:playing.artistName] &&
          scene.hidden && ![picker valueForKey:@"requestedPoster"] && play.imageEdgeInsets.left == 0 &&
          previewKeysMatch([sample valueForKey:@"transport"], play, SGModeArrakis, NO) &&
          rail.bounds.size.width > 0 && fabs(rail.sublayers.firstObject.bounds.size.width - rail.bounds.size.width / 4) < .01,
          @"a playing track keeps its artwork, plain centered Pause and one quarter progress");
    SGSetInt(SGKeyModePlayerBackground, SGRPlayerBackgroundScene);
    refresh();
    NSOperation *poster = [picker valueForKey:@"requestedPoster"];
    check(!scene.hidden && poster && art.image == cover && !art.hidden, @"explicit wallpaper stays behind the cover");
    SGSetInt(SGKeyModePlayerBackground, SGRPlayerBackgroundBlack);
    refresh();
    UIImageView *backdrop = [sample valueForKey:@"backdrop"];
    check(scene.hidden && !scene.image && backdrop.hidden && art.image == cover && coverReads == 1,
          @"switching to Black clears both backdrops without reading artwork twice");
    [photos cancelAllOperations];
    photos.suspended = NO;
    if (saved) [defaults setObject:saved forKey:SGKeyModePlayerBackground];
    else [defaults removeObjectForKey:SGKeyModePlayerBackground];
    SGPrefsChanged();
    playing = nil;
    cover = nil;
}

@interface ModePreviewScene : UIResponder <UIWindowSceneDelegate>
@end

@implementation ModePreviewScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    NSMutableArray *names = [NSMutableArray array];
    for (SGVisualMode mode = SGModeNormal; mode < SGModeCount; ++mode)
        [names addObject:SGModePhotoKey(mode) ?: @"Normal"];
    __block NSUInteger checks = 0, failures = 0;
    void (^check)(BOOL, NSString *) = ^(BOOL ok, NSString *what) {
        if (!ok) {
            fprintf(stderr, "Mode preview check %lu: %s\n", (unsigned long)checks + 1, what.UTF8String);
            ++failures;
        }
        ++checks;
    };
    checkModeDraft(^{ return SGModePicker(names, names); }, check);
    checkPlayingCover(names, check);
    if (failures) HARNESS_FAIL(@"%lu of %lu mode preview checks failed", (unsigned long)failures, (unsigned long)checks);
    printf("PASS mode preview: %ld modes, %lu checks\n", (long)SGModeCount, (unsigned long)checks);
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
