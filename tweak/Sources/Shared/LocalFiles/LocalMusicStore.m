#import <AVFoundation/AVFoundation.h>
#import "LocalMusicStore.h"
#import "LocalAudioImport.h"
#import "LocalFiles.h"
#import "LocalMusicPlayback.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

NSNotificationName const SGLocalMusicFilesDidChangeNotification = @"spotifyglass.localFiles.importsDidChange";
NSNotificationName const SGLocalMusicIndexDidChangeNotification = @"spotifyglass.localFiles.indexDidChange";

// This is only the documented metadata identity used by the existing edit store. It is NOT an
// assigned Spotify URI or a playback capability; no URI constructed here is ever sent to the player.
static NSString *metadataIdentity(NSDictionary *tags) {
    NSMutableArray *parts = [NSMutableArray array];
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"];
    for (NSString *key in @[@"artist", @"album", @"title"]) {
        NSString *part = [tags[key] ?: @"" stringByAddingPercentEncodingWithAllowedCharacters:allowed];
        [parts addObject:[part stringByReplacingOccurrencesOfString:@"%20" withString:@"+"]];
    }
    [parts addObject:[tags[@"seconds"] ?: @0 stringValue]];
    return [@"spotify:local:" stringByAppendingString:[parts componentsJoinedByString:@":"]];
}

static NSString *fieldForKey(NSString *key) {
    static NSDictionary *fields;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fields = @{@"TITLE": @"title", @"ARTIST": @"artist", @"ALBUM": @"album",
                   @"ALBUMARTIST": @"albumArtist", @"ALBUM ARTIST": @"albumArtist",
                   @"TRACKNUMBER": @"track", @"TRACK": @"track", @"DISCNUMBER": @"disc",
                   @"DISC": @"disc", @"COMPILATION": @"compilation"};
    });
    return key ? fields[key] : nil;
}

// Some FLAC assets expose only a subset of their Vorbis comments through AVFoundation.
// Read at most one bounded comment block, ignoring large unrelated fields such as lyrics.
static void readComments(NSData *data, NSMutableDictionary *tags) {
    const uint8_t *bytes = data.bytes;
    if (data.length < 8) return;
    uint32_t vendor;
    memcpy(&vendor, bytes, 4);
    NSUInteger offset = 4 + (NSUInteger)CFSwapInt32LittleToHost(vendor);
    if (offset > data.length - 4) return;
    uint32_t count;
    memcpy(&count, bytes + offset, 4);
    offset += 4;
    count = CFSwapInt32LittleToHost(count);
    if (count > 4096) return;
    for (uint32_t i = 0; i < count && offset <= data.length - 4; ++i) {
        uint32_t length;
        memcpy(&length, bytes + offset, 4);
        length = CFSwapInt32LittleToHost(length);
        offset += 4;
        if (length > data.length - offset) break;
        const uint8_t *entry = bytes + offset;
        offset += length;
        if (length > 16384) continue;
        const uint8_t *separator = memchr(entry, '=', length);
        if (!separator) continue;
        NSString *key = [[NSString alloc] initWithBytes:entry length:separator - entry encoding:NSASCIIStringEncoding];
        NSString *field = fieldForKey(key.uppercaseString);
        if (!field || tags[field]) continue;
        NSString *value = [[NSString alloc] initWithBytes:separator + 1 length:length - (separator - entry) - 1 encoding:NSUTF8StringEncoding];
        if ([value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) tags[field] = value;
    }
}

static BOOL readWord(int fd, off_t at, uint32_t *value) {
    if (pread(fd, value, 4, at) != 4) return NO;
    *value = CFSwapInt32BigToHost(*value);
    return YES;
}

// Walk block headers with pread so padding and pictures are skipped by offset. Retain only
// a range into the verified file, preferring a front cover (type 3) over other pictures.
static NSRange readFLAC(NSURL *url, NSMutableDictionary *tags) {
    NSRange picture = {0, 0};
    int fd = open(url.fileSystemRepresentation, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return picture;
    struct stat info;
    uint32_t magic;
    if (!fstat(fd, &info) && S_ISREG(info.st_mode) && readWord(fd, 0, &magic) && magic == 0x664c6143) {
        off_t at = 4;
        BOOL front = NO, comments = NO;
        for (unsigned block = 0; block < 128 && at <= info.st_size - 4; ++block) {
            uint32_t header;
            if (!readWord(fd, at, &header)) break;
            at += 4;
            NSUInteger kind = (header >> 24) & 127, size = header & 0xffffff;
            if (size > (NSUInteger)(info.st_size - at)) break;
            off_t end = at + size;
            if (kind == 4 && !comments && size <= (1 << 20)) {
                comments = YES;
                NSMutableData *data = [NSMutableData dataWithLength:size];
                if (pread(fd, data.mutableBytes, size, at) == (ssize_t)size) readComments(data, tags);
            } else if (kind == 6 && !front && size >= 32) {
                uint32_t type, mime, description, length;
                if (readWord(fd, at, &type) && (type == 3 || !picture.length) &&
                    readWord(fd, at + 4, &mime) && mime <= size - 32 &&
                    readWord(fd, at + 8 + mime, &description) && description <= size - 32 - mime &&
                    readWord(fd, at + 28 + mime + description, &length) && length && length == size - 32 - mime - description) {
                    picture = NSMakeRange((NSUInteger)end - length, length);
                    front = type == 3;
                }
            }
            if ((header & 0x80000000) || (front && comments)) break;
            at = end;
        }
    }
    close(fd);
    return picture;
}

static void readTag(AVMetadataItem *item, NSMutableDictionary *tags) {
    NSString *identifier = item.identifier;
    NSString *key = [item.key isKindOfClass:NSString.class] ? [(NSString *)item.key uppercaseString] : nil;
    NSString *common = item.commonKey;
    NSString *field = fieldForKey(key);
    // Prefer specific identifiers before commonKey. TPE2 and aART can also be mapped
    // to the common artist field, which must remain the performer of this track.
    if ([identifier isEqual:AVMetadataIdentifierID3MetadataBand] ||
        [identifier isEqual:AVMetadataIdentifieriTunesMetadataAlbumArtist] || [field isEqual:@"albumArtist"]) field = @"albumArtist";
    else if ([identifier isEqual:AVMetadataIdentifieriTunesMetadataDiscCompilation] ||
             [key isEqual:@"TCMP"] || [identifier.lastPathComponent isEqual:@"TCMP"] || [key isEqual:@"COMPILATION"]) {
        NSNumber *flag = item.numberValue;
        if (flag || item.stringValue.length) tags[@"compilation"] = flag ?: @(item.stringValue.boolValue);
        else if (item.dataValue.length == 1) tags[@"compilation"] = @(*(const uint8_t *)item.dataValue.bytes != 0);
        return;
    } else if ([identifier isEqual:AVMetadataIdentifieriTunesMetadataTrackNumber] ||
               [identifier isEqual:AVMetadataIdentifieriTunesMetadataDiscNumber]) {
        field = [identifier isEqual:AVMetadataIdentifieriTunesMetadataTrackNumber] ? @"track" : @"disc";
        NSData *data = item.dataValue;
        if (data.length >= 4 && data.length <= 8) {
            const uint8_t *bytes = data.bytes;
            if (!bytes[0] && !bytes[1]) { tags[field] = data; return; }
        }
    } else if ([identifier isEqual:AVMetadataIdentifierID3MetadataPartOfASet]) field = @"disc";
    else if ([identifier isEqual:AVMetadataIdentifierID3MetadataTrackNumber]) field = @"track";
    else if ([common isEqual:AVMetadataCommonKeyTitle] || [identifier isEqual:AVMetadataIdentifierID3MetadataTitleDescription] ||
             [identifier isEqual:AVMetadataIdentifieriTunesMetadataSongName]) field = @"title";
    else if ([common isEqual:AVMetadataCommonKeyArtist] || [identifier isEqual:AVMetadataIdentifierID3MetadataLeadPerformer] ||
             [identifier isEqual:AVMetadataIdentifieriTunesMetadataArtist]) field = @"artist";
    else if ([common isEqual:AVMetadataCommonKeyAlbumName] || [identifier isEqual:AVMetadataIdentifierID3MetadataAlbumTitle] ||
             [identifier isEqual:AVMetadataIdentifieriTunesMetadataAlbum]) field = @"album";
    if (!field) return;
    NSString *value = item.stringValue;
    if ([value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) tags[field] = value;
}

static NSDictionary *readFile(NSURL *url) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    NSMutableDictionary *tags = [NSMutableDictionary dictionary];
    NSString *artFormat;
    NSNumber *artItem;
    for (NSString *format in asset.availableMetadataFormats) {
        NSArray<AVMetadataItem *> *items = [asset metadataForFormat:format];
        for (NSUInteger index = 0; index < items.count; ++index) {
            AVMetadataItem *item = items[index];
            if ([item.commonKey isEqual:AVMetadataCommonKeyArtwork] ||
                [item.identifier isEqual:AVMetadataIdentifierID3MetadataAttachedPicture] ||
                [item.identifier isEqual:AVMetadataIdentifieriTunesMetadataCoverArt]) {
                if (!artFormat) { artFormat = format; artItem = @(index); }
            } else readTag(item, tags);
        }
    }
    double seconds = CMTimeGetSeconds(asset.duration);
    if (isfinite(seconds) && seconds >= 0) tags[@"seconds"] = @((long long)seconds);
    NSMutableDictionary *result = [@{@"tags": tags} mutableCopy];
    if ([url.pathExtension.lowercaseString isEqual:@"flac"]) {
        NSRange picture = readFLAC(url, tags);
        if (picture.length) result[@"picture"] = [NSValue valueWithRange:picture];
    }
    if (artFormat) { result[@"artFormat"] = artFormat; result[@"artItem"] = artItem; }
    return result;
}

@implementation SGLocalMusicStore {
    dispatch_queue_t _queue;
    SGLocalMusicFileCache *_cache;
    NSArray *_observers;
    NSUInteger _generation;
}
+ (instancetype)sharedStore {
    static SGLocalMusicStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [SGLocalMusicStore new]; });
    return store;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _queue = dispatch_queue_create("spotifyglass.localFiles.index", DISPATCH_QUEUE_SERIAL);
    _cache = [SGLocalMusicFileCache new];
    __weak typeof(self) weakSelf = self;
    NSMutableArray *observers = [NSMutableArray array];
    for (NSString *name in @[SGLocalMusicFilesDidChangeNotification, SGLocalFileEditsDidChangeNotification, SGLocalMusicPlaybackDidChangeNotification]) {
        [observers addObject:[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (NSThread.isMainThread) [weakSelf reload];
            else dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf reload]; });
        }]];
    }
    _observers = observers;
    return self;
}
- (void)dealloc {
    for (id observer in _observers) [NSNotificationCenter.defaultCenter removeObserver:observer];
}
- (void)reload {
    NSUInteger generation = ++_generation;
    dispatch_async(_queue, ^{
        NSURL *folder = SGLocalAudioFolder();
        NSArray *names = SGLocalAudioImportedNames(folder, NSUserDefaults.standardUserDefaults);
        NSDictionary *mappings = names.count ? SGLocalMusicPlaybackMappings() : nil;
        NSMutableArray *songs = [NSMutableArray arrayWithCapacity:names.count];
        for (NSString *name in names) {
            @autoreleasepool {
                NSURL *url = [folder URLByAppendingPathComponent:name];
                NSDictionary *entry = [self->_cache entryForName:name identity:^{ return SGLocalMusicFileIdentity(url); }
                    read:^{ return readFile(url); }];
                if (!entry) continue;
                NSDictionary *file = entry[@"metadata"];
                NSMutableDictionary *tags = [file[@"tags"] mutableCopy];
                NSString *assignedURI = SGLocalMusicVerifiedURI(mappings, name, entry[@"identity"]);
                // A listener can edit an import from All Songs before Spotify first sees it.
                // Keep that edit addressable if Spotify later supplies a different title or duration.
                NSString *uri = assignedURI;
                NSDictionary *edit = SGLocalFileEditFor(uri);
                if (!edit) {
                    NSMutableDictionary *original = [tags mutableCopy];
                    if (![original[@"title"] length]) original[@"title"] = name.lastPathComponent.stringByDeletingPathExtension;
                    NSString *localURI = metadataIdentity(original);
                    edit = SGLocalFileEditFor(localURI);
                    if (edit || !uri) uri = localURI;
                }
                // Spotify can supply names for formats AVFoundation only partially reads.
                // Only an assignment verified against the current file can fill these gaps.
                NSDictionary *assigned = SGLocalFileTags(assignedURI);
                for (NSString *field in @[@"title", @"artist", @"album"])
                    if (![tags[field] length] && [assigned[field] length]) tags[field] = assigned[field];
                if (![tags[@"title"] length]) tags[@"title"] = name.lastPathComponent.stringByDeletingPathExtension;
                SGLocalMusicArtworkReference *artwork;
                NSString *coverPath = SGLocalFileCoverPath(edit);
                if (coverPath) {
                    NSURL *coverURL = [NSURL fileURLWithPath:coverPath];
                    NSArray *identity = SGLocalMusicFileIdentity(coverURL);
                    if (identity) artwork = [[SGLocalMusicArtworkReference alloc] initWithURL:coverURL identity:identity format:nil item:0 edited:YES];
                }
                if (!artwork && file[@"picture"]) {
                    artwork = [[SGLocalMusicArtworkReference alloc] initWithURL:url identity:entry[@"identity"]
                        pictureRange:[file[@"picture"] rangeValue]];
                } else if (!artwork && file[@"artFormat"]) {
                    artwork = [[SGLocalMusicArtworkReference alloc] initWithURL:url identity:entry[@"identity"]
                        format:file[@"artFormat"] item:[file[@"artItem"] unsignedIntegerValue] edited:NO];
                }
                SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:name metadataURI:uri tags:tags edit:edit artwork:artwork];
                song.playbackURI = assignedURI;
                song.fileIdentity = entry[@"identity"];
                [songs addObject:song];
            }
        }
        [self->_cache retainNames:names];
        NSMutableArray *current = [NSMutableArray arrayWithCapacity:songs.count];
        for (SGLocalMusicSong *song in songs) {
            @autoreleasepool {
                if ([song.fileIdentity isEqual:SGLocalMusicFileIdentity([folder URLByAppendingPathComponent:song.name])])
                    [current addObject:song];
                else [self->_cache invalidateName:song.name];
            }
        }
        SGLocalMusicIndex *index = [[SGLocalMusicIndex alloc] initWithSongs:current];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self->_generation) return;
            self->_index = index;
            [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicIndexDidChangeNotification object:self];
        });
    });
}
@end
