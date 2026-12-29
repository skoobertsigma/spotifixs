#import <Foundation/Foundation.h>

extern NSNotificationName const SGSkipSamplesDidChange;
// From a worker only. Nil when the bounded store cannot be read.
NSArray<NSDictionary *> *SGHistorySkipSamples(NSString *accountKey);
