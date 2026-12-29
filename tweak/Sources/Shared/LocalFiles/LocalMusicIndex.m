#import "LocalMusicIndex.h"
#import "LocalFiles.h"
#import "Core/SGLocalize.h"

static NSString *text(id value) {
    return [value isKindOfClass:NSString.class] ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

// Keep punctuation, accents and edition suffixes in the identity. Only search folds accents.
static NSString *singleSpaced(NSString *name) {
    NSArray *words = [name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *parts = [NSMutableArray arrayWithCapacity:words.count];
    for (NSString *word in words) if (word.length) [parts addObject:word];
    return [parts componentsJoinedByString:@" "];
}

static NSString *normalized(NSString *name) {
    return name.lowercaseString.precomposedStringWithCanonicalMapping;
}

static NSString *credit(id value) {
    NSString *name = singleSpaced(text(value));
    NSString *key = normalized(name);
    return [key isEqual:@"unknown artist"] || [key isEqual:@"unknown"] || [key isEqual:@"<unknown>"] ? @"" : name;
}

// ID3 and Vorbis use text such as "03/12". MP4 trkn/disk atoms carry the big-endian
// ordinal after two reserved bytes. Missing or malformed values remain unnumbered.
static NSInteger ordinal(id value) {
    if ([value isKindOfClass:NSData.class]) {
        NSData *data = value;
        const uint8_t *bytes = data.bytes;
        if (data.length < 4 || bytes[0] || bytes[1]) return 0;
        return (bytes[2] << 8) | bytes[3];
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *part = text([value componentsSeparatedByString:@"/"].firstObject);
        if (!part.length || [part rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return 0;
        value = part;
    } else if (![value isKindOfClass:NSNumber.class]) return 0;
    NSInteger number = [value integerValue];
    return number > 0 && number <= UINT16_MAX ? number : 0;
}

@interface SGLocalMusicSong ()
@property (nonatomic, readwrite, strong) SGLocalMusicArtworkReference *artwork;
@property (nonatomic, readonly) BOOL compilation;
@end
@implementation SGLocalMusicSong
- (instancetype)initWithName:(NSString *)name metadataURI:(NSString *)uri tags:(NSDictionary *)tags edit:(NSDictionary *)edit artwork:(SGLocalMusicArtworkReference *)artwork {
    if (!(self = [super init])) return nil;
    _name = [name copy];
    _metadataURI = [uri copy];
    NSMutableDictionary *values = [(tags.count ? tags : SGLocalFileTags(uri) ?: @{}) mutableCopy];
    for (NSString *field in @[@"title", @"artist", @"album", @"albumArtist"]) {
        if (text(edit[field]).length) values[field] = edit[field];
    }
    _title = text(values[@"title"]);
    if (!_title.length) _title = name.lastPathComponent.stringByDeletingPathExtension;
    _albumArtist = credit(values[@"albumArtist"]);
    _artist = credit(values[@"artist"]);
    if (!_artist.length) _artist = _albumArtist;
    _album = singleSpaced(text(values[@"album"]));
    _compilation = ([values[@"compilation"] respondsToSelector:@selector(boolValue)] && [values[@"compilation"] boolValue])
        || [normalized(_albumArtist) isEqual:@"various artists"];
    _folder = [name stringByDeletingLastPathComponent];
    if ([_folder isEqual:@"."]) _folder = @"";
    _disc = ordinal(values[@"disc"]);
    _track = ordinal(values[@"track"]);
    _artwork = artwork;
    return self;
}
@end

@interface SGLocalMusicGroup ()
@property (nonatomic, readwrite, copy) NSArray<NSString *> *key;
@property (nonatomic, readwrite, copy) NSString *name, *artist;
@property (nonatomic, readwrite) BOOL compilation;
- (void)addSong:(SGLocalMusicSong *)song order:(NSUInteger)order;
- (void)finish:(BOOL)album;
@end
@implementation SGLocalMusicGroup {
    NSMutableArray<SGLocalMusicSong *> *_members;
}
- (void)addSong:(SGLocalMusicSong *)song order:(NSUInteger)order {
    if (!_members) _members = [NSMutableArray array];
    [_members addObject:song];
    _importOrder = order;
}
- (void)finish:(BOOL)album {
    _songs = [_members sortedArrayUsingComparator:^NSComparisonResult(SGLocalMusicSong *a, SGLocalMusicSong *b) {
        if (album) {
            NSInteger ad = a.disc ?: 1, bd = b.disc ?: 1;
            if (ad != bd) return ad < bd ? NSOrderedAscending : NSOrderedDescending;
            NSInteger at = a.track ?: NSIntegerMax, bt = b.track ?: NSIntegerMax;
            if (at != bt) return at < bt ? NSOrderedAscending : NSOrderedDescending;
        }
        NSComparisonResult order = [a.title localizedStandardCompare:b.title];
        return order == NSOrderedSame ? [a.name compare:b.name] : order;
    }];
    _members = nil;
    SGLocalMusicArtworkReference *embedded;
    for (SGLocalMusicSong *song in _songs) {
        if (!song.artwork) continue;
        if (!_artwork) _artwork = song.artwork;
        if (!album) break;
        if (!song.artwork.edited) { embedded = song.artwork; break; }
    }
    // Only fill gaps. A per-song edit must never change another song's cover.
    if (embedded) for (SGLocalMusicSong *song in _songs) if (!song.artwork) song.artwork = embedded;
}
@end

static SGLocalMusicGroup *group(NSMutableDictionary *groups, NSArray *key, NSString *name, NSString *artist) {
    SGLocalMusicGroup *group = groups[key];
    if (!group) {
        group = [SGLocalMusicGroup new];
        group.key = key;
        group.name = name;
        group.artist = artist;
        groups[key] = group;
    }
    return group;
}

static NSArray *finishGroups(NSDictionary *groups, BOOL album) {
    for (SGLocalMusicGroup *item in groups.allValues) [item finish:album];
    return [groups.allValues sortedArrayUsingComparator:^NSComparisonResult(SGLocalMusicGroup *a, SGLocalMusicGroup *b) {
        NSComparisonResult order = [a.name localizedStandardCompare:b.name];
        return order == NSOrderedSame ? [a.artist localizedStandardCompare:b.artist] : order;
    }];
}

NSString *SGLocalAlbumArtist(SGLocalMusicGroup *album) {
    return album.artist.length ? album.artist : SGL(@"settings.localmusic.various", @"Various Artists");
}

static BOOL matches(NSString *string, NSString *query) {
    return [string rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
}

@implementation SGLocalMusicIndex
- (instancetype)initWithSongs:(NSArray<SGLocalMusicSong *> *)songs {
    if (!(self = [super init])) return nil;
    _songs = [songs copy];
    NSMutableDictionary *albums = [NSMutableDictionary dictionary], *artists = [NSMutableDictionary dictionary];
    NSMutableDictionary *folders = [NSMutableDictionary dictionary];
    [songs enumerateObjectsUsingBlock:^(SGLocalMusicSong *song, NSUInteger order, BOOL *stop) {
        NSString *performer = normalized(song.artist), *credit = normalized(song.albumArtist);
        [group(artists, @[performer], song.artist, song.artist) addSong:song order:order];
        if (credit.length && ![credit isEqual:performer])
            [group(artists, @[credit], song.albumArtist, song.albumArtist) addSong:song order:order];
        [group(folders, @[song.folder.lowercaseString], song.folder, song.artist) addSong:song order:order];

        // Never infer a shared release from a cover, filename or title alone. An explicit
        // compilation flag lets differently credited tracks share the Various Artists bucket.
        NSString *title = normalized(song.album);
        if (!title.length || [title isEqual:@"unknown album"] || [title isEqual:@"<unknown>"] || [title isEqual:@"unknown"]) return;
        NSString *owner = credit.length ? credit : song.compilation ? @"various artists" : performer;
        if (!owner.length) return;
        NSString *by = credit.length ? song.albumArtist : song.compilation ? @"" : song.artist;
        SGLocalMusicGroup *album = group(albums, @[title, owner], song.album, by);
        if (!album.artist.length && by.length) album.artist = by;
        if (song.compilation) album.compilation = YES;
        [album addSong:song order:order];
    }];
    _albums = finishGroups(albums, YES);
    _artists = finishGroups(artists, NO);
    _folders = finishGroups(folders, NO);
    return self;
}
- (SGLocalMusicGroup *)artistNamed:(NSString *)name {
    if (!name.length) return nil;
    NSString *key = normalized(singleSpaced(name));
    for (SGLocalMusicGroup *artist in self.artists)
        if ([artist.key.firstObject isEqual:key]) return artist;
    return nil;
}
- (SGLocalMusicGroup *)albumForSong:(SGLocalMusicSong *)song {
    if (!song.album.length) return nil;
    for (SGLocalMusicGroup *album in self.albums) if ([album.songs containsObject:song]) return album;
    return nil;
}
- (NSArray<SGLocalMusicGroup *> *)albumsForArtist:(SGLocalMusicGroup *)artist {
    if (!artist.name.length) return @[];
    NSSet *songs = [NSSet setWithArray:artist.songs];
    NSPredicate *match = [NSPredicate predicateWithBlock:^BOOL(SGLocalMusicGroup *album, NSDictionary *bindings) {
        for (SGLocalMusicSong *song in album.songs) if ([songs containsObject:song]) return YES;
        return NO;
    }];
    return [self.albums filteredArrayUsingPredicate:match];
}
- (NSArray<SGLocalMusicGroup *> *)albumsMatching:(NSString *)query sort:(SGLocalMusicSort)sort {
    NSArray *result = self.albums;
    NSString *term = singleSpaced(text(query));
    if (term.length) {
        result = [result filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGLocalMusicGroup *album, NSDictionary *bindings) {
            if (matches(album.name, term) || matches(SGLocalAlbumArtist(album), term)) return YES;
            for (SGLocalMusicSong *song in album.songs)
                if (matches(song.title, term) || matches(song.artist, term)) return YES;
            return NO;
        }]];
    }
    if (sort == SGLocalMusicSortTitle) return result;
    return [result sortedArrayUsingComparator:^NSComparisonResult(SGLocalMusicGroup *a, SGLocalMusicGroup *b) {
        if (sort == SGLocalMusicSortRecent && a.importOrder != b.importOrder)
            return a.importOrder > b.importOrder ? NSOrderedAscending : NSOrderedDescending;
        NSComparisonResult order = [SGLocalAlbumArtist(a) localizedStandardCompare:SGLocalAlbumArtist(b)];
        return order == NSOrderedSame ? [a.name localizedStandardCompare:b.name] : order;
    }];
}
@end
