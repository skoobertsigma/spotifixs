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
    [banner step:[banner valueForKey:@"next"]];
    HARNESS_CHECK(SGRSelectedPlayerStyle() == 0);
    [banner step:[banner valueForKey:@"previous"]];
    HARNESS_CHECK(SGRSelectedPlayerStyle() == SGRStyleCount() - 1);
    if (saved) [prefs setObject:saved forKey:SGRKeyPlayerStyle];
    else [prefs removeObjectForKey:SGRKeyPlayerStyle];
    SGPrefsChanged();
    puts("PASS Player styles search, settings selection, wrap and passive previews");
}
