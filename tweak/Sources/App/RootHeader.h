#import <UIKit/UIKit.h>

@class SGModRow;

// The heading, guide and frequent destinations below the root search field.
// Shortcuts share the directory's page factories and never build a page until tapped.
@interface SGRootHeader : UIView
- (instancetype)initWithLook:(NSString *)look shortcuts:(NSArray<SGModRow *> *)rows
                     catalog:(NSArray<SGModRow *> *)catalog guide:(SGModRow *)guide owner:(UIViewController *)owner;
- (void)refresh;
@end
