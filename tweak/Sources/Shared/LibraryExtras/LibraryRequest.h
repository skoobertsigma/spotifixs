#import "Shared/Account/SGAccountScope.h"

// Main thread, including delivery. Fail closed when the active account
// doesn't own the headers or a continuation would leave spclient.
NSURL *SGLibEndpoint(NSString *address);
NSURLSessionDataTask *SGLibRequest(SGAccountScope *scope, NSURL *url, void (^done)(NSDictionary *json, NSInteger status));
