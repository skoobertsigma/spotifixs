// Reuse the Catalyst visualiser's clock, lyric store, player and fake window.
#define main visualiserHarnessMain
#import "../player-visualiser/main.m"
#undef main
#import "Shared/ShaderPort/SGShaderPort.h"

NSNotificationName const SGShaderPortMotionChanged = @"harness.shaderMotion";
static SGShaderPortCoverage coverage;
SGShaderPortCoverage SGShaderPortFieldCoverage(UIView *field) {
    return field == inkField ? coverage : SGShaderPortUncovered;
}

static void changeCoverage(SGShaderPortCoverage next) {
    coverage = next;
    [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortMotionChanged object:inkField];
}

static BOOL stopped(UIView *view) {
    return ![view valueForKey:@"_link"] && ![view valueForKey:@"_wakeTimer"] && ![[view valueForKey:@"_reading"] boolValue];
}

int main(void) {
    @autoreleasepool {
        HarnessApplication *app = [HarnessApplication new];
        method_setImplementation(class_getClassMethod(UIApplication.class, @selector(sharedApplication)),
            imp_implementationWithBlock(^id(id receiver) { return app; }));
        stubPowerState();
        FakeWindow *window = [FakeWindow new];
        window.screen = [FakeScreen new];
        window.screen.maximumFramesPerSecond = 120;
        gArea = gPlayerLine = CGRectNull;
        gLines = @[wordsLine(@[@[@"first", @100], @[@"second", @1000]], 2000)];
        gPositionMs = 500;
        SGRSetVisualiserStyle(SGRVisualiserPosterID);
        inkField = [HarnessInkField new];
        UIView *view = visualiser();
        id<Probe> probe = (id<Probe>)view;
        [inkField addSubview:view];
        coverage = SGShaderPortFieldOnly;
        gWindow = window;
        [view setValue:@YES forKey:@"ownsCover"];
        [view didMoveToWindow];
        HARNESS_CHECK(stopped(view) && !outputReader && !gCoverTaken);
        changeCoverage(SGShaderPortUncovered);

        for (NSString *style in @[SGRVisualiserPosterID, SGRVisualiserCutID]) {
            SGRSetVisualiserStyle(style);
            for (SGShaderPortCoverage mode = SGShaderPortFieldOnly; mode <= SGShaderPortVideo; mode++) {
                CADisplayLink *link = [view valueForKey:@"_link"];
                HARNESS_CHECK(link && outputReader && gCoverTaken);
                coverage = mode;
                [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortMotionChanged object:[UIView new]];
                HARNESS_CHECK([view valueForKey:@"_link"] == link && gCoverTaken);
                changeCoverage(mode);
                HARNESS_CHECK(stopped(view) && !outputReader && !gCoverTaken);
                NSUInteger reads = lyricReads, draws = hillDraws;
                [probe tick:link];
                [probe playerStateDidReport:SGPlayerState()];
                changeCoverage(mode);
                HARNESS_CHECK(lyricReads == reads && hillDraws == draws && stopped(view));
                [probe readLine];
                HARNESS_CHECK(!gCoverTaken);

                // A break began under the shader. Reveal must read it before reclaiming the sleeve.
                gPositionMs = 9000;
                changeCoverage(SGShaderPortUncovered);
                CADisplayLink *resumed = [view valueForKey:@"_link"];
                HARNESS_CHECK(resumed && resumed != link && outputReader && !gCoverTaken);
                readAt(view, 500);
                reads = lyricReads;
                changeCoverage(SGShaderPortUncovered);
                HARNESS_CHECK(gCoverTaken && lyricReads == reads && [view valueForKey:@"_link"] == resumed);
            }
        }

        changeCoverage(SGShaderPortFieldOnly);
        gLowPower = YES;
        changeCoverage(SGShaderPortUncovered);
        HARNESS_CHECK(stopped(view) && !outputReader && gCoverTaken);
        gLowPower = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:NSProcessInfoPowerStateDidChangeNotification object:nil];
        HARNESS_AWAIT([view valueForKey:@"_link"] && outputReader);
        changeCoverage(SGShaderPortFieldOnly);
        gBuffering = YES;
        [probe playerStateDidReport:SGPlayerState()];
        changeCoverage(SGShaderPortUncovered);
        HARNESS_CHECK(stopped(view) && !outputReader && gCoverTaken);
        gBuffering = NO;
        [probe playerStateDidReport:SGPlayerState()];
        HARNESS_CHECK([view valueForKey:@"_link"] && outputReader);

        // Silence hands Hills to a timer. Takeover must invalidate that timer, too.
        SGRSetVisualiserStyle(@"builtin:hills");
        FakeLink *clock = [FakeLink new];
        clock.duration = 1.0 / 60;
        clock.timestamp = 100;
        [probe tick:clock];
        NSTimer *timer = [view valueForKey:@"_wakeTimer"];
        HARNESS_CHECK(timer.valid && outputReader && ![view valueForKey:@"_link"]);
        changeCoverage(SGShaderPortFieldOnly);
        HARNESS_CHECK(!timer.valid && stopped(view) && !outputReader);
        changeCoverage(SGShaderPortUncovered);
        HARNESS_CHECK([view valueForKey:@"_link"] && outputReader);

        gWindow = nil;
        UIView *preview = visualiser();
        [preview setValue:@YES forKey:@"sample"];
        gWindow = window;
        [preview didMoveToWindow];
        id previewLink = [preview valueForKey:@"_link"];
        changeCoverage(SGShaderPortFieldOnly);
        HARNESS_CHECK(stopped(view) && previewLink && [preview valueForKey:@"_link"] == previewLink && outputReader);
        [(id<Probe>)preview stopRendering];
        HARNESS_CHECK(!outputReader);
        [probe stopRendering];
        changeCoverage(SGShaderPortUncovered);
        HARNESS_CHECK(stopped(view) && !outputReader);
        gWindow = nil;
        [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyVisualiserStyle];
        puts("player visualiser shader coverage: all checks passed");
        return 0;
    }
}
