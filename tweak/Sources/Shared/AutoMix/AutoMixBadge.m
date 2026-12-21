// The AutoMix badge: while two songs are mixed, a glass pill under the Dynamic Island says so, as Apple Music shows
// AutoMix at work, with the two covers in it: the old one slides out and fades as the new one slides in and comes up,
// in step with the mix itself (SGAutoMixEngineMixProgress). It springs in as the mix starts and out once it is over.
// Beside the covers, AutoMix's own mark (AutoMixMark.h) and its name, over a hairline of the brand's spot color that
// fills as the mix goes. Nothing else in it moves: the covers and the hairline already say a mix is under way.
//
// It lives in a window of its own above Spotify's, which takes no touches, so nothing of Spotify's is hooked or moved
// for it, under either look. Its glass is the mod's (Core/SGGlass.h): Liquid Glass from iOS 26, a blur below.
// Updated 30 times a second from a timer, not a display link: a display link capped below 120 Hz drags the player's
// transitions down with it (AGENTS.md). Only with the app in front, where it can be seen: a mix planned in the
// background arms nothing, and the timer stops as the app leaves the front and starts again as it comes back, for
// a mix armed in front that is still to come or under way. Main queue.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Core/SGGlass.h"
#import "Shared/Player/PlayerState.h"
#import "AutoMix.h"
#import "AutoMixMark.h"
#import "SGAutoMixEngine.h"

static const CGFloat kHeight = 46, kCover = 32, kWidth = 176;

@interface SGAutoMixBadge : NSObject
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIView *pill;
@property (nonatomic, strong) UIImageView *oldCover, *freshCover;
@property (nonatomic, strong) UIView *track, *fill;     // the mix's progress, a hairline along the pill's foot
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic) BOOL shown;
@property (nonatomic) CFAbsoluteTime overAt;
@end

static SGAutoMixBadge *sg_badge;
static NSCache<NSString *, UIImage *> *sg_covers;
// The badge holds the covers of the last mix planned: it was armed in front. A mix planned in the background is
// not, and coming back to the front shows nothing for it rather than the mix before's covers.
static BOOL sg_armed;

// The cover a track names, as SGLastTrack.m reads it: Spotify's picture on i.scdn.co.
static NSString *coverAddress(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] && [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    for (NSString *field in @[@"image_large_url", @"image_url", @"image_xlarge_url"]) {
        id value = metadata[field];
        if (![value isKindOfClass:NSString.class] || ![value length]) continue;
        if ([value hasPrefix:@"https://"]) return value;
        if ([value hasPrefix:@"spotify:image:"]) return [@"https://i.scdn.co/image/" stringByAppendingString:[value substringFromIndex:14]];
    }
    return nil;
}

static void loadCover(SPTPlayerTrack *track, UIImageView *into) {
    // Reused views can be armed again before the last download returns, even for a cache hit or no cover.
    static char requestKey;
    NSString *address = coverAddress(track);
    objc_setAssociatedObject(into, &requestKey, address, OBJC_ASSOCIATION_COPY_NONATOMIC);
    into.image = nil;
    if (!address) return;
    if (!sg_covers) {
        sg_covers = [NSCache new];
        sg_covers.countLimit = 32;
    }
    UIImage *kept = [sg_covers objectForKey:address];
    if (kept) {
        into.image = kept;
        return;
    }
    NSURL *url = [NSURL URLWithString:address];
    if (!url) return;
    __weak UIImageView *weak = into;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        // Decode on the session queue at the editor's largest cover size (52 pt at 3x).
        UIImage *image = data ? [[UIImage imageWithData:data] imageByPreparingThumbnailOfSize:CGSizeMake(156, 156)] : nil;
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [sg_covers setObject:image forKey:address];
            UIImageView *view = weak;
            if (view && [address isEqual:objc_getAssociatedObject(view, &requestKey)]) view.image = image;
        });
    }] resume];
}

void SGAutoMixLoadCover(SPTPlayerTrack *track, UIImageView *into) {
    loadCover(track, into);
}

static UIImageView *coverView(void) {
    UIImageView *view = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kCover, kCover)];
    view.contentMode = UIViewContentModeScaleAspectFill;
    view.clipsToBounds = YES;
    view.layer.cornerRadius = 7;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    return view;
}

static UIWindowScene *activeScene(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class] && scene.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)scene;
    }
    return nil;
}

@implementation SGAutoMixBadge

- (BOOL)build {
    if (self.window) return YES;
    UIWindowScene *scene = activeScene();
    if (!scene) return NO;
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.windowLevel = UIWindowLevelAlert + 1;
    window.userInteractionEnabled = NO;
    window.backgroundColor = UIColor.clearColor;
    window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    root.view.userInteractionEnabled = NO;
    window.rootViewController = root;

    UIVisualEffectView *pill = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    pill.frame = CGRectMake(0, 0, kWidth, kHeight);
    pill.layer.cornerRadius = kHeight / 2;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.clipsToBounds = YES;
    pill.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [root.view addSubview:pill];

    UIView *content = pill.contentView;
    self.oldCover = coverView();
    self.freshCover = coverView();
    CGFloat inset = (kHeight - kCover) / 2;
    self.oldCover.center = self.freshCover.center = CGPointMake(inset + kCover / 2 + 6, kHeight / 2);
    [content addSubview:self.oldCover];
    [content addSubview:self.freshCover];

    // Align the rings and the word above the progress line.
    UIImageView *symbol = [[UIImageView alloc] initWithImage:SGAutoMixMark(14)];
    symbol.tintColor = SGBrandMirror();
    [symbol sizeToFit];
    symbol.center = CGPointMake(inset + kCover + 28, (kHeight - 4) / 2);
    [content addSubview:symbol];

    UILabel *name = [UILabel new];
    name.text = @"AutoMix";
    name.textColor = UIColor.whiteColor;
    name.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold] maximumPointSize:18];
    [name sizeToFit];
    name.frame = CGRectMake(CGRectGetMaxX(symbol.frame) + 6, (kHeight - 4 - name.bounds.size.height) / 2,
                            name.bounds.size.width, name.bounds.size.height);
    name.isAccessibilityElement = YES;
    name.accessibilityLabel = @"AutoMix";
    [content addSubview:name];
    // As wide as what it holds.
    CGFloat width = MAX(kWidth - 24, CGRectGetMaxX(name.frame) + 18);
    pill.frame = CGRectMake(0, 0, width, kHeight);

    CGFloat trackX = CGRectGetMinX(symbol.frame);
    self.track = [[UIView alloc] initWithFrame:CGRectMake(trackX, kHeight - 8, width - trackX - 18, 2)];
    self.track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
    self.track.layer.cornerRadius = 1;
    self.track.clipsToBounds = YES;
    [content addSubview:self.track];
    self.fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 2)];
    self.fill.backgroundColor = SGBrandSpot();
    self.fill.layer.cornerRadius = 1;
    [self.track addSubview:self.fill];

    self.pill = pill;
    self.window = window;
    return YES;
}

- (void)place {
    UIView *root = self.window.rootViewController.view;
    CGFloat top = root.safeAreaInsets.top > 0 ? root.safeAreaInsets.top + 6 : 12;
    self.pill.center = CGPointMake(root.bounds.size.width / 2, top + kHeight / 2);
}

// The covers at mix progress p: the old one slides left, shrinks and fades; the new one comes in from the right.
- (void)showProgress:(double)p {
    p = fmax(0, fmin(1, p));
    double eased = p * p * (3 - 2 * p);
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    self.oldCover.alpha = 1 - eased;
    self.oldCover.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformScale(CGAffineTransformMakeTranslation(-10 * eased, 0), 1 - 0.18 * eased, 1 - 0.18 * eased);
    self.freshCover.alpha = eased;
    self.freshCover.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformScale(CGAffineTransformMakeTranslation(10 * (1 - eased), 0), 0.82 + 0.18 * eased, 0.82 + 0.18 * eased);
    self.fill.frame = CGRectMake(0, 0, self.track.bounds.size.width * p, 2);
}

- (void)appear {
    if (self.shown || ![self build]) return;
    self.shown = YES;
    self.window.hidden = NO;
    [self place];
    [self showProgress:0];
    self.pill.alpha = 0;
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    self.pill.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformScale(CGAffineTransformMakeTranslation(0, -30), 0.8, 0.8);
    [UIView animateWithDuration:reduce ? 0.18 : 0.55 delay:0 usingSpringWithDamping:reduce ? 1 : 0.72 initialSpringVelocity:0.4 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.pill.alpha = 1;
        self.pill.transform = CGAffineTransformIdentity;
    } completion:nil];
}

- (void)disappear {
    if (!self.shown) return;
    self.shown = NO;
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:reduce ? 0.16 : 0.35 delay:0 options:UIViewAnimationOptionCurveEaseIn | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self.pill.alpha = 0;
        self.pill.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformScale(CGAffineTransformMakeTranslation(0, -24), 0.85, 0.85);
    } completion:^(BOOL finished) {
        if (self.shown) return;
        self.window.hidden = YES;
    }];
}

- (void)tick {
    double progress = SGAutoMixEngineMixProgress();
    BOOL active = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (progress >= 0 && active) {
        self.overAt = 0;
        [self appear];
        [self showProgress:progress];
        return;
    }
    if (self.shown) {
        // Held a moment on the new cover, then gone.
        [self showProgress:1];
        if (!self.overAt) self.overAt = CFAbsoluteTimeGetCurrent();
        if (CFAbsoluteTimeGetCurrent() - self.overAt > 0.8 || !active) [self disappear];
        if (active) return;
    }
    // Nothing shown and no mix coming (the lookahead still reads the new song while a plan is made): the timer goes
    // until the next mix is armed. Out of the front nothing can be seen, so it goes too, and the app coming back
    // starts it again (SGAutoMixBadgeArm's observer).
    if (active && SGAutoMixEnginePhase() == SGAutoMixLookahead) return;
    [self.timer invalidate];
    self.timer = nil;
}

@end

static void startTicking(void) {
    if (sg_badge.timer) return;
    sg_badge.timer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *timer) { [sg_badge tick]; }];
    [NSRunLoop.mainRunLoop addTimer:sg_badge.timer forMode:NSRunLoopCommonModes];
}

void SGAutoMixBadgeArm(SPTPlayerTrack *old, SPTPlayerTrack *fresh) {
    sg_armed = NO;
    // In the background no window, no covers fetched and no timer: nothing of it could be seen.
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (!sg_badge) sg_badge = [SGAutoMixBadge new];
    if (![sg_badge build]) return;
    loadCover(old, sg_badge.oldCover);
    loadCover(fresh, sg_badge.freshCover);
    sg_armed = YES;
    static dispatch_once_t observing;
    dispatch_once(&observing, ^{
        // Posted on main, but heard without a queue and handed on, as every observer of the mod's is (AGENTS.md).
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (sg_armed && (SGAutoMixEngineMixProgress() >= 0 || SGAutoMixEnginePhase() == SGAutoMixLookahead)) startTicking();
            });
        }];
    });
    startTicking();
}

void SGAutoMixBadgeHide(void) {
    [sg_badge disappear];
}
