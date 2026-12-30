// Checks LocalAudioImport.m as the tweak compiles it: a taken name gets a number and is never overwritten,
// a copy leaves the original, only what Retrine imported is listed, and a delete touches only a listed file.
// Runs in a folder and a defaults suite of its own under the home it is given.
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "../harness-fail.h"
#import "../harness-wait.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdatomic.h>
#include <dlfcn.h>
#include <sys/stat.h>

static atomic_bool refuseNextStat;
int fstatat(int fd, const char *path, struct stat *info, int flags) {
    if ((!strcmp(path, "song 2.mp3") || !strcmp(path, "song.mp3")) && atomic_exchange(&refuseNextStat, false)) {
        errno = EIO;
        return -1;
    }
    // Match the SDK's fstatat declaration. On Intel the unsuffixed entry
    // point writes the legacy struct stat, so regular files look invalid.
    int (*realStat)(int, const char *, struct stat *, int) = dlsym(RTLD_NEXT, "fstatat" __DARWIN_SUF_64_BIT_INO_T);
    HARNESS_CHECK(realStat);
    return realStat(fd, path, info, flags);
}

static NSFileManager *files;

static NSURL *pageFolder;
static NSUserDefaults *pageStore;
static atomic_uint scans;
static BOOL holdNext;
static dispatch_block_t held;
static dispatch_group_t pickerWorkers;
static atomic_uint importBatches;
static NSArray<NSURL *> *expectedBatch;

static NSURL *workerFolder(void) {
    HARNESS_CHECK(!NSThread.isMainThread);
    return pageFolder;
}
static NSArray *scan(NSURL *folder, NSUserDefaults *store) {
    HARNESS_CHECK(!NSThread.isMainThread);
    scans++;
    return SGLocalAudioScanImportedNames(folder, pageStore);
}
static BOOL deleteName(NSString *name, NSURL *folder, NSUserDefaults *store) {
    HARNESS_CHECK(!NSThread.isMainThread);
    return SGLocalAudioDelete(name, folder, pageStore);
}
static NSArray *importFiles(NSArray *urls, NSURL *folder, NSUserDefaults *store, NSArray **failed) {
    HARNESS_CHECK(!NSThread.isMainThread);
    if (expectedBatch) {
        HARNESS_CHECK([urls isEqualToArray:expectedBatch]);
        importBatches++;
    }
    return SGLocalAudioImport(urls, folder, pageStore, failed);
}
static void schedule(dispatch_queue_t queue, dispatch_block_t block) {
    if (queue != dispatch_get_main_queue()) {
        if (pickerWorkers) dispatch_group_async(pickerWorkers, queue, block);
        else dispatch_async(queue, block);
        return;
    }
    dispatch_async(queue, ^{
        if (holdNext) { held = block; holdNext = NO; }
        else block();
    });
}

// Record the requested mode without presenting Files or changing UIKit at runtime.
static NSArray<UTType *> *requestedTypes;
static BOOL requestedCopy;
static UIModalPresentationStyle originalPickerStyle;
@interface UIDocumentPickerViewController (AudioHarness)
- (instancetype)initForAudioHarness:(NSArray<UTType *> *)types asCopy:(BOOL)copy;
@end
@implementation UIDocumentPickerViewController (AudioHarness)
- (instancetype)initForAudioHarness:(NSArray<UTType *> *)types asCopy:(BOOL)copy {
    requestedTypes = [types copy];
    requestedCopy = copy;
    self = [self initForOpeningContentTypes:types asCopy:copy];
    originalPickerStyle = self.modalPresentationStyle;
    return self;
}
@end

#define initForOpeningContentTypes initForAudioHarness
#define dispatch_async schedule
#define SGLocalAudioFolder workerFolder
#define SGLocalAudioScanImportedNames scan
#define SGLocalAudioImport importFiles
#define SGLocalAudioDelete deleteName
#import "Shared/LocalFiles/LocalAudioPage.m"
#undef SGLocalAudioDelete
#undef SGLocalAudioImport
#undef SGLocalAudioScanImportedNames
#undef SGLocalAudioFolder
#undef dispatch_async
#undef initForOpeningContentTypes

UIViewController *SGLocalOrganiserPage(void) { return [UIViewController new]; }
UIViewController *SGLocalDuplicatesPage(void) { return [UIViewController new]; }

static NSString *rendered, *failureMessage;
static UIDocumentPickerViewController *settingsPicker;
static NSUInteger ticks;
NSNotificationName const SGLocalMusicFilesDidChangeNotification = @"imports-changed";
@implementation SGPage
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    if ([controller isKindOfClass:UIDocumentPickerViewController.class]) {
        HARNESS_CHECK(!settingsPicker && [self isKindOfClass:SGLocalAudioSettingsPage.class]);
        settingsPicker = (id)controller;
        if (completion) completion();
        return;
    }
    HARNESS_CHECK([controller isKindOfClass:UIAlertController.class]);
}
@end
@implementation SGModSection @end
@implementation SGModRow @end
@implementation SGModPage
- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro sections:(NSArray *)sections footer:(NSString *)footer {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) _sections = sections;
    return self;
}
- (void)tick { HARNESS_CHECK(NSThread.isMainThread); ticks++; }
- (void)updateIntro:(NSString *)intro sections:(NSArray *)sections {}
- (void)refreshVisibility {}
- (void)revealRowTitled:(NSString *)title {}
@end
SGModRow *SGActionRow(NSString *title, NSString *subtitle, dispatch_block_t action) {
    SGModRow *row = [SGModRow new]; row.action = action; return row;
}
SGModRow *SGPageRow(NSString *title, UIViewController *(^page)(void)) {
    SGModRow *row = [SGModRow new]; row.page = page; return row;
}
SGModRow *SGWithSymbol(SGModRow *row, NSString *symbol) { return row; }
SGModRow *SGWithNew(SGModRow *row, NSString *identifier) { row.markedNewAs = identifier; return row; }
SGModSection *SGSection(NSString *title, NSArray *rows) {
    SGModSection *section = [SGModSection new]; section.rows = rows; return section;
}
SGModSection *SGNotedSection(NSString *title, NSArray *rows, NSString *footer) { return SGSection(title, rows); }
static NSUInteger libraryVisits;
UIViewController *SGLocalMusicLibraryPage(BOOL allSongs) {
    HARNESS_CHECK(allSongs == (libraryVisits == 1));
    ++libraryVisits;
    return nil;
}
UIViewController *SGTopController(void) { return nil; }
void SGPresentDark(UIViewController *page) {}
NSString *SGL(NSString *key, NSString *english) { return [english isEqual:@"None"] ? @"없음" : english; }
UIView *SGNote(NSString *text) { return nil; }
void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom) {}
void SGInsetForBars(UITableView *table) {}
UIColor *SGGrey(void) { return nil; }
NSDictionary *SGLocalFileTags(NSString *uri) { return @{}; }
UIListContentConfiguration *SGPrepareCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbol) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title;
    content.secondaryText = subtitle;
    return content;
}
UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) { return [UITableViewCell new]; }
void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbol) {
    HARNESS_CHECK(NSThread.isMainThread);
    rendered = title;
}
void SGPresentInformation(UIViewController *page, NSString *title, NSString *message) {
    HARNESS_CHECK(NSThread.isMainThread);
    failureMessage = message;
}

static void put(NSURL *url, NSString *text) {
    HARNESS_CHECK([text writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil]);
}

static NSString *text(NSURL *url) {
    return [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil];
}

static NSURL *makeDirectory(NSURL *parent, NSString *name) {
    NSURL *url = [parent URLByAppendingPathComponent:name isDirectory:YES];
    HARNESS_CHECK([files createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil]);
    return url;
}

#define EXPECT_EQ(actual, expected) do { id a = (actual), e = (expected); \
    if (!(a == e || [a isEqual:e])) HARNESS_FAIL(@"%s = %@, expected %@", #actual, a, e); } while (0)

static NSString *rowTitle(SGImportedAudioPage *page, NSIndexPath *path) {
    rendered = nil;
    [page tableView:page.tableView cellForRowAtIndexPath:path];
    return rendered;
}

static dispatch_block_t swipe(SGImportedAudioPage *page, NSIndexPath *path, BOOL expected, NSUInteger *answers) {
    UIContextualAction *action = [page tableView:page.tableView trailingSwipeActionsConfigurationForRowAtIndexPath:path].actions.firstObject;
    HARNESS_CHECK(action);
    __block void (^confirm)(UIAlertAction *);
    Method factory = class_getClassMethod(UIAlertAction.class, @selector(actionWithTitle:style:handler:));
    IMP original = method_getImplementation(factory);
    IMP intercept = imp_implementationWithBlock(^id(id cls, NSString *title, UIAlertActionStyle style, void (^handler)(UIAlertAction *)) {
        if (style == UIAlertActionStyleDestructive) confirm = handler;
        return ((id (*)(id, SEL, NSString *, UIAlertActionStyle, id))original)(cls, method_getName(factory), title, style, handler);
    });
    method_setImplementation(factory, intercept);
    action.handler(action, page.view, ^(BOOL done) {
        HARNESS_CHECK(NSThread.isMainThread && done == expected);
        (*answers)++;
    });
    method_setImplementation(factory, original);
    imp_removeBlock(intercept);
    HARNESS_CHECK(confirm);
    return ^{ confirm(nil); };
}

@interface SGReviewTestPicker : SGAudioPicker
@property (nonatomic, strong) SGLocalImportReviewPage *review;
@end
@implementation SGReviewTestPicker
- (void)showReview:(SGLocalImportReviewPage *)review afterPicker:(UIDocumentPickerViewController *)picker {
    self.review = review;
    [review loadViewIfNeeded];
}
@end

static void pickAndConfirm(NSArray<NSURL *> *urls) {
    SGReviewTestPicker *picker = [SGReviewTestPicker new];
    picker.mode = SGLocalAudioReviewFiles;
    [picker documentPicker:(id)[NSObject new] didPickDocumentsAtURLs:urls];
    HARNESS_AWAIT(picker.review.songs != nil);
    HARNESS_CHECK(picker.review.songs.count == urls.count && picker.review.selection.count == urls.count);
    [picker.review confirmImport];
}

@interface SGPickerHostView : UIView
@property (nonatomic) BOOL attached;
@property (nonatomic) NSUInteger windowChecks;
@end
@implementation SGPickerHostView
- (UIWindow *)window { self.windowChecks++; return self.attached ? (id)self : nil; }
@end

@interface SGPickerHost : UIViewController
@property (nonatomic, strong) SGPickerHostView *surface;
@property (nonatomic, strong) UIViewController *modal;
@property (nonatomic) NSUInteger modalChecks;
@property (nonatomic, strong) SGLocalImportReviewPage *review;
@end
@implementation SGPickerHost
- (UIView *)viewIfLoaded { return self.surface; }
- (UIViewController *)presentedViewController { self.modalChecks++; return self.modal; }
- (void)presentViewController:(UIViewController *)page animated:(BOOL)animated completion:(void (^)(void))completion {
    HARNESS_CHECK(NSThread.isMainThread && self.viewIfLoaded.window && !self.modal && !self.review);
    HARNESS_CHECK([page isKindOfClass:UINavigationController.class]);
    self.review = (id)((UINavigationController *)page).topViewController;
    HARNESS_CHECK([self.review isKindOfClass:SGLocalImportReviewPage.class]);
    if (completion) completion();
}
@end

@interface SGClosingPicker : UIDocumentPickerViewController
@property (nonatomic) BOOL closing;
@end
@implementation SGClosingPicker
- (BOOL)isBeingDismissed { return self.closing; }
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return nil; }
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    HARNESS_FAIL(@"Files was already dismissing");
}
@end

static void directImportChecks(NSURL *root) {
    NSString *suite = @"retrine.local-audio-batch-check";
    pageStore = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [pageStore removePersistentDomainForName:suite];
    pageFolder = makeDirectory(root, @"batch");
    NSURL *source = makeDirectory(root, @"audio");
    NSURL *mp3 = [source URLByAppendingPathComponent:@"Drill Remix.mp3"];
    NSURL *m4a = [source URLByAppendingPathComponent:@"Track.m4a"];
    NSURL *missing = [source URLByAppendingPathComponent:@"missing.mp3"];
    put(mp3, @"MP3");
    put(m4a, @"M4A");
    put([pageFolder URLByAppendingPathComponent:mp3.lastPathComponent], @"Already here");

    // Open must import the batch even when a review or result alert cannot appear.
    SGPickerHost *host = [SGPickerHost new];
    host.surface = [SGPickerHostView new];
    UIViewController *other = [UIViewController new];
    host.modal = other;
    UIDocumentPickerViewController *picker = audioPicker(host, SGLocalAudioImportFiles);
    EXPECT_EQ(requestedTypes, @[UTTypeAudio]);
    HARNESS_CHECK(requestedCopy && picker.allowsMultipleSelection && picker.delegate);
    HARNESS_CHECK(picker.modalPresentationStyle == originalPickerStyle);
    __block NSUInteger changes = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:SGLocalMusicFilesDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            HARNESS_CHECK(NSThread.isMainThread);
            changes++;
        }];
    pickerWorkers = dispatch_group_create();
    expectedBatch = @[mp3, m4a];
    [picker.delegate documentPicker:picker didPickDocumentsAtURLs:@[mp3, missing, m4a]];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [picker.delegate documentPicker:picker didPickDocumentAtURL:mp3];
#pragma clang diagnostic pop
    // Wait for both callbacks' workers and their main-queue completions before counting.
    __block BOOL drained = NO;
    dispatch_group_notify(pickerWorkers, dispatch_get_main_queue(), ^{ drained = YES; });
    HARNESS_AWAIT(drained && changes);
    expectedBatch = nil;
    pickerWorkers = nil;
    [center removeObserver:observer];
    HARNESS_CHECK(importBatches == 1 && changes == 1 && !host.review && host.modal == other);
    EXPECT_EQ(SGLocalAudioImportedNames(pageFolder, pageStore), (@[@"Drill Remix 2.mp3", @"Track.m4a"]));
    EXPECT_EQ(text([pageFolder URLByAppendingPathComponent:@"Drill Remix 2.mp3"]), @"MP3");
    EXPECT_EQ(text([pageFolder URLByAppendingPathComponent:m4a.lastPathComponent]), @"M4A");
    EXPECT_EQ(text([pageFolder URLByAppendingPathComponent:mp3.lastPathComponent]), @"Already here");
    EXPECT_EQ(text(mp3), @"MP3");
    EXPECT_EQ(text(m4a), @"M4A");
    [pageStore removePersistentDomainForName:suite];
    puts("audio picker: direct batch, missing file, name collision and single notification passed");
}

@interface SGAudioTestProvider : NSItemProvider
@property (nonatomic, strong) UTType *audioType;
@property (nonatomic, copy) NSString *suggestion;
@property (nonatomic, strong) NSURL *temporaryFile;
@property (atomic) BOOL finished;
@end
@implementation SGAudioTestProvider
- (NSArray<NSString *> *)registeredTypeIdentifiers { return @[self.audioType.identifier]; }
- (NSString *)suggestedName { return self.suggestion; }
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)type completionHandler:(void (^)(NSURL *, NSError *))done {
    HARNESS_CHECK([self.audioType conformsToType:UTTypeAudio] && [type isEqual:self.audioType.identifier]);
    NSProgress *progress = [NSProgress progressWithTotalUnitCount:1];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *file = self.temporaryFile;
        done(file, file ? nil : [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadNoSuchFileError userInfo:nil]);
        // Files discards this representation as soon as the callback returns.
        if (file) HARNESS_CHECK([files removeItemAtURL:file error:nil]);
        progress.completedUnitCount = 1;
        self.finished = YES;
    });
    return progress;
}
@end

static SGAudioTestProvider *audioProvider(UTType *type, NSString *name, NSURL *file) {
    SGAudioTestProvider *provider = [SGAudioTestProvider new];
    provider.audioType = type;
    provider.suggestion = name;
    provider.temporaryFile = file;
    if (file) put(file, name);
    return provider;
}

static void providerChecks(NSURL *root) {
    NSString *suite = @"retrine.local-audio-provider-check";
    pageStore = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [pageStore removePersistentDomainForName:suite];
    pageFolder = makeDirectory(root, @"provider-imports");
    SGAudioTestProvider *mp3 = audioProvider(UTTypeMP3, @"Provider.mp3", [root URLByAppendingPathComponent:@"temp1.mp3"]);
    SGAudioTestProvider *m4a = audioProvider(UTTypeMPEG4Audio, @"B.m4a", [root URLByAppendingPathComponent:@"temp2.m4a"]);
    SGAudioTestProvider *missing = audioProvider(UTTypeMP3, @"missing.mp3", nil);
    SGAudioTestProvider *other = audioProvider(UTTypePlainText, @"notes.txt", nil);
    __block NSUInteger changes = 0;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    id observer = [center addObserverForName:SGLocalMusicFilesDidChangeNotification object:nil queue:nil
        usingBlock:^(NSNotification *note) {
            HARNESS_CHECK(NSThread.isMainThread);
            changes++;
        }];
    importAudioProviders(nil, @[mp3, other, missing, m4a]);
    HARNESS_AWAIT(changes && mp3.finished && m4a.finished && missing.finished);
    [center removeObserver:observer];
    HARNESS_CHECK(changes == 1 && !other.finished);
    NSArray *names = SGLocalAudioImportedNames(pageFolder, pageStore);
    HARNESS_CHECK(names.count == 2 && [names containsObject:@"Provider.mp3"] && [names containsObject:@"B.m4a"]);
    for (NSString *name in names) EXPECT_EQ(text([pageFolder URLByAppendingPathComponent:name]), name);
    [pageStore removePersistentDomainForName:suite];
    puts("audio providers: temporary files, suggested names, missing file and non-audio filtering passed");
}

static void pickerChecks(NSURL *song) {
    SGPickerHost *host = [SGPickerHost new];
    SGPickerHostView *view = [SGPickerHostView new];
    host.surface = view;
    UIDocumentPickerViewController *audio = audioPicker(host, SGLocalAudioReviewFiles);
    EXPECT_EQ(requestedTypes, @[UTTypeAudio]);
    HARNESS_CHECK(requestedCopy && audio.allowsMultipleSelection && audio.delegate);
    UIDocumentPickerViewController *folder = audioPicker(host, SGLocalAudioReviewFolder);
    EXPECT_EQ(requestedTypes, @[UTTypeFolder]);
    HARNESS_CHECK(!requestedCopy && !folder.allowsMultipleSelection && folder.delegate);

    // Files can begin dismissal without a coordinator, then detach before the host returns.
    SGClosingPicker *picker = [[SGClosingPicker alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
    host.modal = picker;
    picker.closing = YES;
    [audio.delegate documentPicker:picker didPickDocumentsAtURLs:@[song]];
    NSUInteger checks = host.modalChecks;
    HARNESS_AWAIT(host.modalChecks > checks);
    HARNESS_CHECK(!host.review);
    picker.closing = NO;
    checks = host.modalChecks;
    HARNESS_AWAIT(host.modalChecks > checks);
    host.modal = nil;
    NSUInteger windows = view.windowChecks;
    HARNESS_AWAIT(view.windowChecks > windows);
    HARNESS_CHECK(!host.review);
    view.attached = YES;
    HARNESS_AWAIT(host.review);
    // A different modal must not be dismissed or covered by a late answer.
    UIViewController *other = [UIViewController new];
    host.modal = other;
    checks = host.modalChecks;
    [folder.delegate documentPicker:folder didPickDocumentsAtURLs:@[song.URLByDeletingLastPathComponent]];
    HARNESS_AWAIT(host.modalChecks > checks);
    HARNESS_CHECK(host.modal == other);
    view.attached = NO;
    [host.review loadViewIfNeeded];
    HARNESS_AWAIT(host.review.songs != nil);
    HARNESS_CHECK(host.review.songs.count == 1);
    [host.review cancelImport];

    // A compatibility delegate can deliver the same pick through both selectors.
    SGReviewTestPicker *legacy = [SGReviewTestPicker new];
    legacy.mode = SGLocalAudioReviewFiles;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    [legacy documentPicker:audio didPickDocumentAtURL:song];
#pragma clang diagnostic pop
    SGLocalImportReviewPage *first = legacy.review;
    [legacy documentPicker:audio didPickDocumentsAtURLs:@[song]];
    HARNESS_CHECK(first && first == legacy.review);
    [first cancelImport];
    puts("audio picker: copy mode, folder mode, delayed return to the host and single review passed");
}

static void reviewChecks(NSURL *root) {
    NSURL *folder = makeDirectory(root, @"review");
    NSURL *a = [folder URLByAppendingPathComponent:@"01.flac"];
    NSURL *b = [folder URLByAppendingPathComponent:@"02.mp3"];
    NSURL *c = [folder URLByAppendingPathComponent:@"03.m4a"];
    put(b, @"two");
    put(c, @"three");
    put([folder URLByAppendingPathComponent:@"notes.txt"], @"not audio");
    put([folder URLByAppendingPathComponent:@".hidden.mp3"], @"hidden");
    HARNESS_CHECK([files createSymbolicLinkAtURL:[folder URLByAppendingPathComponent:@"alias.mp3"] withDestinationURL:b error:nil]);
    // FLAC comment and front-picture blocks. No audio samples are needed.
    NSArray *fields = @[@"TITLE=Intro", @"ALBUM=Set", @"ARTIST=Test", @"TRACKNUMBER=01/03", @"DISCNUMBER=2"];
    uint32_t words[] = {0, CFSwapInt32HostToLittle((uint32_t)fields.count)};
    NSMutableData *tags = [NSMutableData dataWithBytes:words length:sizeof(words)];
    for (NSString *field in fields) {
        NSData *bytes = [field dataUsingEncoding:NSUTF8StringEncoding];
        uint32_t length = CFSwapInt32HostToLittle((uint32_t)bytes.length);
        [tags appendBytes:&length length:4];
        [tags appendData:bytes];
    }
    NSMutableData *flac = [NSMutableData dataWithBytes:"fLaC" length:4];
    uint32_t header = CFSwapInt32HostToBig(0x04000000 | (uint32_t)tags.length);
    [flac appendBytes:&header length:4];
    [flac appendData:tags];
    uint32_t cover[] = {CFSwapInt32HostToBig(0x86000024), CFSwapInt32HostToBig(3), 0, 0, 0, 0, 0, 0, CFSwapInt32HostToBig(4), 0};
    [flac appendBytes:cover length:sizeof(cover)];
    HARNESS_CHECK([flac writeToURL:a atomically:YES]);
    __block NSUInteger copies = 0;
    __block BOOL done = NO;
    SGLocalImportReviewPage *(^review)(void) = ^{
        SGLocalImportReviewPage *page = [[SGLocalImportReviewPage alloc] initWithURLs:@[folder, a]
            copyFile:^BOOL(NSURL *url) {
                HARNESS_CHECK(!NSThread.isMainThread && [url.lastPathComponent isEqual:a.lastPathComponent]);
                copies++;
                return YES;
            } finished:^(NSUInteger count, NSArray *failed) {
                HARNESS_CHECK(NSThread.isMainThread && count == 1 && copies == 1);
                EXPECT_EQ(failed, (@[@"03.m4a"]));
                done = YES;
            }];
        [page loadViewIfNeeded];
        HARNESS_AWAIT(page.songs != nil);
        return page;
    };
    SGLocalImportReviewPage *page = review();
    HARNESS_CHECK(!copies && page.songs.count == 3 && page.selection.count == 3);
    SGLocalMusicSong *first = page.songs.firstObject;
    HARNESS_CHECK([first.title isEqual:@"Intro"] && [first.artist isEqual:@"Test"] && [first.album isEqual:@"Set"]);
    HARNESS_CHECK(first.track == 1 && first.disc == 2 && first.artwork.pictureRange.length == 4);
    [page cancelImport];
    [page confirmImport];
    HARNESS_CHECK(!copies && !done);
    page = review();
    NSIndexPath *all = [NSIndexPath indexPathForRow:0 inSection:0];
    [page tableView:page.tableView didSelectRowAtIndexPath:all];
    HARNESS_CHECK(!page.selection.count);
    [page tableView:page.tableView didSelectRowAtIndexPath:all];
    [page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
    HARNESS_CHECK(page.selection.count == 2 && ![page.selection containsIndex:1]);
    put(c, @"changed after review");
    [page confirmImport];
    [page confirmImport];
    HARNESS_AWAIT(done);
    puts("Import review: metadata, cover, folder filtering, cancellation, selection and partial copy passed");
}

static void pageChecks(NSURL *root, NSURL *picked, NSUserDefaults *store) {
    pageStore = store;
    pageFolder = makeDirectory(root, @"page");
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    SGModPage *settings = (id)SGLocalFilesSettingsPage();
    for (SGModRow *entry in settings.sections.firstObject.rows) entry.page();
    HARNESS_CHECK(libraryVisits == 2);
    SGModRow *row = settings.sections[1].rows.firstObject;
    [settings loadViewIfNeeded];
    NSArray<SGModRow *> *actions = settings.sections[2].rows;
    SGLocalAudioImportMode modes[] = {SGLocalAudioImportFiles, SGLocalAudioReviewFiles, SGLocalAudioReviewFolder};
    HARNESS_CHECK(actions.count == 4 && actions.lastObject.action);
    SGAudioPicker *direct = nil;
    for (NSUInteger i = 0; i < sizeof(modes) / sizeof(modes[0]); i++) {
        HARNESS_CHECK(actions[i].action);
        actions[i].action();
        BOOL folder = modes[i] == SGLocalAudioReviewFolder;
        EXPECT_EQ(requestedTypes, @[folder ? UTTypeFolder : UTTypeAudio]);
        HARNESS_CHECK(requestedCopy == !folder && settingsPicker.allowsMultipleSelection == !folder);
        SGAudioPicker *delegate = (id)settingsPicker.delegate;
        HARNESS_CHECK([delegate isKindOfClass:SGAudioPicker.class] && delegate.presenter == settings && delegate.mode == modes[i]);
        if (!folder) HARNESS_CHECK(settingsPicker.modalPresentationStyle == originalPickerStyle);
        if (modes[i] == SGLocalAudioImportFiles) direct = delegate;
        else HARNESS_CHECK(delegate != direct);
        settingsPicker = nil;
    }
    NSURL *offline = [root URLByAppendingPathComponent:@"page-offline"];
    HARNESS_CHECK([files moveItemAtURL:pageFolder toURL:offline error:nil]);
    holdNext = YES;
    [settings viewDidAppear:NO];
    HARNESS_AWAIT(held != nil);
    held(); held = nil;
    HARNESS_CHECK(!row.value());
    HARNESS_CHECK([files moveItemAtURL:offline toURL:pageFolder error:nil]);
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    HARNESS_CHECK(!row.value());
    NSURL *a = [picked URLByAppendingPathComponent:@"song.mp3"], *b = [picked URLByAppendingPathComponent:@"fresh.m4a"];
    pickAndConfirm(@[a, b]);
    HARNESS_AWAIT([row.value() isEqual:@"2"]);
    held(); held = nil;
    unsigned before = scans;
    for (int i = 0; i < 20; i++) EXPECT_EQ(row.value(), @"2");
    HARNESS_CHECK(scans == before);
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    [settings viewDidDisappear:NO];
    NSUInteger visibleTicks = ticks;
    held(); held = nil;
    HARNESS_CHECK(ticks == visibleTicks);

    SGImportedAudioPage *page = (id)row.page();
    [page loadViewIfNeeded];
    [page viewDidAppear:NO];
    HARNESS_CHECK(![page tableView:page.tableView numberOfRowsInSection:0]);
    HARNESS_AWAIT([page tableView:page.tableView numberOfRowsInSection:0] == 2);
    NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
    before = scans;
    for (int i = 0; i < 10; i++) EXPECT_EQ(rowTitle(page, first), @"song.mp3");
    HARNESS_CHECK(scans == before);
    static NSUInteger answers;
    dispatch_block_t confirm = swipe(page, [NSIndexPath indexPathForRow:1 inSection:0], YES, &answers);
    HARNESS_CHECK(SGLocalAudioDelete(@"song.mp3", pageFolder, store));
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT([rowTitle(page, first) isEqual:@"fresh.m4a"]);
    confirm();
    HARNESS_AWAIT(answers && [rowTitle(page, first) isEqual:@"No imported files"]);
    HARNESS_CHECK(answers == 1 && ![files fileExistsAtPath:[pageFolder URLByAppendingPathComponent:@"fresh.m4a"].path]);
    pickAndConfirm(@[a]);
    HARNESS_AWAIT([rowTitle(page, first) isEqual:@"song.mp3"]);
    refuseNextStat = YES;
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    held(); held = nil;
    HARNESS_CHECK(!refuseNextStat);
    EXPECT_EQ(rowTitle(page, first), @"song.mp3");
    pickAndConfirm(@[b]);
    HARNESS_AWAIT([page tableView:page.tableView numberOfRowsInSection:0] == 2);
    EXPECT_EQ(rowTitle(page, first), @"song.mp3");
    HARNESS_CHECK(SGLocalAudioDelete(@"fresh.m4a", pageFolder, store));
    puts("audio pages: failed open stays unknown; EIO preserves the verified row and the next scan recovers");
    holdNext = YES;
    [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_AWAIT(held != nil);
    NSURL *replacement = [pageFolder URLByAppendingPathComponent:@"song.mp3"];
    put(replacement, @"Someone else's file");
    swipe(page, first, NO, &answers)();
    HARNESS_AWAIT(answers == 2 && [rowTitle(page, first) isEqual:@"No imported files"]);
    held(); held = nil;
    EXPECT_EQ(rowTitle(page, first), @"No imported files");
    EXPECT_EQ(failureMessage, @"song.mp3");
    EXPECT_EQ(text(replacement), @"Someone else's file");
    [page viewDidDisappear:NO];
    [settings viewDidAppear:NO];
    HARNESS_AWAIT([row.value() isEqual:@"없음"]);
    [settings viewDidDisappear:NO];
    HARNESS_CHECK(answers == 2);
    puts("audio pages: worker-only scan/import/delete, snapshot rendering, stale and hidden completions, swipe identity and failure passed");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        files = NSFileManager.defaultManager;
        NSURL *root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        [files removeItemAtURL:root error:nil];
        NSURL *documents = makeDirectory(root, @"Documents");
        NSURL *picked = makeDirectory(root, @"picked");
        NSURL *other = makeDirectory(root, @"other");
        NSString *suite = @"retrine.local-audio-check";
        [NSUserDefaults.standardUserDefaults removePersistentDomainForName:suite];
        NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:suite];

        // Name numbering.
        EXPECT_EQ(SGLocalAudioNumberedName(@"a.mp3", 1), @"a.mp3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"a.mp3", 2), @"a 2.mp3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"a.mp3", 10), @"a 10.mp3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"a", 3), @"a 3");
        EXPECT_EQ(SGLocalAudioNumberedName(@"x.tar.gz", 2), @"x.tar 2.gz");

        // A file the user put there is never overwritten: the import takes the next number.
        put([documents URLByAppendingPathComponent:@"song.mp3"], @"USER");
        put([documents URLByAppendingPathComponent:@"keep.mp3"], @"USER KEEP");
        put([picked URLByAppendingPathComponent:@"song.mp3"], @"NEW ONE");
        put([picked URLByAppendingPathComponent:@"fresh.m4a"], @"FRESH");
        NSArray<NSString *> *failed = nil;
        NSArray<NSString *> *imported = SGLocalAudioImport(@[[picked URLByAppendingPathComponent:@"song.mp3"]], documents, store, &failed);
        EXPECT_EQ(imported, (@[@"song 2.mp3"]));
        EXPECT_EQ(failed, @[]);
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song.mp3"]), @"USER");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 2.mp3"]), @"NEW ONE");
        // Copy, never move.
        EXPECT_EQ(text([picked URLByAppendingPathComponent:@"song.mp3"]), @"NEW ONE");

        // The same file again, and two of one name in one pick, each get the next free number.
        put([other URLByAppendingPathComponent:@"song.mp3"], @"OTHER");
        imported = SGLocalAudioImport(@[[picked URLByAppendingPathComponent:@"song.mp3"], [other URLByAppendingPathComponent:@"song.mp3"],
                                        [picked URLByAppendingPathComponent:@"fresh.m4a"]], documents, store, &failed);
        EXPECT_EQ(imported, (@[@"song 3.mp3", @"song 4.mp3", @"fresh.m4a"]));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 3.mp3"]), @"NEW ONE");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 4.mp3"]), @"OTHER");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song.mp3"]), @"USER");

        // A file that cannot be copied is named, and the rest of the pick still comes in.
        imported = SGLocalAudioImport(@[[picked URLByAppendingPathComponent:@"missing.mp3"], [other URLByAppendingPathComponent:@"song.mp3"]],
                                      documents, store, &failed);
        EXPECT_EQ(failed, (@[@"missing.mp3"]));
        EXPECT_EQ(imported, (@[@"song 5.mp3"]));
        HARNESS_CHECK(![files fileExistsAtPath:[documents URLByAppendingPathComponent:@"missing.mp3"].path]);

        // Only what was imported is listed, never the user's own files.
        NSArray<NSString *> *expected = @[@"song 2.mp3", @"song 3.mp3", @"song 4.mp3", @"fresh.m4a", @"song 5.mp3"];
        NSArray *registry = [store arrayForKey:SGKeyLocalAudioImported];
        EXPECT_EQ([registry valueForKey:@"name"], expected);
        HARNESS_CHECK(SGLocalAudioIsImported(@"song 2.mp3", documents, store));
        HARNESS_CHECK(!SGLocalAudioIsImported(@"song.mp3", documents, store));
        HARNESS_CHECK(!SGLocalAudioIsImported(@"../song 2.mp3", documents, store));
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);
        NSURL *moved = [root URLByAppendingPathComponent:@"offline"];
        HARNESS_CHECK([files moveItemAtURL:documents toURL:moved error:nil]);
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), @[]);
        EXPECT_EQ([store arrayForKey:SGKeyLocalAudioImported], registry);
        HARNESS_CHECK([files moveItemAtURL:moved toURL:documents error:nil]);
        for (NSString *field in @[@"device", @"size"]) {
            NSMutableDictionary *invalid = [registry.firstObject mutableCopy];
            invalid[field] = @[];
            [store setObject:[[store arrayForKey:SGKeyLocalAudioImported] arrayByAddingObject:invalid] forKey:SGKeyLocalAudioImported];
        }
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);

        // A file the user removed leaves the list, in the defaults too.
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"song 3.mp3"] error:nil]);
        expected = @[@"song 2.mp3", @"song 4.mp3", @"fresh.m4a", @"song 5.mp3"];
        refuseNextStat = YES;
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[@"song 4.mp3", @"fresh.m4a", @"song 5.mp3"]));
        EXPECT_EQ([[store arrayForKey:SGKeyLocalAudioImported] valueForKey:@"name"], expected);
        refuseNextStat = YES;
        HARNESS_CHECK(!SGLocalAudioDelete(@"song 2.mp3", documents, store));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 2.mp3"]), @"NEW ONE");
        EXPECT_EQ([[store arrayForKey:SGKeyLocalAudioImported] valueForKey:@"name"], expected);
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);
        // A folder or a link under a listed name is not the imported file.
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"song 5.mp3"] error:nil]);
        makeDirectory(documents, @"song 5.mp3");
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"fresh.m4a"] error:nil]);
        HARNESS_CHECK([files createSymbolicLinkAtURL:[documents URLByAppendingPathComponent:@"fresh.m4a"] withDestinationURL:[documents URLByAppendingPathComponent:@"keep.mp3"] error:nil]);
        expected = @[@"song 2.mp3", @"song 4.mp3"];
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), expected);

        // Delete: only a listed file, and the user's own files stay.
        HARNESS_CHECK(!SGLocalAudioDelete(@"song.mp3", documents, store));
        HARNESS_CHECK(!SGLocalAudioDelete(@"keep.mp3", documents, store));
        HARNESS_CHECK(!SGLocalAudioDelete(@"../picked/song.mp3", documents, store));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song.mp3"]), @"USER");
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"keep.mp3"]), @"USER KEEP");
        EXPECT_EQ(text([picked URLByAppendingPathComponent:@"song.mp3"]), @"NEW ONE");
        HARNESS_CHECK(SGLocalAudioDelete(@"song 2.mp3", documents, store));
        HARNESS_CHECK(![files fileExistsAtPath:[documents URLByAppendingPathComponent:@"song 2.mp3"].path]);
        EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[@"song 4.mp3"]));
        EXPECT_EQ(text([documents URLByAppendingPathComponent:@"song 4.mp3"]), @"OTHER");
        // Deleting it twice finds it unlisted.
        HARNESS_CHECK(!SGLocalAudioDelete(@"song 2.mp3", documents, store));

        // A file already gone: nothing to delete, and the entry goes.
        HARNESS_CHECK([files removeItemAtURL:[documents URLByAppendingPathComponent:@"song 4.mp3"] error:nil]);
        HARNESS_CHECK(SGLocalAudioDelete(@"song 4.mp3", documents, store));
        EXPECT_EQ([store arrayForKey:SGKeyLocalAudioImported] ?: @[], (@[]));

        // The name taken by another thing after the import. Each import is listed, then the file at its name is
        // swapped; the swapped thing must never be listed, deleted or changed.
        NSURL *swapSource = [picked URLByAppendingPathComponent:@"swap.mp3"];
        put(swapSource, @"IMPORTED");
        for (NSString *kind in @[@"regular file", @"regular file during the confirmation", @"folder with contents", @"folder during the confirmation", @"link"]) {
            BOOL during = [kind containsString:@"during"];
            NSString *name = SGLocalAudioNumberedName(@"swap.mp3", 1);
            [files removeItemAtURL:[documents URLByAppendingPathComponent:name] error:nil];
            imported = SGLocalAudioImport(@[swapSource], documents, store, &failed);
            EXPECT_EQ(imported, (@[name]));
            if (during) EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[name]));   // listed, the page is showing it
            NSURL *url = [documents URLByAppendingPathComponent:name];
            HARNESS_CHECK([files removeItemAtURL:url error:nil]);
            if ([kind hasPrefix:@"regular"]) {
                put(url, @"USER REPLACEMENT");
            } else if ([kind hasPrefix:@"folder"]) {
                makeDirectory(documents, name);
                put([url URLByAppendingPathComponent:@"inside.mp3"], @"INSIDE");
            } else {
                HARNESS_CHECK([files createSymbolicLinkAtURL:url withDestinationURL:[documents URLByAppendingPathComponent:@"keep.mp3"] error:nil]);
            }
            HARNESS_CHECK(!SGLocalAudioIsImported(name, documents, store));
            if (!during) EXPECT_EQ(SGLocalAudioImportedNames(documents, store), (@[]));
            HARNESS_CHECK(!SGLocalAudioDelete(name, documents, store));
            EXPECT_EQ([store arrayForKey:SGKeyLocalAudioImported] ?: @[], (@[]));
            if ([kind hasPrefix:@"regular"]) EXPECT_EQ(text(url), @"USER REPLACEMENT");
            if ([kind hasPrefix:@"folder"]) EXPECT_EQ(text([url URLByAppendingPathComponent:@"inside.mp3"]), @"INSIDE");
            if ([kind isEqualToString:@"link"]) HARNESS_CHECK([files destinationOfSymbolicLinkAtPath:url.path error:nil] != nil);
            EXPECT_EQ(text([documents URLByAppendingPathComponent:@"keep.mp3"]), @"USER KEEP");
            [files removeItemAtURL:url error:nil];
        }
        // The import itself, unchanged, still deletes.
        imported = SGLocalAudioImport(@[swapSource], documents, store, &failed);
        HARNESS_CHECK(SGLocalAudioDelete(imported.firstObject, documents, store));
        HARNESS_CHECK(![files fileExistsAtPath:[documents URLByAppendingPathComponent:imported.firstObject].path]);

        reviewChecks(root);
        directImportChecks(root);
        providerChecks(root);
        pickerChecks([picked URLByAppendingPathComponent:@"song.mp3"]);
        pageChecks(root, picked, store);
        [store removePersistentDomainForName:suite];
        [files removeItemAtURL:root error:nil];
        printf("local audio import: ok\n");
    }
    return 0;
}
