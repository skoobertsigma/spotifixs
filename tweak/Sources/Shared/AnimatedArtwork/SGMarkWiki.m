#import "SGMarkProvider.h"

// Wikidata and Commons share the Action API. A maxlag error, like a failed
// transport, is transient even when the server replies with HTTP 200.
static NSDictionary *object(id value) { return [value isKindOfClass:NSDictionary.class] ? value : nil; }
static NSArray *list(id value) { return [value isKindOfClass:NSArray.class] ? value : nil; }
static NSString *text(id value) { return [value isKindOfClass:NSString.class] && [value length] ? value : nil; }

static void wikiGET(BOOL commons, NSDictionary *arguments, void (^done)(NSDictionary *)) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:commons ?
        @"https://commons.wikimedia.org/w/api.php" : @"https://www.wikidata.org/w/api.php"];
    NSMutableDictionary *params = [@{@"format":@"json", @"formatversion":@"2", @"maxlag":@"5"} mutableCopy];
    [params addEntriesFromDictionary:arguments];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *key in [params.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [items addObject:[NSURLQueryItem queryItemWithName:key value:params[key]]];
    parts.queryItems = items;
    // MediaWiki decodes bare '+' as a space. Keep punctuation significant.
    parts.percentEncodedQuery = [parts.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    SGMarkGET(parts.URL, nil, ^(NSData *data, NSInteger status) {
        NSDictionary *response = status == 200 && data.length ?
            object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
        // Search can be saturated while the Commons category API is healthy.
        if ([params[@"generator"] isEqual:@"search"] &&
            [object(response[@"error"])[@"code"] isEqual:@"cirrussearch-too-busy-error"]) {
            done(response);
            return;
        }
        done(response[@"error"] || response[@"errors"] ? nil : response);
    });
}

static NSArray<NSString *> *values(NSDictionary *claims, NSString *property) {
    NSMutableOrderedSet *values = [NSMutableOrderedSet orderedSet];
    for (id row in list(claims[property])) {
        NSDictionary *statement = object(row);
        if ([statement[@"rank"] isEqual:@"deprecated"] || object(statement[@"qualifiers"])[@"P582"]) continue;
        NSDictionary *snak = object(statement[@"mainsnak"]);
        id raw = object(snak[@"datavalue"])[@"value"];
        NSString *value = text(raw) ?: text(object(raw)[@"text"]);
        if (value.length && value.length <= 240) [values addObject:value];
    }
    return values.array;
}

static BOOL validQID(NSString *qid) {
    return qid.length >= 2 && qid.length <= 18 && [qid hasPrefix:@"Q"] &&
        ![[qid substringFromIndex:1] rangeOfString:@"[^0-9]" options:NSRegularExpressionSearch].length;
}

static void addName(NSMutableOrderedSet *names, NSString *name) {
    if (name.length && name.length <= 100 && names.count < 24 &&
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound)
        [names addObject:name.precomposedStringWithCanonicalMapping];
}

static void loadEntity(NSString *qid, NSDictionary *identity, SGMarkIdentityReply done) {
    wikiGET(NO, @{@"action":@"wbgetentities", @"ids":qid, @"languages":@"en|mul",
                  @"props":@"claims|labels|aliases|sitelinks", @"sitefilter":@"commonswiki|enwiki"}, ^(NSDictionary *response) {
        NSDictionary *entity = object(object(response[@"entities"])[qid]);
        NSDictionary *claims = object(entity[@"claims"]);
        if (!claims || ![entity[@"id"] isEqual:qid]) { done(@{}, entity[@"missing"] != nil); return; }
        NSArray *spotify = values(claims, @"P1902"), *mb = values(claims, @"P434"), *apple = values(claims, @"P2850");
        // Never trust a search hit by itself. Some items only have a link
        // from MusicBrainz, others have a reverse P434 but no Spotify ID.
        BOOL spotifyMatch = [spotify containsObject:identity[@"spotifyID"]];
        BOOL mbMatch = identity[@"mbid"] && [mb containsObject:identity[@"mbid"]];
        if ((!spotifyMatch && !mbMatch && !(identity[@"mbid"] && [identity[@"qid"] isEqual:qid])) ||
            (spotify.count && !spotifyMatch) || (mb.count && identity[@"mbid"] && !mbMatch)) {
            done(@{}, YES);
            return;
        }
        NSMutableDictionary *fields = [@{@"qid":qid, @"wikiLogos":values(claims, @"P154"),
                                          @"wikiSignatures":values(claims, @"P109")} mutableCopy];
        if (!identity[@"mbid"] && mb.count == 1 && [[NSUUID alloc] initWithUUIDString:mb.firstObject])
            fields[@"mbid"] = [mb.firstObject lowercaseString];
        if (!identity[@"appleID"] && apple.count == 1 && [apple.firstObject length] <= 18 &&
            ![apple.firstObject rangeOfString:@"[^0-9]" options:NSRegularExpressionSearch].length)
            fields[@"appleID"] = apple.firstObject;

        NSDictionary *links = object(entity[@"sitelinks"]);
        NSString *category = text(object(links[@"commonswiki"])[@"title"]);
        NSArray *categories = values(claims, @"P373");
        if ([category hasPrefix:@"Category:"]) fields[@"wikiCategory"] = category;
        else if (categories.count == 1) fields[@"wikiCategory"] = [@"Category:" stringByAppendingString:categories.firstObject];
        NSString *article = text(object(links[@"enwiki"])[@"title"]);
        if (article) fields[@"wikiArticle"] = article;

        NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
        for (NSString *lang in @[@"en", @"mul"]) addName(names, text(object(object(entity[@"labels"])[lang])[@"value"]));
        for (NSString *name in values(claims, @"P1477")) addName(names, name);
        for (NSString *name in values(claims, @"P742")) addName(names, name);
        for (id name in list(identity[@"aliases"])) addName(names, text(name));
        for (id alias in list(object(entity[@"aliases"])[@"en"])) addName(names, text(object(alias)[@"value"]));
        fields[@"aliases"] = names.array;
        done(fields, YES);
    });
}

static void resolve(NSDictionary *identity, BOOL useMB, SGMarkIdentityReply done) {
    NSString *statement = useMB ? [@"P434=" stringByAppendingString:identity[@"mbid"]] :
        [@"P1902=" stringByAppendingString:identity[@"spotifyID"]];
    wikiGET(NO, @{@"action":@"query", @"list":@"search", @"srsearch":[@"haswbstatement:" stringByAppendingString:statement],
                  @"srlimit":@"2", @"srprop":@""}, ^(NSDictionary *response) {
        NSArray *hits = list(object(response[@"query"])[@"search"]);
        if (!hits) { done(@{}, NO); return; }
        if (!hits.count && !useMB && [[NSUUID alloc] initWithUUIDString:text(identity[@"mbid"]) ?: @""]) {
            resolve(identity, YES, done);
            return;
        }
        NSString *qid = text(object(hits.firstObject)[@"title"]);
        if (hits.count != 1 || !validQID(qid)) { done(@{}, YES); return; }
        loadEntity(qid, identity, done);
    });
}

void SGMarkWikidata(NSDictionary *identity, SGMarkIdentityReply done) {
    NSString *identifier = text(identity[@"spotifyID"]), *qid = text(identity[@"qid"]);
    if (identifier.length != 22 || [identifier rangeOfString:@"[^A-Za-z0-9]" options:NSRegularExpressionSearch].length) {
        done(@{}, YES);
        return;
    }
    if (validQID(qid)) loadEntity(qid, identity, done);
    else resolve(identity, NO, done);
}

// Batch exact file titles in one request. A name, even if unique in the
// search results, needs corroboration from a category or article on the
// resolved entity. Do not accept redirects to a different type of artwork.
static void addFile(NSMutableOrderedSet *titles, NSString *file) {
    if (!file.length || file.length > 240 || titles.count >= 36 ||
        ![@[@"svg", @"png"] containsObject:file.pathExtension.lowercaseString] ||
        [file.lowercaseString rangeOfString:@"^(placeholder|generic logo|no[ _-]?(logo|image)|image missing|unknown artist)[ _.-]"
            options:NSRegularExpressionSearch].length ||
        [file rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"|#[]{}<>\n\r"]].location != NSNotFound) return;
    [titles addObject:[@"File:" stringByAppendingString:[file stringByReplacingOccurrencesOfString:@"_" withString:@" "]]];
}

static NSString *wikiTitle(NSString *title) {
    return [title stringByReplacingOccurrencesOfString:@"_" withString:@" "].precomposedStringWithCanonicalMapping;
}

static BOOL linked(NSDictionary *page, NSDictionary *identity, BOOL direct) {
    BOOL match = direct;
    for (id row in list(page[@"categories"])) {
        NSString *category = text(object(row)[@"title"]);
        if ([category hasPrefix:@"Category:Deletion requests"] || [category hasPrefix:@"Category:Candidates for speedy deletion"] ||
            [category hasPrefix:@"Category:Copyright violations"]) return NO;
        if ([category isEqual:identity[@"wikiCategory"]]) match = YES;
    }
    if (match) return YES;
    for (id row in list(page[@"globalusage"])) {
        NSDictionary *usage = object(row);
        if ([usage[@"wiki"] isEqual:@"en.wikipedia.org"] && [wikiTitle(text(usage[@"title"])) isEqual:identity[@"wikiArticle"]])
            return YES;
    }
    return NO;
}

static NSString *metadata(NSDictionary *info, NSString *key) {
    return text(object(object(info[@"extmetadata"])[key])[@"value"]);
}

static BOOL validHost(NSURL *url, NSString *host, NSString *prefix) {
    return [url.scheme isEqual:@"https"] && [url.host isEqual:host] && [url.path hasPrefix:prefix] &&
        !url.user && !url.password && !url.port && !url.fragment && ![url.pathComponents containsObject:@".."];
}

static NSDictionary *candidate(NSDictionary *page, NSDictionary *identity, NSSet *direct) {
    NSString *title = text(page[@"title"]);
    BOOL claimed = title && [direct containsObject:title];
    if (!title || !linked(page, identity, claimed)) return nil;
    NSDictionary *info = object(list(page[@"imageinfo"]).firstObject);
    BOOL vector = [info[@"mime"] isEqual:@"image/svg+xml"];
    if (!vector && ![info[@"mime"] isEqual:@"image/png"]) return nil;
    NSURL *url = [NSURL URLWithString:text(info[@"thumburl"]) ?: @""];
    NSURL *source = [NSURL URLWithString:text(info[@"descriptionurl"]) ?: @""];
    BOOL thumbnail = [url.path hasPrefix:@"/wikipedia/commons/thumb/"];
    NSString *original = (thumbnail ? url.URLByDeletingLastPathComponent : url).lastPathComponent;
    if (!validHost(source, @"commons.wikimedia.org", @"/wiki/File:") ||
        ![wikiTitle([source.path substringFromIndex:6]) isEqual:title] ||
        ![wikiTitle(original) isEqual:[title substringFromIndex:5]] ||
        !(validHost(url, @"thumb.wikimedia.org", @"/wikipedia/commons/thumb/") ||
          validHost(url, @"upload.wikimedia.org", @"/wikipedia/commons/")) ||
        ![url.pathExtension.lowercaseString isEqual:@"png"]) return nil;
    // Commons rasterizes SVG with its own renderer. This also avoids fetching
    // multi-megabyte original PNGs or executing arbitrary SVG content.
    CGFloat score = 60 + (vector ? 25 : 0) + (claimed ? 15 : 0);
    NSMutableDictionary *result = [SGMarkAsset(url, source.absoluteString, score) mutableCopy];
    NSString *license = metadata(info, @"LicenseShortName");
    if (!license || license.length > 64) return nil;
    result[@"license"] = license;
    if ([license isEqual:@"Public domain"] || [license isEqual:@"CC0"]) return result;
    NSURL *licenseURL = [NSURL URLWithString:metadata(info, @"LicenseUrl") ?: @""];
    NSString *artist = metadata(info, @"Artist");
    if ((![license hasPrefix:@"CC BY "] && ![license hasPrefix:@"CC BY-SA "]) ||
        !(validHost(licenseURL, @"creativecommons.org", @"/licenses/by/") ||
          validHost(licenseURL, @"creativecommons.org", @"/licenses/by-sa/")) ||
        !artist || artist.length > 2048) return nil;
    // Never render or load the HTML supplied by Commons.
    NSString *credit = [artist stringByReplacingOccurrencesOfString:@"<[^>]*>" withString:@""
        options:NSRegularExpressionSearch range:NSMakeRange(0, artist.length)];
    credit = [[credit stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!credit.length || credit.length > 240) return nil;
    result[@"credit"] = credit;
    result[@"licenseURL"] = licenseURL.absoluteString;
    return result;
}

void SGMarkCommons(NSDictionary *identity, BOOL signature, SGMarkReply done) {
    if (!validQID(text(identity[@"qid"]))) { done(@[], YES); return; }
    NSMutableOrderedSet *titles = [NSMutableOrderedSet orderedSet];
    for (id file in list(identity[signature ? @"wikiSignatures" : @"wikiLogos"])) addFile(titles, text(file));
    NSSet *direct = [NSSet setWithArray:titles.array];
    if (identity[@"wikiCategory"] || identity[@"wikiArticle"]) {
        NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
        addName(names, text(identity[@"name"]));
        for (id name in list(identity[@"aliases"])) addName(names, text(name));
        NSArray *kinds = signature ? @[@"signature", @"sig", @"autograph", @"Signature"] : @[@"logo", @"wordmark", @"Logo"];
        for (NSString *name in names) {
            if (titles.count >= 32) break;
            for (NSString *kind in kinds) for (NSString *ext in @[@"svg", @"png"])
                addFile(titles, [NSString stringWithFormat:@"%@ %@.%@", name, kind, ext]);
        }
    }
    if (!titles.count) { done(@[], YES); return; }
    while (titles.count > 1 && [[titles.array componentsJoinedByString:@"|"] lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 2100)
        [titles removeObjectAtIndex:titles.count - 1];
    wikiGET(YES, @{@"action":@"query", @"titles":[titles.array componentsJoinedByString:@"|"],
        @"prop":@"imageinfo|categories|globalusage", @"cllimit":@"max", @"gufilterlocal":@"1", @"gulimit":@"80",
        @"iiprop":@"url|mime|size|extmetadata", @"iiurlwidth":@"960",
        @"iiextmetadatafilter":@"LicenseShortName|LicenseUrl|Artist"}, ^(NSDictionary *response) {
        NSArray *pages = list(object(response[@"query"])[@"pages"]);
        if (!pages) { done(@[], NO); return; }
        NSMutableArray *results = [NSMutableArray array];
        for (id row in pages) {
            NSDictionary *page = object(row);
            NSString *title = text(page[@"title"]);
            if (!title || ![titles containsObject:title] || page[@"missing"]) continue;
            NSDictionary *asset = candidate(page, identity, direct);
            if (asset) [results addObject:asset];
        }
        [results sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [b[@"score"] compare:a[@"score"]];
        }];
        done(results, YES);
    });
}

// This separate search returns references for human review only. The header
// providers never see a photographic URL. Limit discovery to linked Commons
// categories with a public-domain or CC0 source.
void SGMarkSignedPhotos(NSDictionary *identity, SGMarkReply done) {
    NSString *category = text(identity[@"wikiCategory"]);
    if (!validQID(text(identity[@"qid"])) || ![category hasPrefix:@"Category:"] ||
        [category rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\"|\n\r"]].length) {
        done(@[],YES); return;
    }
    NSString *query = [NSString stringWithFormat:@"incategory:\"%@\" (intitle:signed OR intitle:autographed)",[category substringFromIndex:9]];
    NSDictionary *fields = @{@"action":@"query", @"prop":@"imageinfo|categories", @"cllimit":@"max",
        @"iiprop":@"url|mime|size|extmetadata", @"iiurlwidth":@"1280",
        @"iiextmetadatafilter":@"LicenseShortName"};
    void (^inspect)(NSDictionary *) = ^(NSDictionary *response) {
        if (!response) { done(@[],NO); return; }
        NSMutableArray *references = [NSMutableArray array];
        for (id value in list(object(response[@"query"])[@"pages"])) {
            NSDictionary *page = object(value);
            NSString *title = text(page[@"title"]);
            if (![title hasPrefix:@"File:"] || !linked(page,identity,NO) ||
                ![title.lowercaseString rangeOfString:@"\\b(signed|autographed)\\b" options:NSRegularExpressionSearch].length ||
                ![title.lowercaseString rangeOfString:@"\\b(photo|photograph|portrait|headshot|publicity|promo)\\b" options:NSRegularExpressionSearch].length) continue;
            NSDictionary *info = object(list(page[@"imageinfo"]).firstObject);
            NSString *license = metadata(info,@"LicenseShortName");
            if (!([license isEqual:@"CC0"] || [license isEqual:@"Public domain"]) ||
                !([info[@"mime"] isEqual:@"image/jpeg"] || [info[@"mime"] isEqual:@"image/png"])) continue;
            NSURL *url = [NSURL URLWithString:text(info[@"thumburl"]) ?: @""];
            NSURL *source = [NSURL URLWithString:text(info[@"descriptionurl"]) ?: @""];
            if (!validHost(source,@"commons.wikimedia.org",@"/wiki/File:") ||
                ![wikiTitle([source.path substringFromIndex:6]) isEqual:title] ||
                !(validHost(url,@"thumb.wikimedia.org",@"/wikipedia/commons/thumb/") ||
                  validHost(url,@"upload.wikimedia.org",@"/wikipedia/commons/thumb/")) ||
                ![wikiTitle(url.URLByDeletingLastPathComponent.lastPathComponent) isEqual:[title substringFromIndex:5]]) continue;
            [references addObject:@{@"source":source.absoluteString,@"license":license,@"photoURL":url.absoluteString}];
            if (references.count == 2) break;
        }
        // A truncated category scan without a match is not a definitive miss.
        done(references,references.count || !response[@"continue"]);
    };
    NSMutableDictionary *search = fields.mutableCopy;
    [search addEntriesFromDictionary:@{@"generator":@"search", @"gsrsearch":query,
        @"gsrnamespace":@"6", @"gsrlimit":@"6"}];
    wikiGET(YES, search, ^(NSDictionary *response) {
        if (!response[@"error"]) { inspect(response); return; }
        NSMutableDictionary *scan = fields.mutableCopy;
        [scan addEntriesFromDictionary:@{@"generator":@"categorymembers", @"gcmtitle":category,
            @"gcmtype":@"file", @"gcmlimit":@"25"}];
        wikiGET(YES, scan, inspect);
    });
}
