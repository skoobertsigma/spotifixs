#import "MixCompatibility.h"
#import "MixCompatibilityGrade.h"
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AlbumQueue/AlbumQueue.h"
#import "Shared/ContextMenu/MenuLayout.h"
#import "Shared/MixDJ/MixDJSources.h"
#import "Shared/MixOrder/MixOrder.h"
#import "Shared/Player/PlayerState.h"

static NSString *title(void) {
    return SGL(@"settings.mixfit.title", @"Mix compatibility");
}

static NSString *grade(SGMixFitSound a, SGMixFitSound b) {
    switch (SGMixCompatibilityGrade(a, b)) {
        case SGMixSmooth: return SGL(@"settings.mixfit.smooth", @"Smooth match");
        case SGMixModerate: return SGL(@"settings.mixfit.moderate", @"Moderate match");
        case SGMixWide: return SGL(@"settings.mixfit.wide", @"Large change");
        case SGMixUnknown: return SGL(@"settings.mixfit.unknown", @"Not enough audio data to compare these songs.");
    }
}

// Add to Queue follows the listener's explicit queue, before context and
// autoplay. A context track flagged is_queued still belongs to its context.
static SPTPlayerTrack *predecessor(void) {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *previous = state.track;
    for (SPTPlayerTrack *item in SGPlayerFuture(state)) {
        if (![item respondsToSelector:@selector(URI)]) break;
        NSString *provider = [item respondsToSelector:@selector(provider)] ? item.provider : nil;
        if ([provider isKindOfClass:NSString.class] && provider.length) {
            if (![provider isEqual:@"queue"]) break;
        } else {
            NSDictionary *metadata = [item respondsToSelector:@selector(metadata)] ? item.metadata : nil;
            if (![metadata isKindOfClass:NSDictionary.class] || ![metadata[@"is_queued"] isEqual:@"true"]) break;
        }
        previous = item;
    }
    return previous;
}

static NSString *songInfo(NSString *name, SGMixFitSound sound) {
    if (!SGMixFitKnown(sound)) return name;
    NSMutableArray *facts = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"%.0f BPM", sound.bpm]];
    if (sound.wheel) [facts addObject:[NSString stringWithFormat:@"%d%@", sound.wheel, sound.minor ? @"A" : @"B"]];
    if (isfinite(sound.loudness)) [facts addObject:[NSString stringWithFormat:@"%.1f dB", sound.loudness]];
    return [NSString stringWithFormat:@"%@\n%@", name, [facts componentsJoinedByString:@" · "]];
}

static void showComparison(NSString *candidate) {
    UIViewController *top = SGTopController();
    UIWindow *window = top.viewIfLoaded.window;
    if (!window || top.presentedViewController || top.isBeingDismissed) return;
    SPTPlayerTrack *previous = predecessor();
    NSString *from = SGURIString(previous.URI);
    if (!SGMixDJIsTrackURI(from) || SGPlayerPlaybackIsRemote()) {
        SGPresentInformation(top, title(), SGL(@"settings.mixfit.local", @"Play a Spotify song on this iPhone to compare the next transition."));
        return;
    }
    NSString *previousName = [previous respondsToSelector:@selector(trackTitle)] ? previous.trackTitle : nil;
    SGAccountScope *account = SGAccountScope.current;
    uint64_t epoch = SGPlayerPublishedSourceEpoch();
    BOOL (^valid)(void) = ^BOOL {
        return account && account == SGAccountScope.current && epoch == SGPlayerPublishedSourceEpoch() &&
            !SGPlayerPlaybackIsRemote() && [from isEqualToString:SGURIString(predecessor().URI)];
    };
    NSString *changed = SGL(@"settings.mixfit.changed", @"The queue changed. Check the transition again.");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title()
        message:SGL(@"settings.mixorder.loading", @"Analysing songs…") preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    UIAlertAction *queue = [UIAlertAction actionWithTitle:SGL(@"settings.album.queue.add", @"Add to Queue")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            if (!valid()) {
                [SGGlassNotice showIn:window title:changed detail:nil symbol:@"exclamationmark.circle"];
                return;
            }
            SGQueueTrackURIs(@[candidate], ^(BOOL queued) {
                if (queued) SGShowQueueConfirmation(window, nil);
                else [SGGlassNotice showIn:window
                    title:SGL(@"liked.queue_failed", @"Couldn’t confirm the selection was queued. Check the queue before trying again.")
                    detail:nil symbol:@"exclamationmark.circle"];
            });
        }];
    queue.enabled = NO;
    [alert addAction:queue];
    SGPresentDark(alert);
    [top presentViewController:alert animated:YES completion:nil];

    // The comparison is requested explicitly. Opening a menu never makes
    // network requests, including for songs with no cached metadata.
    __weak UIAlertController *weakAlert = alert;
    __block NSDictionary *names;
    __block BOOL ready = NO;
    void (^render)(void) = ^{
        UIAlertController *panel = weakAlert;
        if (!panel || !ready || panel.isBeingDismissed) return;
        if (!valid()) { panel.message = changed; queue.enabled = NO; return; }
        SGMixFitSound a = SGMixFitForURI(from), b = SGMixFitForURI(candidate);
        NSString *left = previousName.length ? previousName : names[from][@"title"] ?: SGL(@"settings.mixfit.before", @"Previous song");
        NSString *right = names[candidate][@"title"] ?: SGL(@"settings.mixfit.after", @"Selected song");
        panel.title = grade(a, b);
        panel.message = [NSString stringWithFormat:@"%@\n↓\n%@", songInfo(left, a), songInfo(right, b)];
        queue.enabled = YES;
    };
    SGMixDJTrackInfo(@[from, candidate], ^(NSDictionary *info) { names = info; render(); });
    dispatch_group_t work = dispatch_group_create();
    for (NSString *uri in [NSSet setWithObjects:from, candidate, nil]) {
        if (SGMixFitKnown(SGMixFitForURI(uri))) continue;
        dispatch_group_enter(work);
        SGMixDJSoundOf(uri, 8, ^(NSDictionary *sound) { dispatch_group_leave(work); });
    }
    dispatch_group_notify(work, dispatch_get_main_queue(), ^{ ready = YES; render(); });
}

UIAction *SGMixCompatibilityAction(NSString *candidate) {
    if (!SGMixDJIsTrackURI(candidate)) return nil;
    UIAction *action = [UIAction actionWithTitle:title() image:[UIImage systemImageNamed:@"waveform"]
        identifier:@"spotifix.mixCompatibility" handler:^(UIAction *item) { showComparison(candidate); }];
    SGMixFitSound a = SGMixFitForURI(SGURIString(predecessor().URI)), b = SGMixFitForURI(candidate);
    if (SGMixFitKnown(a) && SGMixFitKnown(b) && !SGPlayerPlaybackIsRemote()) action.subtitle = grade(a, b);
    return action;
}

@interface SGMixCompatibilityButton : UIButton
@property (nonatomic, copy) NSString *candidate;
@property (nonatomic, weak) UIViewController *sheet;
@end

@implementation SGMixCompatibilityButton
- (void)compare {
    UIViewController *sheet = self.sheet;
    NSString *uri = self.candidate;
    if (!sheet || !uri || !sheet.viewIfLoaded.window) return;
    [sheet dismissViewControllerAnimated:YES completion:^{ showComparison(uri); }];
}
@end

void SGMixCompatibilityInstall(UIViewController *sheet, UITableView *table, NSString *candidate) {
    if (!table) return;
    UIView *existing = table.tableFooterView;
    SGMixCompatibilityButton *button = [existing isKindOfClass:SGMixCompatibilityButton.class] ? (id)existing : nil;
    if (!SGMixDJIsTrackURI(candidate) || [candidate isEqual:SGURIString(SGPlayerState().track.URI)] ||
        [SGRMenuLayoutForKey(SGKeyTrackMenuLayout)[@"hidden"] containsObject:SGRSpotifyIDPrefix @"11"]) {
        if (button) table.tableFooterView = nil;
        return;
    }
    if (existing && !button) return;
    if (!button) {
        button = [[SGMixCompatibilityButton alloc] initWithFrame:CGRectZero];
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        config.image = [UIImage systemImageNamed:@"waveform"];
        config.imagePadding = 12;
        config.title = title();
        config.baseForegroundColor = UIColor.labelColor;
        config.titleLineBreakMode = NSLineBreakByWordWrapping;
        button.configuration = config;
        button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
        button.accessibilityLabel = title();
        button.accessibilityIdentifier = @"spotifix.mixCompatibility";
        [button addTarget:button action:@selector(compare) forControlEvents:UIControlEventTouchUpInside];
    }
    button.sheet = sheet;
    button.candidate = candidate;
    CGFloat width = table.bounds.size.width;
    CGFloat height = MAX(56, [button sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    CGSize size = CGSizeMake(width, height);
    if (!existing || !CGSizeEqualToSize(button.bounds.size, size)) {
        button.frame = (CGRect){CGPointZero, size};
        table.tableFooterView = button;
        [table invalidateIntrinsicContentSize];
    }
}
