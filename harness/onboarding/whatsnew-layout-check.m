// Keep the release sheet at phone widths even when Catalyst chooses a large desktop window.
#import "App/Onboarding/Onboarding.h"
#import "Core/SGBrand.h"
#import "Settings/SGPageStyle.h"
#import "../harness-fail.h"
#import "onboarding-button.inc"
#import "whatsnew-layout-check.inc"

@interface SGWhatsNewController : UIViewController
@end

void SGShowSigningFixIfPending(void) { HARNESS_FAIL(@"Unexpected signing presentation"); }

@interface WhatsNewLayoutScene : UIResponder <UIWindowSceneDelegate>
@end

@implementation WhatsNewLayoutScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    HARNESS_CHECK(SGWhatsNewChanges().count);
    __attribute__((objc_precise_lifetime)) UIWindow *host = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 768, 900)];
    SGWhatsNewController *controller = [SGWhatsNewController new];
    UIView *sheet = controller.view;
    sheet.autoresizingMask = UIViewAutoresizingNone;
    sheet.frame = CGRectMake(0, 0, 393, 780);
    [host addSubview:sheet];
    UIButton *done = checkWhatsNewLayout(sheet, 0);
    HARNESS_CHECK(fabs(done.bounds.size.width - 345) <= 1);
    sheet.frame = CGRectMake(0, 0, 768, 900);
    HARNESS_CHECK(checkWhatsNewLayout(sheet, 0) == done && fabs(done.bounds.size.width - 560) <= 1);
    sheet.frame = CGRectMake(0, 0, 320, 500);
    HARNESS_CHECK(checkWhatsNewLayout(sheet, 320) == done);
    [controller.view removeFromSuperview];
    puts("PASS release notes layout");
    exit(0);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, nil); }
}
