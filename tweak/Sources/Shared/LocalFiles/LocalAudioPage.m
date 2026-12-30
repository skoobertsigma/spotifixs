// Browsing and managing imports are separate. Only Imported files offers swipe to delete.
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "LocalAudioImport.h"
#import "LocalImportReview.h"
#import "LocalMusicPages.h"
#import "LocalMusicStore.h"
#import "Shared/LocalDuplicates/LocalDuplicates.h"
#import "Shared/LocalOrganiser/LocalOrganiser.h"

@interface SGAudioListing : NSObject
@property (nonatomic, copy) void (^publish)(NSArray<NSString *> *);
@property (nonatomic, readonly) BOOL visible;
- (void)appear;
- (void)disappear;
- (void)invalidate;
@end

@implementation SGAudioListing {
    NSUInteger _generation;
}

- (void)refresh {
    NSUInteger generation = ++_generation;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSArray *names = SGLocalAudioScanImportedNames(SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGAudioListing *listing = weakSelf;
            if (names && listing && generation == listing->_generation) listing.publish(names);
        });
    });
}

- (void)appear {
    _visible = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(refresh) name:SGLocalMusicFilesDidChangeNotification object:nil];
    [self refresh];
}

- (void)invalidate { _generation++; }

- (void)disappear {
    _visible = NO;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self invalidate];
}
@end

#pragma mark - the Imported files page

@interface SGImportedAudioPage : SGPage
@end

@implementation SGImportedAudioPage {
    SGAudioListing *_listing;
    NSArray<NSString *> *_names;
    UIView *_footer;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.localfiles.imported.title", @"Imported files");
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _footer = SGNote(SGL(@"settings.localfiles.imported.footer", @"Only files imported here are listed. Swipe left on a file to delete it."));
    self.tableView.tableFooterView = _footer;
    _listing = [SGAudioListing new];
    __weak typeof(self) weakSelf = self;
    _listing.publish = ^(NSArray *names) {
        SGImportedAudioPage *page = weakSelf;
        if (!page) return;
        page->_names = names;
        [page.tableView reloadData];
    };
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    SGFitNote(self.tableView, _footer, 16, 24);
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_listing appear];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_listing disappear];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _names ? MAX((NSInteger)_names.count, 1) : 0;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"audio");
    if (!_names.count) SGFillCell(cell, SGL(@"settings.localfiles.imported.empty", @"No imported files"), nil, SGGrey(), nil);
    else SGFillCell(cell, _names[(NSUInteger)path.row], nil, nil, @"music.note");
    return cell;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)table trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)path {
    if ((NSUInteger)path.row >= _names.count) return nil;
    NSString *name = _names[(NSUInteger)path.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:SGL(@"common.delete", @"Delete")
        handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
            SGImportedAudioPage *page = weakSelf;
            if (!page) { done(NO); return; }
            [page confirmDelete:name done:done];
        }];
    delete.image = [UIImage systemImageNamed:@"trash"];
    UISwipeActionsConfiguration *configuration = [UISwipeActionsConfiguration configurationWithActions:@[delete]];
    configuration.performsFirstActionWithFullSwipe = NO;   // a full swipe must not skip the question
    return configuration;
}

- (void)confirmDelete:(NSString *)name done:(void (^)(BOOL))done {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.localfiles.delete.title", @"Delete this file?")
        message:[NSString stringWithFormat:SGL(@"settings.localfiles.delete.message", @"%@ is deleted from this iPhone and leaves Spotify's Local Files."), name]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) { done(NO); }]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGImportedAudioPage *page = weakSelf;
        if (!page || !page->_listing.visible) { done(NO); return; }
        [page->_listing invalidate];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            BOOL deleted = SGLocalAudioDelete(name, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults);
            dispatch_async(dispatch_get_main_queue(), ^{
                done(deleted);
                [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
                SGImportedAudioPage *current = weakSelf;
                if (!deleted && current && current->_listing.visible)
                    SGPresentInformation(current, SGL(@"settings.localfiles.delete.failed", @"Could not delete the file"), name);
            });
        });
    }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - the picker

// One answer for the whole pick: the count imported, and the names that could not be.
static void report(UIViewController *presenter, NSUInteger imported, NSArray<NSString *> *failed) {
    NSString *title = imported == 1 ? SGL(@"settings.localfiles.import.done.one", @"Imported 1 file")
        : imported ? [NSString stringWithFormat:SGL(@"settings.localfiles.import.done.many", @"Imported %lu files"), (unsigned long)imported]
        : SGL(@"settings.localfiles.import.failed.title", @"Could not import");
    NSString *message = failed.count
        ? [NSString stringWithFormat:SGL(@"settings.localfiles.import.failed.message", @"These files could not be copied:\n%@"), [failed componentsJoinedByString:@"\n"]] : nil;
    SGPresentInformation(presenter, title, message);
}

// Files can return a security-scoped provider URL or an already local file.
// Keep each grant just for its coordinated read, even when the copy fails.
static BOOL importPickedTrack(NSURL *url, NSURL *folder) {
    if (!url.isFileURL) return NO;
    __block BOOL copied = NO;
    void (^read)(NSURL *) = ^(NSURL *file) {
        if (!SGLocalMusicFileIdentity(file)) return;
        NSArray *failed = nil;
        copied = SGLocalAudioImport(@[file], folder, NSUserDefaults.standardUserDefaults, &failed).count == 1;
    };
    if ([url startAccessingSecurityScopedResource]) {
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        [coordinator coordinateReadingItemAtURL:url options:0 error:nil byAccessor:read];
        [url stopAccessingSecurityScopedResource];
    } else {
        read(url);
    }
    return copied;
}

@interface SGAudioPicker : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *presenter;   // the page that opened Files
@property (nonatomic) SGLocalAudioImportMode mode;
@property (nonatomic) BOOL receivedSelection;
@end

@implementation SGAudioPicker

- (void)afterPicker:(UIDocumentPickerViewController *)picker deadline:(NSTimeInterval)deadline
   dismissalStarted:(BOOL)started present:(void (^)(UIViewController *))present {
    UIViewController *page = self.presenter;
    if (!page) return;
    BOOL attached = picker.presentingViewController != nil;
    BOOL transitioning = picker.isBeingDismissed || picker.transitionCoordinator;
    for (UIViewController *owner = page; owner; owner = owner.parentViewController) {
        UIViewController *modal = owner.presentedViewController;
        if (owner.isBeingDismissed || owner.isMovingFromParentViewController || (modal && modal != picker)) return;
        if (modal == picker) attached = YES;
        if (owner.isBeingPresented || owner.transitionCoordinator) transitioning = YES;
    }
    if (page.viewIfLoaded.window && !attached && !transitioning) {
        present(page);
        return;
    }
    if (NSProcessInfo.processInfo.systemUptime >= deadline) return;
    started |= picker.isBeingDismissed;
    if (attached && !started) {
        started = YES;
        [picker dismissViewControllerAnimated:YES completion:nil];
    }
    // Files can finish its transition before UIKit restores the presenting page's window.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        [self afterPicker:picker deadline:deadline dismissalStarted:started present:present];
    });
}

- (void)afterPicker:(UIDocumentPickerViewController *)picker present:(void (^)(UIViewController *))present {
    BOOL started = picker.isBeingDismissed;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self afterPicker:picker deadline:NSProcessInfo.processInfo.systemUptime + 3 dismissalStarted:started present:present];
    });
}

- (void)showReview:(SGLocalImportReviewPage *)review afterPicker:(UIDocumentPickerViewController *)picker {
    [self afterPicker:picker present:^(UIViewController *page) {
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:review];
        SGPresentDark(navigation);
        [page presentViewController:navigation animated:YES completion:nil];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentAtURL:(NSURL *)url {
    if (url) [self documentPicker:picker didPickDocumentsAtURLs:@[url]];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.count || self.receivedSelection) return;
    self.receivedSelection = YES;
    if (self.mode == SGLocalAudioImportFiles) {
        // Start copying while Files closes. Only the result alert depends on the presenter.
        NSArray<NSURL *> *selection = [urls copy];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (picker.presentingViewController && !picker.isBeingDismissed && !picker.presentedViewController)
                [picker dismissViewControllerAnimated:YES completion:nil];
        });
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSURL *folder = SGLocalAudioFolder();
            NSMutableArray *failed = [NSMutableArray array];
            for (NSURL *url in selection) @autoreleasepool {
                if (!importPickedTrack(url, folder)) [failed addObject:url.lastPathComponent ?: @""];
            }
            NSUInteger count = selection.count - failed.count;
            dispatch_async(dispatch_get_main_queue(), ^{
                [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
                [self afterPicker:picker present:^(UIViewController *page) { report(page, count, failed); }];
            });
        });
        return;
    }
    __weak UIViewController *presenter = self.presenter;
    SGLocalImportReviewPage *review = [[SGLocalImportReviewPage alloc] initWithURLs:urls
        copyFile:^BOOL(NSURL *url) {
            NSArray<NSString *> *failed = nil;
            return SGLocalAudioImport(@[url], SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults, &failed).count == 1;
        } finished:^(NSUInteger imported, NSArray<NSString *> *failed) {
            [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
            UIViewController *page = presenter;
            if (page.viewIfLoaded.window) report(page, imported, failed);
        }];
    [self showReview:review afterPicker:picker];
}

@end

static UIDocumentPickerViewController *audioPicker(UIViewController *top, SGLocalAudioImportMode mode) {
    static char owner;
    SGAudioPicker *delegate = [SGAudioPicker new];
    delegate.presenter = top;
    delegate.mode = mode;
    BOOL folder = mode == SGLocalAudioReviewFolder;
    // Direct import reads in place so Files doesn't have to finish exporting a copy before calling us.
    // The optional review keeps a picker copy while the listener decides which tracks to import.
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[folder ? UTTypeFolder : UTTypeAudio] asCopy:(mode == SGLocalAudioReviewFiles)];
    picker.allowsMultipleSelection = !folder;
    picker.delegate = delegate;
    objc_setAssociatedObject(picker, &owner, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return picker;
}

void SGLocalAudioPresentPicker(UIViewController *top, SGLocalAudioImportMode mode) {
    UIDocumentPickerViewController *picker = audioPicker(top, mode);
    if (mode == SGLocalAudioImportFiles) picker.modalPresentationStyle = UIModalPresentationFullScreen;
    SGPresentDark(picker);
    [top presentViewController:picker animated:YES completion:nil];
}

#pragma mark - Files app paste and drop

// Only accept file representations offered as audio. Never interpret clipboard text or a URL as a path.
static UTType *audioRepresentation(NSItemProvider *provider) {
    for (NSString *identifier in provider.registeredTypeIdentifiers) {
        UTType *type = [UTType typeWithIdentifier:identifier];
        if ([type conformsToType:UTTypeAudio]) return type;
    }
    return nil;
}

@interface SGAudioTransfer : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSURL *file;
@end
@implementation SGAudioTransfer
@end

static NSString *pasteHelp(void) {
    return SGL(@"settings.localfiles.paste.help", @"If Open doesn’t respond, copy songs in the Files app, then tap Paste audio files here.");
}

static void importAudioProviders(UIViewController *page, NSArray<NSItemProvider *> *providers) {
    dispatch_group_t loading = dispatch_group_create();
    NSMutableArray<SGAudioTransfer *> *tracks = [NSMutableArray array];
    for (NSItemProvider *provider in providers) {
        UTType *type = audioRepresentation(provider);
        if (!type) continue;
        SGAudioTransfer *track = [SGAudioTransfer new];
        track.name = provider.suggestedName.lastPathComponent;
        [tracks addObject:track];
        dispatch_group_enter(loading);
        // Request all representations during the drop. Each URL expires as soon as its callback returns.
        [provider loadFileRepresentationForTypeIdentifier:type.identifier completionHandler:^(NSURL *url, NSError *error) {
            if (url.isFileURL && SGLocalMusicFileIdentity(url)) {
                NSString *name = track.name.length ? track.name : url.lastPathComponent;
                if (![[UTType typeWithFilenameExtension:name.pathExtension] conformsToType:UTTypeAudio]) {
                    NSString *ext = [[UTType typeWithFilenameExtension:url.pathExtension] conformsToType:UTTypeAudio]
                        ? url.pathExtension : type.preferredFilenameExtension;
                    if (ext.length) name = [name stringByAppendingPathExtension:ext];
                }
                NSFileManager *fm = NSFileManager.defaultManager;
                NSURL *directory = [fm.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
                if (name.length && ![name hasPrefix:@"."] && [name isEqual:name.lastPathComponent] &&
                    [fm createDirectoryAtURL:directory withIntermediateDirectories:NO attributes:nil error:nil]) {
                    NSURL *file = [directory URLByAppendingPathComponent:name isDirectory:NO];
                    if ([fm copyItemAtURL:url toURL:file error:nil]) track.file = file;
                    else [fm removeItemAtURL:directory error:nil];
                }
            }
            dispatch_group_leave(loading);
        }];
    }
    if (!tracks.count) {
        SGPresentInformation(page, SGL(@"import.none", @"No audio files found"), pasteHelp());
        return;
    }
    __weak UIViewController *presenter = page;
    dispatch_group_notify(loading, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *files = [NSMutableArray array], *failed = [NSMutableArray array];
        for (SGAudioTransfer *track in tracks) {
            if (track.file) [files addObject:track.file];
            else [failed addObject:track.name.length ? track.name : SGL(@"settings.localfiles.import.title", @"Import audio files")];
        }
        NSArray *refused = nil;
        NSUInteger count = SGLocalAudioImport(files, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults, &refused).count;
        [failed addObjectsFromArray:refused];
        for (NSURL *file in files) [NSFileManager.defaultManager removeItemAtURL:file.URLByDeletingLastPathComponent error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
            UIViewController *owner = presenter;
            if (owner.viewIfLoaded.window && !owner.presentedViewController) report(owner, count, failed);
        });
    });
}

void SGLocalAudioPaste(UIViewController *presenter) {
    if (presenter) importAudioProviders(presenter, UIPasteboard.generalPasteboard.itemProviders);
}

@interface SGAudioDrop : NSObject <UITableViewDropDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@end
@implementation SGAudioDrop
- (BOOL)tableView:(UITableView *)table canHandleDropSession:(id<UIDropSession>)session {
    for (UIDragItem *item in session.items) if (audioRepresentation(item.itemProvider)) return YES;
    return NO;
}
- (UITableViewDropProposal *)tableView:(UITableView *)table dropSessionDidUpdate:(id<UIDropSession>)session
             withDestinationIndexPath:(NSIndexPath *)destination {
    return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationCopy];
}
- (void)tableView:(UITableView *)table performDropWithCoordinator:(id<UITableViewDropCoordinator>)coordinator {
    NSMutableArray *providers = [NSMutableArray array];
    for (id<UITableViewDropItem> item in coordinator.items) [providers addObject:item.dragItem.itemProvider];
    importAudioProviders(self.presenter, providers);
}
@end

void SGLocalAudioEnableDrop(UITableViewController *page) {
    static char owner;
    SGAudioDrop *drop = [SGAudioDrop new];
    drop.presenter = page;
    objc_setAssociatedObject(page.tableView, &owner, drop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    page.tableView.dropDelegate = drop;
}

@interface SGLocalAudioSettingsPage : SGModPage
@property (nonatomic, copy) NSString *importCount;
@end

@implementation SGLocalAudioSettingsPage {
    SGAudioListing *_listing;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    SGLocalAudioEnableDrop(self);
    _listing = [SGAudioListing new];
    __weak typeof(self) weakSelf = self;
    _listing.publish = ^(NSArray *names) {
        SGLocalAudioSettingsPage *page = weakSelf;
        page.importCount = names.count ? @(names.count).stringValue : SGL(@"settings.localfiles.imported.value.none", @"None");
        [page tick];
    };
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [_listing appear];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_listing disappear];
}
@end

UIViewController *SGLocalFilesSettingsPage(void) {
    __block __weak SGLocalAudioSettingsPage *weakPage;
    SGModRow *import = SGWithSymbol(SGActionRow(SGL(@"settings.localfiles.import.title", @"Import audio files"), nil,
        ^{ SGLocalAudioPresentPicker(weakPage, SGLocalAudioImportFiles); }), @"square.and.arrow.down");
    SGModRow *review = SGWithSymbol(SGActionRow(SGL(@"import.review", @"Review import"), nil,
        ^{ SGLocalAudioPresentPicker(weakPage, SGLocalAudioReviewFiles); }), @"list.bullet");
    SGWithNew(review, @"160.listening.importReview");
    SGModRow *folder = SGWithSymbol(SGActionRow(SGL(@"settings.stats.action.import_folder", @"Import a folder"), nil,
        ^{ SGLocalAudioPresentPicker(weakPage, SGLocalAudioReviewFolder); }), @"folder.badge.plus");
    SGWithNew(folder, @"160.listening.importFolder");
    SGModRow *paste = SGWithSymbol(SGActionRow(SGL(@"settings.localfiles.paste.title", @"Paste audio files"), pasteHelp(),
        ^{ SGLocalAudioPaste(weakPage); }), @"doc.on.clipboard");
    SGWithNew(paste, @"160.listening.pasteAudio");
    SGModRow *imported = SGWithSymbol(SGPageRow(SGL(@"settings.localfiles.imported.title", @"Imported files"), ^UIViewController *{ return [SGImportedAudioPage new]; }), @"music.note.list");
    imported.value = ^NSString *{ return weakPage.importCount; };
    SGLocalAudioSettingsPage *page = [[SGLocalAudioSettingsPage alloc] initWithTitle:SGL(@"settings.localfiles.title", @"Local files") intro:nil sections:@[
        SGSection(SGL(@"settings.localmusic.library", @"Local Library"), @[
            SGWithSymbol(SGPageRow(SGL(@"settings.localmusic.albums", @"Albums"),
                ^UIViewController *{ return SGLocalMusicLibraryPage(NO); }), @"square.grid.2x2.fill"),
            SGWithSymbol(SGPageRow(SGL(@"settings.localmusic.all_songs", @"All Songs"),
                ^UIViewController *{ return SGLocalMusicLibraryPage(YES); }), @"music.note"),
        ]),
        SGNotedSection(nil, @[imported], SGL(@"settings.localfiles.import.footer", @"Play imports in Spotify’s player from Albums or All Songs. Turn on local audio in Spotify’s settings so it can find new files. Duplicate names get a number.")),
        SGNotedSection(nil, @[import, review, folder, paste], SGL(@"settings.localfiles.import.subtitle", @"Open copies the selected songs immediately. Choose Review import to preview them first.")),
        SGSection(nil, @[
            SGWithNew(SGWithSymbol(SGPageRow(SGL(@"localorganiser.title", @"Organise albums"),
                ^UIViewController *{ return SGLocalOrganiserPage(); }), @"rectangle.stack"), @"160.listening.organise"),
            SGWithNew(SGWithSymbol(SGPageRow(SGL(@"localduplicates.title", @"Duplicate Finder"),
                ^UIViewController *{ return SGLocalDuplicatesPage(); }), @"square.on.square"), @"160.listening.duplicates"),
        ]),
    ] footer:nil];
    weakPage = page;
    return page;
}
