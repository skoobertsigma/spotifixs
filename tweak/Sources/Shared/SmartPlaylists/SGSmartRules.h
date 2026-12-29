#import <Foundation/Foundation.h>
#import "SGSmartFilter.h"

@class SGPlay;

// A property-list snapshot. Optional fields are empty strings.
typedef NSDictionary<NSString *, NSString *> SGSmartRule;
BOOL SGSmartValidField(NSString *field, NSString *value);
BOOL SGSmartUsesHistory(SGSmartRule *rule);
NSArray<SGSmartRule *> *SGSmartRead(NSURL *file);
// A nil previous value creates, a nil replacement deletes. Stale edits fail.
BOOL SGSmartWrite(NSURL *file, SGSmartRule *previous, SGSmartRule *replacement);

@interface SGSmartSong : NSObject
@property (nonatomic, copy) NSString *uri, *title, *artist, *primary;
@property (nonatomic, strong) NSDate *liked;
@property (nonatomic) SGSmartPlays plays;
@end

// Parse a single saved-tracks response. Nil on malformed or incomplete pages.
// Advance by the raw item count, including unavailable songs.
NSArray<SGSmartSong *> *SGSmartParseLikes(id json, NSUInteger offset, NSUInteger *next, NSUInteger *total);
// Pure, off main. Never mutates the saved-tracks snapshot or listening log.
NSArray<SGSmartSong *> *SGSmartMatches(SGSmartRule *rule, NSArray<SGSmartSong *> *likes,
    NSArray<SGPlay *> *history, int64_t now, NSCalendar *calendar);
