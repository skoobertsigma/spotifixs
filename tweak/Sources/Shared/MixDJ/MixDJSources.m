// MixDJSources.h says what is asked. The endpoints are the app's own, from Spotify 9.2.4's strings: inspiredby-mix
// with seed_to_playlist and response-format (its song radio, answered by mediaItems), context-resolve, extended-metadata
// (as Shared/Haptics/SGHapticTrack.m asks it) and audio-attributes' audio analysis. The Made For You hub's address
// is the one its own resolver makes (-[SPTMadeForYouHubURLResolver resolveContentURL]).
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/AdBlock/Protobuf.h"
#import "MixDJ.h"
#import "MixDJSources.h"

static NSString *const kSpclient = @"https://spclient.wg.spotify.com/";

@interface SPTMadeForYouHubURLResolver : NSObject
- (instancetype)initWithTimeZone:(NSTimeZone *)timeZone;
- (id)resolveContentURL;
@end

BOOL SGMixDJIsTrackURI(NSString *uri) {
    if (![uri isKindOfClass:NSString.class] || uri.length != 36 || ![uri hasPrefix:@"spotify:track:"]) return NO;
    for (NSUInteger i = 14; i < uri.length; i++) {
        unichar c = [uri characterAtIndex:i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) return NO;
    }
    return YES;
}

static BOOL isPlaylistURI(id uri) {
    return [uri isKindOfClass:NSString.class] && [uri hasPrefix:@"spotify:playlist:"] && [uri length] == 39;
}

// hm://x answered over https, as the app's own transport would.
static NSString *httpAddress(NSString *address) {
    if ([address hasPrefix:@"hm://"]) return [kSpclient stringByAppendingString:[address substringFromIndex:5]];
    return [address hasPrefix:@"https://"] ? address : nil;
}

// One request with Spotify's headers. `done` gets the body and status on a background queue.
static void ask(NSString *address, NSString *method, NSData *body, NSString *type, NSTimeInterval timeout,
                void (^done)(NSData *data, NSInteger status, NSError *error)) {
    NSURL *url = [NSURL URLWithString:address];
    if (!url) {
        done(nil, 0, nil);
        return;
    }
    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        request.timeoutInterval = timeout;
        [headers enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
            [request setValue:value forHTTPHeaderField:name];
        }];
        if (method) request.HTTPMethod = method;
        if (body) {
            request.HTTPBody = body;
            [request setValue:type forHTTPHeaderField:@"Content-Type"];
        }
        [request setValue:type forHTTPHeaderField:@"Accept"];
        // The mod's own request: the lyrics hook leaves it alone.
        [NSURLProtocol setProperty:@YES forKey:SGLyricsOwnRequestKey inRequest:request];
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
            done(data, status, error);
        }] resume];
    });
}

static void askJSON(NSString *address, NSTimeInterval timeout, void (^done)(id json, NSInteger status, NSError *error)) {
    ask(address, nil, nil, @"application/json", timeout, ^(NSData *data, NSInteger status, NSError *error) {
        id json = status == 200 && data.length && data.length < 8 * 1024 * 1024 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        done(json, status, error);
    });
}

static void onMain(void (^block)(void)) {
    dispatch_async(dispatch_get_main_queue(), block);
}

static NSString *failure(NSInteger status, NSError *error) {
    return error ? error.localizedDescription : [NSString stringWithFormat:@"status %ld", (long)status];
}

#pragma mark - a song's mix

// The first playlist named anywhere in the answer: mediaItems[0].uri as 9.2.4 reads it, found wherever it sits.
static NSString *firstPlaylist(id node, int depth) {
    if (depth > 8) return nil;
    if (isPlaylistURI(node)) return node;
    if ([node isKindOfClass:NSDictionary.class]) {
        id first = node[@"mediaItems"] ?: node[@"uri"];
        NSString *found = first ? firstPlaylist(first, depth + 1) : nil;
        if (found) return found;
        for (id value in [node allValues]) {
            found = firstPlaylist(value, depth + 1);
            if (found) return found;
        }
    } else if ([node isKindOfClass:NSArray.class]) {
        for (id value in node) {
            NSString *found = firstPlaylist(value, depth + 1);
            if (found) return found;
        }
    }
    return nil;
}

void SGMixDJSongMix(NSString *trackURI, void (^done)(NSString *playlistURI)) {
    static NSMutableDictionary<NSString *, NSString *> *kept;
    if (!kept) kept = [NSMutableDictionary dictionary];
    if (kept[trackURI]) {
        done(kept[trackURI]);
        return;
    }
    NSString *address = [NSString stringWithFormat:@"%@inspiredby-mix/v2/seed_to_playlist/%@?response-format=json", kSpclient, trackURI];
    askJSON(address, 15, ^(id json, NSInteger status, NSError *error) {
        NSString *playlist = firstPlaylist(json, 0);
        onMain(^{
            if (playlist) {
                if (kept.count > 200) [kept removeAllObjects];
                kept[trackURI] = playlist;
            } else SGMixDJNote([NSString stringWithFormat:@"no mix for %@: %@%@", trackURI, failure(status, error),
                                json ? @", no playlist in the answer" : @""]);
            done(playlist);
        });
    });
}

#pragma mark - a playlist's songs

void SGMixDJPlaylistTracks(NSString *playlistURI, NSUInteger limit, void (^done)(NSArray<NSString *> *tracks, NSString *name)) {
    NSMutableArray<NSString *> *tracks = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    __block NSString *name;
    __block NSUInteger pages = 0;
    __block void (^page)(NSString *address);
    void (^finish)(NSString *why) = ^(NSString *why) {
        onMain(^{
            if (!tracks.count) SGMixDJNote([NSString stringWithFormat:@"no songs in %@: %@", playlistURI, why ?: @"empty"]);
            done(tracks.count ? tracks : nil, name);
        });
    };
    page = ^(NSString *address) {
        askJSON(address, 15, ^(id json, NSInteger status, NSError *error) {
            if (![json isKindOfClass:NSDictionary.class]) {
                page = nil;
                finish(failure(status, error));
                return;
            }
            id metadata = json[@"metadata"];
            if (!name && [metadata isKindOfClass:NSDictionary.class] && [metadata[@"context_description"] isKindOfClass:NSString.class])
                name = metadata[@"context_description"];
            NSString *next;
            id list = json[@"pages"];
            // A page of a context's pages is itself an answer with tracks, read the same way.
            if (![list isKindOfClass:NSArray.class] && [json[@"tracks"] isKindOfClass:NSArray.class]) list = @[json];
            for (id each in [list isKindOfClass:NSArray.class] ? list : @[]) {
                if (![each isKindOfClass:NSDictionary.class]) continue;
                id more = each[@"next_page_url"] ?: each[@"page_url"];
                if (!next && [more isKindOfClass:NSString.class] && ![each[@"tracks"] isKindOfClass:NSArray.class]) next = more;
                if ([more isKindOfClass:NSString.class] && [each[@"tracks"] isKindOfClass:NSArray.class] && each[@"next_page_url"]) next = more;
                for (id entry in [each[@"tracks"] isKindOfClass:NSArray.class] ? each[@"tracks"] : @[]) {
                    NSString *uri = [entry isKindOfClass:NSDictionary.class] ? entry[@"uri"] : nil;
                    if (!SGMixDJIsTrackURI(uri) || [seen containsObject:uri]) continue;
                    [seen addObject:uri];
                    [tracks addObject:uri];
                }
            }
            NSString *nextAddress = next.length ? httpAddress(next) : nil;
            if (tracks.count < limit && nextAddress && ++pages < 4) {
                page(nextAddress);
                return;
            }
            page = nil;
            finish(nil);
        });
    };
    page([kSpclient stringByAppendingFormat:@"context-resolve/v1/%@", playlistURI]);
}

#pragma mark - the songs' details

// BatchedEntityRequest.entity_request, EntityRequest.entity_uri and .query, ExtensionQuery.extension_kind;
// BatchedExtensionResponse.extended_metadata, EntityExtensionDataArray.extension_data, EntityExtensionData.header,
// .entity_uri and .extension_data, its header's status_code, Any.value (SGHapticTrack.m has the sources).
enum { kRequestEntity = 2, kEntityURI = 1, kEntityQuery = 2, kQueryKind = 1, kReplyArrays = 2, kArrayData = 3,
       kDataHeader = 1, kDataURI = 2, kDataAny = 3, kDataStatus = 1, kAnyValue = 2 };
// spotify.metadata.Track: name, artist (Artist: gid, name), duration (ms, sint32), popularity (sint32).
enum { kTrackName = 2, kTrackArtist = 4, kTrackDuration = 7, kTrackPopularity = 8, kArtistGid = 1, kArtistName = 2 };
static const uint64_t kTrackV4 = 10;

static NSArray<SGPBField *> *allOf(NSArray<SGPBField *> *fields, uint32_t number, uint8_t wire) {
    NSMutableArray<SGPBField *> *found = [NSMutableArray array];
    for (SGPBField *field in fields) if (field.number == number && field.wire == wire) [found addObject:field];
    return found;
}

static NSArray<SGPBField *> *messageIn(NSArray<SGPBField *> *fields, uint32_t number) {
    SGPBField *field = allOf(fields, number, 2).firstObject;
    return field ? SGPBParse(field.payload) : nil;
}

static int32_t zigzag(uint64_t value) {
    return (int32_t)((value >> 1) ^ (~(value & 1) + 1));
}

static NSString *hexOf(NSData *data) {
    NSMutableString *hex = [NSMutableString stringWithCapacity:data.length * 2];
    const unsigned char *bytes = data.bytes;
    for (NSUInteger i = 0; i < data.length; i++) [hex appendFormat:@"%02x", bytes[i]];
    return hex;
}

static NSDictionary *trackFrom(NSArray<SGPBField *> *track) {
    NSString *title = SGPBText(allOf(track, kTrackName, 2).firstObject);
    if (!title.length) return nil;
    NSMutableArray<NSString *> *artists = [NSMutableArray array], *ids = [NSMutableArray array];
    for (SGPBField *field in allOf(track, kTrackArtist, 2)) {
        NSArray<SGPBField *> *artist = SGPBParse(field.payload);
        NSString *name = SGPBText(allOf(artist, kArtistName, 2).firstObject);
        NSData *gid = allOf(artist, kArtistGid, 2).firstObject.payload;
        if (name.length) [artists addObject:name];
        if (gid.length) [ids addObject:hexOf(gid)];
    }
    SGPBField *duration = allOf(track, kTrackDuration, 0).firstObject, *popularity = allOf(track, kTrackPopularity, 0).firstObject;
    return @{@"title": title, @"artists": artists, @"artistIDs": ids,
             @"duration": @(duration ? zigzag(duration.varint) / 1000.0 : 0),
             @"popularity": @(popularity ? zigzag(popularity.varint) : 0)};
}

static NSMutableDictionary<NSString *, NSDictionary *> *sg_info;

void SGMixDJTrackInfo(NSArray<NSString *> *trackURIs, void (^done)(NSDictionary<NSString *, NSDictionary *> *info)) {
    if (!sg_info) sg_info = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSDictionary *> *found = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *asked = [NSMutableArray array];
    NSMutableArray<SGPBField *> *entities = [NSMutableArray array];
    NSData *query = SGPBSerialize(@[SGPBVarint(kQueryKind, kTrackV4)]);
    for (NSString *uri in trackURIs) {
        if (sg_info[uri]) found[uri] = sg_info[uri];
        else if (SGMixDJIsTrackURI(uri) && ![asked containsObject:uri] && asked.count < 100) {
            [asked addObject:uri];
            [entities addObject:SGPBBytes(kRequestEntity, SGPBSerialize(@[SGPBString(kEntityURI, uri), SGPBBytes(kEntityQuery, query)]))];
        }
    }
    if (!asked.count) {
        done(found);
        return;
    }
    ask([kSpclient stringByAppendingString:@"extended-metadata/v0/extended-metadata"], @"POST", SGPBSerialize(entities),
        @"application/x-protobuf", 15, ^(NSData *data, NSInteger status, NSError *error) {
        NSMutableDictionary<NSString *, NSDictionary *> *answered = [NSMutableDictionary dictionary];
        for (SGPBField *arrayField in status == 200 ? allOf(SGPBParse(data), kReplyArrays, 2) : @[]) {
            for (SGPBField *dataField in allOf(SGPBParse(arrayField.payload), kArrayData, 2)) {
                NSArray<SGPBField *> *entry = SGPBParse(dataField.payload);
                NSString *uri = SGPBText(allOf(entry, kDataURI, 2).firstObject);
                if (![asked containsObject:uri]) continue;
                SGPBField *code = allOf(messageIn(entry, kDataHeader), kDataStatus, 0).firstObject;
                if (code && code.varint != 200) continue;
                SGPBField *value = allOf(messageIn(entry, kDataAny), kAnyValue, 2).firstObject;
                NSDictionary *track = value ? trackFrom(SGPBParse(value.payload)) : nil;
                if (track) answered[uri] = track;
            }
        }
        onMain(^{
            if (answered.count < asked.count)
                SGMixDJNote([NSString stringWithFormat:@"details for %lu of %lu songs (%@)", (unsigned long)answered.count,
                             (unsigned long)asked.count, failure(status, error)]);
            if (sg_info.count > 2000) [sg_info removeAllObjects];
            [sg_info addEntriesFromDictionary:answered];
            [found addEntriesFromDictionary:answered];
            done(found);
        });
    });
}

#pragma mark - tempo and key

// Only the track's own numbers of each analysis are kept (a few dozen bytes a song, not its beats and segments), here
// and in Caches/Spotifix/DJ/sounds.plist, so a song's tempo and key are asked once, not once a launch.
static NSMutableDictionary<NSString *, NSDictionary *> *sg_sounds;
static const NSUInteger kSoundsKept = 4000;

static NSURL *soundsFile(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"Spotifix/DJ/sounds.plist"];
}

static NSMutableDictionary<NSString *, NSDictionary *> *sounds(void) {
    if (!sg_sounds) {
        NSData *data = [NSData dataWithContentsOfURL:soundsFile()];
        id kept = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil] : nil;
        sg_sounds = [kept isKindOfClass:NSDictionary.class] ? [kept mutableCopy] : [NSMutableDictionary dictionary];
    }
    return sg_sounds;
}

// Written a few seconds after the last new one, off the main queue.
static void keepSounds(void) {
    static BOOL pending;
    if (pending) return;
    pending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pending = NO;
        NSDictionary *copy = [sg_sounds copy];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSData *data = [NSPropertyListSerialization dataWithPropertyList:copy format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
            NSURL *file = soundsFile();
            [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [data writeToURL:file atomically:YES];
        });
    });
}

NSDictionary *SGMixDJSoundKnown(NSString *trackURI) {
    return trackURI ? sounds()[trackURI] : nil;
}

void SGMixDJSoundOf(NSString *trackURI, NSTimeInterval wait, void (^done)(NSDictionary *sound)) {
    if (sounds()[trackURI] || !SGMixDJIsTrackURI(trackURI)) {
        done(sounds()[trackURI]);
        return;
    }
    __block BOOL answered = NO;
    void (^once)(NSDictionary *) = ^(NSDictionary *sound) {
        if (answered) return;
        answered = YES;
        done(sound);
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ once(nil); });
    NSString *address = [NSString stringWithFormat:@"%@audio-attributes/v1/audio-analysis/%@?format=json", kSpclient, [trackURI substringFromIndex:14]];
    // The answer is large (every beat and segment); only the song's own line is kept. One that comes after `wait` is
    // still kept, for the next pick.
    askJSON(address, 20, ^(id json, NSInteger status, NSError *error) {
        NSDictionary *track = [json isKindOfClass:NSDictionary.class] && [json[@"track"] isKindOfClass:NSDictionary.class] ? json[@"track"] : nil;
        NSMutableDictionary *sound = [NSMutableDictionary dictionary];
        for (NSString *field in @[@"tempo", @"key", @"mode", @"loudness", @"time_signature", @"key_confidence"]) {
            if ([track[field] isKindOfClass:NSNumber.class] && isfinite([track[field] doubleValue])) sound[field] = track[field];
        }
        BOOL usable = [sound[@"tempo"] doubleValue] > 30;
        onMain(^{
            if (usable) {
                NSMutableDictionary<NSString *, NSDictionary *> *kept = sounds();
                if (kept.count > kSoundsKept) [kept removeObjectsForKeys:[kept.allKeys subarrayWithRange:NSMakeRange(0, kept.count / 4)]];
                kept[trackURI] = sound;
                keepSounds();
            }
            once(usable ? sound : nil);
        });
    });
}

#pragma mark - the user's mixes

// An image's https address, from one or a spotify:image: or spotify:mosaic: URI; nil for anything that is not an image.
static NSString *imageAddress(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = value;
    if ([text hasPrefix:@"spotify:image:"]) return [@"https://i.scdn.co/image/" stringByAppendingString:[text substringFromIndex:14]];
    if ([text hasPrefix:@"spotify:mosaic:"]) {
        NSString *ids = [[text substringFromIndex:15] stringByReplacingOccurrencesOfString:@":" withString:@""];
        return ids.length ? [@"https://mosaic.scdn.co/640/" stringByAppendingString:ids] : nil;
    }
    if (![text hasPrefix:@"https://"]) return nil;
    // Spotify's image hosts: i.scdn.co, mosaic.scdn.co, seeded-session-images.scdn.co, pickasso.spotifycdn.com...
    NSString *host = [NSURL URLWithString:text].host.lowercaseString;
    return [host hasSuffix:@"scdn.co"] || [host hasSuffix:@"spotifycdn.com"] ? text : nil;
}

static id dig(id node, NSArray<NSString *> *path) {
    for (NSString *key in path) node = [node isKindOfClass:NSDictionary.class] ? node[key] : nil;
    return node;
}

// A name a listener would read, not a component's ("entity_card", "glue2:card") or an address.
static BOOL readable(id value) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || text.length > 80 || [text hasPrefix:@"spotify:"] || [text hasPrefix:@"http"] || [text hasPrefix:@"hm://"]) return NO;
    if ([text rangeOfString:@"^[a-z0-9]+([_:.\\-][a-z0-9]+)+$" options:NSRegularExpressionSearch].location != NSNotFound) return NO;
    return YES;
}

// The nearest value under `node` (breadth first, a few levels down) of one of `keys` that `accept` takes.
static id nearest(id node, NSArray<NSString *> *keys, BOOL (^accept)(id value)) {
    NSMutableArray *level = [NSMutableArray arrayWithObject:node ?: @{}];
    for (int depth = 0; depth < 5 && level.count; depth++) {
        NSMutableArray *next = [NSMutableArray array];
        for (id each in level) {
            if ([each isKindOfClass:NSDictionary.class]) {
                for (NSString *key in keys) if (accept(each[key])) return each[key];
                for (id value in [each allValues]) if ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) [next addObject:value];
            } else if ([each isKindOfClass:NSArray.class]) {
                [next addObjectsFromArray:each];
            }
        }
        level = next;
    }
    return nil;
}

// Any image address under `node`, the nearest first.
static NSString *imageIn(id node) {
    NSString *known = imageAddress(dig(node, @[@"images", @"main", @"uri"])) ?: imageAddress(dig(node, @[@"image", @"uri"])) ?: imageAddress(node[@"image"]);
    if (known) return known;
    NSMutableArray *level = [NSMutableArray arrayWithObject:node ?: @{}];
    for (int depth = 0; depth < 6 && level.count; depth++) {
        NSMutableArray *next = [NSMutableArray array];
        for (id each in level) {
            NSArray *values = [each isKindOfClass:NSDictionary.class] ? [each allValues] : [each isKindOfClass:NSArray.class] ? each : @[];
            for (id value in values) {
                NSString *address = imageAddress(value);
                if (address) return address;
                if ([value isKindOfClass:NSDictionary.class] || [value isKindOfClass:NSArray.class]) [next addObject:value];
            }
        }
        level = next;
    }
    return nil;
}

static BOOL sg_shownShape;

// Every playlist in the hub's components, in order, once each: its name (text.title, or the nearest readable title
// or name under it), its cover (images.main.uri, or the nearest image under it) and its subtitle. A playlist without
// a readable name is kept as "Mix" with `unnamed`, for its page's name to replace (SGMixDJMixDetails).
static void collect(id node, NSMutableArray<NSDictionary *> *into, NSMutableSet<NSString *> *seen, int depth) {
    if (depth > 14 || into.count >= 80) return;
    if ([node isKindOfClass:NSArray.class]) {
        for (id each in node) collect(each, into, seen, depth + 1);
        return;
    }
    if (![node isKindOfClass:NSDictionary.class]) return;
    id uri = dig(node, @[@"target", @"uri"]) ?: node[@"uri"];
    if (isPlaylistURI(uri) && ![seen containsObject:uri]) {
        [seen addObject:uri];
        if (!sg_shownShape) {
            // What one of the hub's playlists looks like, for the log: the shape changes between versions.
            sg_shownShape = YES;
            NSData *data = [NSJSONSerialization isValidJSONObject:node] ? [NSJSONSerialization dataWithJSONObject:node options:0 error:nil] : nil;
            NSString *shape = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"?";
            SGMixDJNote([@"a hub playlist: " stringByAppendingString:shape.length > 1500 ? [shape substringToIndex:1500] : shape]);
        }
        id title = dig(node, @[@"text", @"title"]);
        if (!readable(title)) title = nearest(node, @[@"title", @"name", @"displayName", @"display_name", @"text"], ^BOOL(id value) { return readable(value); });
        NSMutableDictionary *mix = [@{@"uri": uri, @"name": readable(title) ? title : @"Mix"} mutableCopy];
        if (!readable(title)) mix[@"unnamed"] = @YES;
        NSString *image = imageIn(node);
        if (image) mix[@"image"] = image;
        id detail = dig(node, @[@"text", @"subtitle"]) ?: dig(node, @[@"text", @"description"]);
        if (!readable(detail)) detail = nearest(node, @[@"subtitle", @"description"], ^BOOL(id value) { return readable(value); });
        if (readable(detail) && ![detail isEqual:mix[@"name"]]) mix[@"detail"] = detail;
        [into addObject:mix];
    }
    for (id value in [node allValues]) {
        if ([value isKindOfClass:NSArray.class] || [value isKindOfClass:NSDictionary.class]) collect(value, into, seen, depth + 1);
    }
}

// A playlist's name and cover from its page (context-resolve's metadata), and its cover from Spotify's public embed
// details when the page gives none.
void SGMixDJMixDetails(NSString *playlistURI, void (^done)(NSString *name, NSString *image)) {
    if (!isPlaylistURI(playlistURI)) {
        done(nil, nil);
        return;
    }
    askJSON([kSpclient stringByAppendingFormat:@"context-resolve/v1/%@", playlistURI], 15, ^(id json, NSInteger status, NSError *error) {
        id metadata = [json isKindOfClass:NSDictionary.class] ? json[@"metadata"] : nil;
        NSString *name = readable(metadata[@"context_description"]) ? metadata[@"context_description"] : nil;
        NSString *image;
        for (NSString *key in @[@"image_xlarge_url", @"image_large_url", @"image_url", @"image_small_url"]) {
            image = imageAddress([metadata isKindOfClass:NSDictionary.class] ? metadata[key] : nil);
            if (image) break;
        }
        if (!image && [metadata isKindOfClass:NSDictionary.class]) image = imageIn(metadata);
        if (image) {
            onMain(^{ done(name, image); });
            return;
        }
        NSString *embed = [NSString stringWithFormat:@"https://open.spotify.com/oembed?url=https://open.spotify.com/playlist/%@",
                           [playlistURI substringFromIndex:17]];
        [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:embed] completionHandler:^(NSData *data, NSURLResponse *response, NSError *failed) {
            id details = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSString *thumbnail = [details isKindOfClass:NSDictionary.class] ? imageAddress(details[@"thumbnail_url"]) : nil;
            NSString *title = [details isKindOfClass:NSDictionary.class] && readable(details[@"title"]) ? details[@"title"] : nil;
            onMain(^{ done(name ?: title, thumbnail); });
        }] resume];
    });
}

void SGMixDJHubMixes(void (^done)(NSArray<NSDictionary *> *mixes, NSString *error)) {
    Class resolverClass = NSClassFromString(@"SPTMadeForYouHubURLResolver");
    id address;
    if ([resolverClass instancesRespondToSelector:@selector(initWithTimeZone:)] &&
        [resolverClass instancesRespondToSelector:@selector(resolveContentURL)]) {
        SPTMadeForYouHubURLResolver *resolver = [[resolverClass alloc] initWithTimeZone:NSTimeZone.localTimeZone];
        address = [resolver resolveContentURL];
    }
    if ([address isKindOfClass:NSURL.class]) address = [address absoluteString];
    NSString *http = [address isKindOfClass:NSString.class] ? httpAddress(address) : nil;
    if (!http) {
        SGMixDJNote([NSString stringWithFormat:@"Made For You: no address (%@)", address ?: @"no resolver"]);
        done(nil, @"Spotify's Made For You page could not be found.");
        return;
    }
    askJSON(http, 20, ^(id json, NSInteger status, NSError *error) {
        NSMutableArray<NSDictionary *> *mixes = [NSMutableArray array];
        collect(json, mixes, [NSMutableSet set], 0);
        onMain(^{
            SGMixDJNote([NSString stringWithFormat:@"Made For You (%@): %@, %lu playlists", http, failure(status, error), (unsigned long)mixes.count]);
            done(mixes.count ? mixes : nil, mixes.count ? nil : @"Spotify did not send your mixes. Try again in a moment.");
        });
    });
}
