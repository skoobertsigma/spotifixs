// The real settings picker, registered surfaces and preferences on Catalyst.
// There is no Spotify instance here. Searching must not ask for a sample.
#define SGR_STYLE_SURFACES_ONLY 1
#import "Redesigned/Player/PlayerStyles.m"
#import "Redesigned/Player/PlayerStylesSettings.inc"
#import "Settings/SGSettingsIndex.h"
#import "../harness-fail.h"

static NSInteger artworkReads;
UIImage *SGRNowPlayingArtwork(NSString **uri, NSString **identity) { artworkReads++; return nil; }
NSString *SGURIString(id uri) { return nil; }
SPTPlayerState *SGPlayerState(void) { return nil; }
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
SGRMotionMode SGRCurrentMotion(void) { return SGRMotionStandard; }

static SGVisualGallery *loadedGallery(UIViewController *page) {
    HARNESS_CHECK([page conformsToProtocol:@protocol(SGStandaloneSettingsPage)]);
    HARNESS_CHECK(!page.isViewLoaded);
    SGVisualGallery *gallery = (id)page.view;
    HARNESS_CHECK([gallery isKindOfClass:SGVisualGallery.class]);
    gallery.frame = CGRectMake(0, 0, 393, 852);
    [gallery layoutIfNeeded];
    return gallery;
}

static void checkStagedChoice(void) {
    NSString *key = @"harness.staged.choice";
    SGSetInt(key, 1);
    SGModRow *row = SGChoiceRow(@"Layout", nil, key, @[@"One", @"Two", @"Three"], 0);
    __block NSInteger commits = 0, builds = 0;
    row.chosen = ^(NSInteger index) {
        HARNESS_CHECK(SGInt(key, -1) == index);
        commits++;
    };
    row.visualPreview = ^UIView *(NSInteger index, CGSize size) {
        builds++;
        UIView *candidate = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
        candidate.tag = 10 + index;
        return candidate;
    };
    __attribute__((objc_precise_lifetime)) UIViewController *picker = row.page();
    HARNESS_CHECK(!builds);
    SGVisualGallery *gallery = loadedGallery(picker);
    HARNESS_CHECK(gallery.currentPreview.tag == 11 && gallery.savedIndex == 1 && builds == 3);
    gallery.selectedIndex = 2;
    HARNESS_CHECK(gallery.currentPreview.tag == 12 && SGInt(key, -1) == 1);
    gallery.onBack();
    gallery.onSet(2);
    HARNESS_CHECK(!commits && SGInt(key, -1) == 1);
    picker = row.page();
    gallery = loadedGallery(picker);
    gallery.selectedIndex = 0;
    gallery.onSet(0);
    gallery.onSet(1);
    HARNESS_CHECK(commits == 1 && SGInt(key, -1) == 0);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    SGPrefsChanged();
}

void checkPlayerStyleSettings(void) {
    SGModRow *row = SGRPlayerStylesSettingsRow();
    SGModPage *root = [[SGModPage alloc] initWithTitle:@"Root" intro:nil sections:@[SGSection(nil, @[row])] footer:nil];
    SGSettingsIndex *index = [SGSettingsIndex new];
    [index startWithRoot:root];
    while ([index step]) {}
    SGSettingsHit *result = [index hitsForQuery:@"vinyl"].firstObject;
    HARNESS_CHECK([result.place.firstObject isEqual:row.searchIdentifier]);
    HARNESS_CHECK(!artworkReads);
    [index stop];
    SGRStyleOptionsPage *page = (id)row.page();
    HARNESS_CHECK(!page.isViewLoaded && !artworkReads && page.sections.count == 2);
    SGModRow *layout = page.sections.firstObject.rows.firstObject;
    SGModRow *open = page.sections.firstObject.rows.lastObject;
    HARNESS_CHECK([open.key isEqual:SGRKeyStyleAutoOpen] && !open.defaultOn);
    HARNESS_CHECK([page.sections.lastObject.rows.firstObject.key isEqual:SGRKeyStyleMotion]);
    HARNESS_CHECK([page.sections.lastObject.rows.lastObject.key isEqual:SGRKeyStyleWords]);
    HARNESS_CHECK(layout.menu.count == 7);
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    id saved = [prefs objectForKey:SGRKeyPlayerStyle];
    SGSetInt(SGRKeyPlayerStyle, -3);
    HARNESS_CHECK(SGRSelectedPlayerStyle() == SGRStyleArc);
    [page loadViewIfNeeded];
    HARNESS_CHECK(artworkReads == 1 && page.banner);
    SGRStyleSample *banner = (id)page.banner;
    for (NSInteger i = 0; i < SGRStyleCount(); ++i) {
        layout.chosen(i);
        HARNESS_CHECK(SGRSelectedPlayerStyle() == i && [row.value() isEqual:layout.menu[i]]);
        SGRStyleSurface *sample = (id)banner.subviews.lastObject.subviews.firstObject;
        HARNESS_CHECK(sample.preview && sample.paused && !sample.moving && !sample.userInteractionEnabled);
        HARNESS_CHECK(banner.subviews.count == 3);
    }
    __block NSInteger proposed = NSNotFound;
    banner.choose = ^(NSInteger index) { proposed = index; };
    [banner step:[banner valueForKey:@"next"]];
    NSInteger last = SGRStyleCount() - 1;
    HARNESS_CHECK(proposed == 0 && SGRSelectedPlayerStyle() == last);
    __attribute__((objc_precise_lifetime)) UIViewController *picker = SGVisualChoicePage(layout, proposed);
    SGVisualGallery *gallery = loadedGallery(picker);
    HARNESS_CHECK(gallery.savedIndex == last && !gallery.selectedIndex);
    for (NSInteger i = 0; i <= last; i++) {
        gallery.selectedIndex = i;
        SGRStyleSurface *sample = (id)gallery.currentPreview.subviews.firstObject;
        HARNESS_CHECK(sample.preview && !sample.moving && !sample.userInteractionEnabled);
        HARNESS_CHECK(SGRSelectedPlayerStyle() == last);
    }
    gallery.onBack();
    [banner step:[banner valueForKey:@"previous"]];
    HARNESS_CHECK(proposed == last - 1 && SGRSelectedPlayerStyle() == last);
    picker = SGVisualChoicePage(layout, proposed);
    gallery = loadedGallery(picker);
    gallery.onSet(gallery.selectedIndex);
    HARNESS_CHECK(SGRSelectedPlayerStyle() == last - 1 && [layout.value() isEqual:layout.menu[last - 1]]);
    checkStagedChoice();
    if (saved) [prefs setObject:saved forKey:SGRKeyPlayerStyle];
    else [prefs removeObjectForKey:SGRKeyPlayerStyle];
    SGPrefsChanged();
    puts("PASS Player styles search, saved choice, Cancel, single Set and passive previews");
}
