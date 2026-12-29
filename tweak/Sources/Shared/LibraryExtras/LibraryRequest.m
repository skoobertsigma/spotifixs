#import "LibraryRequest.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/SGBoundedRequest.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

NSURL *SGLibEndpoint(NSString *address) {
    if (![address isKindOfClass:NSString.class] || !address.length || address.length > 8192) return nil;
    if ([address hasPrefix:@"hm://"]) address = [address substringFromIndex:4];
    if ([address hasPrefix:@"/"] && ![address hasPrefix:@"//"])
        address = [@"https://spclient.wg.spotify.com" stringByAppendingString:address];
    NSURLComponents *parts = [NSURLComponents componentsWithString:address];
    if (![parts.scheme isEqual:@"https"] || ![parts.host isEqual:@"spclient.wg.spotify.com"] ||
        parts.user || parts.password || parts.port || parts.fragment || !parts.path.length ||
        [parts.path hasPrefix:@"//"] || [parts.path.pathComponents containsObject:@".."]) return nil;
    return parts.URL;
}

NSURLSessionDataTask *SGLibRequest(SGAccountScope *scope, NSURL *url, void (^done)(NSDictionary *, NSInteger)) {
    if (!scope || scope != SGAccountScope.current || scope != SGSpclientHeaderAccount() ||
        ![url isEqual:SGLibEndpoint(url.absoluteString)]) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (scope == SGAccountScope.current) done(nil, 0); });
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.allHTTPHeaderFields = SGSpclientCurrentHeaders();
    request.timeoutInterval = 15;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    NSURLSessionDataTask *task = SGBoundedRequestTask(request, 25, ^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = !error && status == 200 && data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (scope == SGAccountScope.current) done([json isKindOfClass:NSDictionary.class] ? json : nil, status);
        });
    });
    [task resume];
    return task;
}
