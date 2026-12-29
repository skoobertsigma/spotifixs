#import "LocalImportReviewMetadata.inc"
#import "LocalMusicStore.h"
#import "LocalAudioImport.h"
#import "LocalFiles.h"
#import "LocalMusicPlayback.h"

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
