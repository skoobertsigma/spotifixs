// Standalone fixture. All requests, including thumbnails, are synthetic.
#import "Shared/AnimatedArtwork/SGMarkWiki.m"

static NSArray *responses;
static NSMutableArray *requests;
static NSString *const spotify = @"12345678901234567890aB";
static NSString *const mbid = @"12345678-1234-1234-1234-123456789abc";

static void check(BOOL condition, const char *message) {
    if (!condition) { fprintf(stderr, "Commons fixture failed: %s\n", message); exit(1); }
}

void SGMarkGET(NSURL *url, NSDictionary *headers, SGMarkHTTPReply done) {
    check(!headers.count && [url.scheme isEqual:@"https"] &&
          [@[@"www.wikidata.org", @"commons.wikimedia.org"] containsObject:url.host], "unexpected request");
    check(requests.count < responses.count, "unexpected extra query");
    id response = responses[requests.count];
    [requests addObject:url.absoluteString];
    if ([response isKindOfClass:NSNumber.class]) done(nil, [response integerValue]);
    else done([NSJSONSerialization dataWithJSONObject:response options:0 error:nil], 200);
}

NSDictionary *SGMarkAsset(NSURL *url, NSString *source, CGFloat score) {
    return @{@"url":url.absoluteString, @"source":source, @"score":@(score)};
}

static NSDictionary *entity(NSDictionary *claims) {
    return @{@"entities":@{@"Q42":@{@"id":@"Q42", @"claims":claims,
        @"sitelinks":@{@"commonswiki":@{@"title":@"Category:Test+'"}, @"enwiki":@{@"title":@"Test+' (artist)"}}}}};
}

static NSDictionary *claim(id value) {
    return @{@"mainsnak":@{@"datavalue":@{@"value":value}}, @"rank":@"normal"};
}

static NSDictionary *identity(NSDictionary *input, NSArray *mock, BOOL expected) {
    requests = [NSMutableArray array];
    responses = mock;
    __block NSDictionary *answer;
    SGMarkWikidata(input, ^(NSDictionary *fields, BOOL definitive) {
        check(!answer && fields && definitive == expected, "Wikidata reply");
        answer = fields;
    });
    check(answer && requests.count == responses.count, "Wikidata request count");
    return answer;
}

static NSDictionary *page(NSString *file, NSString *category) {
    NSString *name = [file stringByReplacingOccurrencesOfString:@" " withString:@"_"];
    NSString *link = [@"https://commons.wikimedia.org/wiki/File:" stringByAppendingString:name];
    NSString *url = [NSString stringWithFormat:@"https://thumb.wikimedia.org/wikipedia/commons/thumb/b/bb/%@/960px-%@.png", name, name];
    return @{@"title":[@"File:" stringByAppendingString:file], @"categories":@[@{@"title":category}],
        @"imageinfo":@[@{@"mime":@"image/svg+xml", @"descriptionurl":link,
            @"thumburl":url,
            @"extmetadata":@{@"Artist":@{@"value":@"<a href='x'>Writer</a>"},
                @"LicenseShortName":@{@"value":@"CC BY-SA 4.0"},
                @"LicenseUrl":@{@"value":@"https://creativecommons.org/licenses/by-sa/4.0"}}}]};
}

static NSArray *commons(NSDictionary *artist, BOOL signature, id response, BOOL expected) {
    responses = @[response];
    requests = [NSMutableArray array];
    __block NSArray *answer;
    SGMarkCommons(artist, signature, ^(NSArray *rows, BOOL definitive) {
        check(!answer && rows && definitive == expected, "Commons reply");
        answer = rows;
    });
    check(answer && requests.count == 1, "Commons request count");
    return answer;
}

int main(void) {
    @autoreleasepool {
        NSDictionary *input = @{@"spotifyID":spotify, @"name":@"Test+'"};
        NSDictionary *found = @{@"query":@{@"search":@[@{@"title":@"Q42"}]}};
        NSDictionary *missing = @{@"query":@{@"search":@[]}};
        NSDictionary *duplicate = @{@"query":@{@"search":@[@{@"title":@"Q42"}, @{@"title":@"Q43"}]}};
        check(!identity(input, @[duplicate], YES).count, "ambiguous matches");
        check(!identity(input, @[missing], YES).count, "missing artist");
        check(!identity(input, @[@429], NO).count, "rate limit");
        check(!identity(input, @[@{@"error":@{@"code":@"maxlag"}}], NO).count, "API maxlag");
        check(!identity(input, @[found, entity(@{@"P1902":@[claim(spotify.lowercaseString)]})], YES).count, "ID case");
        check(!identity(input, @[found, entity(@{@"P1902":@[]})], YES).count, "stale search result");
        NSDictionary *viaMB = @{@"spotifyID":spotify, @"mbid":mbid};
        check(identity(viaMB, @[missing, found, entity(@{@"P434":@[claim(mbid)]})], YES).count > 0, "MusicBrainz fallback");
        check(!identity(viaMB, @[found, entity(@{@"P434":@[claim(mbid)], @"P1902":@[claim(@"other")]})], YES).count,
              "conflicting IDs");
        NSDictionary *data = entity(@{@"P1902":@[claim(spotify)], @"P434":@[claim(mbid)], @"P2850":@[claim(@"12345")],
            @"P109":@[claim(@"Autograph.svg"), @{@"rank":@"deprecated", @"mainsnak":claim(@"Old.svg")[@"mainsnak"]}],
            @"P154":@[claim(@"Official.svg"), claim(@"Placeholder.svg")], @"P1477":@[claim(@{@"text":@"Real Name"})]});
        NSMutableDictionary *artist = [input mutableCopy];
        [artist addEntriesFromDictionary:identity(input, @[found, data], YES)];
        check([artist[@"mbid"] isEqual:mbid] && [artist[@"appleID"] isEqual:@"12345"] &&
            [artist[@"aliases"] containsObject:@"Real Name"], "mapping and birth name");
        NSArray *pages = @[page(@"Official.svg", @"Category:Unrelated"), page(@"Autograph.svg", @"Category:Unrelated"),
            page(@"Old.svg", @"Category:Unrelated"), page(@"Real Name sig.svg", @"Category:Test+'"),
            page(@"Real Name signature.svg", @"Category:Other person"), page(@"Real Name autograph.svg", @"Category:Deletion requests May"),
            page(@"Test sig.svg", @"Category:Test+'"), page(@"Placeholder.svg", @"Category:Test+'")];
        NSDictionary *results = @{@"query":@{@"pages":pages}};
        NSArray *signatures = commons(artist, YES, results, YES);
        check(signatures.count == 2 && [signatures[0][@"source"] hasSuffix:@"Autograph.svg"] &&
              [signatures[1][@"source"] hasSuffix:@"Real_Name_sig.svg"], "signature linkage");
        check([requests[0] containsString:@"%2B"] && [signatures[0][@"credit"] isEqual:@"Writer"], "punctuation and HTML");
        NSArray *logos = commons(artist, NO, results, YES);
        check(logos.count == 1 && [logos[0][@"source"] hasSuffix:@"Official.svg"], "P154 selection");
        NSMutableDictionary *bad = [pages[0] mutableCopy];
        NSMutableDictionary *info = [bad[@"imageinfo"][0] mutableCopy];
        info[@"thumburl"] = @"https://untrusted.invalid/image.png";
        bad[@"imageinfo"] = @[info];
        check(!commons(artist, NO, @{@"query":@{@"pages":@[bad]}}, YES).count, "external host");
        info[@"thumburl"] = @"https://upload.wikimedia.org/wikipedia/commons/a/ab/Unrelated.png";
        check(!commons(artist, NO, @{@"query":@{@"pages":@[bad]}}, YES).count, "wrong thumbnail");
        check(!commons(artist, YES, @503, NO).count, "Commons unavailable");
        NSString *file = @"Example signed portrait.jpg";
        NSMutableDictionary *photo = [page(file,@"Category:Test+'") mutableCopy];
        NSMutableDictionary *picture = [photo[@"imageinfo"][0] mutableCopy];
        picture[@"mime"] = @"image/jpeg";
        picture[@"extmetadata"] = @{@"LicenseShortName":@{@"value":@"CC0"}};
        photo[@"imageinfo"] = @[picture];
        responses = @[@{@"query":@{@"pages":@[photo]}}];
        requests = [NSMutableArray array];
        SGMarkSignedPhotos(artist, ^(NSArray *rows, BOOL ok){
            check(ok && rows.count==1 && rows[0][@"photoURL"] && !rows[0][@"image"] && !rows[0][@"url"], "review only");
        });
        check(requests.count == 1, "discovery request count");
        requests = [NSMutableArray array];
        responses = @[@{@"error":@{@"code":@"cirrussearch-too-busy-error"}},responses[0]];
        SGMarkSignedPhotos(artist, ^(NSArray *rows, BOOL ok){
            check(ok && rows.count==1 && rows[0][@"photoURL"], "signed photo fallback");
        });
        check(requests.count == 2 && [requests[1] containsString:@"generator=categorymembers"], "bounded category scan");
        requests = [NSMutableArray array];
        responses = @[@429];
        SGMarkSignedPhotos(artist, ^(NSArray *rows, BOOL ok){
            check(!ok && !rows.count, "signed photo rate limit");
        });
        check(requests.count == 1, "retried a rate limit");
        puts("Wikidata and Commons fixtures passed");
    }
    return 0;
}
