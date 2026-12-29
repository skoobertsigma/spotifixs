#import "SGSmartRules.h"
#import "Shared/Account/SGAccountScope.h"
#import "Settings/SGPage.h"

NSString *SGSmartTitle(void);
NSString *SGSmartSummary(SGSmartRule *rule);
NSString *SGSmartAccountMessage(void);
NSString *SGSmartStorageMessage(void);
NSURL *SGSmartFile(SGAccountScope *account);
UIViewController *SGSmartEditor(SGAccountScope *account, SGSmartRule *rule, void (^saved)(SGSmartRule *rule));
UIViewController *SGSmartResults(SGAccountScope *account, SGSmartRule *rule);
