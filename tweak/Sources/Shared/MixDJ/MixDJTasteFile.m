#import "MixDJTasteFile.h"
#import <fcntl.h>
#import <math.h>
#import <sys/stat.h>
#import <unistd.h>

static const NSUInteger kMaxBytes = 1024 * 1024;
static NSString *const kFormat = @"echo-dj-memory.v1";

static BOOL numberIn(id value, double low, double high) {
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double n = [value doubleValue];
    return isfinite(n) && n >= low && n <= high;
}

// Accept only the fields MixDJTaste actually understands, in both directions. Names go into DJ prompts.
static BOOL validEntries(NSDictionary *entries, BOOL artists, double latest) {
    if (![entries isKindOfClass:NSDictionary.class] || entries.count > 300) return NO;
    NSCharacterSet *invalid = [NSCharacterSet characterSetWithCharactersInString:
        artists ? @"0123456789abcdef" : @"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"].invertedSet;
    for (NSString *key in entries) {
        if (![key isKindOfClass:NSString.class]) return NO;
        if (artists) {
            if (key.length != 32 || [key rangeOfCharacterFromSet:invalid].location != NSNotFound) return NO;
        } else {
            if (key.length != 36 || ![key hasPrefix:@"spotify:track:"] ||
                [[key substringFromIndex:14] rangeOfCharacterFromSet:invalid].location != NSNotFound) return NO;
        }
        NSDictionary *entry = entries[key];
        if (![entry isKindOfClass:NSDictionary.class] || !numberIn(entry[@"s"], -6, 4) || !numberIn(entry[@"t"], 1, latest)) return NO;
        if (!artists) {
            if (entry.count != 2) return NO;
            continue;
        }
        NSString *name = entry[@"n"];
        if (name && (![name isKindOfClass:NSString.class] || name.length > 512 ||
                     [name rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound)) return NO;
        NSArray *skips = entry[@"k"];
        if (skips && (![skips isKindOfClass:NSArray.class] || skips.count > 5)) return NO;
        for (id time in skips) if (!numberIn(time, 1, latest)) return NO;
        if (entry[@"ban"] && !numberIn(entry[@"ban"], 1, latest)) return NO;
        if (entry[@"bc"] && (!entry[@"ban"] || !numberIn(entry[@"bc"], 0, 3.000001))) return NO;
        NSUInteger fields = 2 + (name != nil) + (skips != nil) + (entry[@"ban"] != nil) + (entry[@"bc"] != nil);
        if (entry.count != fields) return NO;
    }
    return YES;
}

static BOOL validMemory(NSDictionary *memory) {
    double latest = NSDate.date.timeIntervalSince1970 + 300;
    return [memory isKindOfClass:NSDictionary.class] && memory.count == 2 &&
           validEntries(memory[@"artists"], YES, latest) && validEntries(memory[@"songs"], NO, latest);
}

NSString *SGMixDJTasteFileName(NSUUID *identity) {
    return [NSString stringWithFormat:@"Echo DJ %@.json", [identity.UUIDString substringToIndex:8]];
}

// Open only regular files. Limit the actual read even if a provider changes its reported size.
static NSDictionary *readArchive(NSURL *file) {
    int fd = open(file.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return nil;
    struct stat info;
    if (fstat(fd, &info) || !S_ISREG(info.st_mode) || info.st_size <= 0 || (uint64_t)info.st_size > kMaxBytes) {
        close(fd);
        return nil;
    }
    NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
    NSData *data = [handle readDataUpToLength:(NSUInteger)info.st_size + 1 error:nil];
    [handle closeAndReturnError:nil];
    if (data.length != (NSUInteger)info.st_size) return nil;
    NSDictionary *archive = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![archive isKindOfClass:NSDictionary.class] || archive.count != 3 || ![kFormat isEqual:archive[@"format"]] ||
        ![archive[@"id"] isKindOfClass:NSString.class] || ![[NSUUID alloc] initWithUUIDString:archive[@"id"]] ||
        !validMemory(archive[@"memory"])) return nil;
    return archive;
}

NSDictionary *SGMixDJTasteFileRead(NSURL *file) {
    if (!file.isFileURL) return nil;
    __block NSDictionary *memory;
    [[NSFileCoordinator new] coordinateReadingItemAtURL:file options:NSFileCoordinatorReadingWithoutChanges error:nil byAccessor:^(NSURL *url) {
        memory = readArchive(url)[@"memory"];
    }];
    // An empty first snapshot can receive future picks, but must never erase existing memory on restore.
    return [memory[@"artists"] count] || [memory[@"songs"] count] ? memory : nil;
}

BOOL SGMixDJTasteFileWrite(NSURL *folder, NSUUID *identity, NSDictionary *memory, BOOL create, BOOL (^current)(void)) {
    if (!folder.isFileURL || !identity || !validMemory(memory)) return NO;
    NSDictionary *archive = @{@"format": kFormat, @"id": identity.UUIDString, @"memory": memory};
    NSData *data = [NSJSONSerialization dataWithJSONObject:archive options:0 error:nil];
    if (!data.length || data.length > kMaxBytes) return NO;
    NSURL *file = [folder URLByAppendingPathComponent:SGMixDJTasteFileName(identity)];
    __block BOOL saved = NO;
    [[NSFileCoordinator new] coordinateWritingItemAtURL:file options:0 error:nil byAccessor:^(NSURL *target) {
        if (!create) {
            // Never recreate a deleted file or replace a different backup moved over this one.
            if ([identity.UUIDString isEqual:readArchive(target)[@"id"]] && current())
                saved = [data writeToURL:target options:NSDataWritingAtomic error:nil];
            return;
        }
        // Atomic creation without overwriting. NSData cannot combine those options in a single write.
        NSURL *temporary = [target.URLByDeletingLastPathComponent URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
        if (![data writeToURL:temporary options:NSDataWritingWithoutOverwriting error:nil]) return;
        saved = current() && [NSFileManager.defaultManager moveItemAtURL:temporary toURL:target error:nil];
        if (!saved) [NSFileManager.defaultManager removeItemAtURL:temporary error:nil];
    }];
    return saved;
}
