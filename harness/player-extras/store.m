#import "Shared/PlayerExtras/JournalStore.h"
#import "../harness-fail.h"

int main(int argc, const char **argv) {
    @autoreleasepool {
        NSURL *root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        NSURL *file = [root URLByAppendingPathComponent:@"journal.plist"];
        NSURL *other = [root URLByAppendingPathComponent:@"other.plist"];
        NSDictionary *entry = @{@"id":NSUUID.UUID.UUIDString, @"uri":@"spotify:track:0000000000000000000001",
            @"artist":@"Test", @"title":@"Song", @"date":NSDate.date, @"text":@"Test note", @"seconds":@9.5};
        HARNESS_CHECK(SGJournalRead(file).count == 0);
        HARNESS_CHECK(SGJournalChange(file, nil, entry).count == 1);
        HARNESS_CHECK(SGJournalRead(other).count == 0);
        HARNESS_CHECK(!SGJournalChange(file, nil, entry));
        NSMutableDictionary *edited = [entry mutableCopy];
        edited[@"text"] = @"Updated";
        HARNESS_CHECK(SGJournalChange(file, entry, edited).count == 1);
        HARNESS_CHECK(!SGJournalChange(file, entry, nil));
        HARNESS_CHECK([SGJournalRead(file).firstObject isEqual:edited]);
        NSMutableDictionary *album = [entry mutableCopy];
        album[@"id"] = NSUUID.UUID.UUIDString;
        album[@"uri"] = @"spotify:album:0000000000000000000002";
        HARNESS_CHECK(!SGJournalChange(file, nil, album));
        [album removeObjectForKey:@"seconds"];
        HARNESS_CHECK(SGJournalChange(file, nil, album).count == 2);
        HARNESS_CHECK(SGJournalChange(file, edited, nil).count == 1);
        HARNESS_CHECK([SGJournalRead(file).firstObject isEqual:album]);
        HARNESS_CHECK([@"bad file" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        HARNESS_CHECK(!SGJournalChange(file, nil, edited));
        HARNESS_CHECK([[NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil] isEqual:@"bad file"]);
        puts("Private music journal storage checks passed");
    }
}
