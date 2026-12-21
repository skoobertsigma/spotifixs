#import <Foundation/Foundation.h>

// Draft songs are [primary artist, title] pairs. Only a confirmed catalog
// response can supply the Spotify ID used to save one of them.
NSDictionary *SGEchoDraft(NSDictionary *answer);
BOOL SGEchoSpotifyID(id value);
NSString *SGEchoMatchedURI(NSDictionary *response, NSArray<NSString *> *song);

// One successful turn in the sheet. Only draft and messages are model input.
// A local title, Spotify matches and checkmarks stay on this version.
@interface SGEchoRevision : NSObject
@property (nonatomic, copy, readonly) NSDictionary *draft;
@property (nonatomic, copy, readonly) NSArray<NSString *> *messages, *replies;
@property (nonatomic, copy) NSString *customName;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSArray<NSString *> *uris;
@property (nonatomic, strong, readonly) NSMutableIndexSet *selected;
- (instancetype)initWithDraft:(NSDictionary *)draft requests:(NSArray<NSString *> *)messages previous:(SGEchoRevision *)previous;
- (void)reviewMatches:(NSArray<NSString *> *)uris;
// Before matching, share the text draft. With a checklist, share only selected songs.
- (NSString *)shareText;
@end

// Local candidate rows are in recency order and carry uri, artist, title,
// optional album, plays and cached tempo. No model-supplied IDs enter this path.
SGEchoRevision *SGEchoHistoryRevision(NSArray<NSDictionary *> *tracks, NSArray<NSString *> *requests,
                                      SGEchoRevision *previous, NSString *name, NSString *fallback);
NSURL *SGEchoPlaylistPicker(SGEchoRevision *revision);
