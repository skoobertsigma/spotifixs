#import <Foundation/Foundation.h>

#define SGKeySongSnooze @"spotifyglass.songSnooze"

typedef NS_ENUM(NSInteger, SGSnoozeTerm) {
    SGSnoozeEnd, SGSnoozeDay, SGSnoozeWeek, SGSnoozeMonth
};

BOOL SGSnoozeSongURI(NSString *uri);
NSDate *SGSnoozeEndDate(SGSnoozeTerm term, NSDate *start, NSCalendar *calendar);
// Keyed by canonical song URI, scoped to the authenticated account key.
NSDictionary<NSString *, NSDictionary *> *SGSnoozeList(NSUserDefaults *defaults, NSString *key, NSDate *now);
NSDictionary *SGSnoozeEntry(NSUserDefaults *defaults, NSString *key, NSString *uri, NSDate *now);
BOOL SGChangeSnooze(NSUserDefaults *defaults, NSString *key, NSString *uri, NSString *title, NSString *artist,
                    NSDate *now, NSDate *until, NSDictionary *expected);
void SGPruneSnoozes(NSUserDefaults *defaults, NSString *key, NSDate *now);
