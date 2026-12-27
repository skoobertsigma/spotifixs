#import "Shared/ShaderPort/SGPortRenderer.h"
#import "Shared/ShaderPort/SGPortLyricMotion.h"
#import <AVFoundation/AVFoundation.h>
#import "metal-failure.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Settings/SGSettingsIndex.h"
#import "../harness-wait.h"
#include <stdatomic.h>

#import "Settings/SGModPage.h"
#import "Core/SGVisualMode.m"
SGModRow *SGLyricsWordTimingRow(void) { return SGActionRow(@"Timing", nil, nil); }
NSNotificationName const SGPortSceneVideoChanged = @"SGPortSceneVideoChanged";
NSURL *SGPortSceneVideoURL(SGPortShader *shader) { return nil; }
void SGPortChooseSceneVideo(SGPortShader *shader) {}
void SGPortRemoveSceneVideo(SGPortShader *shader) {}

static NSURL *root;
static NSBundle *resources, *app;
static atomic_uint rootReads;
static dispatch_semaphore_t holdScan;
NSBundle *SGResourceBundle(void) {
    atomic_fetch_add(&rootReads, 1);
    if (holdScan) {
        HARNESS_CHECK(!NSThread.isMainThread);
        HARNESS_CHECK(!dispatch_semaphore_wait(holdScan, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
    }
    return resources;
}
@interface NSBundle (ShaderFixture)
+ (NSBundle *)fixtureBundle;
@end
@implementation NSBundle (ShaderFixture)
+ (NSBundle *)fixtureBundle { return app; }
@end
#define mainBundle fixtureBundle
#define NSSearchPathForDirectoriesInDomains(directory, domain, expand) @[root.path]
#import "Shared/ShaderPort/SGShaderPortStore.m"
#undef NSSearchPathForDirectoriesInDomains
#undef mainBundle
#import "Shared/ShaderPort/SGPortImport.m"
NSData *CloverDraftPackage(NSData *zip, NSString **problem) { HARNESS_FAIL(@"unexpected draft"); }
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
NSString *SGL(NSString *key, NSString *english) { return english; }
SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    return (SGPortFrame){.size = size, .scale = scale};
}

// Only the clip writer below uses these selectors. Withhold its first
// readiness callback without changing AVFoundation for any other caller.
static BOOL blockMovie;
static AVAssetWriter *blockedWriter;
static dispatch_block_t lateReady;
@implementation AVAssetWriter (ShaderFixture)
+ (instancetype)fixtureWriterWithURL:(NSURL *)url fileType:(AVFileType)type error:(NSError **)error {
    AVAssetWriter *writer = [self assetWriterWithURL:url fileType:type error:error];
    if (blockMovie) blockedWriter = writer;
    return writer;
}
@end
@implementation AVAssetWriterInput (ShaderFixture)
- (void)fixtureRequestOnQueue:(dispatch_queue_t)queue usingBlock:(dispatch_block_t)feed {
    if (!blockMovie) { [self requestMediaDataWhenReadyOnQueue:queue usingBlock:feed]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        lateReady = ^{ dispatch_sync(queue, feed); };
    });
}
@end
#define assetWriterWithURL fixtureWriterWithURL
#define requestMediaDataWhenReadyOnQueue fixtureRequestOnQueue
#import "Shared/ShaderPort/SGShaderPortClip.m"
#undef requestMediaDataWhenReadyOnQueue
#undef assetWriterWithURL

static NSURL *makeFolder(NSURL *base, NSString *name) {
    NSURL *url = [base URLByAppendingPathComponent:name isDirectory:YES];
    HARNESS_CHECK([NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil]);
    return url;
}

static void checkPendingSettings(void) {
    SGModPage *settings = [[SGModPage alloc] initWithTitle:@"Clover" intro:nil sections:SGShaderPortSections() footer:nil];
    SGSettingsIndex *index = [SGSettingsIndex new];
    __block BOOL found = NO;
    __weak SGSettingsIndex *search = index;
    index.grew = ^{
        found = [[[search hitsForQuery:@"Siri Cut"] firstObject].title isEqual:@"Siri Cut"];
    };
    [index startWithRoot:settings];
    while ([index step]) {}
    HARNESS_CHECK(!found && index.running && [index hitsForQuery:@"Performance"].count);
    SGModRow *player = settings.sections[1].rows.firstObject;
    SGModPage *picker = (SGModPage *)player.page();
    SGModRow *adjust = picker.sections.firstObject.rows.firstObject;
    HARNESS_CHECK([adjust.title isEqual:@"Adjust selected shader"]);
    SGModPage *parameters = (SGModPage *)adjust.page();
    HARNESS_CHECK(!parameters.sections.count);
    dispatch_semaphore_signal(holdScan);
    HARNESS_AWAIT(found && !index.running);
    HARNESS_CHECK([parameters.title isEqual:@"Siri Cut"]);
    SGModRow *sensitivity = parameters.sections.firstObject.rows.firstObject;
    HARNESS_CHECK([sensitivity.title isEqual:@"Lobe sensitivity"] && sensitivity.number && sensitivity.number() == 1.5);
    NSLog(@"Cold Settings: active search found Siri Cut; open adjustment page loaded Lobe sensitivity 1.5");
}

static void checkColdPicks(void) {
    SGShaderPortSpot player = SGShaderPortSpotPlayer, lock = SGShaderPortSpotLockScreen;
    SGShaderPortSetPick(player, @"builtin:prism");
    SGShaderPortSetPick(lock, @"builtin:lyrics");
    SGPortShader *loop = SGShaderPortPick(player);
    SGPortShader *card = SGShaderPortPick(lock);
    HARNESS_CHECK(loop.builtInPrism && loop == SGShaderPortPick(player));
    HARNESS_CHECK(card.lockStyle && card == SGShaderPortPick(lock));
    HARNESS_CHECK([SGShaderPortPickName(player) isEqual:@"Prism (built-in)"]);
    HARNESS_CHECK([SGShaderPortPickName(lock) isEqual:@"Synced lyrics (built-in)"]);
    HARNESS_CHECK(!SGShaderPortLibraryLoading() && !atomic_load(&rootReads));
    card.clipStatus = @"ready";

    NSString *identifier = @"workshop:f6c17912-e44c-4b7e-91ba-6520f9c5df41";
    SGShaderPortSetPick(player, identifier);
    NSString *key = @"spotifyglass.shaderport.param.0.workshop:f6c17912-e44c-4b7e-91ba-6520f9c5df41.sensitivity";
    [NSUserDefaults.standardUserDefaults setDouble:1.5 forKey:key];
    __block NSUInteger changes = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread && [SGShaderPortPickName(player) isEqual:@"Siri Cut"]);
        changes++;
    }];
    holdScan = dispatch_semaphore_create(0);
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    HARNESS_CHECK(!SGShaderPortPick(player));
    HARNESS_CHECK([SGShaderPortPickName(player) isEqual:@"…"]);
    HARNESS_CHECK([SGShaderPortLibrary() containsObject:loop]);
    NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - start;
    HARNESS_AWAIT(atomic_load(&rootReads));
    HARNESS_CHECK(SGShaderPortLibraryLoading() && !changes);
    checkPendingSettings();
    HARNESS_AWAIT(changes);
    holdScan = nil;
    [center removeObserver:observer];
    HARNESS_CHECK(atomic_load(&rootReads) == 1 && changes == 1);
    SGModRow *lockRow = SGShaderPortSections()[1].rows.lastObject;
    SGModPage *lockPicker = (SGModPage *)lockRow.page();
    SGModRow *dim = lockPicker.sections.firstObject.rows.firstObject;
    HARNESS_CHECK([dim.key isEqual:SGKeyLockScreenDimArtwork] && dim.changed);
    __block BOOL notified = NO;
    id listener = [center addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        notified = YES;
    }];
    dim.changed(YES);
    [center removeObserver:listener];
    HARNESS_CHECK(notified);
    NSArray *library = SGShaderPortLibrary();
    HARNESS_CHECK([library containsObject:loop] && [library containsObject:card]);
    HARNESS_CHECK(card == SGShaderPortPick(lock) && [card.clipStatus isEqual:@"ready"]);
    SGPortShader *shader = SGShaderPortPick(player);
    HARNESS_CHECK([shader.identifier isEqual:identifier] && [library containsObject:shader]);
    HARNESS_CHECK(shader.params.firstObject.value == 1.5);
    dispatch_apply(8, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t index) {
        HARNESS_CHECK(SGShaderPortPick(player) == shader);
    });
    [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    card.clipStatus = nil;
    SGShaderPortSetPick(player, nil);
    SGShaderPortSetPick(lock, nil);
    NSLog(@"Cold picks: built-ins 0 scans, installed %.3f ms before releasing 1 background scan", elapsed * 1000);
}

static void checkBarEffects(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    SGShaderPortSpot tab = SGShaderPortSpotTabBar;
    HARNESS_CHECK(!SGShaderPortOn() && !SGShaderPortPick(tab));
    [prefs setBool:YES forKey:SGKeyShaderPortAmbience];
    HARNESS_CHECK(SGShaderPortPick(tab) == SGShaderPortTabAmbience());
    NSArray<SGPortShader *> *available = SGShaderPortShadersForSpot(tab);
    HARNESS_CHECK(available.count == 14);
    NSUInteger scenes = 0;
    SGModRow *entry = SGShaderPortSections()[1].rows[1];
    HARNESS_CHECK([entry.title isEqual:@"Tab bar"] && !entry.waitsOn);
    SGModPage *page = (SGModPage *)SGShaderPortTabBarPage();
    SGModRow *off = page.sections[1].rows[1];
    HARNESS_CHECK([off.title isEqual:@"Off"] && !off.checked());
    for (SGPortShader *shader in available) {
        BOOL cinema = [shader.collection isEqual:@"Cinema"];
        if (cinema) {
            ++scenes;
            HARNESS_CHECK([shader.params.lastObject.identifier isEqual:@"response"]);
            HARNESS_CHECK(!shader.problem && [shader.source containsString:@"Scene tabScene("]);
            HARNESS_CHECK(![shader.source containsString:@"TabScene.metalh"]);
        }
        HARNESS_CHECK(shader.fps <= 24 && shader.scale <= .5);
        if (!shader.builtInPrism) {
            HARNESS_CHECK(shader.bundledTabEffect && shader.params.count == (cinema ? 3 : 2));
            SGModRow *choice = nil;
            for (SGModSection *section in page.sections)
                for (SGModRow *row in section.rows)
                    if ([row.title isEqual:shader.name]) choice = row;
            HARNESS_CHECK(choice.action && choice.checked && !choice.checked());
            choice.action();
            HARNESS_CHECK(choice.checked() && !off.checked() && page.sections[0].rows[0].visible());
            HARNESS_CHECK(SGShaderPortPick(tab) == shader && [entry.value() isEqual:shader.name]);
            HARNESS_CHECK([prefs boolForKey:SGKeyShaderPortAmbience] && !SGShaderPortOn());
        }
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
        if (!renderer || renderer.problem) HARNESS_FAIL(@"%@: %@", shader.name, renderer.problem);
        HARNESS_CHECK(!renderer.wantsClip && !renderer.wantsLyrics && !renderer.wantsText);
        HARNESS_CHECK(renderer.wantsAudio);
        if (cinema) HARNESS_CHECK(!renderer.wantsDetailedAudio);
        if ([shader.identifier isEqual:@"spotifix.tab.waveform"]) {
            HARNESS_CHECK(renderer.wantsSound && renderer.wantsWaveform && !renderer.wantsSpectrum && !renderer.wantsKeys);
        }
        SGShaderPortFeed *feed = [SGShaderPortFeed new];
        feed.barPrimary = feed.barSecondary = UIColor.redColor;
        [renderer takeFeed:feed];
        // Even if a hidden mini player's old touch rect reaches the renderer,
        // the bundled effects must stay on the tab row during a paused preview.
        SGPortBarFrame bar = {.layout = {.capsule = {{8,72},{304,52}}, .cover = {{16,78},{40,40}},
            .islands = {{{8,130},{240,54}},{{254,130},{54,54}}}, .tabs = {{{8,130},{80,54}},{{88,130},{80,54}}},
            .tabCount = 2, .islandCount = 2, .selected = 1}, .tab = {0,1,.2,1}};
        SGPortFrame frame = {.size={320,192}, .scale=1, .time=1, .playing=NO, .bar=&bar};
        MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
            width:320 height:192 mipmapped:NO];
        desc.usage = MTLTextureUsageRenderTarget;
        desc.storageMode = MTLStorageModeShared;
        id<MTLTexture> texture = [renderer.device newTextureWithDescriptor:desc];
        NSData *previous = nil;
        for (int pass = 0; pass < 6; ++pass) {
            frame.playing = pass >= 2;
            if (pass < 3) {
                frame.time += .2;
                bar.tab.z += .15;
            } else if (pass == 3) {
                // Hold time, selection, bass, treble and cover fixed.
                frame.beat = .92;
            } else if (pass == 4) {
                feed.barPrimary = feed.barSecondary = UIColor.blueColor;
                [renderer takeFeed:feed];
            } else {
                bar.hits = (simd_float4){.81,.49,.14,1};
            }
            id<MTLCommandBuffer> command = [renderer draw:frame into:texture opaque:NO];
            [command commit];
            [command waitUntilCompleted];
            HARNESS_CHECK(command.status == MTLCommandBufferStatusCompleted);
            NSMutableData *pixels = [NSMutableData dataWithLength:320*192*4];
            [texture getBytes:pixels.mutableBytes bytesPerRow:320*4 fromRegion:MTLRegionMake2D(0,0,320,192) mipmapLevel:0];
            const uint8_t *rgba = pixels.bytes;
            NSUInteger lit = 0, strong = 0, red = 0, blue = 0;
            for (NSUInteger i = 3; i < pixels.length; i += 4) {
                if (!rgba[i]) continue;
                // BGRA8Unorm puts blue first.
                blue += rgba[i-3];
                red += rgba[i-1];
                if (shader.builtInPrism) { ++lit; continue; }
                NSUInteger y = i / (320*4);
                HARNESS_CHECK(y >= 130 && y < 184);
                NSUInteger x = (i / 4) % 320;
                if (cinema)
                    HARNESS_CHECK((x >= 8 && x < 248) || (x >= 254 && x < 308));
                if (rgba[i] >= 128) ++strong;
                if ([shader.identifier isEqual:@"spotifix.tab.waveform"]) HARNESS_CHECK(y >= 175);
                ++lit;
            }
            HARNESS_CHECK(lit && (shader.builtInPrism || lit < 320*192));
            if (pass == 3) HARNESS_CHECK(red > blue);
            if (pass == 4) HARNESS_CHECK(blue > red);
            // Strong accents should leave most of the native material clear.
            if (cinema && pass < 5) HARNESS_CHECK(strong > 0 && strong < (240+54)*54/3);
            if (pass == 1 || pass == 3 || pass == 4 || (cinema && pass == 5))
                HARNESS_CHECK(![previous isEqual:pixels]);
            previous = pixels;
        }

        // The player is above the drawable, so its y is negative in UIKit.
        // Neither its offset nor the stale touch frame is a second emitter.
        for (int i = 0; i < 2; ++i) {
            bar.layout.islands[i].origin.y = 0;
            bar.layout.tabs[i].origin.y = 0;
        }
        bar.tab.z = 10000;
        bar.hits = (simd_float4){.782,0,0,1};
        bar.miniPlayer = CGRectMake(8,-58,304,52);
        bar.miniRadius = 26;
        frame.beat = 0;
        desc.width = 304;
        desc.height = 52;
        id<MTLTexture> mini = [renderer.device newTextureWithDescriptor:desc];
        renderer.backdrop = mini;
        id<MTLCommandBuffer> pair = [renderer draw:frame into:texture opaque:NO];
        renderer.backdrop = nil;
        [pair commit];
        [pair waitUntilCompleted];
        HARNESS_CHECK(pair.status == MTLCommandBufferStatusCompleted);
        uint8_t card[52][304][4];
        [mini getBytes:card bytesPerRow:304*4 fromRegion:MTLRegionMake2D(0,0,304,52) mipmapLevel:0];
        NSUInteger light = 0;
        for (int y=0; y<52; ++y)
            for (int x=0; x<304; ++x) light += card[y][x][3];
        HARNESS_CHECK(light > 0);
        if (!shader.builtInPrism) HARNESS_CHECK(!card[0][0][3] && !card[51][303][3]);
        if ([shader.identifier isEqual:@"spotifix.tab.echo"]) {
            // One 91 pt circle around (128,27) meets the tab rim at x=215,
            // the near card rim at x=212, and the far card rim at x=164.
            uint8_t row[320][4];
            [texture getBytes:row bytesPerRow:320*4 fromRegion:MTLRegionMake2D(0,1,320,1) mipmapLevel:0];
            HARNESS_CHECK(row[215][3] > 160 && card[50][204][3] > 160 && card[1][156][3] > 160);
            HARNESS_CHECK(card[1][204][3] < 96 && card[50][156][3] < 96);

            // Inline, the same front reaches x=126 from the leading tab.
            // Keep the 304 px target to exercise a different scale on each axis.
            bar.layout.islands[0] = bar.layout.tabs[0] = CGRectMake(8,0,54,54);
            bar.layout.tabs[1] = bar.layout.islands[1];
            bar.layout.selected = 0;
            bar.tab = (simd_float4){1,0,10000,1};
            bar.miniPlayer = CGRectMake(70,1,176,52);
            renderer.backdrop = mini;
            pair = [renderer draw:frame into:texture opaque:NO];
            renderer.backdrop = nil;
            [pair commit];
            [pair waitUntilCompleted];
            HARNESS_CHECK(pair.status == MTLCommandBufferStatusCompleted);
            [mini getBytes:card bytesPerRow:304*4 fromRegion:MTLRegionMake2D(0,0,304,52) mipmapLevel:0];
            HARNESS_CHECK(card[25][96][3] > 22 && card[25][174][3] < 8);
        }
    }
    HARNESS_CHECK(scenes == 8);
    off.action();
    HARNESS_CHECK(off.checked() && !SGShaderPortPick(tab) && ![prefs boolForKey:SGKeyShaderPortAmbience]);
    HARNESS_CHECK(![prefs objectForKey:SGKeyShaderPortTabBar]);
}

static void checkFilmMotion(SGPortShader *shader) {
    SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
    if (!renderer || renderer.problem) HARNESS_FAIL(@"%@: %@", shader.name, renderer.problem);
    HARNESS_CHECK(renderer.wantsAudio && !renderer.wantsDetailedAudio);
    SGPortBarFrame bar = {.layout = {
        .islands = {{{8,0},{304,54}}}, .tabs = {{{8,0},{76,54}},{{84,0},{76,54}}},
        .tabCount = 2, .islandCount = 1, .selected = 1}, .tab = {0,1,10000,1},
        .miniPlayer = {{8,-58},{304,52}}, .miniRadius = 18};
    SGPortFrame frame = {.size={320,54}, .scale=1, .time=1, .playing=YES, .bar=&bar};
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
        width:320 height:54 mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget;
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> row = [renderer.device newTextureWithDescriptor:desc];
    desc.width = 304;
    desc.height = 52;
    id<MTLTexture> mini = [renderer.device newTextureWithDescriptor:desc];
    NSMutableArray<NSData *> *previous = [NSMutableArray array];
    for (int pass = 0; pass < 4; ++pass) {
        // Change one input at a time across both drawables.
        if (pass == 1) frame.time += .75;
        if (pass == 2) frame.beat = .93;
        if (pass == 3) bar.tab.z = .2;
        renderer.backdrop = mini;
        id<MTLCommandBuffer> pair = [renderer draw:frame into:row opaque:NO];
        renderer.backdrop = nil;
        [pair commit];
        [pair waitUntilCompleted];
        HARNESS_CHECK(pair.status == MTLCommandBufferStatusCompleted);
        for (int pane = 0; pane < 2; pane++) {
            id<MTLTexture> texture = pane ? mini : row;
            NSUInteger w = texture.width, h = texture.height;
            NSMutableData *pixels = [NSMutableData dataWithLength:w*h*4];
            [texture getBytes:pixels.mutableBytes bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0];
            const uint8_t *data = pixels.bytes;
            HARNESS_CHECK(!data[3] && !data[pixels.length-1]);
            if (pass && [previous[pane] isEqual:pixels])
                HARNESS_FAIL(@"%@ pane %d did not respond to pass %d", shader.name, pane, pass);
            previous[pane] = pixels;
        }
    }
}

static void checkFilmBars(void) {
    SGShaderPortSpot tab = SGShaderPortSpotTabBar;
    SGPortCatalog *saved = sg_library;
    NSURL *folder = [resources.resourceURL URLByAppendingPathComponent:@"SpotifixTabs"];
    SGShaderPortSetPick(tab, @"spotifix.tab.sheen");
    int linked = 0, custom = 0;
    for (SGVisualMode mode = SGModeNormal; mode < SGModeCount; ++mode) @autoreleasepool {
        sg_modeAtLaunch = mode;
        const SGCinemaStyle *style = SGModeCinema(mode);
        if (!style) {
            HARNESS_CHECK([SGShaderPortPickIdentifier(tab) isEqual:@"spotifix.tab.sheen"]);
            continue;
        }
        // Rescan just the bar folder as if each film had launched separately.
        NSMutableDictionary *effects = [NSMutableDictionary dictionary];
        collect(folder, YES, @"SpotifixTabs", effects);
        sg_library = [[SGPortCatalog alloc] initWithItems:effects.allValues];
        SGPortShader *pick = SGShaderPortPick(tab);
        HARNESS_CHECK(pick.bundledTabEffect && [pick.collection isEqual:@"Cinema"]);
        if (SGModeFilmStyle(mode)) {
            ++custom;
            HARNESS_CHECK([pick.name isEqual:style->film] && effects.count == 14);
            checkFilmMotion(pick);
        } else {
            ++linked;
            NSString *expected = mode == SGModeNightCity ? @"spotifix.tab.city" :
                mode == SGModePeriapsis ? @"spotifix.tab.periapsis" : @"spotifix.tab.rain";
            HARNESS_CHECK([pick.identifier isEqual:expected] && effects.count == 13);
        }
        SGShaderPortSetPick(tab, nil);
        HARNESS_CHECK(!SGShaderPortPick(tab));
        sg_modeAtLaunch = SGModeNormal;
        HARNESS_CHECK([SGShaderPortPickIdentifier(tab) isEqual:@"spotifix.tab.sheen"]);
        sg_modeAtLaunch = mode;
        HARNESS_CHECK(!SGShaderPortPick(tab));
        SGShaderPortSetPick(tab, @"spotifix.tab.echo");
        HARNESS_CHECK([SGShaderPortPick(tab).identifier isEqual:@"spotifix.tab.echo"]);
        SGShaderPortSetPick(tab, pick.identifier);
        HARNESS_CHECK(SGShaderPortPick(tab) == pick);
    }
    sg_modeAtLaunch = SGModeNormal;
    sg_library = saved;
    HARNESS_CHECK(linked == 3 && custom == 17);
    SGShaderPortSetPick(tab, nil);
}

// Render the actual bundled effects and the same source as a Workshop import.
// Only the bundled copy may skip unused audio rows and the full-screen upscale.
static void checkLyricEffects(void) {
    NSUInteger count = 0;
    for (SGPortShader *effect in SGShaderPortShadersForSpot(SGShaderPortSpotLyrics)) @autoreleasepool {
        if (!effect.bundledLyricVisualiser) continue;
        count++;
        SGPortShader *copy = [SGPortShader new];
        copy.identifier = effect.identifier;
        copy.source = effect.source;
        copy.spot = effect.spot;
        copy.linePass = copy.backgroundPass = YES;
        copy.backgroundScale = effect.backgroundScale;
        copy.params = effect.params;
        SGPortRenderer *live = [[SGPortRenderer alloc] initWithShader:effect];
        SGPortRenderer *reference = [[SGPortRenderer alloc] initWithShader:copy];
        HARNESS_CHECK(!live.problem && !reference.problem && live.wantsSound && !live.wantsKeys);
        BOOL trace = [effect.identifier isEqual:@"workshop:spotifix.lyrics.trace"];
        HARNESS_CHECK(live.wantsWaveform == trace && live.wantsSpectrum == !trace);
        HARNESS_CHECK(reference.wantsWaveform && reference.wantsSpectrum);
        HARNESS_CHECK(live.lyricBackdropScale == .2f && reference.lyricBackdropScale == 1);

        SGShaderPortFeed *feed = [SGShaderPortFeed new];
        feed.color0 = UIColor.redColor;
        UIGraphicsImageRenderer *image = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4)];
        feed.artwork = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
        }];
        float bins[128], pcm[256];
        for (int i = 0; i < 256; ++i) { bins[i%128] = .65f; pcm[i] = sinf(i * .08f); }
        SGPortWord *word = [SGPortWord new];
        word.text = @"Glow"; word.bounds = CGRectMake(0,0,90,32); word.end = 2;
        SGPortLine *line = [[SGPortLine alloc] initWithDevice:live.device words:@[word]
            size:word.bounds.size em:24 scale:1 manifest:effect.manifest];
        HARNESS_CHECK(line);
        SGPortLineRecord record = line.record;
        record.rect = (simd_float4){24,88,90,32};
        record.singing = 1; record.end = record.sungEnd = record.lineTiming = 2;
        line.record = record;
        [line updateAt:1];
        SGPortFrame frame = {.size={160,240}, .scale=1, .time=1, .position=1, .playing=YES,
                             .em=24, .anchor=88, .bass=.4f, .mid=.3f};
        NSData *ink = nil, *small = nil;
        for (SGPortRenderer *renderer in @[live, reference]) {
            [renderer takeFeed:feed];
            HARNESS_CHECK(![renderer valueForKey:@"artwork"] && [[renderer valueForKey:@"artworkReady"] boolValue]);
            [renderer takeSound:renderer.wantsSpectrum ? bins : NULL wave:renderer.wantsWaveform ? pcm : NULL];
            renderer.lines = @[line];
            renderer.stagePixels = (CGRect){CGPointZero, frame.size};
            MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                width:160 height:240 mipmapped:NO];
            desc.usage = MTLTextureUsageRenderTarget;
            desc.storageMode = MTLStorageModeShared;
            id<MTLTexture> text = [renderer.device newTextureWithDescriptor:desc];
            desc.width = SGPortLyricPixels(160, 1, renderer.lyricBackdropScale);
            desc.height = SGPortLyricPixels(240, 1, renderer.lyricBackdropScale);
            renderer.backdrop = [renderer.device newTextureWithDescriptor:desc];
            id<MTLCommandBuffer> command = [renderer draw:frame into:text opaque:NO];
            [command commit]; [command waitUntilCompleted];
            HARNESS_CHECK(command.status == MTLCommandBufferStatusCompleted);
            HARNESS_CHECK(([renderer valueForKey:@"background"] != nil) == (renderer == reference));
            NSMutableData *words = [NSMutableData dataWithLength:160*240*4];
            [text getBytes:words.mutableBytes bytesPerRow:160*4 fromRegion:MTLRegionMake2D(0,0,160,240) mipmapLevel:0];
            HARNESS_CHECK(![words isEqual:[NSMutableData dataWithLength:words.length]]);
            NSMutableData *colors = [NSMutableData dataWithLength:desc.width*desc.height*4];
            [renderer.backdrop getBytes:colors.mutableBytes bytesPerRow:desc.width*4
                fromRegion:MTLRegionMake2D(0,0,desc.width,desc.height) mipmapLevel:0];
            if (renderer == live) { ink = words; small = colors; continue; }
            HARNESS_CHECK([ink isEqual:words] && small.length == 32*48*4);
            // At a 5x stretch every fifth destination pixel lands exactly on a source texel.
            const uint8_t *a = small.bytes, *b = colors.bytes;
            for (int y = 0; y < 48; ++y) for (int x = 0; x < 32; ++x)
                for (int c = 0; c < 4; ++c)
                    HARNESS_CHECK(abs(a[(y*32+x)*4+c] - b[((5*y+2)*160+5*x+2)*4+c]) <= 1);
        }
    }
    HARNESS_CHECK(count == 3);
}

static void checkCatalogIndex(void) {
    NSArray<SGPortShader *> *items = SGShaderPortLibrary();
    NSUInteger comparisons = 0;
    for (SGPortShader *item in items) {
        SGPortShader *first = nil;
        for (SGPortShader *candidate in items) {
            comparisons++;
            if (candidate.spot == item.spot && [candidate.identifier isEqual:item.identifier]) {
                first = candidate;
                break;
            }
        }
        HARNESS_CHECK(lookup(item.spot, item.identifier, NULL) == first);
    }
    HARNESS_CHECK(!lookup(SGShaderPortSpotPlayer, @"missing", NULL));
    HARNESS_CHECK(!lookup(SGShaderPortSpotLyrics, @"off", NULL));
    NSLog(@"Shader picks matched %lu linear comparisons in %lu indexed lookups",
          (unsigned long)comparisons, (unsigned long)items.count);
}

static void checkCombinedPack(NSURL *bundle) {
    NSFileManager *manager = NSFileManager.defaultManager;
    NSArray *folders = @[legacyFolder, @"CinemaCards", @"SpotifixLyrics", @"SpotifixTabs"];
    for (NSString *name in folders) {
        NSURL *link = [resources.resourceURL URLByAppendingPathComponent:name];
        HARNESS_CHECK([manager createSymbolicLinkAtURL:link withDestinationURL:
            [bundle URLByAppendingPathComponent:name] error:nil]);
    }
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSpot player = SGShaderPortSpotPlayer, lock = SGShaderPortSpotLockScreen;
    HARNESS_CHECK(SGShaderPortShadersForSpot(player).count == 184);
    checkCatalogIndex();
    checkBarEffects();
    checkFilmBars();
    checkLyricEffects();
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLyrics).count == 40);
    NSArray<SGPortShader *> *cards = SGShaderPortShadersForSpot(lock);
    HARNESS_CHECK(cards.count == 58);
    NSMutableSet *identifiers = [NSMutableSet set];
    NSUInteger editions = 0;
    for (SGPortShader *card in cards) {
        HARNESS_CHECK(![identifiers containsObject:card.identifier]);
        [identifiers addObject:card.identifier];
        if (card.cinemaCard && [card.identifier hasPrefix:@"style:"]) {
            SGShaderPortSetPick(lock, card.identifier);
            HARNESS_CHECK(SGShaderPortPick(lock) == card);
            SGShaderPortSetPick(lock, [@"workshop:" stringByAppendingString:card.identifier]);
            HARNESS_CHECK([SGShaderPortPick(lock).lockStyle[@"css"] length]);
            editions++;
        }
    }
    HARNESS_CHECK(editions == 3);
    SGShaderPortSetPick(lock, @"builtin:match");
    SGSetEnabled(SGKeyShaderPort, YES);
    NSUInteger films = 0, loops = 0;
    for (SGPortShader *scene in SGShaderPortShadersForSpot(player)) {
        if (!scene.cinemaPoster) continue;
        SGShaderPortSetPick(player, scene.identifier);
        HARNESS_CHECK([SGShaderPortLockPick().cinemaPoster isEqual:scene.cinemaPoster]);
        if (scene.bundledSceneVideo) {
            NSURL *clip = SGPortScenePlaybackURL(scene, nil);
            HARNESS_CHECK(scene.usesSceneVideo && clip.isFileURL && [clip isEqual:scene.bundledSceneVideo]);
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:clip options:nil];
            AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
            HARNESS_CHECK(asset.playable && track && ![asset tracksWithMediaType:AVMediaTypeAudio].count);
            HARNESS_CHECK(CMTimeGetSeconds(asset.duration) > 0 && CMTimeGetSeconds(asset.duration) <= 30);
            HARNESS_CHECK(track.nominalFrameRate > 0 && track.nominalFrameRate <= 30.05);
            NSURL *custom = [root URLByAppendingPathComponent:@"manual.mov"];
            HARNESS_CHECK([SGPortScenePlaybackURL(scene, custom) isEqual:custom]);
            NSString *key = SGPortSceneVideoPreference(scene);
            SGSetEnabled(key, NO);
            HARNESS_CHECK(!SGPortScenePlaybackURL(scene, nil));
            HARNESS_CHECK([SGPortScenePlaybackURL(scene, custom) isEqual:custom]);
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
            SGPrefsChanged();
            HARNESS_CHECK([SGPortScenePlaybackURL(scene, nil) isEqual:clip]);
            loops++;
        } else HARNESS_CHECK(!SGPortScenePlaybackURL(scene, nil));
        films++;
    }
    HARNESS_CHECK(films == 20 && loops == 6);
    SGShaderPortSetPick(player, nil);
    SGShaderPortSetPick(lock, nil);
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyShaderPort];
    SGPrefsChanged();
    for (NSString *name in folders)
        HARNESS_CHECK([manager removeItemAtURL:[resources.resourceURL URLByAppendingPathComponent:name] error:nil]);
}

static void checkPack(NSString *path, NSURL *bundle) {
    resources = [NSBundle bundleWithURL:makeFolder(root, @"Retrine.bundle")];
    NSURL *pack = [resources.resourceURL URLByAppendingPathComponent:@"CloverShaders"];
    HARNESS_CHECK(pack && [NSFileManager.defaultManager createSymbolicLinkAtURL:pack
        withDestinationURL:[NSURL fileURLWithPath:path] error:nil]);
    checkColdPicks();
    NSMutableSet *images = [NSMutableSet set];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        if (shader.problem) HARNESS_FAIL(@"%@: %@", shader.name, shader.problem);
        if (shader.builtInPrism) continue;
        if ([shader.identifier isEqual:@"builtin:lyrics"]) {
            HARNESS_CHECK(shader.lockStyle);
            continue;
        }
        if (shader.spot == SGShaderPortSpotLockScreen) {
            HARNESS_CHECK([shader.lockStyle[@"css"] length]);
        } else {
            BOOL line = shader.spot == SGShaderPortSpotLyrics;
            HARNESS_CHECK(shader.linePass == line);
            HARNESS_CHECK([shader.source containsString:line ? @"cloverLineVertex(" : @"cloverVertex("]);
            HARNESS_CHECK([shader.source containsString:line ? @"cloverLineFragment(" : @"cloverFragment("]);
        }
        for (NSURL *url in shader.imageFiles.allValues) {
            HARNESS_CHECK([url checkResourceIsReachableAndReturnError:nil]);
            [images addObject:url];
        }
    }
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotPlayer).count == 164);
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLyrics).count == 37);
    HARNESS_CHECK(SGShaderPortShadersForSpot(SGShaderPortSpotLockScreen).count == 29);
    HARNESS_CHECK(images.count == 12 && SGShaderPortFontFiles().count == 46);
    NSLog(@"Bundled pack: 163 Player, 36 Lyrics, 27 Lock Screen, 12 images, 46 fonts");
    checkCombinedPack(bundle);
    HARNESS_CHECK([NSFileManager.defaultManager removeItemAtURL:pack error:nil]);
}

static void checkRoots(void) {
    SGShaderPortSpot player = SGShaderPortSpotPlayer;
    SGShaderPortSetPick(player, @"Same");
    HARNESS_CHECK(!SGShaderPortPick(player) && [SGShaderPortPickName(player) isEqual:@"Same (missing)"]);
    NSString *legacy = legacyFolder, *current = @"CloverShaders";
    HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:[root URLByAppendingPathComponent:legacy].path]);
    HARNESS_CHECK([SGShaderPortImportDir() isEqual:[root URLByAppendingPathComponent:current].path]);
    app = [NSBundle bundleWithURL:makeFolder(root, @"Host.bundle")];
    NSArray *bases = @[resources.resourceURL, app.resourceURL, resources.resourceURL, app.resourceURL, root, root];
    NSArray *names = @[legacy, legacy, current, current, legacy, current];
    NSMutableSet *expected = [NSMutableSet set];
    for (NSUInteger i = 0; i < bases.count; i++) {
        NSURL *dir = makeFolder(bases[i], names[i]);
        NSString *title = [NSString stringWithFormat:@"Source%lu", (unsigned long)i];
        NSURL *shader = [makeFolder(dir, @"Player") URLByAppendingPathComponent:@"Same.metal"];
        HARNESS_CHECK([@"vertex fragment" writeToURL:shader atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        NSData *sidecar = [NSJSONSerialization dataWithJSONObject:@{@"name":title} options:0 error:nil];
        HARNESS_CHECK([sidecar writeToURL:[shader.URLByDeletingPathExtension URLByAppendingPathExtension:@"json"] atomically:YES]);
        NSURL *fonts = makeFolder(dir, @"Fonts/Family");
        NSURL *unique = [fonts URLByAppendingPathComponent:[title stringByAppendingPathExtension:@"otf"]];
        NSURL *shared = [fonts URLByAppendingPathComponent:@"Family.ttf"];
        HARNESS_CHECK([sidecar writeToURL:unique atomically:YES] && [sidecar writeToURL:shared atomically:YES]);
        [expected addObject:unique.URLByResolvingSymlinksInPath];
        [expected addObject:shared.URLByResolvingSymlinksInPath];
        SGShaderPortReloadLibrary();
        HARNESS_AWAIT(!SGShaderPortLibraryLoading());
        NSArray<SGPortShader *> *players = SGShaderPortShadersForSpot(SGShaderPortSpotPlayer);
        HARNESS_CHECK(players.count == 2 && [players.lastObject.name isEqual:title]);
        HARNESS_CHECK(SGShaderPortPick(player) == players.lastObject);
        NSArray *files = SGShaderPortFontFiles();
        HARNESS_CHECK(files.count == expected.count && [expected isEqual:[NSSet setWithArray:[files valueForKey:@"URLByResolvingSymlinksInPath"]]]);
        [expected removeObject:shared.URLByResolvingSymlinksInPath];
    }
    NSURL *broken = [root URLByAppendingPathComponent:@"CloverShaders/Player/Same.metal"];
    HARNESS_CHECK([@"vertex" writeToURL:broken atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    unsigned before = atomic_load(&rootReads);
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:lyrics");
    holdScan = dispatch_semaphore_create(0);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(atomic_load(&rootReads) > before);
    __block BOOL delivered = NO;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    __block NSUInteger changes = 0;
    id observer = [center addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        HARNESS_CHECK(NSThread.isMainThread);
        changes++;
    }];
    SGShaderPortWhenReady(^{
        HARNESS_CHECK(NSThread.isMainThread && !SGShaderPortPick(player));
        HARNESS_CHECK([SGShaderPortPickName(player) isEqual:@"Source5"]);
        delivered = YES;
    });
    dispatch_group_t group = dispatch_group_create();
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    dispatch_group_async(group, queue, ^{ SGShaderPortReloadLibrary(); });
    dispatch_group_async(group, queue, ^{
        HARNESS_CHECK(!SGShaderPortPick(player) && SGShaderPortPick(SGShaderPortSpotLockScreen).lockStyle);
    });
    HARNESS_AWAIT(!dispatch_group_wait(group, DISPATCH_TIME_NOW));
    dispatch_semaphore_signal(holdScan);
    HARNESS_AWAIT(atomic_load(&rootReads) == before + 2);
    HARNESS_CHECK(!delivered && SGShaderPortLibraryLoading());
    dispatch_semaphore_signal(holdScan);
    HARNESS_AWAIT(delivered && !SGShaderPortLibraryLoading());
    [center removeObserver:observer];
    HARNESS_CHECK(changes == 1);
    holdScan = nil;
    HARNESS_CHECK(SGShaderPortShadersForSpot(player).count == 1);
    SGShaderPortSetPick(player, nil);
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, nil);
    HARNESS_CHECK([@"vertex fragment" writeToURL:broken atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    NSLog(@"Shader and font precedence passed across six roots; broken override and concurrent reload passed");
}

static void checkCardImport(void) {
    NSURL *file = [root URLByAppendingPathComponent:@"Card.json"];
    NSMutableDictionary *style = [@{@"id":@"sample", @"engine":@1, @"css":@"body{color:white;}"} mutableCopy];
    SGPortShader *(^readCard)(void) = ^{
        NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"style":style} options:NSJSONWritingSortedKeys error:nil];
        HARNESS_CHECK([data writeToURL:file atomically:YES]);
        SGPortShader *card = SGShaderPortRead(file, SGShaderPortSpotLockScreen);
        HARNESS_CHECK(card.lockStyle && !card.problem);
        return card;
    };
    HARNESS_CHECK([readCard().identifier isEqual:@"style:sample"]);
    style[@"css"] = @"body{color:blue;}";
    HARNESS_CHECK([readCard().lockStyle[@"css"] isEqual:@"body{color:blue;}"]);
}

static id failPipeline(id device, SEL sel, MTLRenderPipelineDescriptor *descriptor, MTLPipelineOption options,
                       MTLRenderPipelineReflection **reflection, NSError **error) {
    if (error) *error = [NSError errorWithDomain:MTLLibraryErrorDomain code:MTLLibraryErrorInternal userInfo:nil];
    return nil;
}

static NSURL *clipFor(SGPortShader *shader, SGShaderPortFeed *feed, BOOL allowRender) {
    __block BOOL finished = NO;
    __block NSURL *result;
    SGShaderPortLockClip(shader, feed, allowRender, ^(NSURL *file) { result = file; finished = YES; });
    HARNESS_AWAIT(finished);
    if (allowRender || result) HARNESS_CHECK(result && [NSFileManager.defaultManager fileExistsAtPath:result.path]);
    return result;
}

static void checkBlockedMovie(SGPortShader *shader, SGShaderPortFeed *feed) {
    for (int fault = 0; fault < 2; ++fault) {
        blockMovie = YES;
        __block BOOL delivered = NO;
        SGShaderPortLockClip(shader, feed, YES, ^(NSURL *file) {
            HARNESS_CHECK(fault && !file);
            delivered = YES;
        });
        HARNESS_AWAIT(lateReady != nil);
        HARNESS_CHECK(blockedWriter.status == AVAssetWriterStatusWriting);
        blockMovie = NO;
        double start = CACurrentMediaTime();
        if (fault) {
            [blockedWriter cancelWriting]; // terminal writer, no more input requests
            HARNESS_AWAIT(delivered);
        } else SGShaderPortCancelLockClip();
        // A miss goes through the same serial encoder as the cancelled job.
        HARNESS_CHECK(!clipFor(shader, feed, NO));
        HARNESS_CHECK(CACurrentMediaTime() - start < 15 && delivered == fault);
        HARNESS_CHECK(![NSFileManager.defaultManager fileExistsAtPath:blockedWriter.outputURL.path]);
        lateReady();
        lateReady = nil;
        blockedWriter = nil;
    }
}

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 5) return 2;
    root = [NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
    @autoreleasepool {
        checkPack(@(argv[3]), [NSURL fileURLWithPath:@(argv[4]) isDirectory:YES]);
        checkRoots();
        checkCardImport();
    }
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *folder = [[NSURL fileURLWithPath:SGShaderPortImportDir()] URLByAppendingPathComponent:@"Player/Companion" isDirectory:YES];
    HARNESS_CHECK([manager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]);
    SGShaderPortFeed *feed = [SGShaderPortFeed new];
    feed.trackURI = @"fresh";
    NSURL *asset = [folder URLByAppendingPathComponent:@"image.png"];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    UIGraphicsImageRenderer *image = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4) format:format];
    feed.artwork = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.redColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(feed.artwork) writeToURL:asset atomically:YES]);
    feed.artworkID = @"old";
    feed.color0 = UIColor.redColor;
    NSMutableDictionary *package = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:@(argv[2])]
        options:NSJSONReadingMutableContainers error:nil];
    package[@"shader"][@"manifest"][@"kind"] = @"bar";
    NSURL *tabFile = [root URLByAppendingPathComponent:@"Tab.json"];
    HARNESS_CHECK([[NSJSONSerialization dataWithJSONObject:package options:0 error:nil] writeToURL:tabFile atomically:YES]);
    NSString *tabError = nil;
    SGPortShader *barImport = installFile(tabFile, &tabError);
    if (!barImport) HARNESS_FAIL(@"tab import: %@", tabError);
    HARNESS_CHECK(barImport.spot == SGShaderPortSpotTabBar && !barImport.bundledTabEffect);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(SGShaderPortSpotTabBar, barImport.identifier);
    HARNESS_CHECK([SGShaderPortPick(SGShaderPortSpotTabBar).identifier isEqual:barImport.identifier]);
    SGShaderPortSetPick(SGShaderPortSpotTabBar, nil);
    package[@"shader"][@"manifest"][@"kind"] = @"lock_screen";
    package[@"shader"][@"manifest"][@"images"] = @[@{@"slot":@0, @"file":@"image.png"}];
    NSURL *source = [root URLByAppendingPathComponent:@"Companion.json"];
    HARNESS_CHECK([[NSJSONSerialization dataWithJSONObject:package options:0 error:nil] writeToURL:source atomically:YES]);
    NSURL *oldAsset = [makeFolder(root, [legacyFolder stringByAppendingPathComponent:@"Player/Companion"]) URLByAppendingPathComponent:@"image.png"];
    HARNESS_CHECK([manager moveItemAtURL:asset toURL:oldAsset error:nil]);
    HARNESS_CHECK([SGShaderPortRead(source, SGShaderPortSpotPlayer).imageFiles[@0] isEqual:oldAsset]);
    HARNESS_CHECK([manager copyItemAtURL:oldAsset toURL:asset error:nil]);
    NSString *problem = nil;
    SGPortShader *installed = installFile(source, &problem);
    if (!installed) HARNESS_FAIL(@"install: %@", problem);
    SGShaderPortReloadLibrary();
    HARNESS_AWAIT(!SGShaderPortLibraryLoading());
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, installed.identifier);
    SGPortShader *shader = SGShaderPortPick(SGShaderPortSpotLockScreen);
    HARNESS_CHECK([shader.imageFiles[@0] isEqual:asset]);
    HARNESS_CHECK(![manager fileExistsAtPath:SGMotionMadeFile(@"fresh").URLByDeletingLastPathComponent.path]);
    checkBlockedMovie(shader, feed);
    NSURL *leased = clipFor(shader, feed, YES);
    AVURLAsset *movie = [AVURLAsset URLAssetWithURL:leased options:nil];
    AVAssetTrack *video = [movie tracksWithMediaType:AVMediaTypeVideo].firstObject;
    HARNESS_CHECK(video && CGSizeEqualToSize(video.naturalSize, CGSizeMake(480, 640)));
    HARNESS_CHECK(fabs(CMTimeGetSeconds(movie.duration) - 6) < .01 && fabs(video.nominalFrameRate - 15) < .01);
    SGShaderPortSetPick(SGShaderPortSpotLockScreen, @"builtin:prism");
    SGPortShader *loop = SGShaderPortPick(SGShaderPortSpotLockScreen);
    dispatch_block_t checkTransient = ^{
        __block BOOL finished = NO;
        SGShaderPortLockClip(loop, feed, YES, ^(NSURL *file) {
            HARNESS_CHECK(!file);
            finished = YES;
        });
        HARNESS_AWAIT(finished);
        HARNESS_CHECK(!loop.problem && SGShaderPortPick(SGShaderPortSpotLockScreen) == loop);
    };
    withoutCommandQueue(checkTransient);
    withMetalMethod(@selector(newRenderPipelineStateWithDescriptor:options:reflection:error:), (IMP)failPipeline, checkTransient);
    SGPortCompileMetrics before = SGPortCompilation();
    HARNESS_CHECK(!clipFor(loop, nil, NO));
    HARNESS_CHECK(SGPortCompilation().preparations == before.preparations && SGPortCompilation().skipped == before.skipped + 1);
    NSURL *prismFile = clipFor(loop, feed, YES);
    SGPortCompileMetrics rendered = SGPortCompilation();
    HARNESS_CHECK(rendered.mainCompiles == before.mainCompiles && rendered.libraries == before.libraries + 1);
    feed.trackURI = @"other";
    HARNESS_CHECK([clipFor(loop, feed, YES) isEqual:prismFile]);
    HARNESS_CHECK([clipFor(loop, nil, NO) isEqual:prismFile]);
    HARNESS_CHECK(SGPortCompilation().preparations == rendered.preparations);
    HARNESS_CHECK(![clipFor(shader, feed, YES) isEqual:leased]);
    HARNESS_CHECK(SGPortCompilation().hits == rendered.hits + 1 && SGPortCompilation().pipelines == rendered.pipelines);
    feed.trackURI = @"fresh";
    SGShaderPortFeed *snapshot = [feed movieSnapshotForURI:@"fresh" labels:@[] replacing:nil];
    HARNESS_CHECK(![feed movieSnapshotForURI:@"fresh" labels:@[] replacing:snapshot]);
    UIImage *replacement = [image imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.blueColor setFill]; UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
    HARNESS_CHECK([UIImagePNGRepresentation(replacement) writeToURL:asset atomically:YES]);
    HARNESS_CHECK(![clipFor(shader, feed, YES) isEqual:leased]);
    feed.artwork = replacement;
    feed.artworkID = @"new";
    HARNESS_CHECK([feed movieSnapshotForURI:@"fresh" labels:@[] replacing:snapshot].artwork == replacement);

    NSURL *late = SGMotionMadeFile(@"in-flight");
    dispatch_semaphore_t resume = dispatch_semaphore_create(0);
    __block BOOL cleared = NO, started = NO, finished = NO;
    SGMotionMakeFile(late, NO, ^BOOL(NSURL *stage) {
        dispatch_async(dispatch_get_main_queue(), ^{ started = YES; });
        HARNESS_CHECK(!dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, HarnessWaitSeconds * NSEC_PER_SEC)));
        return [@"movie" writeToURL:stage atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }, ^(BOOL ok) { HARNESS_CHECK(!ok); dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; }); });
    HARNESS_AWAIT(started);
    SGMotionStoreClear(^(BOOL ok) { HARNESS_CHECK(ok); cleared = YES; });
    HARNESS_AWAIT(cleared);
    dispatch_semaphore_signal(resume);
    HARNESS_AWAIT(finished);
    HARNESS_CHECK([manager fileExistsAtPath:leased.path] && ![manager fileExistsAtPath:late.path]);
    NSLog(@"Fresh motion store, active lease and clear during encode passed");
    return 0;
} }
