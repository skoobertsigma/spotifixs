#import "SGPortCards.h"
#import "SGPortPerformance.h"
#import "SGPortCard.h"
#import "Shared/Player/PlayerState.h"
#import "Core/SGCore.h"
#import <WebKit/WebKit.h>

// Compatibility renderer for imported HTML/CSS only. The user must enable
// the original design. Collect a single background per track, then release
// WebKit. Native timing and glyph rendering stay outside the document.
@interface SGPortCards : NSObject <WKNavigationDelegate>
@property SGPortShader *pick;
@property UIImage *cover;
@property WKWebView *web;
@property NSDictionary *setup, *meta;
@property UIImage *image;
@property (copy) void (^refresh)(void);
@property BOOL ready, busy;
- (void)draw;
@end

static SGPortCards *cards;

void SGPortCardsReset(void) {
    cards.pick.clipStatus = nil;
    cards.web.navigationDelegate = nil;
    [cards.web stopLoading];
    cards = nil;
}

static NSDictionary *setupFor(NSDictionary *style, UIImage *image) {
    NSMutableString *css = [NSMutableString string];
    NSArray *fonts = style[@"fonts"];
    if ([fonts isKindOfClass:NSArray.class] && fonts.count) {
        for (NSURL *url in SGShaderPortFontFiles()) {
            if (![@[@"ttf",@"otf"] containsObject:url.pathExtension.lowercaseString]) continue;
            NSString *file = url.lastPathComponent.stringByDeletingPathExtension;
            for (NSString *family in fonts) {
                if (![family isKindOfClass:NSString.class] || !family.length ||
                    ![[file componentsSeparatedByString:@"-"].firstObject isEqual:[family stringByReplacingOccurrencesOfString:@" " withString:@""]]) continue;
                NSData *font = [NSData dataWithContentsOfURL:url];
                if (!font.length) continue;
                [css appendFormat:@"@font-face{font-family:'%@';font-weight:%@;font-style:%@;src:url(data:font/ttf;base64,%@)}",
                    family, [file containsString:@"Bold"] ? @"700" : [file containsString:@"Regular"] ? @"400" : @"100 900",
                    [file containsString:@"Italic"] ? @"italic" : @"normal", [font base64EncodedStringWithOptions:0]];
                break;
            }
        }
    }
    [css appendString:style[@"css"]];
    NSString *markup = [style[@"template"] isKindOfClass:NSString.class] ? style[@"template"] : nil;
    return @{@"css":css, @"template":markup.length ? markup : SGCardTemplate,
             @"cover":image ? [UIImageJPEGRepresentation(image,.87) base64EncodedStringWithOptions:0] ?: @"" : @""};
}

@implementation SGPortCards
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    self.ready = YES;
    [self draw];
}

- (void)failed:(NSError *)error {
    if (cards != self) return;
    _pick.clipStatus = @"Card unavailable";
    SGLog(@"shader port: card %@ failed: %@", _pick.name, error.localizedDescription);
    _web = nil;
    _ready = NO;
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web { [self failed:nil]; }
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }

- (void)draw {
    if (cards != self || !_ready || _busy || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (SGCloverPaused() || !SGPortUsesWebLayout(_pick)) return;
    _busy = YES;
    NSMutableDictionary *d = _meta.mutableCopy;
    [d addEntriesFromDictionary:@{@"index":@0, @"count":@0, @"kind":@"intro",
        @"line":@"", @"prev":@"", @"next":@"", @"translation":@"",
        @"time":@"", @"prevTime":@"", @"nextTime":@""}];
    __weak SGPortCards *weak = self;
    [_web callAsyncJavaScript:SGCardDraw arguments:@{@"setup":_setup ?: NSNull.null,@"d":d}
        inFrame:nil inContentWorld:WKContentWorld.defaultClientWorld completionHandler:^(id height,NSError *error) {
        SGPortCards *job = weak;
        if (!job || job != cards) return;
        if (error || [height integerValue] <= 0) { [job failed:error]; return; }
        job.setup = nil;
        if (SGCloverPaused() || !SGPortUsesWebLayout(job.pick) ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
            job.busy = NO;
            return;
        }
        WKSnapshotConfiguration *config = [WKSnapshotConfiguration new];
        config.snapshotWidth = @(480 / MAX(1,job.web.traitCollection.displayScale));
        [job.web takeSnapshotWithConfiguration:config completionHandler:^(UIImage *image,NSError *failure) {
            if (job != cards) return;
            if (!image) { [job failed:failure]; return; }
            // Snapshot dimensions can be rounded to the display scale.
            // Normalize once for the shared glyph coordinates, then release
            // WebKit. No per-line snapshots or JPEG round trip.
            job.ready = NO;
            job.web.navigationDelegate = nil;
            job.web = nil;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
                UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
                format.scale = 1;
                format.opaque = YES;
                UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc]
                    initWithSize:CGSizeMake(480, 640) format:format];
                UIImage *background = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                    [UIColor.blackColor setFill];
                    UIRectFill(CGRectMake(0, 0, 480, 640));
                    [image drawInRect:CGRectMake(0, 0, 480, 640)];
                    // Keep arbitrary bright templates legible behind the trace.
                    const CGFloat rgba[] = {0,0,0,0, 0,0,0,.55};
                    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
                    CGGradientRef shade = CGGradientCreateWithColorComponents(space, rgba, NULL, 2);
                    CGContextDrawLinearGradient(context.CGContext, shade, CGPointMake(0, 300),
                                                CGPointMake(0, 422), kCGGradientDrawsAfterEndLocation);
                    CGGradientRelease(shade);
                    CGColorSpaceRelease(space);
                }];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (job != cards) return;
                    job.image = background;
                    job.refresh();
                });
            });
        }];
    }];
}
@end

UIImage *SGPortCardFor(SGPortShader *pick, UIImage *cover, void (^refresh)(void)) {
    if (!SGPortUsesWebLayout(pick)) { SGPortCardsReset(); return nil; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
        return cards.pick == pick ? cards.image : nil;
    if (cards.pick != pick || cards.cover != cover) {
        SGPortCardsReset();
        SGPortCards *job = cards = [SGPortCards new];
        job.pick = pick;
        job.cover = cover;
        job.refresh = refresh;
        SPTPlayerTrack *track = SGPlayerState().track;
        job.meta = @{@"title":track.trackTitle ?: @"", @"artist":track.artistName ?: @"",
                     @"album":[track.metadata[@"album_title"] description] ?: @"", @"dir":@"auto",
                     @"lang":NSLocale.preferredLanguages.firstObject ?: @"en"};
        pick.clipStatus = @"Preparing cards";
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            NSDictionary *setup = setupFor(pick.lockStyle,cover);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (job != cards) return;
                if (!SGPortUsesWebLayout(pick) || SGCloverPaused() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
                    SGPortCardsReset();
                    return;
                }
                job.setup = setup;
                WKWebViewConfiguration *config = [WKWebViewConfiguration new];
                config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
                config.defaultWebpagePreferences.allowsContentJavaScript = NO;
                job.web = [[WKWebView alloc] initWithFrame:CGRectMake(0,0,480,640) configuration:config];
                job.web.navigationDelegate = job;
                [job.web loadHTMLString:SGCardDocument baseURL:nil];
            });
        });
    }
    [cards draw];
    return cards.image;
}
