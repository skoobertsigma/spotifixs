#import <UIKit/UIKit.h>
#import "Shared/Account/SGAccountScope.h"
#import "Shared/PlaylistHistory/SGPlaylistHistory.h"

@interface SGRPlaylistVisit : NSObject
@property (nonatomic, readonly) NSString *uri;
@property (nonatomic, readonly) SGAccountScope *account;
- (instancetype)initWithURI:(NSString *)uri;
- (void)capture;
- (void)refresh:(void (^)(SGPlaylistHistory *history, NSString *failure))done;
@end

@interface SGRPlaylistVisit (Presentation)
- (void)presentFrom:(UIViewController *)presenter;
@end
