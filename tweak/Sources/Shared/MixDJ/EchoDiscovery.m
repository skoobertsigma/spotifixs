#import "EchoDiscovery.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Settings/SGModPage.h"

NSInteger SGEchoDiscoveryLevel(void) {
    NSInteger level = SGInt(SGKeyEchoDiscovery, 50);
    return level < 0 || level > 100 ? 50 : level;
}

SGModRow *SGEchoDiscoveryRow(void) {
    SGModRow *row = SGSliderRow(SGL(@"settings.mixdj.discovery", @"Discovery"),
        SGL(@"settings.mixdj.discovery_hint", @"Slide left for familiar songs or right for new ones. At 50%, Echo uses its usual balance. Based on the last 90 days of listening and Echo’s memory."),
        0, 100, 1, ^double { return SGEchoDiscoveryLevel(); }, ^(double value) {
            NSInteger level = MIN(100, MAX(0, lround(value)));
            if (level == SGEchoDiscoveryLevel()) return;
            SGSetInt(SGKeyEchoDiscovery, level);
            // A drag can deliver many values. Refresh once, after the final change.
            static NSUInteger generation;
            NSUInteger revision = ++generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (generation == revision) SGEchoDiscoveryChanged();
            });
        }, ^NSString *(double value) { return [NSString stringWithFormat:@"%ld%%", lround(value)]; });
    return SGWithTile(row, @"sparkle.magnifyingglass", UIColor.systemTealColor);
}
