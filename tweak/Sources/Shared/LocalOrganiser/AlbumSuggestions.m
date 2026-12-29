#import "AlbumSuggestions.h"
#import "Shared/LocalFiles/LocalFiles.h"

static NSString *key(NSString *text) {
    return text.lowercaseString.precomposedStringWithCanonicalMapping;
}

static NSString *clean(NSString *text, BOOL album) {
    NSString *name = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *value = key(name);
    return !name.length || [value isEqual:@"unknown"] || [value isEqual:@"<unknown>"] ||
        [value isEqual:(album ? @"unknown album" : @"unknown artist")] ? @"" : name;
}

// Only strip a trailing edition or disc label, never ordinary text in brackets,
// part numbers, years in titles, or a live/remix credit.
static NSString *baseTitle(NSString *title, BOOL discsOnly) {
    static NSRegularExpression *label;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *pattern = @"(?:\\s*[-–—:(\\[]\\s*|\\s+)(?:(disc|disk|cd)\\s*\\d{1,2}(?:\\s*(?:of|/)\\s*\\d{1,2})?|(?:super\\s+)?(?:deluxe|expanded|special|standard|bonus|collector['’]?s)(?:\\s+(?:edition|version))?|(?:\\d{4}\\s+)?remaster(?:ed)?(?:\\s+(?:edition|\\d{4}))?|(?:\\d{1,3}(?:st|nd|rd|th)\\s+)?anniversary\\s+edition)\\s*[)\\]]?$";
        label = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    });
    for (NSUInteger pass = 0; pass < 3; pass++) {
        NSTextCheckingResult *match = [label firstMatchInString:title options:0 range:NSMakeRange(0, title.length)];
        if (!match || !match.range.location || (discsOnly && [match rangeAtIndex:1].location == NSNotFound)) break;
        title = [title substringToIndex:match.range.location];
    }
    return title;
}

// A flat import folder is not evidence that two songs are related. Infer only
// from explicit "Artist - [Album -] Title" filenames and unambiguous peer tags.
static NSArray<NSString *> *fileParts(SGLocalMusicSong *song) {
    NSString *name = song.name.lastPathComponent.stringByDeletingPathExtension;
    NSMutableArray<NSString *> *parts = [[name componentsSeparatedByString:@" - "] mutableCopy];
    NSCharacterSet *nonDigits = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
    if (parts.count > 1 && [parts.firstObject rangeOfCharacterFromSet:nonDigits].location == NSNotFound)
        [parts removeObjectAtIndex:0];
    if (parts.count == 3 && [parts[1] rangeOfCharacterFromSet:nonDigits].location == NSNotFound)
        [parts removeObjectAtIndex:1];
    return parts;
}

static void remember(NSMutableDictionary *hints, NSString *name, NSString *value) {
    NSString *previous = hints[key(name)];
    hints[key(name)] = !previous || [key(previous) isEqual:key(value)] ? value : @"";
}

@interface SGAlbumSuggestion ()
@property (nonatomic, strong) SGLocalMusicIndex *index;
@property (nonatomic, readwrite, copy) NSArray<SGLocalMusicSong *> *songs;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *editions;
@property (nonatomic, readwrite, copy) NSString *album, *artist;
@property (nonatomic, readwrite) BOOL needsAlbum, needsArtist;
@end

@implementation SGAlbumSuggestion
- (BOOL)wouldChange:(SGLocalMusicSong *)song album:(NSString *)album artist:(NSString *)artist {
    NSString *title = clean(album, YES);
    return (_needsAlbum && title.length && ![key(title) isEqual:key(song.album)]) ||
        (_needsArtist && clean(artist, NO).length);
}
- (BOOL)saveInIndex:(SGLocalMusicIndex *)current selected:(NSIndexSet *)selection
              album:(NSString *)album artist:(NSString *)artist {
    if (!current || current != _index || !selection.count || selection.lastIndex >= _songs.count ||
        !SGLocalProtectedDataGeneration()) return NO;
    album = clean(album, YES);
    artist = clean(artist, NO);
    BOOL saved = NO;
    for (SGLocalMusicSong *song in [_songs objectsAtIndexes:selection]) {
        if (![self wouldChange:song album:album artist:artist]) continue;
        // Start with the user's overrides, not the index's fallback names.
        NSMutableDictionary *edit = [SGLocalFileEditFor(song.metadataURI) mutableCopy] ?: [NSMutableDictionary dictionary];
        if (_needsAlbum && album.length) edit[@"album"] = album;
        if (_needsArtist && artist.length) edit[@"artist"] = artist;
        if (!SGLocalFileSaveEdit(song.metadataURI, edit, nil, YES)) return NO;
        saved = YES;
    }
    return saved;
}
@end

@implementation SGAlbumSuggestions
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index {
    if (!(self = [super init])) return nil;
    NSCountedSet *identities = [NSCountedSet set];
    NSMutableDictionary *byArtist = [NSMutableDictionary dictionary], *byAlbum = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSArray *, NSMutableArray<SGLocalMusicGroup *> *> *families = [NSMutableDictionary dictionary];
    NSMutableArray<NSArray<SGLocalMusicGroup *> *> *ordered = [NSMutableArray array];
    for (SGLocalMusicSong *song in index.songs) {
        if (song.metadataURI) [identities addObject:song.metadataURI];
        if (song.playbackURI.length && ![song.playbackURI isEqual:song.metadataURI]) [identities addObject:song.playbackURI];
    }
    for (SGLocalMusicGroup *group in index.albums) {
        if (!group.compilation) {
            remember(byArtist, group.artist, group.name);
            remember(byAlbum, group.name, group.artist);
        } else {
            byAlbum[key(group.name)] = @"";
        }
        NSArray *family = @[group.key.lastObject, key(baseTitle(group.name, NO))];
        if (!families[family]) {
            families[family] = [NSMutableArray array];
            [ordered addObject:families[family]];
        }
        [families[family] addObject:group];
    }
    // One override applies to every file with that metadata URI. Never let a
    // selection silently change an unchecked copy, even in a different album.
    BOOL (^editable)(SGLocalMusicSong *) = ^BOOL(SGLocalMusicSong *song) {
        return SGLocalFileTags(song.metadataURI) && ![song.metadataURI containsString:@"#"] &&
            [identities countForObject:song.metadataURI] == 1;
    };
    NSMutableArray *items = [NSMutableArray array];
    for (NSArray<SGLocalMusicGroup *> *variants in ordered) {
        if (variants.count < 2) continue;
        NSMutableArray *songs = [NSMutableArray array], *names = [NSMutableArray array];
        SGLocalMusicGroup *target = variants.firstObject;
        for (SGLocalMusicGroup *variant in variants) {
            if (variant.songs.count > target.songs.count ||
                (variant.songs.count == target.songs.count && variant.name.length < target.name.length)) target = variant;
            [names addObject:variant.name];
            for (SGLocalMusicSong *song in variant.songs) {
                if (editable(song)) [songs addObject:song];
                else _skipped = YES;
            }
        }
        if (!songs.count) continue;
        SGAlbumSuggestion *merge = [SGAlbumSuggestion new];
        merge.index = index;
        merge.songs = songs;
        merge.editions = names;
        merge.album = baseTitle(target.name, YES);
        merge.artist = target.artist;
        merge.needsAlbum = YES;
        [items addObject:merge];
    }
    for (SGLocalMusicSong *song in index.songs) {
        NSString *album = clean(song.album, YES);
        if (album.length && song.artist.length) continue;
        if (!editable(song)) { _skipped = YES; continue; }
        SGAlbumSuggestion *missing = [SGAlbumSuggestion new];
        missing.index = index;
        missing.songs = @[song];
        missing.needsAlbum = !album.length;
        missing.needsArtist = !song.artist.length;
        NSArray<NSString *> *parts = fileParts(song);
        NSString *artist = song.artist;
        if (!artist.length && parts.count >= 2) artist = clean(parts[0], NO);
        if (!album.length && parts.count == 3 && [key(artist) isEqual:key(clean(parts[0], NO))])
            album = clean(parts[1], YES);
        missing.artist = artist.length ? artist : byAlbum[key(album)] ?: @"";
        missing.album = album.length ? album : byArtist[key(song.albumArtist.length ? song.albumArtist : missing.artist)] ?: @"";
        [items addObject:missing];
    }
    _items = [items copy];
    return self;
}
@end
