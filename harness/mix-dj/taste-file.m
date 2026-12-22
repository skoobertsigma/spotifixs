#import "../harness-fail.h"
#import "Shared/MixDJ/MixDJTasteFile.h"

int main(void) {
    @autoreleasepool {
        NSFileManager *files = NSFileManager.defaultManager;
        NSUUID *identity = NSUUID.UUID;
        NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
            URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
        HARNESS_CHECK([files createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil]);
        NSURL *file = [folder URLByAppendingPathComponent:SGMixDJTasteFileName(identity)];
        NSString *artist = @"0123456789abcdef0123456789abcdef", *track = @"spotify:track:0123456789abcdefghijkl";
        NSNumber *now = @(NSDate.date.timeIntervalSince1970);
        NSDictionary *entry = @{@"n": @"Artist", @"t": now, @"s": @(-3), @"k": @[now], @"ban": now, @"bc": @3};
        NSDictionary *memory = @{@"artists": @{artist: entry}, @"songs": @{track: @{@"t": now, @"s": @1.5}}};
        NSDictionary *empty = @{@"artists": @{}, @"songs": @{}};
        BOOL (^current)(void) = ^BOOL { return YES; };
        BOOL (^cancelled)(void) = ^BOOL { return NO; };

        HARNESS_CHECK(!SGMixDJTasteFileWrite(folder, identity, memory, YES, cancelled));
        HARNESS_CHECK(![files fileExistsAtPath:file.path]);
        HARNESS_CHECK(SGMixDJTasteFileWrite(folder, identity, empty, YES, current));
        HARNESS_CHECK(!SGMixDJTasteFileRead(file));
        HARNESS_CHECK(SGMixDJTasteFileWrite(folder, identity, memory, NO, current));
        HARNESS_CHECK([SGMixDJTasteFileRead(file) isEqual:memory]);
        HARNESS_CHECK(!SGMixDJTasteFileWrite(folder, identity, empty, YES, current));
        HARNESS_CHECK(!SGMixDJTasteFileWrite(folder, identity, empty, NO, cancelled));

        NSMutableDictionary *extra = [memory mutableCopy];
        extra[@"apiKey"] = @"not a preference";
        HARNESS_CHECK(!SGMixDJTasteFileWrite(folder, identity, extra, NO, current));
        HARNESS_CHECK([SGMixDJTasteFileRead(file) isEqual:memory]);
        NSData *original = [NSData dataWithContentsOfURL:file];
        NSMutableDictionary *archive = [[NSJSONSerialization JSONObjectWithData:original options:0 error:nil] mutableCopy];
        HARNESS_CHECK(archive.count == 3 && [archive[@"memory"] isEqual:memory]);
        for (NSDictionary *bad in @[extra, @{@"artists": @[], @"songs": @{}},
                                    @{@"artists": @{@"bad": entry}, @"songs": @{}},
                                    @{@"artists": @{}, @"songs": @{@"spotify:episode:x": entry}},
                                    @{@"artists": @{}, @"songs": @{track: @{@"s": @YES, @"t": now}}},
                                    @{@"artists": @{}, @"songs": @{track: @{@"s": @100, @"t": now}}},
                                    @{@"artists": @{artist: @{@"s": @0, @"t": now, @"k": @[@1,@2,@3,@4,@5,@6]}}, @"songs": @{}},
                                    @{@"artists": @{artist: @{@"s": @0, @"t": now, @"token": @"other"}}, @"songs": @{}}]) {
            archive[@"memory"] = bad;
            HARNESS_CHECK([[NSJSONSerialization dataWithJSONObject:archive options:0 error:nil] writeToURL:file atomically:YES]);
            HARNESS_CHECK(!SGMixDJTasteFileRead(file));
        }
        archive[@"memory"] = memory;
        archive[@"id"] = NSUUID.UUID.UUIDString;
        NSData *other = [NSJSONSerialization dataWithJSONObject:archive options:0 error:nil];
        HARNESS_CHECK([other writeToURL:file atomically:YES]);
        HARNESS_CHECK(!SGMixDJTasteFileWrite(folder, identity, empty, NO, current));
        HARNESS_CHECK([[NSData dataWithContentsOfURL:file] isEqual:other]);
        archive[@"format"] = @"future-version";
        HARNESS_CHECK([[NSJSONSerialization dataWithJSONObject:archive options:0 error:nil] writeToURL:file atomically:YES]);
        HARNESS_CHECK(!SGMixDJTasteFileRead(file));
        HARNESS_CHECK([[NSMutableData dataWithLength:1024 * 1024 + 1] writeToURL:file atomically:YES]);
        HARNESS_CHECK(!SGMixDJTasteFileRead(file));
        HARNESS_CHECK([files removeItemAtURL:file error:nil]);
        HARNESS_CHECK(!SGMixDJTasteFileWrite(folder, identity, empty, NO, current));
        HARNESS_CHECK([files removeItemAtURL:folder error:nil]);
    }
    return 0;
}
