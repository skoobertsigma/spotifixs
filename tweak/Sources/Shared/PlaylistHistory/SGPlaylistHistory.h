#import <Foundation/Foundation.h>

// Values are immutable and newest first. Membership is by song, in playlist
// order. Another copy of a song or a change to the sort order isn't a removal.
@interface SGPlaylistVersion : NSObject
@property (nonatomic, readonly) NSDate *date;
@property (nonatomic, readonly) NSOrderedSet<NSString *> *songs;
- (NSArray<NSString *> *)songsMissingFrom:(SGPlaylistVersion *)other;
@end

enum { SGPlaylistRecoveryLimit = 100 };
// Nil if any selected song has reappeared. Always let Spotify's picker own
// destination permissions and the final user confirmation.
NSURL *SGPlaylistRecoveryURL(NSArray<NSString *> *removed, NSOrderedSet<NSString *> *selected, SGPlaylistVersion *fresh);

@interface SGPlaylistHistory : NSObject
@property (nonatomic, readonly) NSArray<SGPlaylistVersion *> *versions;
@property (nonatomic, readonly) NSDictionary<NSString *, NSArray<NSString *> *> *labels;
// Serialize reads and writes on a background queue. A nil songs argument
// reads without recording, including when Spotify only supplied a partial list.
+ (instancetype)historyForAccount:(NSString *)key playlist:(NSString *)playlist
                            songs:(NSArray<NSString *> *)songs labels:(NSDictionary *)labels at:(NSDate *)date;
@end
