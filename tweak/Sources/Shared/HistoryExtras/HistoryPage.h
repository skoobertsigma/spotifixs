#import "HistoryExtras.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/ListeningStatsStyle.h"
#import "Shared/ListeningStats/SGPlayLog.h"

// A page snapshots its options on main when asked for the calculation.
// Only that returned block runs on the worker queue.
typedef id (^SGHistoryCalculation)(NSArray<SGPlay *> *plays, NSCalendar *calendar, NSDate *now);

@interface SGHistoryPage : SGModPage
@property (nonatomic, readonly) SGAccountScope *account;
@property (nonatomic, readonly) NSCalendar *calendar;
@property (nonatomic, readonly) BOOL current;
- (instancetype)initWithTitle:(NSString *)title explanation:(NSString *)intro;
- (SGHistoryCalculation)calculation;
- (void)showResult:(id)result;
- (void)reloadHistory;
- (void)display:(NSArray<SGModSection *> *)sections;
- (void)message:(NSString *)message;
- (SGModSection *)historyLink;
- (SGModRow *)song:(SGPlay *)play detail:(NSString *)detail;
@end

NSString *SGHistorySongURI(SGPlay *play);
NSString *SGHistorySummary(NSUInteger count, int64_t ms);
NSString *SGHistoryNoLink(void);
NSString *SGHistoryPlaybackError(void);
