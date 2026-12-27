#import <UIKit/UIKit.h>

@interface ControlBundle : NSObject
+ (instancetype)mainBundle;
+ (instancetype)bundleWithURL:(NSURL *)url;
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)extension;
@property(nonatomic, readonly) NSArray *preferredLocalizations;
@end
@implementation ControlBundle
+ (instancetype)mainBundle { return [self new]; }
+ (instancetype)bundleWithURL:(NSURL *)url { return [self new]; }
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)extension {
    return [NSURL fileURLWithPath:[name stringByAppendingPathExtension:extension]];
}
- (NSArray *)preferredLocalizations { return @[@"ko"]; }
@end

@interface ControlAsset : NSObject
@property(nonatomic, strong) NSData *data;
@end
@implementation ControlAsset
- (instancetype)initWithName:(NSString *)name bundle:(ControlBundle *)bundle {
    if ((self = [super init])) {
        NSDictionary *assets = @{
            @"_i18n.KEYS":@[@"encore:sEncoreShuffleButtonOff", @"encore:sEncoreShuffleButtonOn",
                             @"encore:sEncoreShuffleButtonOnSmartShuffle", @"encore:sEncoreAccessibilityPlay",
                             @"encore:sEncoreAccessibilityPause"],
            @"_i18n.ko":@[@"끔", @"켬", @"스마트 셔플 켬", @"재생", @"일시 정지"],
            @"_i18n.en":@[@"Off", @"On", @"Smart Shuffle", @"Play", @"Pause"]
        };
        if (assets[name]) _data = [NSJSONSerialization dataWithJSONObject:assets[name] options:0 error:NULL];
    }
    return self;
}
@end

#define NSBundle ControlBundle
#define NSDataAsset ControlAsset
#import "Redesigned/Kit/SGRActionRow.m"
