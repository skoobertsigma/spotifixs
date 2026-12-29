#import "LocalMusicListing.h"

static NSArray *allSongs(SGLocalMusicIndex *index, NSString *query) {
    NSArray *songs = index.songs;
    NSString *term = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (term.length) {
        songs = [songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGLocalMusicSong *song, NSDictionary *bindings) {
            return [song.title localizedStandardContainsString:term] || [song.artist localizedStandardContainsString:term] ||
                [song.album localizedStandardContainsString:term] || [song.albumArtist localizedStandardContainsString:term] ||
                [song.name localizedStandardContainsString:term];
        }]];
    }
    return [songs sortedArrayUsingComparator:^NSComparisonResult(SGLocalMusicSong *a, SGLocalMusicSong *b) {
        NSComparisonResult order = [a.title localizedStandardCompare:b.title];
        return order == NSOrderedSame ? [a.name localizedStandardCompare:b.name] : order;
    }];
}

@implementation SGLocalMusicListing
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray *)key
                        query:(NSString *)query sort:(SGLocalMusicSort)sort {
    if (!(self = [super init])) return nil;
    BOOL album = [kind isEqual:@"album"];
    if ([kind isEqual:@"song"]) {
        _songs = allSongs(index, query);
    } else if (album && !key) {
        _groups = [index albumsMatching:query sort:sort];
        NSMutableArray *songs = [NSMutableArray array];
        for (SGLocalMusicGroup *item in _groups) [songs addObjectsFromArray:item.songs];
        _songs = [songs copy];
    } else {
        NSArray *groups = album ? index.albums : [kind isEqual:@"artist"] ? index.artists : index.folders;
        if (!key) _groups = groups;
        else {
            for (SGLocalMusicGroup *item in groups) if ([item.key isEqual:key]) { _group = item; break; }
            _songs = _group.songs;
            if ([kind isEqual:@"artist"]) _artistAlbums = [index albumsForArtist:_group];
        }
    }

    _playable = [_songs filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGLocalMusicSong *song, NSDictionary *bindings) {
        return song.playbackURI.length > 0;
    }]];
    if (key && album && _songs.lastObject.disc > 1) {
        NSMutableArray *discs = [NSMutableArray array];
        NSInteger previous = 0;
        for (SGLocalMusicSong *song in _songs) {
            NSInteger number = song.disc ?: 1;
            if (number != previous) [discs addObject:[NSMutableArray array]];
            [discs.lastObject addObject:song];
            previous = number;
        }
        _discs = [discs copy];
    }
    return self;
}
@end
