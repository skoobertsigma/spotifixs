#import "SGAlbumCovers.h"
#import "SGCoverMedia.h"
#import "Core/SGPrefs.h"
#import "Shared/SpotifyMetadata/SGSpotifyMetadata.h"
#import "SGMotionCatalog.h"
#import "SGMotionClip.h"
#import "SGMotionTicket.h"
#import "Core/SGDataRoot.h"
#import "Shared/SpotifyMetadata/SGSpotifyAlbumIdentity.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <dirent.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <stdatomic.h>

static NSURL *root, *manifest;
static NSDictionary *choices;
static NSMutableDictionary<NSString *, SGAlbumCoverEdit *> *edits;
@class SGCoverLease;
static NSMapTable<NSString *, SGCoverLease *> *leases;
static NSMutableDictionary<NSString *, NSURL *> *stills;
// Published once, before any master is handed out. A later lock-screen crop
// callback can read the group from a background queue, even after it drains.
static dispatch_group_t recovery;
static NSMutableSet<NSString *> *earlyLookups, *earlyRequests;
static NSDictionary<NSString *, id> *digestOwners;
static NSMutableDictionary *generations;
static NSMutableSet *upgrades;
static NSMutableOrderedSet *upgradeQueue;
static NSMutableDictionary *retryAfter, *keyRequests;
static BOOL upgrading;
static atomic_bool pendingListUpgrade, displaySeen;
static _Atomic double nextRetryUptime;
static NSUInteger sequence;
static NSCache *observed;
static const NSUInteger maxKeys = 16;
static char leaseKey;
static NSString *const masterSuffix = @".mp4";
static NSString *const stillSuffix = @".still.jpg";
static NSArray *suffixes(void) { return @[masterSuffix, stillSuffix, @".still.jpg.partial", @".square.mp4", @".tall.mp4", @".square.mp4.partial", @".tall.mp4.partial"]; }
static BOOL movieExtension(NSString *extension) {
    return extension.length && [[UTType typeWithFilenameExtension:extension] conformsToType:UTTypeMovie];
}
static NSError *failure(NSInteger code) { return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:nil]; }
static BOOL fail(NSError **error, NSError *reason) { if (error) *error = reason; return NO; }
static NSError *posix(void) { return [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil]; }
static BOOL uuid(id text) {
    return [text isKindOfClass:NSString.class] && [[[[NSUUID alloc] initWithUUIDString:text] UUIDString] isEqual:text];
}
static NSURL *part(NSString *rev, NSString *suffix) { return [root URLByAppendingPathComponent:[rev stringByAppendingString:suffix] isDirectory:NO]; }
static NSString *stillRevision(NSDictionary *row) { return row[@"revision"] ?: row[@"stillRevision"]; }
static BOOL regular(NSURL *url, struct stat *st) {
    return lstat(url.fileSystemRepresentation, st) == 0 && S_ISREG(st->st_mode);
}
static void unlinkRegular(NSURL *url) {
    struct stat st;
    if (regular(url, &st) && unlink(url.fileSystemRepresentation)) NSLog(@"[Retrine] cover cleanup: %@", posix());
}
static BOOL hex(id text, NSUInteger length) {
    if (![text isKindOfClass:NSString.class] || [text length] != length) return NO;
    for (NSUInteger n = 0; n < length; n++) {
        unichar c = [text characterAtIndex:n];
        if (!(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f')) return NO;
    }
    return YES;
}
static NSString *digest(id identifier) {
    return hex(identifier, 40) && [identifier hasPrefix:@"ab67616d"] ? [identifier substringFromIndex:16] : nil;
}
NSString *SGAlbumCoverImageKey(id value) {
    NSString *url = [value isKindOfClass:NSURL.class] ? [value absoluteString] : value;
    if (![url isKindOfClass:NSString.class]) return nil;
    if ([url hasPrefix:@"spotify:image:ab67616d"]) return digest([url substringFromIndex:@"spotify:image:".length]);
    if ([url hasPrefix:@"https://i.scdn.co/image/ab67616d"]) return digest([url substringFromIndex:@"https://i.scdn.co/image/".length]);
    return nil;
}
static BOOL validRecord(id entry) {
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    NSArray *keys = entry[@"spotifyImages"];
    if (keys && (![keys isKindOfClass:NSArray.class] || keys.count > maxKeys)) return NO;
    for (id key in keys) if (!hex(key, 24)) return NO;
    NSUInteger count = [entry count] - (keys != nil);
    if ([entry[@"kind"] isEqual:@"photo"]) return count == 2 && uuid(entry[@"revision"]);
    NSString *still = entry[@"stillRevision"];
    return count == 3 + (still != nil) && (!still || uuid(still)) && [entry[@"kind"] isEqual:@"edition"] && SGMotionValidEdition(entry[@"storefront"], entry[@"id"]);
}

static void publish(void);
static NSURL *pin(NSURL *url, NSString *rev);
static void upgrade(NSString *uri, dispatch_block_t done);
static void runNextUpgrade(void) {
    if (upgrading || !upgradeQueue.count) return;
    NSString *uri = upgradeQueue.firstObject;
    NSNumber *generation = generations[uri];
    [upgradeQueue removeObjectAtIndex:0];
    upgrading = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_block_t done = ^{ upgrading = NO; runNextUpgrade(); };
        if ([generations[uri] isEqual:generation]) upgrade(uri, done); else done();
    });
}
static void retryUpgrade(NSString *uri, NSNumber *generation) {
    if (![generation isEqual:generations[uri]]) return;
    [upgrades addObject:uri];
    // A playing track can ask on every state report. Foregrounding permits an earlier retry.
    static const NSTimeInterval retryIntervalSeconds = 60;
    double deadline = NSProcessInfo.processInfo.systemUptime + retryIntervalSeconds;
    retryAfter[uri] = @(deadline);
    double earliest = atomic_load(&nextRetryUptime);
    if (earliest == 0 || deadline < earliest) atomic_store(&nextRetryUptime, deadline);
    atomic_store(&pendingListUpgrade, true);
}
static void requestUpgrade(NSString *uri) {
    if (earlyRequests) {
        if (choices[uri]) [earlyRequests addObject:uri];
        return;
    }
    if (![upgrades containsObject:uri]) return;
    if ([retryAfter[uri] doubleValue] > NSProcessInfo.processInfo.systemUptime) return;
    [upgrades removeObject:uri];
    [retryAfter removeObjectForKey:uri];
    [upgradeQueue addObject:uri];
    runNextUpgrade();
}
void SGAlbumCoverListRequested(void) {
    if (!atomic_load(&displaySeen)) atomic_store(&displaySeen, true);
    double next = atomic_load(&nextRetryUptime);
    if (next > 0 && NSProcessInfo.processInfo.systemUptime < next) return;
    if (atomic_load(&pendingListUpgrade) && atomic_exchange(&pendingListUpgrade, false))
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSString *uri in upgrades.allObjects) requestUpgrade(uri);
            double earliest = 0;
            for (NSString *uri in upgrades) {
                double t = [retryAfter[uri] doubleValue];
                if (t > 0 && (earliest == 0 || t < earliest)) earliest = t;
            }
            atomic_store(&nextRetryUptime, earliest);
            if (upgrades.count) atomic_store(&pendingListUpgrade, true);
        });
}

static BOOL regularAt(int fd, const char *name) {
    struct stat st;
    return !fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) && S_ISREG(st.st_mode);
}

// The directory entry normally carries the type. Only an unknown type or a
// deletion needs a separate file check. Never follow links during recovery.
static NSSet *indexStills(int fd, NSSet *live) {
    NSMutableSet *found = [NSMutableSet set];
    NSMutableArray *orphans = [NSMutableArray array];
    NSArray *managed = suffixes();
    DIR *dir = fdopendir(fd);
    BOOL complete = NO;
    while (dir) {
        errno = 0;
        struct dirent *item = readdir(dir);
        if (!item) { complete = errno == 0; break; }
        if (item->d_type != DT_REG && item->d_type != DT_UNKNOWN) continue;
        NSString *name = [NSString stringWithUTF8String:item->d_name];
        if (name.length <= 36 || [name characterAtIndex:36] != '.') continue;
        NSString *revision = [name substringToIndex:36];
        NSString *suffix = [name substringFromIndex:36];
        BOOL selected = [live containsObject:revision];
        if (selected && [suffix isEqual:stillSuffix]) {
            if (item->d_type == DT_REG || regularAt(fd, item->d_name)) [found addObject:revision];
            continue;
        }
        BOOL input = [suffix isEqual:@".input"] || ([suffix hasPrefix:@".input."] &&
            [suffix componentsSeparatedByString:@"."].count == 3 && movieExtension(suffix.pathExtension));
        BOOL abandoned = (!selected || [suffix hasSuffix:@".partial"]) && [managed containsObject:suffix];
        if ((input || abandoned) && uuid(revision)) [orphans addObject:name];
    }
    if (complete) {
        // Finish enumerating before changing the directory under the cursor.
        for (NSString *name in orphans) {
            const char *path = name.fileSystemRepresentation;
            if (regularAt(fd, path) && unlinkat(fd, path, 0) && errno != ENOENT) NSLog(@"[Retrine] cover cleanup: %@", posix());
        }
    } else {
        // A failed enumeration doesn't turn a valid selection into a migration.
        for (NSString *rev in live)
            if (regularAt(fd, [rev stringByAppendingString:stillSuffix].fileSystemRepresentation)) [found addObject:rev];
    }
    if (dir) closedir(dir); else close(fd);
    return found;
}

static void recoverFiles(int directory, NSSet *live) {
    earlyLookups = live.count ? [NSMutableSet set] : nil;
    earlyRequests = [NSMutableSet set];
    recovery = dispatch_group_create();
    __block NSSet *found;
    dispatch_group_async(recovery, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        found = indexStills(directory, live);
    });
    dispatch_group_notify(recovery, dispatch_get_main_queue(), ^{
        earlyLookups = nil;
        NSSet *requested = earlyRequests;
        earlyRequests = nil;
        // A removal or metadata write may already have changed the manifest.
        for (NSString *uri in choices) {
            NSDictionary *row = choices[uri];
            NSString *rev = stillRevision(row);
            if (!stills[uri] && rev && [found containsObject:rev]) stills[uri] = pin(part(rev, stillSuffix), rev);
            if (!stills[uri] || ![row[@"spotifyImages"] count]) [upgrades addObject:uri];
        }
        if (stills.count) publish();
        for (NSString *uri in requested) requestUpgrade(uri);
        atomic_store(&pendingListUpgrade, upgrades.count != 0);
        if (atomic_load(&displaySeen)) SGAlbumCoverListRequested();
    });
}

// An import or crop can create an uncommitted file with a cleanup suffix.
static void afterRecovery(dispatch_queue_t queue, dispatch_block_t work) {
    if (recovery) dispatch_group_notify(recovery, queue, work);
    else dispatch_async(queue, work);
}

static BOOL openStore(BOOL create, NSError **error) {
    if (choices && (!create || manifest)) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    root = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"Covers" isDirectory:YES];
    if (!root) return fail(error, failure(NSFileReadUnknownError));
    struct stat directory, st;
    BOOL existing = !lstat(root.fileSystemRepresentation, &directory);
    if (!existing) {
        if (errno != ENOENT) return fail(error, posix());
        // A known-empty library needs no directory, leases or recovery job.
        // The first edit opens it again and validates any intervening manifest.
        if (!create) { choices = @{}; return YES; }
        if (![fm createDirectoryAtURL:root withIntermediateDirectories:YES attributes:nil error:error]) return NO;
        if (lstat(root.fileSystemRepresentation, &directory)) return fail(error, posix());
    }
    if (!S_ISDIR(directory.st_mode)) return fail(error, failure(NSFileReadInvalidFileNameError));
    if (![root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:error]) return NO;
    NSURL *catalog = [root URLByAppendingPathComponent:@"choices.plist" isDirectory:NO];
    NSDictionary *snapshot = @{};
    if (!lstat(catalog.fileSystemRepresentation, &st)) {
        if (!S_ISREG(st.st_mode)) return fail(error, failure(NSFileReadCorruptFileError));
        snapshot = [NSDictionary dictionaryWithContentsOfURL:catalog error:error];
        if (!snapshot) return NO;
    } else if (errno != ENOENT) return fail(error, posix());
    NSMutableSet *live = [NSMutableSet set];
    for (NSString *key in snapshot) {
        NSDictionary *row = snapshot[key];
        if (!SGSpotifyValidURI(key, @"album") || !validRecord(row)) return fail(error, failure(NSFileReadCorruptFileError));
        if (row[@"revision"]) [live addObject:row[@"revision"]];
        if (row[@"stillRevision"]) [live addObject:row[@"stillRevision"]];
    }
    int fd = -1;
    if (existing || snapshot.count) {
        fd = open(root.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (fd < 0) return fail(error, posix());
        if (fstat(fd, &st) || st.st_dev != directory.st_dev || st.st_ino != directory.st_ino) {
            close(fd);
            return fail(error, failure(NSFileReadInvalidFileNameError));
        }
        // The fixed manifest staging name must be available to immediate edits.
        if (regularAt(fd, "choices.pending") && unlinkat(fd, "choices.pending", 0)) NSLog(@"[Retrine] cover cleanup: %@", posix());
    }
    manifest = catalog;
    choices = snapshot;
    digestOwners = nil;
    leases = [NSMapTable strongToWeakObjectsMapTable];
    stills = [NSMutableDictionary dictionary];
    generations = [NSMutableDictionary dictionary];
    upgrades = [NSMutableSet set];
    upgradeQueue = [NSMutableOrderedSet orderedSet];
    retryAfter = [NSMutableDictionary dictionary];
    keyRequests = [NSMutableDictionary dictionary];
    for (NSString *uri in snapshot) generations[uri] = @(++sequence);
    if (fd >= 0) recoverFiles(fd, live);
    return YES;
}
static BOOL load(NSError **error) { return openStore(NO, error); }

__attribute__((constructor)) static void recoverCovers(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *failed = retryAfter.allKeys;
            [retryAfter removeAllObjects];
            atomic_store(&nextRetryUptime, 0);
            for (NSString *uri in failed) requestUpgrade(uri);
        });
    }];
    dispatch_async(dispatch_get_main_queue(), ^{ NSError *error; if (!load(&error)) NSLog(@"[Retrine] cover recovery: %@", error); });
}

static void retire(NSString *revision) {
    if (!revision || [leases objectForKey:revision]) return;
    for (NSDictionary *row in choices.allValues) if ([row[@"revision"] isEqual:revision] || [row[@"stillRevision"] isEqual:revision]) return;
    for (NSString *suffix in suffixes()) unlinkRegular(part(revision, suffix));
}
@interface SGCoverLease : NSObject
@property (copy) NSString *revision;
@end
@implementation SGCoverLease
- (void)dealloc {
    NSString *rev = _revision;
    dispatch_async(dispatch_get_main_queue(), ^{ retire(rev); });
}
@end

static NSURL *pin(NSURL *url, NSString *rev) {
    SGCoverLease *lease = [leases objectForKey:rev];
    if (!lease) {
        lease = [SGCoverLease new]; lease.revision = rev;
        [leases setObject:lease forKey:rev];
    }
    objc_setAssociatedObject(url, &leaseKey, lease, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return url;
}
static NSURL *leased(NSString *rev, NSString *suffix) {
    if (!rev) return nil;
    NSURL *url = part(rev, suffix);
    struct stat st;
    return regular(url, &st) ? pin(url, rev) : nil;
}
static void publish(void) {
    digestOwners = nil;
    NSMutableDictionary *byKey = [NSMutableDictionary dictionary];
    for (NSString *uri in [stills.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        for (NSString *key in choices[uri][@"spotifyImages"]) byKey[key] = stills[uri];
    }
    SGListCoverPublish(byKey.copy);
}
NSURL *SGAlbumCoverPassiveStillURL(NSString *uri) {
    if (!uri.length || (!choices && !load(nil))) return nil;
    // Synchronous callers need the right cover even on the first run-loop turn.
    if (earlyLookups && !stills[uri] && choices[uri] && ![earlyLookups containsObject:uri]) {
        [earlyLookups addObject:uri];
        stills[uri] = leased(stillRevision(choices[uri]), stillSuffix);
    }
    return stills[uri];
}
NSURL *SGAlbumCoverStillURL(NSString *uri) {
    NSURL *file = SGAlbumCoverPassiveStillURL(uri);
    if (uri.length && choices) requestUpgrade(uri);
    return file;
}
NSString *SGAlbumCoverStillToken(NSString *uri) { return SGAlbumCoverStillURL(uri).lastPathComponent; }
BOOL SGAlbumCoverHasStills(void) {
    // Until indexing finishes, let the queue request individual covers without
    // probing every selection to find out whether any stills exist.
    return stills.count != 0 || (earlyLookups && choices.count != 0);
}

static BOOL commit(NSDictionary *next, NSArray *changed, NSString *kind, BOOL all, NSError **error) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    NSURL *pending = [root URLByAppendingPathComponent:@"choices.pending" isDirectory:NO];
    if (!data) return NO;
    NSError *writeError = nil;
    if (![data writeToURL:pending options:NSDataWritingWithoutOverwriting error:&writeError]) {
        if (![writeError.domain isEqual:NSCocoaErrorDomain] || writeError.code != NSFileWriteFileExistsError) unlinkRegular(pending);
        return fail(error, writeError);
    }
    if (rename(pending.fileSystemRepresentation, manifest.fileSystemRepresentation)) {
        NSError *reason = posix(); unlinkRegular(pending); return fail(error, reason);
    }
    NSDictionary *previous = choices;
    choices = [next copy];
    for (NSString *key in changed) {
        if ([kind isEqual:@"choice"]) {
            [upgrades removeObject:key];
            [upgradeQueue removeObject:key];
            [retryAfter removeObjectForKey:key];
            generations[key] = next[key] ? @(++sequence) : nil;
        }
        retire(previous[key][@"revision"]);
        retire(previous[key][@"stillRevision"]);
        if (![kind isEqual:SGAlbumCoverChangeKeys]) stills[key] = leased(stillRevision(next[key]), stillSuffix);
    }
    publish();
    [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:all ? nil : changed.firstObject
        userInfo:@{SGAlbumCoverChangeKindKey:kind, SGAlbumCoverChangedURIsKey:changed}];
    return YES;
}

NSString *SGAlbumCoverUniqueAlbum(NSString *digestKey) {
    if (!digestKey) return nil;
    if (!digestOwners) {
        NSMutableDictionary *owners = [NSMutableDictionary dictionary];
        for (NSString *uri in choices) for (NSString *key in choices[uri][@"spotifyImages"]) {
            id previous = owners[key];
            owners[key] = previous && ![previous isEqual:uri] ? (id)NSNull.null : uri;
        }
        digestOwners = owners.copy;
    }
    id match = digestOwners[digestKey];
    return [match isKindOfClass:NSString.class] && SGAlbumCoverPassiveStillURL(match) ? match : nil;
}
NSNumber *SGAlbumCoverGeneration(NSString *uri) { return uri ? generations[uri] : nil; }
NSDictionary *SGAlbumCoverPeekRecord(NSString *uri) {
    // Recovery owns initialization. Until it succeeds, never infer Automatic.
    return choices && uri ? choices[uri] : @{};
}
NSURL *SGAlbumCoverPinImport(NSString *uri) {
    NSString *rev = choices[uri][@"revision"];
    return rev ? pin(part(rev, masterSuffix), rev) : nil;
}

NSArray<NSString *> *SGAlbumCoverURIs(NSError **error) {
    return load(error) ? choices.allKeys : nil;
}
NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) {
    NSDictionary *row = SGSpotifyValidURI(uri, @"album") && load(error) ? choices[uri] : nil;
    if (row) requestUpgrade(uri);
    if (!row[@"spotifyImages"] && !row[@"stillRevision"]) return row;
    return [row dictionaryWithValuesForKeys:row[@"revision"] ? @[@"kind", @"revision"] : @[@"kind", @"id", @"storefront"]];
}
SGMotionTicket *SGAlbumCoverResolve(NSString *uri, CGFloat pixels, void (^done)(NSURL *)) {
    NSError *error = nil;
    NSDictionary *row = SGAlbumCoverChoice(uri, &error);
    if (!row && !error) return nil;
    if ([row[@"kind"] isEqual:@"edition"]) return SGMotionExactEdition(row[@"storefront"], row[@"id"], pixels, done);
    NSURL *file = leased(row[@"revision"], masterSuffix);
    SGMotionTicket *ticket = [SGMotionTicket new];
    dispatch_async(dispatch_get_main_queue(), ^{ if (!ticket.cancelled) done(file); });
    return ticket;
}
NSURL *SGAlbumCoverCropURL(NSURL *master, CGFloat ratio) {
    SGCoverLease *lease = objc_getAssociatedObject(master, &leaseKey);
    if (!lease) return nil;
    NSURL *url = part(lease.revision, ratio == 1 ? @".square.mp4" : @".tall.mp4");
    objc_setAssociatedObject(url, &leaseKey, master, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return url;
}
void SGAlbumCoverMakeCrop(NSURL *master, NSURL *crop, CGFloat ratio, void (^done)(NSURL *)) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("app.retrine.cover.crop", DISPATCH_QUEUE_SERIAL); });
    afterRecovery(queue, ^{
        struct stat st;
        done(regular(crop, &st) || SGMotionClipShape(master, ratio, crop) ? crop : nil);
    });
}

BOOL SGAlbumCoverRemove(NSString *uri, NSError **error) {
    if (!SGSpotifyValidURI(uri, @"album")) return fail(error, failure(NSFileReadInvalidFileNameError));
    [edits[uri] cancel];
    if (!load(error)) return NO;
    if (!choices[uri]) return YES;
    NSMutableDictionary *next = choices.mutableCopy;
    [next removeObjectForKey:uri];
    return commit(next, @[uri], @"choice", NO, error);
}
BOOL SGAlbumCoverRemoveAll(NSError **error) {
    for (SGAlbumCoverEdit *edit in edits.allValues) [edit cancel];
    return load(error) && (!choices.count || commit(@{}, choices.allKeys, @"choice", YES, error));
}
void SGAlbumCoverUsage(void (^done)(NSUInteger, uint64_t, NSError *)) {
    NSError *error;
    if (!load(&error)) { done(0, 0, error); return; }
    NSDictionary *snapshot = choices;
    NSMutableArray *holds = [NSMutableArray array];
    for (NSDictionary *row in snapshot.allValues) {
        NSString *rev = stillRevision(row);
        if (rev) [holds addObject:pin(part(rev, stillSuffix), rev)];
    }
    afterRecovery(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        uint64_t bytes = 0;
        NSError *problem = nil;
        for (NSDictionary *row in snapshot.allValues) {
            NSString *rev = row[@"revision"] ?: row[@"stillRevision"];
            if (!rev) continue;
            for (NSString *suffix in suffixes()) {
                struct stat st;
                if (lstat(part(rev, suffix).fileSystemRepresentation, &st)) {
                    if (errno == ENOENT && !([suffix isEqual:masterSuffix] && row[@"revision"]) &&
                        !([suffix isEqual:stillSuffix] && row[@"stillRevision"])) continue;
                    problem = posix(); break;
                }
                if (!S_ISREG(st.st_mode)) { problem = failure(NSFileReadCorruptFileError); break; }
                bytes += st.st_size;
            }
            if (problem) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [holds removeAllObjects]; done(snapshot.count, bytes, problem); });
    });
}

static NSArray *merge(NSArray *old, NSArray *incoming) {
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSetWithArray:old ?: @[]];
    for (NSString *key in incoming) {
        if (set.count >= maxKeys) break;
        [set addObject:key];
    }
    return set.array;
}
static void update(NSString *uri, NSDictionary *row, NSString *kind) {
    NSMutableDictionary *next = choices.mutableCopy;
    next[uri] = row;
    NSError *error;
    if (!commit(next, @[uri], kind, NO, &error)) NSLog(@"[Retrine] cover %@ update: %@", kind, error);
}
static void addKeys(NSString *uri, NSArray *keys) {
    NSDictionary *row = choices[uri];
    if (!row || !keys.count) return;
    NSArray *joined = merge(row[@"spotifyImages"], keys);
    if (![joined isEqual:row[@"spotifyImages"]]) {
        NSMutableDictionary *next = row.mutableCopy;
        next[@"spotifyImages"] = joined;
        update(uri, next, SGAlbumCoverChangeKeys);
    }
}
NSArray<NSString *> *SGAlbumCoverMetadataKeys(NSDictionary *metadata) {
    if (![metadata isKindOfClass:NSDictionary.class]) return @[];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *field in metadata) {
        if (![field isKindOfClass:NSString.class] || ![field hasPrefix:@"image_"] || ![field hasSuffix:@"url"]) continue;
        NSString *key = SGAlbumCoverImageKey(metadata[field]);
        if (key) [keys addObject:key];
    }
    return keys;
}
void SGAlbumCoverObserveMetadata(NSString *uri, NSDictionary *metadata) {
    if (!SGSpotifyValidURI(uri, @"album")) return;
    NSArray *keys = SGAlbumCoverMetadataKeys(metadata);
    if (!keys.count) return;
    if (!observed) { observed = [NSCache new]; observed.countLimit = 256; }
    [observed setObject:merge([observed objectForKey:uri], keys) forKey:uri];
    addKeys(uri, keys);
}
static void fetchKeys(NSString *uri) {
    NSString *path = SGSpotifyAlbumMetadataPath(uri);
    NSNumber *generation = generations[uri];
    if (!path || !generation || [keyRequests[uri] isEqual:generation]) return;
    keyRequests[uri] = generation;
    SGSpotifyMetadataRequestAllowConstrained(path, nil, SGFlag(SGKeyMotionLowData, NO), ^(NSData *data, NSInteger status, NSError *error) {
        id json = !error && status == 200 && data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        id group = [json isKindOfClass:NSDictionary.class] ? json[@"cover_group"] : nil;
        id images = [group isKindOfClass:NSDictionary.class] ? group[@"image"] : nil;
        BOOL answered = [json isKindOfClass:NSDictionary.class];
        NSMutableArray *keys = [NSMutableArray array];
        for (id item in [images isKindOfClass:NSArray.class] ? images : @[]) {
            NSString *key = [item isKindOfClass:NSDictionary.class] ? digest(item[@"file_id"]) : nil;
            if (key) [keys addObject:key];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![generation isEqual:keyRequests[uri]]) return;
            [keyRequests removeObjectForKey:uri];
            if (![generation isEqual:generations[uri]]) return;
            if (answered) addKeys(uri, keys);
            else if (![choices[uri][@"spotifyImages"] count]) retryUpgrade(uri, generation);
        });
    });
}
static void upgrade(NSString *uri, dispatch_block_t done) {
    NSDictionary *row = choices[uri];
    if (![row[@"spotifyImages"] count]) fetchKeys(uri);
    addKeys(uri, [observed objectForKey:uri]);
    if (stills[uri]) { done(); return; }
    NSNumber *generation = generations[uri];
    NSString *rev = row[@"revision"] ?: NSUUID.UUID.UUIDString;
    SGAlbumCoverResolve(uri, SGMotionPixels(), ^(NSURL *file) {
        if (!file || ![generation isEqual:generations[uri]]) { retryUpgrade(uri, generation); done(); return; }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSError *error = nil;
            BOOL ok = SGCoverWriteStill(nil, file, part(rev, stillSuffix), &error);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!ok) NSLog(@"[Retrine] cover migration: %@", error);
                else if ([generation isEqual:generations[uri]]) {
                    NSDictionary *current = choices[uri];
                    if (current[@"revision"]) {
                        NSURL *still = leased(rev, stillSuffix);
                        for (NSString *key in choices)
                            if ([stillRevision(choices[key]) isEqual:rev]) stills[key] = still;
                        publish();
                        [NSNotificationCenter.defaultCenter postNotificationName:SGAlbumCoverChanged object:uri
                            userInfo:@{SGAlbumCoverChangeKindKey:SGAlbumCoverChangeStill, SGAlbumCoverChangedURIsKey:@[uri]}];
                    } else {
                        NSMutableDictionary *next = current.mutableCopy;
                        next[@"stillRevision"] = rev;
                        update(uri, next, SGAlbumCoverChangeStill);
                    }
                }
                retire(rev);
                if (!stills[uri]) retryUpgrade(uri, generation);
                done();
            });
        });
    });
}

@implementation SGAlbumCoverEdit {
    NSString *_uri;
    SGMotionTicket *_ticket;
    NSProgress *_provider;
    NSURLSessionDownloadTask *_download;
    void (^_completion)(NSError *);
}
+ (instancetype)beginForAlbum:(NSString *)uri {
    if (!SGSpotifyValidURI(uri, @"album")) return nil;
    if (!edits) edits = [NSMutableDictionary dictionary];
    [edits[uri] cancel];
    SGAlbumCoverEdit *edit = [self new];
    edit->_uri = uri.copy;
    edit->_progress = [NSProgress progressWithTotalUnitCount:100];
    edits[uri] = edit;
    return edit;
}
- (void)cancel {
    [_progress cancel]; [_provider cancel]; [_ticket cancel]; [_download cancel];
    if (edits[_uri] == self) [edits removeObjectForKey:_uri];
    if (_completion) [self finish:nil error:failure(NSUserCancelledError)];
}
- (void)finish:(NSDictionary *)row error:(NSError *)error {
    void (^done)(NSError *) = _completion;
    _completion = nil; _ticket = nil; _provider = nil; _download = nil;
    if (!done) return;
    if (edits[_uri] != self || _progress.cancelled) error = failure(NSUserCancelledError);
    if (edits[_uri] == self) [edits removeObjectForKey:_uri];
    if (!error && load(&error)) {
        NSMutableDictionary *next = choices.mutableCopy;
        NSMutableDictionary *record = row.mutableCopy;
        NSArray *keys = merge(choices[_uri][@"spotifyImages"], [observed objectForKey:_uri]);
        if (keys.count) record[@"spotifyImages"] = keys;
        next[_uri] = record;
        if (commit(next, @[_uri], @"choice", NO, &error)) {
            _progress.completedUnitCount = 100;
            if (choices[_uri] == record) fetchKeys(_uri);
        }
    }
    done(error);
}
- (BOOL)start:(void (^)(NSError *))done {
    _completion = [done copy];
    NSError *error = nil;
    if (edits[_uri] == self && !_progress.cancelled && openStore(YES, &error)) return YES;
    [self finish:nil error:error ?: failure(NSUserCancelledError)];
    return NO;
}
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done {
    if (![self start:done]) return;
    NSString *store = [row[@"storefront"] copy], *identifier = [row[@"id"] copy];
    if (!SGMotionValidEdition(store, identifier)) { [self finish:nil error:failure(NSFileReadCorruptFileError)]; return; }
    dispatch_group_t initialRecovery = recovery;
    _ticket = SGMotionExactEdition(store, identifier, SGMotionPixels(), ^(NSURL *file) {
        if (self.progress.cancelled) return;
        if (!file) {
            [self finish:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorResourceUnavailable userInfo:nil]];
            return;
        }
        NSString *rev = NSUUID.UUID.UUIDString;
        void (^write)(NSURL *) = ^(NSURL *picture) {
            // The download callback only owns its temporary URL until it returns.
            if (initialRecovery) dispatch_group_wait(initialRecovery, DISPATCH_TIME_FOREVER);
            NSError *error = nil;
            BOOL ok = !self.progress.cancelled && SGCoverPlayable(file) && SGCoverWriteStill(picture, file, part(rev, stillSuffix), &error);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finish:@{@"kind":@"edition", @"storefront":store, @"id":identifier, @"stillRevision":rev}
                       error:ok ? nil : error ?: failure(NSFileReadCorruptFileError)];
                retire(rev);
            });
        };
        NSString *pixels = @(SGCoverStillMaxPixels).stringValue;
        NSString *artwork = row[@"artwork"];
        NSURL *url = [artwork isKindOfClass:NSString.class] ? [NSURL URLWithString:[[artwork stringByReplacingOccurrencesOfString:@"{w}" withString:pixels]
            stringByReplacingOccurrencesOfString:@"{h}" withString:pixels]] : nil;
        if ([url.scheme isEqual:@"https"]) {
            NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
            request.allowsConstrainedNetworkAccess = SGFlag(SGKeyMotionLowData, NO);
            self->_download = [NSURLSession.sharedSession downloadTaskWithRequest:request completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
                write(!error && [(NSHTTPURLResponse *)response statusCode] == 200 ? location : nil);
            }];
            [self->_download resume];
        } else dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ write(nil); });
    });
}
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done {
    if (![self start:done]) return;
    UTType *ut = [UTType typeWithIdentifier:type];
    BOOL image = [ut conformsToType:UTTypeImage];
    if (!image && ![ut conformsToType:UTTypeMovie]) { [self finish:nil error:failure(NSFeatureUnsupportedError)]; return; }
    NSString *rev = NSUUID.UUID.UUIDString;
    NSURL *output = part(rev, masterSuffix);
    CGFloat pixels = SGMotionPixels();
    afterRecovery(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSProgress *loading = [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *providerError) {
            NSError *reason = providerError;
            struct stat st;
            BOOL readable = !reason && url.isFileURL && !self.progress.cancelled && regular(url, &st);
            NSURL *alias = nil;
            if (readable && !image && !movieExtension(url.pathExtension)) {
                // AVURLAsset uses the suffix to pick a demuxer. A link costs no source bytes.
                NSString *ext = ut.preferredFilenameExtension;
                NSURL *named = part(rev, [@".input." stringByAppendingString:movieExtension(ext) ? ext : @"mov"]);
                if (!link(url.fileSystemRepresentation, named.fileSystemRepresentation)) alias = named;
            }
            BOOL ok = readable && SGCoverEncode(alias ?: url, ut, output, pixels, self.progress, &reason);
            if (ok) ok = SGCoverWriteStill(image ? url : nil, output, part(rev, stillSuffix), &reason);
            if (alias) unlinkRegular(alias);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finish:@{@"kind":@"photo", @"revision":rev} error:ok ? nil : reason ?: failure(NSFileReadCorruptFileError)];
                retire(rev);
            });
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.progress.cancelled) [loading cancel];
            else if (self->_completion) self->_provider = loading;
        });
    });
}
@end
