#import "EchoTools.h"
#import "EchoControls.h"
#import "EchoDiscovery.h"
#import "MixDJ.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/Account/SGAccountScope.h"

static NSString *whyTitle(void) { return SGL(@"echo.why.title", @"Why this song?"); }

@interface SGEchoWhyPage : SGModPage
@end

@implementation SGEchoWhyPage
- (void)viewDidLoad {
    [super viewDidLoad];
    for (NSString *name in @[SGMixDJChangedNotification, SGAccountDidChange])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(render:) name:name object:nil];
    [self render:nil];
}

- (void)render:(NSNotification *)note {
    NSMutableArray *sections = [NSMutableArray array];
    for (NSNumber *playing in @[@YES, @NO]) {
        NSDictionary *facts = SGEchoPickFacts(playing.boolValue);
        if (!facts) continue;
        NSString *label = playing.boolValue ? SGL(@"settings.player.queue.now", @"Now Playing") :
            SGL(@"settings.player.queue.menu", @"Playing Next");
        SGModRow *song = SGStatRow(facts[@"title"], ^NSString *{ return facts[@"artist"]; });
        [sections addObject:SGNotedSection(label, @[song], facts[@"reason"])];
    }
    NSString *hint = sections.count ? SGL(@"echo.why.hint", @"These are the signals Echo found when it ranked each song. Turn on Show pick details for the numbers.")
        : SGL(@"echo.why.wait", @"When Echo picks a song, you’ll see where it came from and how it fits your listening here.");
    [self updateIntro:hint sections:sections];
}
@end

SGModRow *SGEchoWhyRow(void) {
    SGModRow *row = SGPageRow(whyTitle(), ^UIViewController *{
        return [[SGEchoWhyPage alloc] initWithTitle:whyTitle() intro:nil sections:@[] footer:nil];
    });
    row.searchLeaf = YES;
    return SGWithTile(SGSearchIdentified(row, @"echo.why"), @"questionmark.bubble", UIColor.systemBlueColor);
}

#define SGKeyEchoRotation @"spotifyglass.mixdj.artistRotation"

NSUInteger SGEchoRotationGap(void) {
    return SGEchoRotationSize(SGInt(SGKeyEchoRotation, 0));
}

SGModRow *SGEchoRotationRow(void) {
    NSArray *gaps = @[@0, @1, @2, @3, @5, @10];
    NSArray *labels = @[SGL(@"common.off", @"Off"), @"1", @"2", @"3", @"5", @"10"];
    SGModRow *row = SGMenuRow(SGL(@"echo.rotation.title", @"Artist rotation"), labels,
        ^NSString *{ return labels[[gaps indexOfObject:@(SGEchoRotationGap())]]; }, ^(NSInteger index) {
            if (index < 0 || (NSUInteger)index >= gaps.count) return;
            NSInteger gap = [gaps[index] integerValue];
            if (SGEchoRotationGap() == (NSUInteger)gap) return;
            SGSetInt(SGKeyEchoRotation, gap);
            SGEchoRotationChanged();
        });
    row.subtitle = SGL(@"echo.rotation.hint", @"Choose how many other Echo picks must play before the same lead artist can return. Songs you queue stay in place.");
    return SGWithTile(SGSearchIdentified(row, @"echo.rotation"), @"person.2.wave.2", UIColor.systemOrangeColor);
}

#define SGKeyEchoEnergy @"spotifyglass.mixdj.energy"
#define SGKeyEchoIntensity @"spotifyglass.mixdj.intensity"

static NSInteger levelFor(NSString *key) {
    NSInteger value = SGInt(key, 50);
    return value >= 0 && value <= 100 ? value : 50;
}

NSInteger SGEchoMoodEnergy(void) { return levelFor(SGKeyEchoEnergy); }
NSInteger SGEchoMoodIntensity(void) { return levelFor(SGKeyEchoIntensity); }

static NSString *moodTitle(void) { return SGL(@"echo.mood.title", @"Live mood steering"); }
static NSUInteger revision;

static SGModRow *moodSlider(NSString *key, NSString *label, NSString *hint) {
    BOOL familiar = [key isEqual:SGKeyEchoDiscovery];
    SGModRow *row = SGSliderRow(label, hint, 0, 100, 1, ^double {
        return familiar ? 100 - SGEchoDiscoveryLevel() : levelFor(key);
    }, ^(double value) {
        NSInteger amount = lround(familiar ? 100 - value : value);
        if (amount == levelFor(key)) return;
        SGSetInt(key, amount);
        NSUInteger edited = ++revision;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (edited == revision) SGEchoMoodChanged();
        });
    }, ^NSString *(double value) { return [NSString stringWithFormat:@"%ld%%", lround(value)]; });
    return SGSearchIdentified(row, key);
}

static SGModPage *moodPage(void) {
    __block __weak SGModPage *page;
    NSArray *sliders = @[
        moodSlider(SGKeyEchoEnergy, SGL(@"echo.mood.energy", @"Energy"),
            SGL(@"echo.mood.energy_hint", @"Slide right for a faster beat.")),
        moodSlider(SGKeyEchoIntensity, SGL(@"echo.mood.intensity", @"Intensity"),
            SGL(@"echo.mood.intensity_hint", @"Slide right for songs with a louder sound. Playback volume stays the same.")),
        moodSlider(SGKeyEchoDiscovery, SGL(@"echo.mood.familiar", @"Familiarity"),
            SGL(@"echo.mood.familiar_hint", @"Slide right for more familiar music. This moves Discovery in the opposite direction."))
    ];
    SGModRow *reset = SGActionRow(SGL(@"common.reset", @"Reset"), nil, ^{
        revision++;
        for (NSString *key in @[SGKeyEchoEnergy, SGKeyEchoIntensity, SGKeyEchoDiscovery]) SGSetInt(key, 50);
        SGEchoMoodChanged();
        [page.tableView reloadData];
    });
    SGModRow *next = SGStatRow(SGL(@"settings.player.queue.menu", @"Playing Next"), ^NSString *{
        return SGMixDJMenuSubtitle();
    });
    SGModPage *result = [[SGModPage alloc] initWithTitle:moodTitle()
        intro:SGL(@"echo.mood.hint", @"Guide Echo’s upcoming picks as you listen. At 50% each slider is neutral. Songs already queued stay in place.")
        sections:@[SGSection(nil, @[next]), SGSection(nil, sliders), SGSection(nil, @[reset])] footer:nil];
    page = result;
    return result;
}

SGModRow *SGEchoMoodRow(void) {
    SGModRow *row = SGPageRow(moodTitle(), ^UIViewController *{ return moodPage(); });
    return SGWithTile(SGSearchIdentified(row, @"echo.mood"), @"slider.horizontal.3", UIColor.systemPinkColor);
}
