#import "SGMarkProvider.h"
#import "SGFanart.h"
#import "SGFanartMetadata.h"

static NSDictionary *dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSArray *array(id value) {
    return [value isKindOfClass:NSArray.class] ? value : nil;
}

static NSDictionary *response(NSData *data) {
    return data.length ? dictionary([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
}

static NSString *text(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 512) return nil;
    NSString *s = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return s.length ? s : nil;
}

static NSString *nameKey(id value) {
    return [text(value).precomposedStringWithCanonicalMapping.lowercaseString stringByReplacingOccurrencesOfString:@"\u2019" withString:@"'"];
}

static BOOL matchesArtist(id value, NSDictionary *identity) {
    NSString *key = nameKey(value);
    if ([key isEqual:nameKey(identity[@"name"])]) return YES;
    for (NSString *alias in array(identity[@"aliases"])) if ([key isEqual:nameKey(alias)]) return YES;
    return NO;
}

static BOOL matches(NSString *value, NSString *pattern) {
    return [value rangeOfString:pattern options:NSRegularExpressionSearch].length > 0;
}

// The URL lookup establishes an exact Spotify ID. Use only ID links and
// typed aliases on that same MusicBrainz artist (never a search hint).
static NSDictionary *artistFields(NSDictionary *record, NSString *resource, NSString *name) {
    NSMutableOrderedSet *aliases = [NSMutableOrderedSet orderedSet];
    NSString *canonical = text(record[@"name"]);
    if (!canonical) return nil;
    [aliases addObject:canonical];
    for (id item in array(record[@"aliases"])) {
        NSDictionary *alias = dictionary(item);
        if ([alias[@"ended"] isEqual:@YES] ||
            !([alias[@"type"] isEqual:@"Artist name"] || [alias[@"type"] isEqual:@"Legal name"])) continue;
        NSString *value = text(alias[@"name"]);
        if (value) [aliases addObject:value];
    }

    NSMutableSet *apple = [NSMutableSet set], *credited = [NSMutableSet set], *wiki = [NSMutableSet set];
    BOOL linked = NO;
    for (id item in array(record[@"relations"])) {
        NSDictionary *rel = dictionary(item);
        if (![rel[@"target-type"] isEqual:@"url"] || [rel[@"ended"] isEqual:@YES]) continue;
        NSString *raw = text(dictionary(rel[@"url"])[@"resource"]);
        NSString *credit = text(rel[@"source-credit"]);
        if ([raw isEqual:resource]) {
            linked = YES;
            if (credit) [aliases addObject:credit];
        } else if (matches(raw, @"^https://(www\\.)?wikidata\\.org/wiki/Q[1-9][0-9]{0,15}$")) {
            [wiki addObject:raw.lastPathComponent];
        } else if (matches(raw, @"^https://(music|itunes)\\.apple\\.com/([a-z]{2}/)?artist/([^/?#]+/)?(id)?[1-9][0-9]{0,19}$")) {
            NSString *artist = raw.lastPathComponent;
            if ([artist hasPrefix:@"id"]) artist = [artist substringFromIndex:2];
            if ([nameKey(credit) isEqual:nameKey(name)]) [credited addObject:artist];
            if (!credit) [apple addObject:artist];
        }
    }
    if (!linked || !matchesArtist(name, @{@"aliases":aliases.array})) return nil;
    NSMutableDictionary *fields = [@{@"mbid":SGCatalogMBID(record[@"id"]), @"aliases":aliases.array} mutableCopy];
    // Some acts have separate services for each stage name. An explicit
    // matching credit is stronger than an otherwise ambiguous group.
    if (credited.count == 1) fields[@"appleID"] = credited.anyObject;
    else if (!credited.count && apple.count == 1) fields[@"appleID"] = apple.anyObject;
    if (wiki.count == 1) fields[@"qid"] = wiki.anyObject;
    NSMutableOrderedSet *releases = [NSMutableOrderedSet orderedSet];
    for (id item in array(record[@"release-groups"])) {
        NSDictionary *release = dictionary(item);
        NSString *title = text(release[@"title"]);
        if (title && !array(release[@"secondary-types"]).count) [releases addObject:title];
        if (releases.count == 25) break;
    }
    fields[@"releases"] = releases.array;
    return fields;
}

void SGMarkBrainz(NSString *spotifyID, NSString *name, SGMarkIdentityReply done) {
    if (spotifyID.length != 22 || !matches(spotifyID, @"^[a-zA-Z0-9]{22}$") || !text(name)) { done(@{}, YES); return; }
    NSString *resource = [@"https://open.spotify.com/artist/" stringByAppendingString:spotifyID];
    NSURLComponents *parts = [NSURLComponents componentsWithString:@"https://musicbrainz.org/ws/2/url"];
    parts.queryItems = @[[NSURLQueryItem queryItemWithName:@"resource" value:resource],
                         [NSURLQueryItem queryItemWithName:@"inc" value:@"artist-rels"],
                         [NSURLQueryItem queryItemWithName:@"fmt" value:@"json"]];
    SGMarkGET(parts.URL, nil, ^(NSData *data, NSInteger status) {
        NSDictionary *links = response(data);
        if (status != 200 || !array(links[@"relations"])) { done(@{}, status == 404); return; }
        NSDictionary *artist = SGCatalogLink(links, resource);
        NSString *mbid = SGCatalogMBID(artist[@"id"]);
        if (!mbid) { done(@{}, YES); return; }
        NSString *url = [NSString stringWithFormat:@"https://musicbrainz.org/ws/2/artist/%@?inc=url-rels+aliases+release-groups&fmt=json", mbid];
        SGMarkGET([NSURL URLWithString:url], nil, ^(NSData *details, NSInteger code) {
            NSDictionary *record = response(details);
            if (code != 200 || !array(record[@"relations"])) {
                // Keep a corroborated direct ID for this request while the
                // remaining links are unavailable. Retry enrichment later.
                BOOL safe = code != 404 && [nameKey(artist[@"name"]) isEqual:nameKey(name)];
                done(safe ? @{@"mbid":mbid} : @{}, code == 404);
                return;
            }
            if (![SGCatalogMBID(record[@"id"]) isEqual:mbid]) { done(@{}, YES); return; }
            done(artistFields(record, resource, name) ?: @{}, YES);
        });
    });
}

void SGMarkFanart(NSDictionary *identity, SGMarkReply done) {
    NSString *mbid = SGCatalogMBID(identity[@"mbid"]);
    if (!mbid) { done(@[], YES); return; }
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    NSString *project = SGFanartProjectKey(), *client = SGFanartKey();
    if (project.length) headers[@"api-key"] = project;
    if (client.length) headers[@"client-key"] = client;
    if (!headers.count) { done(@[], YES); return; }
    NSString *endpoint = [@"https://webservice.fanart.tv/v3.2/music/" stringByAppendingString:mbid];
    SGMarkGET([NSURL URLWithString:endpoint], headers, ^(NSData *data, NSInteger status) {
        NSDictionary *record = response(data);
        if (status != 200 || !SGCatalogMBID(record[@"mbid_id"]) || record[@"error"]) { done(@[], status == 404); return; }
        if (record[@"name"] && !matchesArtist(record[@"name"], identity)) { done(@[], YES); return; }
        NSString *source = [@"https://fanart.tv/artist/" stringByAppendingString:mbid];
        NSMutableArray *results = [NSMutableArray array];
        for (NSDictionary *mark in SGCatalogLogos(record, mbid)) {
            // The automatic lookup tries six renditions at most. Reserve
            // the last slot for a standard PNG if every HD image fails.
            if (results.count == 5 && [mark[@"kind"] isEqual:@"hdmusiclogo"]) continue;
            [results addObject:SGMarkAsset(mark[@"url"], source, [mark[@"score"] doubleValue])];
            if (results.count == 6) break;
        }
        done(results, YES);
    });
}

void SGMarkAudioDB(NSDictionary *identity, SGMarkReply done) {
    NSString *mbid = SGCatalogMBID(identity[@"mbid"]);
    if (!mbid) { done(@[], YES); return; }
    // TheAudioDB publishes 123 for free development use. Never send a
    // private key in a URL. The v2 endpoint takes it in a header.
    NSString *key = SGMarkAudioKey();
    NSString *base = key ? @"https://www.theaudiodb.com/api/v2/json/lookup/artist_mb/" :
                           @"https://www.theaudiodb.com/api/v1/json/123/artist-mb.php?i=";
    SGMarkGET([NSURL URLWithString:[base stringByAppendingString:mbid]], key ? @{@"X-API-KEY":key} : nil,
        ^(NSData *data, NSInteger status) {
            NSDictionary *record = response(data);
            id rows = record[key ? @"lookup" : @"artists"];
            if (status != 200 || record[@"Message"] || (!array(rows) && rows != NSNull.null)) { done(@[], NO); return; }
            if (array(rows).count != 1) { done(@[], YES); return; }
            NSDictionary *artist = dictionary([rows firstObject]);
            NSString *artistID = [artist[@"idArtist"] isKindOfClass:NSNumber.class] ?
                [artist[@"idArtist"] stringValue] : text(artist[@"idArtist"]);
            if (![SGCatalogMBID(artist[@"strMusicBrainzID"]) isEqual:mbid] ||
                !matchesArtist(artist[@"strArtist"], identity) || !matches(artistID, @"^[1-9][0-9]{0,17}$")) {
                done(@[], YES); return;
            }
            NSURL *url = SGCatalogPNG(artist[@"strArtistLogo"]);
            if (!url || ![@[@"r2.theaudiodb.com", @"www.theaudiodb.com", @"theaudiodb.com"] containsObject:url.host.lowercaseString] ||
                ![url.path.stringByDeletingLastPathComponent isEqual:@"/images/media/artist/logo"]) {
                done(@[], YES); return;
            }
            NSString *source = [@"https://www.theaudiodb.com/artist/" stringByAppendingString:artistID];
            done(@[SGMarkAsset(url, source, 70)], YES);
        });
}
