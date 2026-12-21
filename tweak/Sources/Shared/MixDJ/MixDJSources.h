// What the DJ asks Spotify, as the signed-in app (SGSpclientHeaders): a song's mix, a playlist's songs, the songs'
// names and artists, their tempo and key, and the user's mixes. Every `done` runs on main; nil is a failure, which
// is logged (SGMixDJNote) with its status.
#import <Foundation/Foundation.h>

// spotify:track: with a 22-character base62 id.
BOOL SGMixDJIsTrackURI(NSString *uri);

// The playlist of a song's mix (its song radio): inspiredby-mix/v2/seed_to_playlist.
void SGMixDJSongMix(NSString *trackURI, void (^done)(NSString *playlistURI));

// A playlist's songs in order, as track URIs, up to `limit`: context-resolve, its pages followed.
void SGMixDJPlaylistTracks(NSString *playlistURI, NSUInteger limit, void (^done)(NSArray<NSString *> *tracks, NSString *name));

// Each song's details from extended-metadata (TRACK_V4), by URI: title, artists (names), artistIDs (hex gids),
// popularity (0-100), duration (s). Songs Spotify did not answer for are missing. Asked once per song a session.
void SGMixDJTrackInfo(NSArray<NSString *> *trackURIs, void (^done)(NSDictionary<NSString *, NSDictionary *> *info));

// A song's tempo (BPM), key (0-11, -1 unknown), key_confidence (0-1), mode (1 major, 0 minor), time_signature and
// loudness (dB) from its audio analysis, only those kept (in memory and in Caches, up to 4000 songs, so each is asked
// once). Nil when it could not be had in `wait` seconds; one that comes later is still kept.
void SGMixDJSoundOf(NSString *trackURI, NSTimeInterval wait, void (^done)(NSDictionary *sound));
// The same numbers when they are kept already, else nil; asks nothing. Main queue.
NSDictionary *SGMixDJSoundKnown(NSString *trackURI);

// The user's Made For You hub's playlists: [{uri, name, image, detail}], in the hub's order.
// A mix without a readable name in the hub is {uri, name: "Mix", unnamed: YES}.
void SGMixDJHubMixes(void (^done)(NSArray<NSDictionary *> *mixes, NSString *error));

// A playlist's name and cover from its own page (or Spotify's public embed details for the cover); either may be nil.
void SGMixDJMixDetails(NSString *playlistURI, void (^done)(NSString *name, NSString *image));
