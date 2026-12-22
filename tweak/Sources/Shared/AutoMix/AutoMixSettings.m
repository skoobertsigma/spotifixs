// The AutoMix page (App/ModSettings.x links it from the root, under either look): its header over the switch, then
// the Transition length and Match tempo, which gray out while the switch is off, the transitions set by hand
// (AutoMixEditor.m), and the logs. It has no restart note: a change takes effect at the next song.
#import "Core/SGGlass.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGPlaybackHeader.h"
#import "Shared/Player/PlaybackLog.h"
#import "AutoMix.h"
#import "AutoMixPreview.h"
#import "AutoMixMark.h"
#import "SGAutoMixPairs.h"

#if !SG_PERSONAL
static SGModRow *playerOption(NSString *title, NSString *key) {
    SGModRow *row = SGOptionRow(title, nil, key);
    row.visible = ^BOOL { return SGFlag(SGKeyAutoMix, NO); };
    row.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixPlayerOptionsDidChangeNotification object:nil];
    };
    return row;
}
#endif

static NSString *pairCount(void) {
    NSUInteger count = SGAutoMixPairCount();
    return count ? [NSString stringWithFormat:@"%lu", (unsigned long)count] : SGL(@"settings.automix.none", @"None");
}

UIViewController *SGAutoMixSettingsPage(void) {
    __block __weak SGModPage *weakPage;
    SGPlaybackHeader *header = [[SGPlaybackHeader alloc] initWithTitle:@"AutoMix"
        detail:SGL(@"settings.automix.intro", @"Each song blends into the next, on the beat when the two tempos can be matched.")
        mark:^UIImage *(BOOL on, CGFloat height) { return SGAutoMixRecords(on, round(height * 0.84)); }
        enabled:^BOOL { return SGFlag(SGKeyAutoMix, NO); }];
    SGModRow *toggle = SGOptionRow(@"AutoMix", nil, SGKeyAutoMix);
    toggle.changed = ^(BOOL on) {
        SGAutoMixApply(on);
        [header refresh];
        [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixPlayerOptionsDidChangeNotification object:nil];
    };
    // A single-color silhouette for small tiles and a pair of records for the header.
    SGWithTile(toggle, @"arrow.triangle.merge", UIColor.systemIndigoColor);
    toggle.tileGlyph = SGAutoMixMark(14);

    SGModRow *length = SGSliderRow(SGL(@"settings.automix.duration", @"Transition length"), SGL(@"settings.automix.duration_hint", @"How much of the next song plays under the last one, at most."),
        kSGAutoMixShortestBlend, kSGAutoMixLongestBlend, 1,
        ^double { return (double)SGInt(SGKeyAutoMixBlendSeconds, kSGAutoMixDefaultBlend); },
        ^(double value) {
            SGSetInt(SGKeyAutoMixBlendSeconds, lround(value));
            SGAutoMixEngineSettingsChanged();
        },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%ld s", lround(value)]; });
    length.waitsOn = SGKeyAutoMix;
    SGWithTile(length, @"timer", UIColor.systemIndigoColor);

    SGModRow *tempo = SGSwitchRow(SGL(@"settings.automix.tempo", @"Match tempo"), SGL(@"settings.automix.tempo_hint", @"Both songs ease toward each other's tempo, up to 16%, so their beats land together."), SGKeyAutoMixMatchTempo);
    tempo.waitsOn = SGKeyAutoMix;
    tempo.changed = ^(BOOL on) { SGAutoMixEngineSettingsChanged(); };
    SGWithTile(tempo, @"metronome.fill", UIColor.systemIndigoColor);

#if !SG_PERSONAL
    NSArray<SGModRow *> *player = @[
        playerOption(SGL(@"settings.automix.showprogress.title", @"Transitions in the progress bar"), SGKeyAutoMixShowProgress),
        playerOption(SGL(@"settings.automix.showqueue.title", @"Transitions in the queue"), SGKeyAutoMixShowQueue),
        playerOption(SGL(@"settings.automix.artwork.title", @"Artwork moves with the mix"), SGKeyAutoMixArtwork),
    ];
#endif

    SGModRow *pairs = SGStatActionRow(SGL(@"settings.automix.pairs", @"Saved transitions"), SGL(@"settings.automix.pairs_hint", @"Set from AutoMix transition in the player's ⋯ menu."), ^NSString * { return pairCount(); }, ^{
        NSUInteger count = SGAutoMixPairCount();
        if (!count) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.automix.forget_title", @"Forget your transitions?")
            message:SGL(@"settings.automix.forget_message", @"AutoMix will choose the transition again for each saved pair.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.automix.forget_all", @"Forget all") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            SGAutoMixPairForgetAll();
            [weakPage.tableView reloadData];
        }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
    SGWithTile(pairs, @"slider.horizontal.below.rectangle", UIColor.systemBlueColor);
    SGWithNew(pairs, @"autoMixSavedTransitions");

    SGModRow *log = SGActionRow(SGL(@"settings.automix.log", @"Copy AutoMix log"), SGL(@"settings.automix.log_hint", @"What AutoMix decided for each song this session, to paste into a report."), ^{
        UIPasteboard.generalPasteboard.string = SGAutoMixLog();
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    });
    SGWithTile(log, @"doc.on.doc.fill", UIColor.systemGrayColor);

    SGModRow *playback = SGActionRow(SGL(@"settings.automix.playback_log", @"Copy playback log"), SGL(@"settings.automix.playback_log_hint", @"Each pause, stall and skip this session, and who asked for it: Spotify, you or Spotifix."), ^{
        UIPasteboard.generalPasteboard.string = SGPlaybackLog();
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    });
    SGWithTile(playback, @"list.bullet.rectangle.fill", UIColor.systemGrayColor);

    NSString *blend = SGL(@"settings.automix.blend_note", @"Use 1× speed and queue another song. AutoMix turns off Spotify’s Crossfade and Automix. If the beats don’t match, you’ll hear a five-second fade. On a mobile connection, hotspot or Low Data Mode, songs play separately if the next one hasn’t loaded enough.");
    NSString *yours = SGL(@"settings.automix.saved_note", @"Save a transition once and it plays whenever those two songs come up in that order, in any playlist.");
    SGModPage *page = [[SGModPage alloc] initWithTitle:@"AutoMix" intro:nil sections:@[
        SGNotedSection(nil, @[toggle], nil),
        SGNotedSection(SGL(@"settings.automix.transition", @"Transition"), @[length], nil),
        SGNotedSection(nil, @[tempo], blend),
#if !SG_PERSONAL
        SGNotedSection(nil, player, SGL(@"settings.automix.player.footer", @"In both players, the bar glows and shows the transition type as songs blend. The redesigned player also marks transitions in the queue and previews crossfades on the bar and cover.")),
#endif
        SGNotedSection(SGL(@"settings.automix.your_transitions", @"Your transitions"), @[pairs], yours),
        SGNotedSection(nil, @[log, playback], nil),
    ] footer:nil];
    page.banner = header;
    page.navigationItem.title = @"";
    page.navigationItem.backButtonTitle = page.title;
    page.tiles = YES;
    weakPage = page;
    return page;
}
