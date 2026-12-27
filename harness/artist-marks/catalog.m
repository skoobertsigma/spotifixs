// Standalone fixture. No Keychain, metadata or image request escapes the test.
#import "Shared/AnimatedArtwork/SGMarkCatalog.m"

static NSString *const spotify = @"0000000000000000000001";
static NSString *const resource = @"https://open.spotify.com/artist/0000000000000000000001";
static NSString *const mbid = @"00000000-0000-0000-0000-000000000001";
static NSString *const other = @"00000000-0000-0000-0000-000000000002";
static NSArray *replies;
static NSUInteger requests;
static NSString *client, *project, *audio;
NSString *SGFanartKey(void) { return client; }
NSString *SGFanartProjectKey(void) { return project; }
NSString *SGMarkAudioKey(void) { return audio; }

static void check(BOOL ok, const char *message) {
    if (!ok) { fprintf(stderr, "Catalog fixture failed: %s\n", message); exit(1); }
}

NSDictionary *SGMarkAsset(NSURL *url, NSString *source, CGFloat score) {
    return @{@"url":url.absoluteString, @"source":source, @"score":@(score)};
}

void SGMarkGET(NSURL *url, NSDictionary *headers, SGMarkHTTPReply done) {
    check(requests < replies.count && [url.scheme isEqual:@"https"], "unplanned request");
    for (NSString *key in headers.allValues) check(![url.absoluteString containsString:key], "credential in URL");
    if ([url.host isEqual:@"musicbrainz.org"]) {
        check(!headers.count, "credential sent to MusicBrainz");
        if (!requests) {
            NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
            NSMutableDictionary *items = [NSMutableDictionary dictionary];
            for (NSURLQueryItem *item in parts.queryItems) items[item.name] = item.value;
            check([url.path isEqual:@"/ws/2/url"] && [items[@"resource"] isEqual:resource] &&
                  [items[@"inc"] isEqual:@"artist-rels"] && [items[@"fmt"] isEqual:@"json"], "wrong Spotify lookup");
        } else check([url.path.lastPathComponent isEqual:mbid] && [url.query containsString:@"url-rels+aliases+release-groups"],
                     "unexpected artist enrichment");
    } else if ([url.host isEqual:@"webservice.fanart.tv"]) {
        check([url.path isEqual:[@"/v3.2/music/" stringByAppendingString:mbid]], "unexpected Fanart endpoint");
        check([headers[@"api-key"] isEqual:project] && [headers[@"client-key"] isEqual:client], "Fanart headers");
    } else {
        check([url.host isEqual:@"www.theaudiodb.com"], "unexpected metadata host");
        check(audio ? [url.path hasSuffix:[@"/lookup/artist_mb/" stringByAppendingString:mbid]] &&
                      [headers[@"X-API-KEY"] isEqual:audio] :
                      [url.path hasSuffix:@"/123/artist-mb.php"] && [url.query hasSuffix:mbid] && !headers.count,
              "wrong AudioDB endpoint or key");
    }
    id payload = replies[requests++];
    if ([payload isKindOfClass:NSNumber.class]) done(nil, [payload integerValue]);
    else done([NSJSONSerialization dataWithJSONObject:payload options:0 error:nil], 200);
}

static NSDictionary *resolve(NSArray *fixtures, NSString *name, BOOL expected) {
    replies = fixtures; requests = 0;
    __block NSDictionary *result;
    SGMarkBrainz(spotify, name, ^(NSDictionary *fields, BOOL ok) {
        check(!result && fields && ok == expected, "identity reply"); result = fields;
    });
    check(result && requests == replies.count, "identity request count");
    return result;
}

static NSArray *lookup(BOOL fanart, id fixture, BOOL expected) {
    replies = fixture ? @[fixture] : @[]; requests = 0;
    __block NSArray *result;
    SGMarkReply reply = ^(NSArray *assets, BOOL ok) {
        check(!result && assets && ok == expected, "logo reply"); result = assets;
    };
    NSDictionary *identity = @{@"name":@"User'", @"mbid":mbid, @"aliases":@[@"Old Name"]};
    if (fanart) SGMarkFanart(identity, reply);
    else SGMarkAudioDB(identity, reply);
    check(result && requests == replies.count, "logo request count");
    return result;
}

static NSDictionary *URLRelation(NSString *url) {
    return @{@"target-type":@"url", @"url":@{@"resource":url}};
}

int main(void) {
    @autoreleasepool {
        NSDictionary *one = @{@"target-type":@"artist", @"artist":@{@"id":mbid, @"name":@"User'"}};
        NSDictionary *two = @{@"target-type":@"artist", @"artist":@{@"id":other, @"name":@"User'"}};
        NSDictionary *ended = @{@"target-type":@"artist", @"artist":@{@"id":other}, @"ended":@YES};
        NSDictionary *links = @{@"resource":resource, @"relations":@[one, ended]};
        NSMutableDictionary *detail = [@{@"id":mbid, @"name":@"User'",
            @"aliases":@[@{@"type":@"Search hint", @"name":@"User"}, @{@"type":@"Legal name", @"name":@"Legal"}],
            @"relations":@[URLRelation(resource), URLRelation(@"https://www.wikidata.org/wiki/Q42"), URLRelation(@"https://music.apple.com/us/artist/123")],
            @"release-groups":@[@{@"title":@"Release One"}, @{@"title":@"Release Two"}, NSNull.null]} mutableCopy];
        NSDictionary *fields = resolve(@[links,detail], @"USER\u2019", YES);
        check([fields[@"mbid"] isEqual:mbid] && [fields[@"qid"] isEqual:@"Q42"] &&
              [fields[@"appleID"] isEqual:@"123"] && [fields[@"aliases"] containsObject:@"Legal"] &&
              [fields[@"releases"] count] == 2, "valid ID links, aliases and releases");
        check(!resolve(@[links,detail], @"User", YES).count, "discarded punctuation");
        check(!resolve(@[@{@"resource":resource, @"relations":@[one,two]}], @"User'", YES).count, "namesakes");
        check(!resolve(@[@{@"resource":@"another", @"relations":@[one]}], @"User'", YES).count, "mismatched Spotify ID");
        check(!resolve(@[@503], @"User'", NO).count, "throttle");
        check([resolve(@[links,@503], @"User'", NO)[@"mbid"] isEqual:mbid], "temporary enrichment failure");
        check(!resolve(@[links,@503], @"User", NO).count, "partial name mismatch");
        detail[@"relations"] = @[URLRelation(resource), URLRelation(@"https://music.apple.com/ca/artist/123"),
                                  URLRelation(@"https://music.apple.com/us/artist/567")];
        check(!resolve(@[links,detail], @"User'", YES)[@"appleID"], "multiple IDs for same name");
        detail[@"id"] = other;
        check(!resolve(@[links,detail], @"User'", YES).count, "unrelated artist details");

        check(!lookup(YES, nil, YES).count, "Fanart request without key");
        project = @"fixture-project"; client = @"fixture-client";
        NSString *prefix = [NSString stringWithFormat:@"https://assets.fanart.tv/fanart/music/%@/hdmusiclogo/", mbid];
        NSArray *hd = @[@{@"url":[prefix stringByAppendingString:@"low.png"], @"likes":@1},
                        @{@"url":[prefix stringByAppendingString:@"best.png"], @"likes":@"12"},
                        @{@"url":@"https://assets.fanart.tv.invalid/fanart/foreign.png", @"likes":@900},
                        @{@"url":@"https://assets.fanart.tv/fanart/music/another/hdmusiclogo/misplaced.png", @"likes":@500},
                        @{@"url":[prefix stringByAppendingString:@"best.png"]}, NSNull.null];
        NSMutableDictionary *page = [@{@"name":@"Old Name", @"mbid_id":mbid, @"hdmusiclogo":hd,
            @"musiclogo":@[@{@"url":@"https://assets.fanart.tv/fanart/legacy.png", @"likes":@800}]} mutableCopy];
        NSArray *marks = lookup(YES, page, YES);
        check(marks.count == 3 && [marks[0][@"url"] hasSuffix:@"best.png"] && [marks[2][@"url"] hasSuffix:@"legacy.png"],
              "HD ranking, fallback or duplicate");
        NSMutableArray *many = [NSMutableArray array];
        for (NSUInteger i = 0; i < 8; i++)
            [many addObject:@{@"url":[prefix stringByAppendingFormat:@"%lu.png", (unsigned long)i], @"likes":@(i)}];
        page[@"hdmusiclogo"] = many;
        marks = lookup(YES, page, YES);
        check(marks.count == 6 && [marks[0][@"url"] hasSuffix:@"7.png"] && [marks[5][@"url"] hasSuffix:@"legacy.png"],
              "standard logo omitted after many HD versions");
        page[@"mbid_id"] = other;
        check(!lookup(YES, page, YES).count && !lookup(YES, @404, YES).count && !lookup(YES, @429, NO).count &&
              !lookup(YES, @{}, NO).count,
              "Fanart identity and status handling");

        NSString *good = @"https://r2.TheAudioDB.com/images/media/artist/logo/asset.png";
        NSMutableDictionary *row = [@{@"idArtist":@"12345", @"strArtist":@"User'", @"strMusicBrainzID":mbid,
            @"strArtistThumb":@"https://r2.theaudiodb.com/images/media/artist/thumb/photo.jpg", @"strArtistLogo":good} mutableCopy];
        NSDictionary *data = @{@"artists":@[row]};
        check([lookup(NO, data, YES).firstObject[@"url"] isEqual:good], "missing AudioDB logo");
        for (id invalid in @[NSNull.null, @"", @"https://r2.theaudiodb.com/images/media/artist/logo/placeholder.png",
            @"https://r2.theaudiodb.com/images/media/artist/thumb/bad.png", @"https://bad.example/images/media/artist/logo/bad.png",
            @"https://r2.theaudiodb.com/images/media/artist/logo/%2e%2e%2fthumb%2fbad.png"]) {
            row[@"strArtistLogo"] = invalid;
            check(!lookup(NO, data, YES).count, "accepted placeholder, non-logo or missing logo");
        }
        row[@"strArtistLogo"] = good;
        row[@"strMusicBrainzID"] = other;
        check(!lookup(NO, data, YES).count, "AudioDB MBID mismatch");
        row[@"strMusicBrainzID"] = mbid;
        row[@"strArtist"] = @"User";
        check(!lookup(NO, data, YES).count, "AudioDB name mismatch");
        row[@"strArtist"] = @"User'";
        check(!lookup(NO, @{@"artists":NSNull.null}, YES).count && !lookup(NO, @0, NO).count, "missing vs offline");
        audio = @"fixture-audio";
        check(lookup(NO, @{@"lookup":@[row]}, YES).count == 1 && !lookup(NO, @401, NO).count, "v2 header and failure");
        puts("Artist catalogs passed");
    }
    return 0;
}
