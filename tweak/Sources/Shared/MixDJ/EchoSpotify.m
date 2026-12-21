#import "EchoSpotify.h"
#import "EchoPlaylist.h"
#import <AuthenticationServices/ASWebAuthenticationSession.h>
#import <CommonCrypto/CommonDigest.h>

typedef void (^SGEchoResponse)(NSDictionary *json, NSInteger status);

@interface SGEchoSpotify () <ASWebAuthenticationPresentationContextProviding>
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, strong) ASWebAuthenticationSession *login;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy) NSString *token;
@property (nonatomic, strong) NSDate *expiry;
@property (nonatomic, strong) NSCache<NSArray<NSString *> *, NSString *> *matches;
@end

static NSString *base64URL(const void *bytes, NSUInteger size) {
    NSString *text = [[NSData dataWithBytes:bytes length:size] base64EncodedStringWithOptions:0];
    return [[[text stringByReplacingOccurrencesOfString:@"+" withString:@"-"] stringByReplacingOccurrencesOfString:@"/" withString:@"_"]
            stringByReplacingOccurrencesOfString:@"=" withString:@""];
}

static NSString *nonce(void) {
    uint8_t bytes[32];
    arc4random_buf(bytes, sizeof bytes);
    return base64URL(bytes, sizeof bytes);
}

// RFC 3986 unreserved characters only. A literal + in a title must not become a space.
static NSString *form(NSDictionary<NSString *, NSString *> *fields) {
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in fields)
        [parts addObject:[NSString stringWithFormat:@"%@=%@", key, [fields[key] stringByAddingPercentEncodingWithAllowedCharacters:allowed]]];
    return [parts componentsJoinedByString:@"&"];
}

static NSString *stringValue(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

@implementation SGEchoSpotify

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.timeoutIntervalForRequest = 15;
        config.URLCache = nil;
        config.HTTPShouldSetCookies = NO;
        _session = [NSURLSession sessionWithConfiguration:config];
        _matches = [NSCache new];
        _matches.countLimit = 80;
    }
    return self;
}

- (void)dealloc {
    [_login cancel];
    [_session invalidateAndCancel];
}

+ (NSString *)redirectURI { return @"spotifix-echo://callback"; }

- (ASPresentationAnchor)presentationAnchorForWebAuthenticationSession:(ASWebAuthenticationSession *)session {
    return self.window;
}

- (BOOL)connected { return self.token.length && self.expiry.timeIntervalSinceNow > 30; }

- (void)request:(NSMutableURLRequest *)request done:(SGEchoResponse)done {
    __weak typeof(self) weakSelf = self;
    [[self.session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id json = !error && status >= 200 && status < 300 && data.length ?
            [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!weakSelf) return;
            if (status == 401) weakSelf.token = nil;
            done([json isKindOfClass:NSDictionary.class] ? json : nil, status);
        });
    }] resume];
}

- (void)connect:(NSString *)clientID window:(UIWindow *)window done:(void (^)(BOOL))done {
    if (!window || self.login || clientID.length != 32 ||
        [clientID rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"abcdefABCDEF0123456789"].invertedSet].location != NSNotFound) {
        done(NO);
        return;
    }
    [self.matches removeAllObjects];
    self.window = window;
    NSString *verifier = nonce(), *state = nonce(), *redirect = SGEchoSpotify.redirectURI;
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(verifier.UTF8String, (CC_LONG)verifier.length, digest);
    NSString *query = form(@{@"client_id": clientID, @"response_type": @"code", @"redirect_uri": redirect,
        @"state": state, @"scope": @"playlist-modify-private", @"code_challenge_method": @"S256",
        @"code_challenge": base64URL(digest, sizeof digest)});
    NSURL *url = [NSURL URLWithString:[@"https://accounts.spotify.com/authorize?" stringByAppendingString:query]];
    __weak typeof(self) weakSelf = self;
    self.login = [[ASWebAuthenticationSession alloc] initWithURL:url callbackURLScheme:[NSURL URLWithString:redirect].scheme
        completionHandler:^(NSURL *callback, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGEchoSpotify *owner = weakSelf;
            if (!owner) return;
            owner.login = nil;
            NSURLComponents *parts = callback ? [NSURLComponents componentsWithURL:callback resolvingAgainstBaseURL:NO] : nil;
            NSMutableDictionary *values = [NSMutableDictionary dictionary];
            for (NSURLQueryItem *item in parts.queryItems) {
                if (values[item.name]) { done(NO); return; }
                if (item.value) values[item.name] = item.value;
            }
            parts.query = nil;
            NSString *code = stringValue(values[@"code"]);
            if (error || ![parts.string isEqual:redirect] || ![state isEqual:values[@"state"]] || !code.length) {
                done(NO);
                return;
            }
            NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://accounts.spotify.com/api/token"]];
            request.HTTPMethod = @"POST";
            [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
            request.HTTPBody = [form(@{@"grant_type": @"authorization_code", @"client_id": clientID, @"redirect_uri": redirect,
                                       @"code": code, @"code_verifier": verifier}) dataUsingEncoding:NSUTF8StringEncoding];
            [owner request:request done:^(NSDictionary *json, NSInteger status) {
                weakSelf.token = stringValue(json[@"access_token"]);
                NSNumber *lifetime = json[@"expires_in"];
                weakSelf.expiry = [NSDate dateWithTimeIntervalSinceNow:[lifetime isKindOfClass:NSNumber.class] ? lifetime.doubleValue : 0];
                done(weakSelf.connected);
            }];
        });
    }];
    self.login.presentationContextProvider = self;
    self.login.prefersEphemeralWebBrowserSession = YES;
    if (![self.login start]) {
        self.login = nil;
        done(NO);
    }
}

- (void)api:(NSString *)path body:(NSDictionary *)body done:(SGEchoResponse)done {
    if (!self.connected) { done(nil, 401); return; }
    NSURL *url = [NSURL URLWithString:[@"https://api.spotify.com/v1/" stringByAppendingString:path]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:[@"Bearer " stringByAppendingString:self.token] forHTTPHeaderField:@"Authorization"];
    if (body) {
        request.HTTPMethod = @"POST";
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [self request:request done:done];
}

// One search at a time, preserving order. A rate limit or network error stops the batch.
- (void)search:(NSArray<NSArray<NSString *> *> *)songs results:(NSMutableArray<NSString *> *)results
      progress:(void (^)(NSUInteger))progress done:(void (^)(NSArray<NSString *> *, NSInteger))done {
    if (results.count == songs.count) { done(results.copy, 200); return; }
    // Reuse confirmed matches when refining or retrying. Keep ordering and duplicate
    // suppression local to this draft. A miss or failed request is always retryable.
    if (!self.connected) { done(nil, 401); return; }
    NSArray *song = songs[results.count];
    NSString *cached = [self.matches objectForKey:song];
    if (cached) {
        [results addObject:[results containsObject:cached] ? @"" : cached];
        progress(results.count);
        [self search:songs results:results progress:progress done:done];
        return;
    }
    NSString *query = form(@{@"type": @"track", @"limit": @"10", @"q": [song componentsJoinedByString:@" "]});
    __weak typeof(self) weakSelf = self;
    [self api:[@"search?" stringByAppendingString:query] body:nil done:^(NSDictionary *json, NSInteger status) {
        if (!json) { done(nil, status); return; }
        NSString *uri = SGEchoMatchedURI(json, song);
        if (uri) [weakSelf.matches setObject:uri forKey:song];
        [results addObject:uri && ![results containsObject:uri] ? uri : @""];
        progress(results.count);
        [weakSelf search:songs results:results progress:progress done:done];
    }];
}

- (void)match:(NSArray<NSArray<NSString *> *> *)songs progress:(void (^)(NSUInteger))progress
         done:(void (^)(NSArray<NSString *> *, NSInteger))done {
    [self search:songs results:[NSMutableArray array] progress:progress done:done];
}

- (void)save:(NSString *)name uris:(NSArray<NSString *> *)uris done:(void (^)(NSURL *, BOOL, NSInteger))done {
    if (!uris.count || uris.count > 20 || !name.length) { done(nil, NO, 0); return; }
    for (NSString *uri in uris) {
        if (![uri hasPrefix:@"spotify:track:"] || !SGEchoSpotifyID([uri substringFromIndex:@"spotify:track:".length])) {
            done(nil, NO, 0);
            return;
        }
    }
    // Finish both requests together. Never retry an ambiguous write automatically.
    [self api:@"me/playlists" body:@{@"name": name, @"public": @NO} done:^(NSDictionary *json, NSInteger status) {
        NSString *identifier = json[@"id"];
        if (!SGEchoSpotifyID(identifier)) { done(nil, NO, status); return; }
        NSURL *link = [NSURL URLWithString:[@"https://open.spotify.com/playlist/" stringByAppendingString:identifier]];
        NSString *path = [NSString stringWithFormat:@"playlists/%@/items", identifier];
        [self api:path body:@{@"uris": uris} done:^(NSDictionary *result, NSInteger code) {
            done(link, stringValue(result[@"snapshot_id"]).length > 0, code);
        }];
    }];
}
@end
