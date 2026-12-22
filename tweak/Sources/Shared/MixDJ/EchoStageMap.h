#pragma once
#import <UIKit/UIKit.h>
#import "EchoStageScene.h"

NSString *SGEchoBandName(NSInteger band);
NSString *SGEchoBandSymbol(NSInteger band);
BOOL SGEchoStageAllowsAnimation(void);

@interface SGEchoStageMap : UIView
@property (nonatomic, copy) void (^edited)(SGEchoScene scene, NSInteger selection, BOOL finished);
- (void)reloadSources;
- (void)showScene:(SGEchoScene)scene selection:(NSInteger)selection animated:(BOOL)animated;
- (void)showLevels:(const float *)levels;
@end
