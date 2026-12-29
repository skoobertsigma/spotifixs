#import "LocalMusicResolver.h"
#import "LocalMusicTransport.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/Account/SGAccountScope.h"

// GetLocalFileUri and GetLocalFilePath each take and return one UTF-8 string
// in field 1. Keep all requests inside the app's own local files service.
static NSString *localString(NSData *data) {
    if (![data isKindOfClass:NSData.class] || !data.length || data.length > 32768) return nil;
    NSArray *fields = SGPBParse(data);
    NSString *value = SGPBText(SGPBFirst(fields, 1));
    if (!value.length || [value rangeOfString:@"\0" options:NSLiteralSearch].location != NSNotFound) return nil;
    return value;
}

static NSString *normalizedPath(NSString *path) {
    // iOS may report the same sandbox under either prefix. Avoid filesystem
    // resolution here. The actual identity is checked again on a worker.
    return [path hasPrefix:@"/private/var/"] ? [path substringFromIndex:8] : path;
}

@interface SGLocalMusicResolution : NSObject
- (void)begin:(NSArray<SGLocalMusicSong *> *)songs folder:(NSURL *)folder
       known:(NSDictionary *)known done:(SGLocalMusicResolved)done;
- (void)cancel;
@end

@implementation SGLocalMusicResolution {
    NSURL *_folder;
    SGAccountScope *_account;
    NSMutableDictionary<NSString *, NSString *> *_resolved;
    NSMutableSet<NSString *> *_conflicts;
    NSMutableDictionary<NSString *, dispatch_block_t> *_inFlight;
    NSMutableArray<NSString *> *_remaining;
    NSUInteger _cursor, _round;
    SGLocalMusicResolved _done;
}
- (void)cancel {
    _done = nil;
    for (dispatch_block_t cancel in _inFlight.allValues) cancel();
    [_inFlight removeAllObjects];
}
- (void)complete {
    SGLocalMusicResolved done = _done;
    [self cancel];
    if (done) done([_resolved copy], [_conflicts copy]);
}
- (void)begin:(NSArray<SGLocalMusicSong *> *)songs folder:(NSURL *)folder
       known:(NSDictionary *)known done:(SGLocalMusicResolved)done {
    _folder = folder;
    _account = SGAccountScope.current;
    _done = [done copy];
    _resolved = [known mutableCopy];
    _conflicts = [NSMutableSet set];
    _inFlight = [NSMutableDictionary dictionary];
    _remaining = [NSMutableArray array];
    for (SGLocalMusicSong *song in songs) if (!_resolved[song.name]) [_remaining addObject:song.name];
    __weak typeof(self) weakSelf = self;
    // Bound the entire selection, even for very large libraries or a silent scanner.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [weakSelf complete];
    });
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf pump]; });
}
- (void)finishName:(NSString *)name uri:(NSString *)uri {
    if (uri) _resolved[name] = uri;
    [_inFlight removeObjectForKey:name];
    [self pump];
}
- (void)lookup:(NSString *)name {
    NSString *path = [_folder URLByAppendingPathComponent:name].path;
    if (_round % 2) {
        if ([path hasPrefix:@"/private/var/"]) path = normalizedPath(path);
        else if ([path hasPrefix:@"/var/"]) path = [@"/private" stringByAppendingString:path];
    }
    __weak typeof(self) weakSelf = self;
    _inFlight[name] = SGLocalMusicQuery(@"GetLocalFileUri", SGPBSerialize(@[SGPBString(1, path)]), ^(NSData *data) {
        SGLocalMusicResolution *owner = weakSelf;
        if (!owner || !owner->_done) return;
        if (owner->_account != SGAccountScope.current) { [owner complete]; return; }
        NSString *uri = localString(data);
        if (![uri hasPrefix:@"spotify:local:"] || [uri componentsSeparatedByString:@":"].count != 6 ||
            ![[NSURL URLWithString:uri].absoluteString isEqual:uri]) {
            [owner finishName:name uri:nil];
            return;
        }
        owner->_inFlight[name] = SGLocalMusicQuery(@"GetLocalFilePath", SGPBSerialize(@[SGPBString(1, uri)]), ^(NSData *reply) {
            SGLocalMusicResolution *current = weakSelf;
            if (!current || !current->_done) return;
            NSString *back = localString(reply);
            BOOL matches = [normalizedPath(path) isEqual:normalizedPath(back)];
            if (back.length && !matches) [current->_conflicts addObject:name];
            [current finishName:name uri:matches ? uri : nil];
        });
    });
}
- (void)pump {
    if (!_done) return;
    if (_account != SGAccountScope.current) { [self complete]; return; }
    if (SGLocalMusicTransportAvailable()) {
        while (_cursor < _remaining.count && _inFlight.count < 6) [self lookup:_remaining[_cursor++]];
    }
    if (_inFlight.count) return;
    // Scanner responses can lag an import by a few turns. Retry misses only.
    NSMutableArray *misses = [NSMutableArray array];
    for (NSString *name in _remaining)
        if (!_resolved[name] && ![_conflicts containsObject:name]) [misses addObject:name];
    _remaining = misses;
    static const int delays[] = {200, 500, 1000, 1600};
    if (!_remaining.count || _round >= sizeof(delays) / sizeof(*delays)) { [self complete]; return; }
    _cursor = 0;
    int delay = delays[_round++];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [weakSelf pump]; });
}
@end

dispatch_block_t SGLocalMusicResolve(NSArray<SGLocalMusicSong *> *songs, NSURL *folder,
                                     NSDictionary<NSString *, NSString *> *known, SGLocalMusicResolved done) {
    SGLocalMusicResolution *batch = [SGLocalMusicResolution new];
    [batch begin:songs folder:folder known:known done:done];
    return ^{ [batch cancel]; };
}
