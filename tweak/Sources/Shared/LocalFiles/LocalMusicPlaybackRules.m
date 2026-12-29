#import "LocalMusicPlayback.h"
#import "Core/SGLocalize.h"

NSString *SGLocalMusicPathKey(NSString *path) {
    // File URLs and the scanner can use different Unicode normalization forms
    // and /private/var aliases. Preserve case, punctuation and all components.
    if ([path hasPrefix:@"/private/var/"]) path = [path substringFromIndex:8];
    return path.precomposedStringWithCanonicalMapping;
}

BOOL SGLocalMusicSupportsVersion(NSString *version) {
    // Keep in sync with the supported app builds. Runtime selectors and each file's
    // assignment still have to check out before exposing a command.
    return [version isEqual:@"9.1.90"] || [version isEqual:@"9.2.0"] ||
        [version isEqual:@"9.2.2"] || [version isEqual:@"9.2.4"] ||
        [version isEqual:@"9.2.6"] || [version isEqual:@"9.2.10"];
}

BOOL SGLocalMusicObservationContract(Class stateClass, Class trackClass) {
    for (NSString *name in @[@"track", @"isPlaying", @"isLoading", @"position", @"playbackId"])
        if (![stateClass instancesRespondToSelector:NSSelectorFromString(name)]) return NO;
    for (NSString *name in @[@"URI", @"metadata"])
        if (![trackClass instancesRespondToSelector:NSSelectorFromString(name)]) return NO;
    return YES;
}

@implementation SGLocalMusicObservations {
    NSString *_uri, *_path;
    id _playbackID;
    SGAccountScope *_session;
    NSArray *_identity;
}
- (NSDictionary *)captureURI:(NSString *)uri path:(NSString *)path playbackID:(id)playbackID
                     session:(SGAccountScope *)session readIdentity:(NSArray *(^)(void))readIdentity {
    if (!uri.length || !path.length || !playbackID) return nil;
    if ([_playbackID isEqual:playbackID] && [_uri isEqual:uri] && [_path isEqual:path]) {
        if (_session == session) return nil;
    } else {
        _playbackID = playbackID;
        _uri = [uri copy];
        _path = [path copy];
        _identity = [readIdentity() copy];
    }
    _session = session;
    return _identity ? @{@"uri": _uri, @"identity": _identity} : nil;
}
- (NSDictionary *)verifiedObservation:(NSDictionary *)observation currentIdentity:(NSArray *)identity {
    return identity && [observation[@"identity"] isEqual:identity] ? observation : nil;
}
@end

BOOL SGLocalMusicNeedsSettings(NSError *error) {
    return [error.domain isEqual:@"Retrine.LocalMusic"] && error.code == SGLocalMusicIndexing;
}

NSString *SGLocalMusicFailureMessage(NSError *error) {
    if (SGLocalMusicNeedsSettings(error))
        return SGL(@"settings.localmusic.indexing", @"Spotify hasn’t indexed this file yet. Check that local audio is on, then try again.");
    if ([error.domain isEqual:@"Retrine.LocalMusic"] && error.code == SGLocalMusicRemote)
        return SGL(@"settings.localmusic.remote", @"Switch playback to this iPhone to play local files.");
    if ([error.domain isEqual:@"Retrine.LocalMusic"] && error.code == SGLocalMusicAmbiguous)
        return SGL(@"settings.localmusic.ambiguous", @"Spotify matched this song to a different file. Check for duplicate imports.");
    id reasons = error.userInfo[@"kSPTPlayerErrorDisallowReasonsKey"];
    if ([error.domain isEqual:@"com.spotify.SPTPlayer"] &&
        ([reasons isKindOfClass:NSSet.class] || [reasons isKindOfClass:NSArray.class]) &&
        [reasons containsObject:@"mft_disallow"])
        return SGL(@"settings.localmusic.free_limit", @"Spotify Free limits playing chosen songs. Spoof Premium in Spotifix Settings lifts this limit.");
    return SGL(@"settings.localmusic.failed", @"Spotify could not play this.");
}
