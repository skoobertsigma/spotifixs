// MusicKit signs catalogue requests for supported app IDs. An explicit
// credential remains optional for installations without that service.
#import "SGMarkProvider.h"
#import "SGArtistMusicKit.h"
#import "Core/SGKeychain.h"

static NSDictionary *appleAccount(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: @"Spotifix.AppleMusic",
             (__bridge id)kSecAttrAccount: @"artist-logo-developer-token"};
}

static BOOL validToken(NSString *value) {
    if (!value.length || value.length > 4096) return NO;
    return [value rangeOfString:@"\\A[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\z" options:NSRegularExpressionSearch].length > 0;
}

static NSString *appleToken(void) {
    NSMutableDictionary *query = [appleAccount() mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecAttrSynchronizable] = @NO;
    CFTypeRef result = NULL;
    NSString *token;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) == errSecSuccess)
        token = [[NSString alloc] initWithData:CFBridgingRelease(result) encoding:NSASCIIStringEncoding];
    if (!token) token = NSProcessInfo.processInfo.environment[@"SPOTIFIX_APPLE_MUSIC_TOKEN"];
    return validToken(token) ? token : nil;
}

BOOL SGMarkHasAppleToken(void) { return appleToken() != nil; }

BOOL SGMarkSaveAppleToken(NSString *token) {
    return (!token || validToken(token)) && SGStoreDeviceKey(appleAccount(), token) == errSecSuccess;
}

static NSDictionary *object(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString *artistID(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return nil;
        value = [value stringValue];
    }
    return [value isKindOfClass:NSString.class] && [value length] && [value length] <= 20 &&
        ![value hasPrefix:@"0"] && ![value rangeOfString:@"[^0-9]" options:NSRegularExpressionSearch].length ? value : nil;
}

// Keep accents and punctuation. A typographic apostrophe is equivalent to
// its ASCII form, but absence of an apostrophe is meaningful.
static NSString *nameKey(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *trimmed = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [trimmed.precomposedStringWithCanonicalMapping.lowercaseString stringByReplacingOccurrencesOfString:@"\u2019" withString:@"'"];
}

static NSString *releaseKey(id value) {
    NSString *key = nameKey(value);
    for (NSString *ending in @[@" - single", @" - ep"]) {
        if ([key hasSuffix:ending]) return [key substringToIndex:key.length - ending.length];
    }
    return key;
}

static NSSet<NSString *> *namesakes(NSArray *rows, NSString *name) {
    NSMutableSet *matches = [NSMutableSet set];
    for (id item in rows) {
        NSDictionary *row = object(item);
        if (![row[@"wrapperType"] isEqual:@"artist"] || ![nameKey(row[@"artistName"]) isEqual:name]) continue;
        NSString *identifier = artistID(row[@"artistId"]);
        if (identifier) [matches addObject:identifier];
    }
    return matches;
}

// Search metadata can supply a missing Apple ID only when two distinct
// releases corroborate the same name and no second ID passes that test.
static NSString *matchedID(NSArray *rows, NSString *name, NSSet *identifiers, NSSet *releases) {
    NSMutableDictionary<NSString *, NSMutableSet *> *overlap = [NSMutableDictionary dictionary];
    for (id item in rows) {
        NSDictionary *row = object(item);
        if (![row[@"wrapperType"] isEqual:@"collection"] || ![row[@"collectionType"] isEqual:@"Album"] ||
            ![nameKey(row[@"artistName"]) isEqual:name]) continue;
        NSString *identifier = artistID(row[@"artistId"]);
        NSString *key = releaseKey(row[@"collectionName"]);
        if (!identifier || ![identifiers containsObject:identifier] || ![releases containsObject:key]) continue;
        if (!overlap[identifier]) overlap[identifier] = [NSMutableSet set];
        [overlap[identifier] addObject:key];
    }
    NSString *matched = nil;
    for (NSString *identifier in overlap) {
        if (overlap[identifier].count < 2) continue;
        if (matched) return nil;
        matched = identifier;
    }
    return matched;
}

static void metadata(NSURL *url, void (^done)(NSArray *)) {
    SGMarkGET(url, @{}, ^(NSData *data, NSInteger status) {
        if (status != 200 || !data.length) { done(nil); return; }
        NSArray *rows = object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil])[@"results"];
        done([rows isKindOfClass:NSArray.class] ? rows : nil);
    });
}

// Fit the display's pixel budget without enlarging a small master. Only
// template URLs from Apple's image host are accepted. Never request a JPEG.
static NSURL *wordmarkURL(NSDictionary *art) {
    NSString *url = art[@"url"];
    NSNumber *width = art[@"width"], *height = art[@"height"];
    if (![url isKindOfClass:NSString.class] || ![width isKindOfClass:NSNumber.class] ||
        ![height isKindOfClass:NSNumber.class] || ![url containsString:@"{w}x{h}"]) return nil;
    double w = width.doubleValue, h = height.doubleValue;
    if (!(w >= 64 && w <= 65536 && h >= 12 && h <= 65536)) return nil;
    double scale = MIN(1, MIN(1024 / w, 640 / h));
    NSString *size = [NSString stringWithFormat:@"%ldx%ld", lround(w * scale), lround(h * scale)];
    url = [url stringByReplacingOccurrencesOfString:@"{w}x{h}" withString:size];
    url = [url stringByReplacingOccurrencesOfString:@"{c}" withString:@"bb"];
    url = [url stringByReplacingOccurrencesOfString:@"{f}" withString:@"png"];
    if ([url hasSuffix:@".jpg"]) url = [[url substringToIndex:url.length - 4] stringByAppendingString:@".png"];
    NSURL *asset = [NSURL URLWithString:url];
    if (![asset.scheme isEqual:@"https"] || asset.port || asset.user || asset.password || asset.query || asset.fragment ||
        ![asset.host.lowercaseString rangeOfString:@"\\Ais[0-9]+-ssl\\.mzstatic\\.com\\z" options:NSRegularExpressionSearch].length ||
        ![asset.path.stringByStandardizingPath hasPrefix:@"/image/thumb/"] || ![asset.pathExtension isEqual:@"png"]) return nil;
    return asset;
}

static NSArray *logos(NSDictionary *record, NSString *identifier, NSSet *names) {
    NSDictionary *attributes = object(record[@"attributes"]);
    if (![record[@"type"] isEqual:@"artists"] || ![artistID(record[@"id"]) isEqual:identifier] ||
        ![names containsObject:nameKey(attributes[@"name"])]) return @[];
    NSDictionary *editorial = object(attributes[@"editorialArtwork"]);
    NSString *portrait = wordmarkURL(object(attributes[@"artwork"])).path.stringByDeletingLastPathComponent;
    NSString *source = [@"https://music.apple.com/us/artist/" stringByAppendingString:identifier];
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *candidates = [NSMutableArray array];
    for (NSString *key in @[@"musicContentColorLogoTrimmed", @"musicContentColorLogo", @"musicContentMonochromeLogoTrimmed", @"artistLogo"]) {
        NSDictionary *logo = object(editorial[key]);
        if (!logo && [key isEqual:@"artistLogo"]) logo = object(attributes[key]);
        NSURL *asset = wordmarkURL(logo);
        if (!asset || [asset.path.stringByDeletingLastPathComponent isEqual:portrait] || [seen containsObject:asset]) continue;
        [seen addObject:asset];
        [candidates addObject:SGMarkAsset(asset, source, 100 - candidates.count)];
    }
    return candidates;
}

void SGMarkApple(NSDictionary *identity, SGMarkReply done) {
    NSString *token = appleToken();
    BOOL native = [SGArtistKit() authorized];
    if (!token && !native) { done(@[], NO); return; }
    NSString *name = nameKey(identity[@"name"]);
    NSString *identifier = artistID(identity[@"appleID"]);
    if (!name.length || (identity[@"appleID"] && !identifier)) { done(@[], YES); return; }
    NSMutableSet *names = [NSMutableSet setWithObject:name];
    NSArray *aliases = identity[@"aliases"];
    if ([aliases isKindOfClass:NSArray.class]) {
        for (id alias in aliases) if (nameKey(alias).length) [names addObject:nameKey(alias)];
    }
    void (^fetch)(NSString *) = ^(NSString *verified) {
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:
            @"https://api.music.apple.com/v1/catalog/us/artists/%@?extend=editorialArtwork", verified]];
        SGMarkHTTPReply parse = ^(NSData *data, NSInteger status) {
            if (status != 200 || !data.length) { done(@[], status == 404); return; }
            NSDictionary *body = object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]);
            NSArray *records = body[@"data"];
            if (![records isKindOfClass:NSArray.class] || records.count != 1 ||
                !object(object(records.firstObject)[@"attributes"])) {
                done(@[], NO);
                return;
            }
            done(logos(records.firstObject, verified, names), YES);
        };
        if (!token) { SGMarkGET(url, nil, parse); return; }
        NSUInteger generation = SGMarkGeneration();
        SGMarkGET(url, @{@"Authorization":[@"Bearer " stringByAppendingString:token]}, ^(NSData *data, NSInteger status) {
            if ((status == 401 || status == 403) && native && generation == SGMarkGeneration() && [SGArtistKit() authorized])
                SGMarkGET(url, nil, parse);
            else parse(data,status);
        });
    };
    if (identifier) { fetch(identifier); return; }
    NSMutableSet *releases = [NSMutableSet set];
    NSArray *titles = identity[@"releases"];
    if (![titles isKindOfClass:NSArray.class]) { done(@[], YES); return; }
    for (id title in titles) {
        NSString *key = releaseKey(title);
        if (key.length >= 3 && ![names containsObject:key]) [releases addObject:key];
    }
    if (releases.count < 2) { done(@[], YES); return; }
    // The album search can return a page full of a prolific namesake's
    // releases. First find artist IDs, then sample each discography in one
    // bounded request. A missing artist in that response leaves a possible tie.
    NSURLComponents *search = [NSURLComponents componentsWithString:
        @"https://itunes.apple.com/search?country=us&entity=musicArtist&limit=25"];
    search.queryItems = [search.queryItems arrayByAddingObject:[NSURLQueryItem queryItemWithName:@"term" value:identity[@"name"]]];
    search.percentEncodedQuery = [search.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    metadata(search.URL, ^(NSArray *artists) {
        if (!artists) { done(@[], NO); return; }
        NSSet *ids = namesakes(artists, name);
        if (!ids.count || ids.count > 8) { done(@[], YES); return; }
        NSString *list = [[ids.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@","];
        NSURL *albums = [NSURL URLWithString:[NSString stringWithFormat:
            @"https://itunes.apple.com/lookup?id=%@&entity=album&country=us&limit=30", list]];
        metadata(albums, ^(NSArray *rows) {
            if (!rows || ![namesakes(rows, name) isEqual:ids]) { done(@[], NO); return; }
            NSString *matched = matchedID(rows, name, ids, releases);
            if (matched) fetch(matched);
            else done(@[], YES);
        });
    });
}
