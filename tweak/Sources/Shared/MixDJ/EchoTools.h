#import <Foundation/Foundation.h>
@class SGModRow;

SGModRow *SGEchoWhyRow(void);
// A snapshot only for the playing or upcoming Echo pick in this account.
NSDictionary *SGEchoPickFacts(BOOL playing);

SGModRow *SGEchoRotationRow(void);
NSUInteger SGEchoRotationGap(void);
void SGEchoRotationChanged(void);

SGModRow *SGEchoMoodRow(void);
void SGEchoMoodChanged(void);
NSInteger SGEchoMoodEnergy(void);
NSInteger SGEchoMoodIntensity(void);
