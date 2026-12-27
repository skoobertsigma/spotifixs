#pragma once
#import "Core/SGVisualMode.h"

// Supply a numeric launch preference before SGVisualMode captures it.
// The controller may replace its defaults domain later during the test.
@interface SGRPlayerModeLaunch : NSObject @end
@implementation SGRPlayerModeLaunch
+ (void)load {
    const char *value = getenv("PLAYER_TEST_MODE");
    if (value) [NSUserDefaults.standardUserDefaults setVolatileDomain:@{SGKeyVisualMode:@(atoi(value))} forName:NSArgumentDomain];
}
@end
