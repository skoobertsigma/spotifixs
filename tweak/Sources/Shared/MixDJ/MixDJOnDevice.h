// The DJ's brain on the iPhone itself (MixDJOnDevice.swift): Apple Intelligence's language model, iOS 26, on the
// iPhones that have it. Only MixDJClaude.m asks it, routing the pick and the DJ of a mood (SGKeyMixDJBrain).
#import <Foundation/Foundation.h>

@interface SGMixDJOnDevice : NSObject
// nil when the model can answer, else why not ("Apple Intelligence is off in Settings").
@property (class, readonly, nullable) NSString *unavailableReason;
+ (void)prewarm;
// The answer held to `schema` (a flat JSON schema, MixDJClaude.m's), as a dictionary of its fields, or nil and why
// not. The reason starts with its kind: "declined", "too long", "rate limited", "busy", "unavailable" or "failed".
// `done` on main.
+ (void)respondWithInstructions:(nonnull NSString *)instructions prompt:(nonnull NSString *)prompt schema:(nonnull NSDictionary *)schema
                      maxTokens:(NSInteger)maxTokens done:(nonnull void (^)(NSDictionary *_Nullable answer, NSString *_Nullable error))done;
@end
