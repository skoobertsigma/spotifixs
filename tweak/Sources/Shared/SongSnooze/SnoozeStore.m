#import "SnoozeStore.h"
#import "SnoozeRules.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"

BOOL SGSnoozeSongURI(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return NO;
    return SGSpotifyValidURI(uri, @"track") || ([uri hasPrefix:@"spotify:local:"] &&
        [uri rangeOfString:@"^spotify:local:[^:]*:[^:]*:[^:]*:[0-9]+$" options:NSRegularExpressionSearch].location == 0);
}

NSDate *SGSnoozeEndDate(SGSnoozeTerm term, NSDate *start, NSCalendar *calendar) {
    // Keep the local time across daylight-saving changes and use a real
    // calendar month, including shorter months after the 29th–31st.
    if (term < SGSnoozeDay || term > SGSnoozeMonth || !start) return nil;
    return [calendar dateByAddingUnit:term == SGSnoozeMonth ? NSCalendarUnitMonth : NSCalendarUnitDay
                                 value:term == SGSnoozeWeek ? 7 : 1 toDate:start options:0];
}

static NSDictionary *records(NSUserDefaults *defaults, NSString *key) {
    if (!key.length) return nil;
    id value = [defaults dictionaryForKey:SGKeySongSnooze][key];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static BOOL active(NSDictionary *entry, NSDate *now) {
    if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"until"] isKindOfClass:NSNumber.class] ||
        ![entry[@"title"] isKindOfClass:NSString.class] || ![entry[@"artist"] isKindOfClass:NSString.class]) return NO;
    return SGSnoozeInEffect(now.timeIntervalSince1970, [entry[@"until"] doubleValue]);
}

NSDictionary *SGSnoozeEntry(NSUserDefaults *defaults, NSString *key, NSString *uri, NSDate *now) {
    uri = SGSongMenuCanonicalURI(uri);
    if (!uri.length) return nil;
    NSDictionary *entry = records(defaults, key)[uri];
    return active(entry, now) && SGSnoozeSongURI(uri) ? entry : nil;
}

NSDictionary<NSString *, NSDictionary *> *SGSnoozeList(NSUserDefaults *defaults, NSString *key, NSDate *now) {
    NSDictionary *saved = records(defaults, key);
    NSMutableDictionary *entries = [NSMutableDictionary dictionary];
    for (NSString *uri in saved)
        if (SGSnoozeSongURI(uri) && active(saved[uri], now)) entries[uri] = saved[uri];
    return entries.copy;
}

static void save(NSUserDefaults *defaults, NSString *key, NSDictionary *entries) {
    NSMutableDictionary *accounts = [[defaults dictionaryForKey:SGKeySongSnooze] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (entries.count) accounts[key] = entries;
    else [accounts removeObjectForKey:key];
    if (accounts.count) [defaults setObject:accounts forKey:SGKeySongSnooze];
    else [defaults removeObjectForKey:SGKeySongSnooze];
}

void SGPruneSnoozes(NSUserDefaults *defaults, NSString *key, NSDate *now) {
    NSDictionary *entries = SGSnoozeList(defaults, key, now);
    if (entries.count != records(defaults, key).count) save(defaults, key, entries);
}

BOOL SGChangeSnooze(NSUserDefaults *defaults, NSString *key, NSString *uri, NSString *title, NSString *artist,
                    NSDate *now, NSDate *until, NSDictionary *expected) {
    uri = SGSongMenuCanonicalURI(uri);
    if (!key.length || !SGSnoozeSongURI(uri) || !now) return NO;
    NSMutableDictionary *entries = [SGSnoozeList(defaults, key, now) mutableCopy];
    // A stale menu or swipe cannot undo or overwrite a later choice.
    if (expected ? ![expected isEqual:entries[uri]] : entries[uri] != nil) return NO;
    if (until) {
        NSDictionary *entry = @{@"title":[title isKindOfClass:NSString.class] && title.length ? title : uri,
                                @"artist":[artist isKindOfClass:NSString.class] ? artist : @"",
                                @"until":@(until.timeIntervalSince1970)};
        if (!active(entry, now)) return NO;
        entries[uri] = entry;
    } else {
        if (!expected) return NO;
        [entries removeObjectForKey:uri];
    }
    save(defaults, key, entries);
    return [entries isEqual:records(defaults, key) ?: @{}];
}
