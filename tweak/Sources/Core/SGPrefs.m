#import "SGPrefs.h"
#if SG_PERSONAL
#import "SGLocalize.h"
#endif
#import <os/lock.h>
#import <stdatomic.h>

// Hooks read switches on every layout and frame, and a defaults read takes CFPreferences' lock: each key's
// stored value (NSNull for none) is kept after its first read and all are dropped whenever the defaults
// change, so a write still applies to the next read.
static os_unfair_lock memoLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, id> *memo;
static NSUInteger memoGeneration;
static atomic_bool restartPending;

NSSet<NSString *> *SGPrivatePreferenceKeys(void) {
    static NSSet<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = [NSSet setWithArray:@[SGKeyDriverToken, SGKeyDriverTokenRotated, SGKeyDriverTokenLegacyRotation,
                                    @"spotifyglass.musixmatch.token", @"spotifyglass.motion.token", @"spotifyglass.mixdj.taste.files",
                                    @"spotifyglass.redesign.lyrics.lineCorrections"]];
    });
    return keys;
}

BOOL SGPrivatePreferenceKey(NSString *key) {
    return [SGPrivatePreferenceKeys() containsObject:key];
}

// Set on the thread inside SGPrefsWriteUnmemoized, whose write changes nothing the memo holds.
static _Thread_local BOOL writingUnmemoized;

void SGPrefsChanged(void) {
    if (writingUnmemoized) return;
    os_unfair_lock_lock(&memoLock);
    [memo removeAllObjects];
    memoGeneration++;
    os_unfair_lock_unlock(&memoLock);
}

static void ensureMemo(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        memo = [NSMutableDictionary dictionary];
        // Posted on the writing thread, which a main-queue observer would leave waiting on main.
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) { SGPrefsChanged(); }];
    });
}

static id readScalar(NSString *key) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    // These readers accept numeric values and numeric strings. Other property-list values
    // from an import or hand edit are unset, including the stock marker.
    if (![value isKindOfClass:NSNumber.class] && ![value isKindOfClass:NSString.class]) value = nil;
    return value;
}

static void publishScalar(NSString *key, id value, NSUInteger generation) {
    os_unfair_lock_lock(&memoLock);
    // A write during the read dropped the memo, and the value read may predate it.
    if (generation == memoGeneration) memo[key] = value ?: NSNull.null;
    os_unfair_lock_unlock(&memoLock);
}

static id stored(NSString *key) {
    ensureMemo();
    os_unfair_lock_lock(&memoLock);
    id value = memo[key];
    NSUInteger generation = memoGeneration;
    os_unfair_lock_unlock(&memoLock);
    if (value) return value == NSNull.null ? nil : value;
    value = readScalar(key);
    publishScalar(key, value, generation);
    return value;
}

BOOL SGFlag(NSString *key, BOOL fallback) {
    ensureMemo();
    os_unfair_lock_lock(&memoLock);
    id value = memo[key];
    id stock = (value == NSNull.null && fallback) ? memo[SGKeyStock] : nil;
    NSUInteger generation = memoGeneration;
    os_unfair_lock_unlock(&memoLock);

    if (value) {
        if (value != NSNull.null) return [value boolValue];
        if (!fallback) return NO;
        if (stock) return stock == NSNull.null ? YES : ![stock boolValue];
        stock = readScalar(SGKeyStock);
        publishScalar(SGKeyStock, stock, generation);
        return ![stock boolValue];
    }

    value = readScalar(key);
    if (value || !fallback) {
        publishScalar(key, value, generation);
        return value ? [value boolValue] : NO;
    }

    os_unfair_lock_lock(&memoLock);
    if (generation == memoGeneration) memo[key] = NSNull.null;
    stock = memo[SGKeyStock];
    generation = memoGeneration;
    os_unfair_lock_unlock(&memoLock);
    if (stock) return stock == NSNull.null ? YES : ![stock boolValue];

    stock = readScalar(SGKeyStock);
    publishScalar(SGKeyStock, stock, generation);
    return ![stock boolValue];
}

BOOL SGEnabled(NSString *key) {
    return SGFlag(key, YES);
}

BOOL SGHidden(NSString *key) {
    return SGFlag(key, NO);
}

void SGSetEnabled(NSString *key, BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:key];
    SGPrefsChanged();
}

NSInteger SGInt(NSString *key, NSInteger fallback) {
    id value = stored(key);
    return value ? [value integerValue] : fallback;
}

NSString *SGString(NSString *key) {
    id value = stored(key);
    if ([value isKindOfClass:NSString.class]) return value;
    return [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
}

void SGPrefsWriteUnmemoized(void (^write)(void)) {
    BOOL was = writingUnmemoized;
    writingUnmemoized = YES;
    write();
    writingUnmemoized = was;
}

void SGSetInt(NSString *key, NSInteger value) {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
    SGPrefsChanged();
}

NSString *const SGFlagOverridePrefix = @"spotifyglass.flag.";

#if SG_PERSONAL
// Ignore old experiments without deleting them. A named switch can only restore values it can write.
BOOL SGPersonalFlagAllowed(NSString *key, id value) {
    static NSDictionary<NSString *, NSArray<NSNumber *> *> *switches;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURL *url = [SGResourceBundle() URLForResource:@"flags" withExtension:@"plist"];
        NSDictionary *catalog = url ? [NSDictionary dictionaryWithContentsOfURL:url error:nil] : nil;
        switches = catalog[@"switches"];
    });
    return [value isKindOfClass:NSNumber.class] && [switches[key] containsObject:value];
}
#endif

id SGFlagOverride(NSString *key) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:[SGFlagOverridePrefix stringByAppendingString:key]];
#if SG_PERSONAL
    if (value && !SGPersonalFlagAllowed(key, value)) return nil;
#endif
    return value;
}

void SGSetFlagOverride(NSString *key, id value) {
    key = [SGFlagOverridePrefix stringByAppendingString:key];
    if (value) [NSUserDefaults.standardUserDefaults setObject:value forKey:key];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
}

void SGMigrateKey(NSString *from, NSString *to) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id value = [store objectForKey:from];
    if (!value || [store objectForKey:to]) return;
    [store setObject:value forKey:to];
    [store removeObjectForKey:from];
}

BOOL SGRestartPending(void) {
    return atomic_load(&restartPending);
}

NSNotificationName const SGWillRestartNotification = @"spotifyglass.willRestart";

void SGRestartPrepareExit(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGWillRestartNotification object:nil];
}

void SGRestartSpotify(void) {
    atomic_store(&restartPending, YES);
    [NSUserDefaults.standardUserDefaults synchronize];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRestartPrepareExit();
        exit(0);
    });
}
