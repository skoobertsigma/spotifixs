#import <Foundation/Foundation.h>
#include <math.h>

// Shared with the single-image client. Only current, unambiguous Spotify
// artist relationships are evidence. Name searches never establish an ID.
static inline NSString *SGCatalogMBID(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 36) return nil;
    return [[NSUUID alloc] initWithUUIDString:value].UUIDString.lowercaseString;
}

static inline NSDictionary *SGCatalogLink(NSDictionary *response, NSString *resource) {
    if (![response[@"resource"] isEqual:resource] || ![response[@"relations"] isKindOfClass:NSArray.class]) return nil;
    NSDictionary *match = nil;
    for (NSDictionary *rel in response[@"relations"]) {
        if (![rel isKindOfClass:NSDictionary.class] || ![rel[@"target-type"] isEqual:@"artist"] ||
            [rel[@"ended"] isEqual:@YES]) continue;
        NSDictionary *artist = rel[@"artist"];
        if (![artist isKindOfClass:NSDictionary.class]) return nil;
        NSString *mbid = SGCatalogMBID(artist[@"id"]);
        if (!mbid || (match && ![mbid isEqual:SGCatalogMBID(match[@"id"])])) return nil;
        match = artist;
    }
    return match;
}

static inline NSURL *SGCatalogPNG(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] > 1024 ||
        [value rangeOfString:@"(?i)%(2e|2f|5c|25|00)" options:NSRegularExpressionSearch].length) return nil;
    NSURL *url = [NSURL URLWithString:value];
    if (![url.scheme.lowercaseString isEqual:@"https"] || !url.host.length || url.user || url.password ||
        url.port || url.query || url.fragment || [url.pathComponents containsObject:@".."] ||
        ![url.pathExtension.lowercaseString isEqual:@"png"]) return nil;
    NSString *file = url.lastPathComponent.lowercaseString;
    if ([file rangeOfString:@"^(default|placeholder|generic|no[-_]?(image|logo)|missing|blank|unknown|transparent|sample)([-_.]|$)"
                    options:NSRegularExpressionSearch].length) return nil;
    return url;
}

static inline NSInteger SGCatalogCount(id value) {
    return [value respondsToSelector:@selector(integerValue)] ? MAX(0, [value integerValue]) : 0;
}

// Each entry contains a validated PNG URL and its relative score. HD stays
// ahead of standard even with the decoder's additional readability bonus.
static inline NSArray<NSDictionary *> *SGCatalogLogos(NSDictionary *artist, NSString *mbid) {
    if (!mbid || ![SGCatalogMBID(artist[@"mbid_id"]) isEqual:mbid]) return @[];
    NSMutableArray *logos = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *kind in @[@"hdmusiclogo", @"musiclogo"]) {
        if (![artist[kind] isKindOfClass:NSArray.class]) continue;
        NSString *folder = [NSString stringWithFormat:@"/fanart/music/%@/%@", mbid, kind];
        for (NSDictionary *row in artist[kind]) {
            if (![row isKindOfClass:NSDictionary.class]) continue;
            NSURL *url = SGCatalogPNG(row[@"url"]);
            if (![url.host.lowercaseString isEqual:@"assets.fanart.tv"] || [seen containsObject:url]) continue;
            // Older images predate the artist-specific directory structure.
            NSString *parent = url.path.stringByDeletingLastPathComponent.lowercaseString;
            if (![parent isEqual:folder] && ![parent isEqual:@"/fanart"] && ![parent isEqual:@"/fanart/music"]) continue;
            NSInteger w = SGCatalogCount(row[@"width"]), h = SGCatalogCount(row[@"height"]);
            if ((w && w < 96) || (h && h < 18)) continue;
            CGFloat ratio = h ? (CGFloat)w / h : 0;
            CGFloat score = [kind isEqual:@"hdmusiclogo"] ? 62 : 22;
            score += MIN(12, 2 * log2(1.0 + SGCatalogCount(row[@"likes"])));
            score += MIN(5, w / 160.0);
            if (ratio >= 1.5 && ratio <= 6) score += 5;
            [logos addObject:@{@"url":url, @"score":@(score), @"kind":kind}];
            [seen addObject:url];
        }
    }
    return [logos sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult order = [b[@"score"] compare:a[@"score"]];
        return order ?: [[a[@"url"] absoluteString] compare:[b[@"url"] absoluteString]];
    }];
}
