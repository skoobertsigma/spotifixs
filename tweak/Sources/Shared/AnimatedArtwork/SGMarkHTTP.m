#import "SGMarkProvider.h"
#import "SGArtistMusicKit.h"
#import "AnimatedArtwork.h"
#import "Core/SGPrefs.h"

#ifndef SG_VERSION
#define SG_VERSION "dev"
#endif

dispatch_queue_t SGMarkQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("app.retrine.artist-artwork",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    return queue;
}

NSDictionary *SGMarkAsset(NSURL *url, NSString *sourceURL, CGFloat score) {
    return @{@"url":url.absoluteString ?: @"", @"source":sourceURL ?: @"", @"score":@(score)};
}

// Bounded streaming. No shared Spotify cookies, credentials, redirects, or
// on-disk URL cache (some metadata endpoints contain a key in the path).
enum { byteLimit = 4 * 1024 * 1024 };
@interface SGMarkTransfer : NSObject <NSURLSessionDataDelegate>
@property (nonatomic) NSUInteger generation;
@property (nonatomic, strong) NSMutableData *bytes;
@property (nonatomic, strong) NSURLRequest *request;
@property (nonatomic, strong) NSMutableArray<SGMarkHTTPReply> *listeners;
@property (nonatomic, strong) NSURLSession *session;
- (void)finish:(NSData *)bytes response:(NSHTTPURLResponse *)http status:(NSInteger)status;
@end

static NSMutableDictionary<NSArray *, SGMarkTransfer *> *transfers;
static NSMutableDictionary<NSString *, NSMutableArray<SGMarkTransfer *> *> *pending;
static NSMutableDictionary<NSString *, NSNumber *> *nextStart, *retry;
static NSMutableSet<NSString *> *scheduled;

static NSArray *requestKey(NSURLRequest *request, NSUInteger generation) {
    return @[request.URL, request.allHTTPHeaderFields ?: @{}, @(generation)];
}

static NSTimeInterval spacing(NSString *host) {
    if ([host isEqual:@"musicbrainz.org"]) return 1.1;
    if ([host isEqual:@"www.theaudiodb.com"] || [host isEqual:@"theaudiodb.com"]) return 2.1;
    if ([host isEqual:@"itunes.apple.com"]) return 3.25;
    if ([host hasSuffix:@".wikidata.org"] || [host isEqual:@"commons.wikimedia.org"]) return 1.05;
    return 0.55;
}

static void startNext(NSString *host) {
    if (!pending[host].count || [scheduled containsObject:host]) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (retry[host].doubleValue > now) {
        NSArray *skipped = pending[host].copy;
        [pending removeObjectForKey:host];
        for (SGMarkTransfer *t in skipped) {
            [transfers removeObjectForKey:requestKey(t.request,t.generation)];
            for (SGMarkHTTPReply callback in t.listeners) callback(nil, 429);
        }
        return;
    }
    NSTimeInterval delay = nextStart[host].doubleValue - now;
    if (delay > 0) {
        [scheduled addObject:host];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), SGMarkQueue(), ^{
            [scheduled removeObject:host];
            startNext(host);
        });
        return;
    }
    SGMarkTransfer *t = pending[host].firstObject;
    [pending[host] removeObjectAtIndex:0];
    if (t.generation != SGMarkGeneration()) {
        [transfers removeObjectForKey:requestKey(t.request,t.generation)];
        for (SGMarkHTTPReply callback in t.listeners) callback(nil, 0);
        startNext(host);
        return;
    }
    nextStart[host] = @(now + spacing(host));
    if ([host isEqual:@"api.music.apple.com"] && ![t.request valueForHTTPHeaderField:@"Authorization"]) {
        // Route only authenticated catalogue requests through MusicKit. Keep
        // the same queue, generation, rate limits and timeouts as other work.
        Class<SGArtistMusicKitBridge> kit = SGArtistKit();
        if (![kit authorized]) {
            [t finish:nil response:nil status:0];
        } else {
            __weak SGMarkTransfer *weak = t;
            [kit send:t.request reply:^(NSData *data, NSHTTPURLResponse *http, NSInteger status) {
                dispatch_async(SGMarkQueue(), ^{
                    [weak finish:data response:http status:status];
                });
            }];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12*NSEC_PER_SEC), SGMarkQueue(), ^{
                [weak finish:nil response:nil status:0];
            });
        }
        startNext(host);
        return;
    }
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache = nil;
    config.URLCredentialStorage = nil;
    config.HTTPShouldSetCookies = NO;
    config.timeoutIntervalForRequest = 8;
    config.timeoutIntervalForResource = 14;
    t.session = [NSURLSession sessionWithConfiguration:config delegate:t delegateQueue:nil];
    [[t.session dataTaskWithRequest:t.request] resume];
    startNext(host);
}

@implementation SGMarkTransfer
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response
        completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    completion(response.expectedContentLength > byteLimit ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (_bytes.length + data.length > byteLimit) { _bytes = nil; [task cancel]; }
    else [_bytes appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [session finishTasksAndInvalidate];
    self.session = nil;
    NSHTTPURLResponse *http = [task.response isKindOfClass:NSHTTPURLResponse.class] ? (id)task.response : nil;
    NSInteger status = error ? 0 : http.statusCode;
    dispatch_async(SGMarkQueue(), ^{
        [self finish:self.bytes response:http status:status];
    });
}
- (void)finish:(NSData *)bytes response:(NSHTTPURLResponse *)http status:(NSInteger)status {
    NSArray *key = requestKey(self.request,self.generation);
    if (transfers[key] != self) return;
    NSString *host = self.request.URL.host.lowercaseString;
    if (status == 429 || status == 503) {
        NSTimeInterval wait = MAX(60, [http valueForHTTPHeaderField:@"Retry-After"].doubleValue);
        retry[host] = @(NSProcessInfo.processInfo.systemUptime + wait);
    }
    if (bytes.length > byteLimit) status = 0;
    [transfers removeObjectForKey:key];
    for (SGMarkHTTPReply callback in self.listeners) {
        if (self.generation == SGMarkGeneration()) callback(status == 200 ? bytes : nil, status);
        else callback(nil, 0);
    }
}
@end

void SGMarkGET(NSURL *url, NSDictionary *headers, SGMarkHTTPReply done) {
    NSString *host = url.host.lowercaseString;
    if (![url.scheme.lowercaseString isEqual:@"https"] || !host.length || url.port || url.user || url.password ||
        url.fragment || url.absoluteString.length > 8192) { done(nil, 0); return; }
    if (!transfers) {
        transfers = [NSMutableDictionary dictionary];
        pending = [NSMutableDictionary dictionary];
        nextStart = [NSMutableDictionary dictionary];
        retry = [NSMutableDictionary dictionary];
        scheduled = [NSMutableSet set];
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.allowsConstrainedNetworkAccess = SGFlag(SGKeyMotionLowData, NO);
    request.allHTTPHeaderFields = headers;
    [request setValue:@"Spotifix/" SG_VERSION " (https://gitlab.com/picklerickroll123/spotifix)" forHTTPHeaderField:@"User-Agent"];
    NSUInteger generation = SGMarkGeneration();
    NSArray *key = requestKey(request,generation);
    if (transfers[key]) { [transfers[key].listeners addObject:[done copy]]; return; }
    if (transfers.count >= 40 || retry[host].doubleValue > NSProcessInfo.processInfo.systemUptime) { done(nil, 429); return; }
    SGMarkTransfer *t = [SGMarkTransfer new];
    t.request = request;
    t.generation = generation;
    t.bytes = [NSMutableData data];
    t.listeners = [NSMutableArray arrayWithObject:[done copy]];
    transfers[key] = t;
    if (!pending[host]) pending[host] = [NSMutableArray array];
    [pending[host] addObject:t];
    startNext(host);
}
