#import "PlayerExtras.h"
#import "AdaptiveRules.h"
#import "Core/SGPrefs.h"
#import "Core/SGVisualMode.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/MixDJ/MixDJSources.h"
#import "Shared/MixOrder/MixOrder.h"
#import "Shared/ModeSchedule/ModeSchedule.h"
#import "Shared/Player/SGPlayingArtwork.h"

#define SGAdaptiveKind @"spotifyglass.redesign.adaptive.source"
static NSString *const modes[] = {@"spotifyglass.redesign.adaptive.soft", @"spotifyglass.redesign.adaptive.mid",
                                   @"spotifyglass.redesign.adaptive.bold"};
static const NSInteger defaults[] = {SGModeBlueSession, SGModeAurora, SGModeWildfire};

NSString *SGAdaptiveTitle(void) { return SGL(@"extras.adaptive.title", @"Adaptive visual modes"); }

static int colourBucket(CGImageRef image) {
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!ctx) return -1;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, 1, 1), image);
    CGContextRelease(ctx);
    return pixel[3] ? SGAdaptiveArt(pixel[0], pixel[1], pixel[2]) : -1;
}

NSInteger SGAdaptiveModeForState(SPTPlayerState *state) {
    static NSString *previousURI;
    static __weak UIImage *sample;
    static __weak SGAccountScope *account;
    static NSInteger previousKind;
    static int bucket = -1;
    static NSUInteger generation;
    NSInteger kind = SGInt(SGAdaptiveKind, 0);
    NSString *uri = kind ? SGURIString(state.track.URI) : nil;
    if (kind < SGAdaptEnergy || kind > SGAdaptArt || !SGAccountScope.current ||
        (![uri hasPrefix:@"spotify:track:"] && ![uri hasPrefix:@"spotify:local:"])) {
        if (previousURI) { previousURI = nil; sample = nil; generation++; }
        return -1;
    }
    UIImage *art = kind == SGAdaptArt ? SGCurrentArtwork() : nil;
    if (kind != previousKind || ![uri isEqual:previousURI] || account != SGAccountScope.current || sample != art) {
        NSUInteger request = ++generation;
        account = SGAccountScope.current;
        previousURI = [uri copy];
        previousKind = kind;
        sample = art;
        bucket = -1;
        if (kind == SGAdaptArt) {
            if (art.CGImage) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                int index = colourBucket(art.CGImage);
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (request != generation || art != SGCurrentArtwork()) return;
                    bucket = index;
                    SGRefreshAutomaticMode();
                });
            });
        } else if (SGMixDJIsTrackURI(uri)) {
            SGMixFitSound s = SGMixFitForURI(uri);
            bucket = SGAdaptiveSound((int)kind, s.bpm, s.loudness);
            if (bucket < 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (generation != request || account != SGAccountScope.current ||
                    ![uri isEqual:SGURIString(SGPlayerState().track.URI)]) return;
                SGMixDJSoundOf(uri, 8, ^(NSDictionary *sound) {
                    if (!sound || generation != request) return;
                    bucket = SGAdaptiveSound((int)kind, [sound[@"tempo"] doubleValue],
                        sound[@"loudness"] ? [sound[@"loudness"] doubleValue] : NAN);
                    SGRefreshAutomaticMode();
                });
            });
        }
    }
    if (kind == SGAdaptArt && !art) return -1;
    if (bucket < 0 || bucket > 2) return -1;
    NSInteger choice = SGInt(modes[bucket], defaults[bucket]);
    return choice >= 0 && choice < SGModeCount ? choice : -1;
}

UIViewController *SGAdaptivePage(void) {
    SGModRow *kind = SGChoiceRow(SGL(@"extras.adaptive.source", @"Choose by"), nil, SGAdaptiveKind,
        @[SGL(@"common.off", @"Off"), SGL(@"extras.adaptive.energy", @"Energy"),
          SGL(@"extras.adaptive.tempo", @"Tempo"), SGL(@"extras.adaptive.art", @"Artwork colours")], 0);
    kind.chosen = ^(NSInteger index) { SGRefreshAutomaticMode(); };
    NSArray *labels = @[SGL(@"extras.adaptive.low", @"Calm, slow or cool"),
                        SGL(@"extras.adaptive.mid", @"Balanced or neutral"), SGL(@"extras.adaptive.high", @"Energetic, fast or warm")];
    NSArray *titles = SGAllVisualModeTitles();
    NSMutableArray *rows = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        SGModRow *row = SGChoiceRow(labels[i], nil, modes[i], titles, defaults[i]);
        row.chosen = ^(NSInteger index) { SGRefreshAutomaticMode(); };
        row.choiceThumbnail = ^UIImage *(NSUInteger index) {
            return index ? SGModePhotoPreview(SGResourceBundle(), (SGVisualMode)index) : nil;
        };
        [rows addObject:row];
    }
    return [[SGModPage alloc] initWithTitle:SGAdaptiveTitle()
        intro:SGL(@"extras.adaptive.intro", @"Switch themes with each song. Energy combines tempo and loudness. Album themes take priority. Without a match, your schedule or usual mode applies.")
        sections:@[SGSection(nil, @[kind]), SGSection(nil, rows)] footer:nil];
}
