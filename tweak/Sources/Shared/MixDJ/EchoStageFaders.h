#pragma once
#import "EchoStageMap.h"

@interface SGEchoStageFaders : UIView
@property (nonatomic, copy) void (^edited)(NSInteger band, int level, BOOL finished);
@property (nonatomic, copy) void (^selected)(NSInteger band);
- (void)showScene:(SGEchoScene)scene selection:(NSInteger)selection;
- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated;
@end
