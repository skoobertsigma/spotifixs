#import <Foundation/Foundation.h>

#define SGMixDJOpenAIModelID @"gpt-5.4-mini"

BOOL SGMixDJValidOpenAIKey(NSString *key);
NSURLRequest *SGMixDJOpenAIRequest(NSString *instructions, NSDictionary *schema, NSString *prompt, NSString *key);
NSDictionary *SGMixDJOpenAIAnswer(id reply, NSString **error);
