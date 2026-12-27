// Compile this fixture alone. Simulate a configured token without reading a
// developer's Keychain, and capture the exact catalog and search requests.
#import "Core/SGKeychain.h"

static BOOL manual = YES, allowed;
static NSInteger manualFailure;
NSUInteger SGMarkGeneration(void) { return 1; }
@interface SGArtistMusicKit : NSObject
@end
@implementation SGArtistMusicKit
+ (BOOL)authorized { return allowed; }
@end
static NSString *const sampleToken = @"test.token.only";
static OSStatus fakeRead(CFDictionaryRef query, CFTypeRef *item) {
    if (!manual) return errSecItemNotFound;
    *item = CFBridgingRetain([sampleToken dataUsingEncoding:NSASCIIStringEncoding]);
    return errSecSuccess;
}
#define SecItemCopyMatching fakeRead
#import "Shared/AnimatedArtwork/SGMarkApple.m"
#undef SecItemCopyMatching

static NSInteger catalogStatus = 200;
static NSDictionary *catalog;
static NSArray *artists;
static NSArray *results;
static NSUInteger requests;

static void check(BOOL condition, const char *reason) {
    if (!condition) { fprintf(stderr, "Apple artist fixture failed: %s\n", reason); exit(1); }
}

NSDictionary *SGMarkAsset(NSURL *url, NSString *source, CGFloat score) {
    return @{@"url":url.absoluteString, @"source":source, @"score":@(score)};
}

void SGMarkGET(NSURL *url, NSDictionary *headers, SGMarkHTTPReply done) {
    ++requests;
    check([url.scheme isEqual:@"https"], "insecure request");
    if ([url.host isEqual:@"itunes.apple.com"]) {
        BOOL search = [url.path isEqual:@"/search"];
        check(headers.count == 0, "search received a token");
        check(search ? [url.absoluteString containsString:@"%2B"] : [url.query containsString:@"id=1234,9999&"],
            "search dropped punctuation or batch omitted a namesake");
        done([NSJSONSerialization dataWithJSONObject:@{@"results":search ? artists : results} options:0 error:nil], 200);
        return;
    }
    check([url.host isEqual:@"api.music.apple.com"] && [url.path isEqual:@"/v1/catalog/us/artists/1234"] &&
          [url.query isEqual:@"extend=editorialArtwork"], "unexpected request");
    if (headers[@"Authorization"]) {
        check(manual && [headers[@"Authorization"] isEqual:[@"Bearer " stringByAppendingString:sampleToken]], "unexpected API token");
        if (manualFailure) { done(nil,manualFailure); return; }
    } else check(allowed && headers.count==0, "unsigned catalogue request");
    done(catalogStatus == 200 ? [NSJSONSerialization dataWithJSONObject:catalog options:0 error:nil] : nil, catalogStatus);
}

static NSArray *lookup(NSDictionary *identity, NSUInteger expectedRequests, BOOL expectedStatus) {
    requests = 0;
    __block NSArray *reply;
    SGMarkApple(identity, ^(NSArray *assets, BOOL definitive) {
        check(!reply && assets != nil && definitive == expectedStatus, "incorrect reply or failure classification");
        reply = assets;
    });
    check(requests == expectedRequests && reply != nil, "unexpected request count or missing reply");
    return reply;
}

static NSDictionary *response(NSString *identifier, NSString *name, NSDictionary *editorial) {
    NSDictionary *photo = @{@"width":@720, @"height":@720,
        @"url":@"https://is1-ssl.mzstatic.com/image/thumb/photo/{w}x{h}bb.jpg"};
    return @{@"data":@[@{@"id":identifier, @"type":@"artists",
        @"attributes":@{@"name":name, @"artwork":photo, @"editorialArtwork":editorial}}]};
}

static NSDictionary *album(NSNumber *identifier, NSString *title) {
    return @{@"wrapperType":@"collection", @"collectionType":@"Album", @"artistName":@"Test+",
             @"artistId":identifier, @"collectionName":title};
}

int main(void) {
    @autoreleasepool {
        check(SGMarkHasAppleToken() && !SGMarkSaveAppleToken(@"bad.token.injection\r\n"), "credential validation");
        NSDictionary *artist = @{@"appleID":@"1234", @"name":@"Test'"};
        NSDictionary *mark = @{@"width":@3000, @"height":@900,
            @"url":@"https://is1-ssl.mzstatic.com/image/thumb/wordmark/{w}x{h}bb.jpg"};
        NSDictionary *other = @{@"width":@512, @"height":@128,
            @"url":@"https://is2-ssl.mzstatic.com/image/thumb/alternate/{w}x{h}{c}.{f}"};
        NSDictionary *editorial = @{@"musicContentColorLogoTrimmed":mark, @"musicContentColorLogo":mark, @"artistLogo":other};
        catalog = response(@"1234", @"TEST\u2019", editorial);
        NSArray *found = lookup(artist, 1, YES);
        check(found.count == 2 && [found[0][@"url"] isEqual:@"https://is1-ssl.mzstatic.com/image/thumb/wordmark/1024x307bb.png"] &&
              [found[1][@"url"] hasSuffix:@"/512x128bb.png"], "wrong URL, fit, deduplication or ranking");
        catalog = response(@"1234", @"Test", editorial);
        check(!lookup(artist, 1, YES).count, "apostrophe lost");
        catalog = response(@"9999", @"Test'", editorial);
        check(!lookup(artist, 1, YES).count, "wrong Apple ID");
        catalog = response(@"1234", @"Test'", @{@"banner":mark});
        check(!lookup(artist, 1, YES).count, "substituted photo or banner");
        catalog = response(@"1234", @"Test'", @{@"artistLogo":@{@"width":@720, @"height":@720,
            @"url":@"https://is2-ssl.mzstatic.com/image/thumb/photo/{w}x{h}bb.jpg"}});
        check(!lookup(artist, 1, YES).count, "accepted a portrait duplicated in the logo field");
        catalog = response(@"1234", @"Test'", @{@"artistLogo":@{@"width":@640, @"height":@200,
            @"url":@"https://is1-ssl.mzstatic.com.invalid/image/thumb/wordmark/{w}x{h}bb.jpg"}});
        check(!lookup(artist, 1, YES).count, "foreign CDN");
        catalog = @{@"data":@[NSNull.null]};
        check(!lookup(artist, 1, NO).count, "malformed response");
        for (NSNumber *status in @[@0, @401, @429, @503, @404]) {
            catalogStatus = status.integerValue;
            check(!lookup(artist, 1, catalogStatus == 404).count, "network failure or missing resource");
        }
        catalogStatus = 200;
        catalog = response(@"1234", @"Test+", editorial);
        NSDictionary *unlinked = @{@"name":@"Test+", @"releases":@[@"One", @"Two"]};
        check(!lookup(@{@"name":@"Test+"}, 0, YES).count, "trusted a name alone");
        artists = @[@{@"wrapperType":@"artist", @"artistName":@"Test+", @"artistId":@1234},
                    @{@"wrapperType":@"artist", @"artistName":@"Test+", @"artistId":@9999}];
        results = @[artists[0], album(@1234, @"One"), album(@1234, @"Two")];
        check(!lookup(unlinked, 2, NO).count, "incomplete namesake evidence accepted");
        results = [artists arrayByAddingObjectsFromArray:@[album(@1234, @"One"), album(@1234, @"One - Single")]];
        check(!lookup(unlinked, 2, YES).count, "duplicate release counted twice");
        results = [artists arrayByAddingObjectsFromArray:@[album(@1234, @"One"), album(@1234, @"Two - EP")]];
        check(lookup(unlinked, 3, YES).count == 2, "distinct release evidence ignored");
        results = [results arrayByAddingObjectsFromArray:@[album(@9999, @"One"), album(@9999, @"Two")]];
        check(!lookup(unlinked, 2, YES).count, "unresolved namesakes");
        manual=NO;
        check(!lookup(artist,0,NO).count, "queried without consent or credentials");
        allowed=YES;
        catalog=response(@"1234",@"Test'",editorial);
        check(lookup(artist,1,YES).count==2, "MusicKit without manual token");
        catalog=response(@"9999",@"Test'",editorial);
        check(!lookup(artist,1,YES).count, "native ID mismatch");
        catalog=response(@"1234",@"Test'",@{});
        check(!lookup(artist,1,YES).count, "native portrait fallback");
        catalog=response(@"1234",@"Test'",editorial);
        manual=YES;
        manualFailure=401;
        check(lookup(artist,2,YES).count==2, "expired manual token blocked MusicKit");
        manualFailure=429;
        check(!lookup(artist,1,NO).count, "bypassed rate limit");
        puts("Apple Music artist wordmark checks passed.");
    }
    return 0;
}
