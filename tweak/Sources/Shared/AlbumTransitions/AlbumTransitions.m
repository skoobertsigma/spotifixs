#import "AlbumTransitions.h"
#import "AlbumOrder.h"
#import "Core/SGLocalize.h"
#import "Core/SGPrefs.h"
#import "Settings/SGModPage.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumTracks.h"

@interface SPTPlayerTrack (SGAlbumTransitions)
@property (nonatomic, readonly) id albumURI;
@end

static NSString *albumOf(SPTPlayerTrack *song) {
    NSString *uri = SGTrackAlbumURI(song);
    if (!uri.length && [song respondsToSelector:@selector(albumURI)]) uri = SGURIString(song.albumURI);
    return [uri hasPrefix:@"spotify:album:"] && uri.length > @"spotify:album:".length ? uri : nil;
}

static SGAlbumOrder reportedOrder(NSDictionary *a, NSDictionary *b) {
    if (![a isKindOfClass:NSDictionary.class] || ![b isKindOfClass:NSDictionary.class]) return SGAlbumOrderUnknown;
    return SGAlbumOrderForNumbers(SGAlbumOrdinal([a[@"disc_number"] description].UTF8String),
                                  SGAlbumOrdinal([a[@"track_number"] description].UTF8String),
                                  SGAlbumOrdinal([b[@"disc_number"] description].UTF8String),
                                  SGAlbumOrdinal([b[@"track_number"] description].UTF8String));
}

// The player often supplies album_uri but no ordinals. Reuse the bounded
// album lookup that powers track search, only for songs on the same release.
// The visitor resets position to 1 on each disc. Never join across that break.
static NSSet *pairsFromAlbum(NSData *data, NSString *requested) {
    NSMutableSet *pairs = [NSMutableSet set];
    __block NSString *previous;
    NSDictionary *album = SGSpotifyVisitAlbum(data, ^BOOL(NSString *uri, NSString *name, NSUInteger position) {
        if (position > 1 && previous) [pairs addObject:@[previous, uri]];
        previous = uri;
        return pairs.count <= 4096;
    });
    if (!album || !previous || (album[@"uri"] && ![requested isEqual:album[@"uri"]])) return nil;
    if (album[@"gid"] && ![requested isEqual:SGSpotifyURIFromGID(album[@"gid"], @"album")]) return nil;
    return pairs.copy;
}

// Main-queue state. At most one request, with no disk cache of playback history.
static SGAccountScope *owner;
static NSString *releaseURI;
static NSSet *adjacent;
static dispatch_block_t cancelRequest;
static NSDate *retryAfter;
static NSUInteger revision;

static void resetAlbum(void) {
    ++revision;
    if (cancelRequest) cancelRequest();
    cancelRequest = nil;
    owner = nil;
    releaseURI = nil;
    adjacent = nil;
    retryAfter = nil;
}

static BOOL protect(SPTPlayerTrack *from, SPTPlayerTrack *to, BOOL deferWhileLoading) {
    if (!SGFlag(SGKeyAlbumTransitions, NO) || !from || !to) return NO;
    NSString *album = albumOf(from);
    if (![album isEqual:albumOf(to)]) return NO;
    NSString *a = SGURIString(from.URI), *b = SGURIString(to.URI);
    if (![a hasPrefix:@"spotify:track:"] || ![b hasPrefix:@"spotify:track:"] || [a isEqual:b]) return NO;
    if ([from respondsToSelector:@selector(metadata)] && [to respondsToSelector:@selector(metadata)]) {
        SGAlbumOrder order = reportedOrder(from.metadata, to.metadata);
        if (order != SGAlbumOrderUnknown) return order == SGAlbumOrderConsecutive;
    }
    SGAccountScope *account = SGAccountScope.current;
    if (account != owner || ![releaseURI isEqual:album]) resetAlbum();
    if (!account) return NO;
    if (adjacent) return [adjacent containsObject:@[a, b]];
    if (cancelRequest) return deferWhileLoading;
    if (retryAfter.timeIntervalSinceNow > 0) return NO;
    NSString *path = SGSpotifyAlbumMetadataPath(album);
    if (!path) return NO;
    owner = account;
    releaseURI = album;
    NSUInteger request = ++revision;
    cancelRequest = SGSpotifyMetadataRequestAllowConstrained(path, nil, NO, ^(NSData *data, NSInteger status, NSError *error) {
        NSSet *pairs = !error && status == 200 ? pairsFromAlbum(data, album) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (revision != request) return;
            if (account != SGAccountScope.current || !SGFlag(SGKeyAlbumTransitions, NO)) {
                resetAlbum();
                return;
            }
            cancelRequest = nil;
            adjacent = pairs;
            retryAfter = pairs ? nil : [NSDate dateWithTimeIntervalSinceNow:120];
            // The previous decision cancelled AutoMix's wake. Re-evaluate
            // even when unavailable, so a lookup failure won't disable mixes.
            if (SGAutoMixEngineOn() && [album isEqual:albumOf(SGPlayerState().track)])
                SGAutoMixEngineSettingsChanged();
        });
    });
    return deferWhileLoading;
}

BOOL SGProtectAlbumTransition(SPTPlayerTrack *from, SPTPlayerTrack *to) {
    return protect(from, to, YES);
}

BOOL SGConfirmedAlbumTransition(SPTPlayerTrack *from, SPTPlayerTrack *to) {
    return protect(from, to, NO);
}

SGModRow *SGAlbumTransitionsRow(void) {
    SGModRow *row = SGOptionRow(SGL(@"settings.listening.protect_album", @"Protect album transitions"),
        SGL(@"settings.listening.protect_album_note", @"Skip AutoMix between consecutive tracks on the same disc, even in playlists. Your saved transitions stay available."),
        SGKeyAlbumTransitions);
    row.changed = ^(BOOL on) {
        if (!on) resetAlbum();
        if (SGAutoMixEngineOn()) SGAutoMixEngineSettingsChanged();
    };
    return SGWithTile(row, @"opticaldisc", UIColor.systemIndigoColor);
}
