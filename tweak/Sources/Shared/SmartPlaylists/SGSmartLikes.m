#import "SGSmartLikes.h"
#import "SGSmartRules.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"

// Always construct the next request from the offset. Never follow a server-
// supplied URL or redirect with account-specific headers.
@interface SGSmartNoRedirect : NSObject <NSURLSessionTaskDelegate>
@end

@implementation SGSmartNoRedirect
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
@end

static NSURLSession *likesSession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.URLCache = nil;
        config.HTTPShouldSetCookies = NO;
        config.timeoutIntervalForRequest = 15;
        config.timeoutIntervalForResource = 30;
        session = [NSURLSession sessionWithConfiguration:config delegate:[SGSmartNoRedirect new] delegateQueue:nil];
    });
    return session;
}

@implementation SGSmartLikes {
    SGAccountScope *_account;
    NSMutableArray<SGSmartSong *> *_songs;
    NSURLSessionDataTask *_task;
    void (^_progress)(NSUInteger, NSUInteger);
    void (^_done)(NSArray<SGSmartSong *> *, NSInteger);
}

- (void)dealloc { [_task cancel]; }

- (void)load:(SGAccountScope *)account progress:(void (^)(NSUInteger, NSUInteger))progress
        done:(void (^)(NSArray<SGSmartSong *> *, NSInteger))done {
    _account = account;
    _songs = [NSMutableArray array];
    _progress = [progress copy];
    _done = [done copy];
    [self readOffset:0 total:0];
}

- (void)readOffset:(NSUInteger)offset total:(NSUInteger)expected {
    if (!_account || _account != SGAccountScope.current) return;
    NSString *auth = _account == SGSpclientHeaderAccount() ? SGSpclientCurrentHeaders()[@"authorization"] : nil;
    if (!auth.length) { _done(nil, 401); return; }
    NSString *url = [NSString stringWithFormat:@"https://api.spotify.com/v1/me/tracks?limit=50&offset=%lu", (unsigned long)offset];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    [request setValue:auth forHTTPHeaderField:@"Authorization"];
    __weak typeof(self) weakSelf = self;
    _task = [likesSession() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = !error && status == 200 && data.length && data.length < 8 * 1024 * 1024 ?
            [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSUInteger next = offset, total = expected;
        NSArray *page = SGSmartParseLikes(json, offset, &next, &total);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGSmartLikes *owner = weakSelf;
            if (!owner || owner->_account != SGAccountScope.current) return;
            if (!page) { owner->_done(nil, status); return; }
            [owner->_songs addObjectsFromArray:page];
            if (next == total) { owner->_done(owner->_songs.copy, status); return; }
            owner->_progress(next, total);
            [owner readOffset:next total:total];
        });
    }];
    [_task resume];
}
@end
