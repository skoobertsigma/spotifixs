#pragma once
#import <UIKit/UIKit.h>

#define SGKeyModeSchedule @"spotifyglass.redesign.schedule"
#define SGKeyScheduleDayStart SGKeyModeSchedule @".dayStart"
#define SGKeyScheduleNightStart SGKeyModeSchedule @".nightStart"
#define SGKeyScheduleDayMode SGKeyModeSchedule @".dayMode"
#define SGKeyScheduleNightMode SGKeyModeSchedule @".nightMode"

UIViewController *SGModeSchedulePage(void);
NSArray<NSString *> *SGAllVisualModeTitles(void);
void SGRefreshAutomaticMode(void);
