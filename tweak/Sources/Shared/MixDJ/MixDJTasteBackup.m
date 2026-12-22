#import "MixDJTasteBackup.h"
#import "MixDJTaste.h"
#import "MixDJTasteFile.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import <stdatomic.h>

// Only taste changes schedule work. No playback timer, directory scan or background assertion.
static dispatch_queue_t backupQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("Echo.DJ.memory", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    });
    return queue;
}

static NSDictionary *destination(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJTasteFiles];
}

static void setDestination(NSDictionary *state) {
    SGPrefsWriteUnmemoized(^{
        if (state) [NSUserDefaults.standardUserDefaults setObject:state forKey:SGKeyMixDJTasteFiles];
        else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyMixDJTasteFiles];
    });
}

static NSUUID *identityOf(NSDictionary *state) {
    NSString *value = state[@"id"];
    return [value isKindOfClass:NSString.class] ? [[NSUUID alloc] initWithUUIDString:value] : nil;
}

// Invalidate delayed writes and Files requests already waiting for coordination on reset, stop or restore.
static atomic_ulong generation;
static NSUInteger changes;
static NSString *opening;

void SGMixDJTasteBackupStop(void) {
    ++generation;
    opening = nil;
    setDestination(nil);
}

static NSString *backupTitle(void) { return SGL(@"settings.mixdj.backup.title", @"DJ memory backup"); }
static NSString *failed(void) { return SGL(@"settings.mixdj.backup.failed", @"Couldn’t save the backup. Check folder access or choose another folder."); }

static NSString *lastSaved(NSDictionary *state) {
    if (![state[@"saved"] isKindOfClass:NSDate.class] || !identityOf(state)) return nil;
    NSString *date = [NSDateFormatter localizedStringFromDate:state[@"saved"] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
    return [NSString stringWithFormat:@"%@\n%@", SGMixDJTasteFileName(identityOf(state)),
            [NSString stringWithFormat:SGL(@"settings.mixdj.backup.saved", @"Last saved %@"), date]];
}

static void alertOn(UIViewController *owner, UIAlertController *alert) {
    if (!owner.viewIfLoaded.window || owner.presentedViewController) return;
    SGPresentDark(alert);
    [owner presentViewController:alert animated:YES completion:nil];
}

static void showMessage(UIViewController *owner, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:backupTitle() message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleDefault handler:nil]];
    alertOn(owner, alert);
}

// Called on the utility queue. iOS includes the picker grant when a bookmark is made inside its security scope.
static NSData *save(NSURL *selection, NSDictionary *state, BOOL (^current)(void)) {
    NSData *bookmark = state[@"bookmark"];
    BOOL stale = NO;
    NSURL *folder = selection;
    if (!folder && [bookmark isKindOfClass:NSData.class])
        folder = [NSURL URLByResolvingBookmarkData:bookmark options:NSURLBookmarkResolutionWithoutUI relativeToURL:nil
                             bookmarkDataIsStale:&stale error:nil];
    if (!folder.isFileURL || ![folder startAccessingSecurityScopedResource]) return nil;
    @try {
        if (selection || stale)
            bookmark = [folder bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
        if (!bookmark.length || !current()) return nil;
        // Defaults returns an immutable snapshot. Never enumerate the live, mutable DJ dictionaries off main.
        NSDictionary *memory = [NSUserDefaults.standardUserDefaults dictionaryForKey:SGKeyMixDJTaste] ?: @{@"artists": @{}, @"songs": @{}};
        return SGMixDJTasteFileWrite(folder, identityOf(state), memory, selection != nil, current) ? bookmark : nil;
    } @finally {
        [folder stopAccessingSecurityScopedResource];
    }
}

static void schedule(NSURL *selection, NSDictionary *state, void (^done)(BOOL)) {
    unsigned long ticket = ++generation;
    NSUInteger before = changes;
    BOOL (^current)(void) = ^BOOL {
        return ticket == generation && [state[@"id"] isEqual:destination()[@"id"]];
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, selection ? 0 : 20 * NSEC_PER_SEC), backupQueue(), ^{
        if (!current()) return;
        NSData *bookmark = save(selection, state, current);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!current()) return;
            if (bookmark) {
                setDestination(@{@"id": state[@"id"], @"bookmark": bookmark, @"saved": NSDate.date});
                // A pick may have landed during first setup, before a reusable bookmark existed.
                if (changes != before) SGMixDJTasteBackupChanged();
            } else if (selection) {
                SGMixDJTasteBackupStop();
            } else {
                // A missing provider or lost permission should not wake Files again on every track.
                NSMutableDictionary *paused = [state mutableCopy];
                paused[@"paused"] = @YES;
                setDestination(paused);
            }
            if (done) done(bookmark != nil);
        });
    });
}

void SGMixDJTasteBackupChanged(void) {
    changes++;
    NSDictionary *state = destination();
    if (![state[@"bookmark"] isKindOfClass:NSData.class] || state[@"paused"] || !identityOf(state)) return;
    if (!state[@"pending"]) {
        NSMutableDictionary *pending = [state mutableCopy];
        pending[@"pending"] = @YES;
        setDestination(pending);
        state = pending;
    }
    schedule(nil, state, nil);
}

void SGMixDJTasteBackupResume(void) {
    // If iOS ended the session during the debounce, finish on the next use of the DJ.
    if (destination()[@"pending"]) SGMixDJTasteBackupChanged();
}

static void confirmRestore(UIViewController *owner, NSString *name, NSDictionary *memory, void (^reload)(void)) {
    if (!memory) {
        showMessage(owner, SGL(@"settings.mixdj.backup.invalid", @"Couldn’t read this backup. Choose an Echo DJ memory file with saved preferences."));
        return;
    }
    NSString *warning = SGL(@"settings.mixdj.backup.replace", @"This replaces learned preferences and exclusions on this iPhone. Automatic backups will stop. Existing files stay in Files.");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.backup.confirm", @"Replace the DJ’s memory?")
        message:[NSString stringWithFormat:@"%@\n\n%@", warning, name] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.backup.restore", @"Restore from Files") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) {
            // Apply exactly the validated snapshot the listener approved, with no second read from Files.
            SGMixDJTasteRestore(memory);
            reload();
        }]];
    alertOn(owner, alert);
}

@interface SGMixDJTastePicker : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic, copy) void (^reload)(void);
@property (nonatomic) BOOL restoring;
@end

@implementation SGMixDJTastePicker
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url.isFileURL) return;
    void (^picked)(void) = ^{
        if (self.restoring) {
            dispatch_async(backupQueue(), ^{
                BOOL scoped = [url startAccessingSecurityScopedResource];
                NSDictionary *memory = scoped ? SGMixDJTasteFileRead(url) : nil;
                if (scoped) [url stopAccessingSecurityScopedResource];
                dispatch_async(dispatch_get_main_queue(), ^{ confirmRestore(self.owner, url.lastPathComponent, memory, self.reload); });
            });
        } else {
            NSDictionary *state = @{@"id": NSUUID.UUID.UUIDString};
            opening = state[@"id"];
            setDestination(state);
            schedule(url, state, ^(BOOL saved) {
                opening = nil;
                self.reload();
                showMessage(self.owner, saved ? lastSaved(destination()) : failed());
            });
        }
    };
    if (self.owner.presentedViewController == controller) [controller dismissViewControllerAnimated:YES completion:picked];
    else picked();
}
@end

static void pick(UIViewController *owner, BOOL restoring, void (^reload)(void)) {
    SGMixDJTastePicker *delegate = [SGMixDJTastePicker new];
    delegate.owner = owner;
    delegate.reload = reload;
    delegate.restoring = restoring;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:restoring ? @[UTTypeJSON] : @[UTTypeFolder] asCopy:NO];
    picker.delegate = delegate;
    static char pickerKey;
    objc_setAssociatedObject(picker, &pickerKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGPresentDark(picker);
    [owner presentViewController:picker animated:YES completion:nil];
}

static BOOL paused(NSDictionary *state) {
    return state && ![opening isEqual:state[@"id"]] &&
        (state[@"paused"] || ![state[@"bookmark"] isKindOfClass:NSData.class] || !identityOf(state));
}

SGModRow *SGMixDJTasteBackupRow(void (^reload)(void)) {
    SGModRow *row = SGStatActionRow(backupTitle(),
        SGL(@"settings.mixdj.backup.hint", @"Automatically save what Echo learns to iCloud Drive or another Files folder."), ^NSString *{
            NSDictionary *state = destination();
            if ([opening isEqual:state[@"id"]]) return @"…";
            if (paused(state)) return SGL(@"settings.mixdj.backup.paused", @"Paused");
            return state ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        }, ^{
            NSDictionary *state = destination();
            NSMutableArray *parts = [NSMutableArray array];
            if (paused(state)) [parts addObject:failed()];
            NSString *saved = lastSaved(state);
            if (saved) [parts addObject:saved];
            [parts addObject:SGL(@"settings.mixdj.backup.privacy", @"Choose a private folder. Anyone with access can read artist names, song IDs, scores, skips and exclusions. API keys and other settings stay on this iPhone. Stopping leaves the file in Files.")];
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:backupTitle()
                message:[parts componentsJoinedByString:@"\n\n"] preferredStyle:UIAlertControllerStyleAlert];
            __weak UIViewController *owner = SGTopController();
            if (!state || paused(state))
                [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.backup.choose", @"Choose backup folder")
                    style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { pick(owner, NO, reload); }]];
            if (state)
                [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.backup.stop", @"Stop backups")
                    style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { SGMixDJTasteBackupStop(); reload(); }]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.backup.restore", @"Restore from Files")
                style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { pick(owner, YES, reload); }]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            alertOn(owner, alert);
        });
    return SGWithTile(row, @"icloud.and.arrow.up", UIColor.systemBlueColor);
}
