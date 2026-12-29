#import "LocalDuplicates.h"
#import "DuplicateScan.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/LocalFiles/LocalMusicStore.h"

static NSString *heading(BOOL exact) {
    return exact ? SGL(@"localduplicates.identical", @"Identical files")
                 : SGL(@"localduplicates.editions", @"Possible alternate editions");
}

static NSString *changedMessage(void) {
    return SGL(@"localduplicates.changed", @"These files could not be verified. Go back and scan again.");
}

static NSOperationQueue *fileQueue(void) {
    static NSOperationQueue *queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = [NSOperationQueue new];
        queue.maxConcurrentOperationCount = 1;
        queue.qualityOfService = NSQualityOfServiceUserInitiated;
    });
    return queue;
}

static NSString *detail(SGDuplicateFile *file) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *text in @[file.title, file.artist, file.album]) if (text.length) [parts addObject:text];
    if (file.seconds > 0)
        [parts addObject:[NSString stringWithFormat:@"%lld:%02lld", (long long)file.seconds / 60, (long long)file.seconds % 60]];
    [parts addObject:[NSByteCountFormatter stringFromByteCount:file.size countStyle:NSByteCountFormatterCountStyleFile]];
    return [parts componentsJoinedByString:@" · "];
}

@interface SGDuplicateReview : SGModPage
@property (nonatomic, strong) SGDuplicateGroup *group;
@property (nonatomic, strong) SGDuplicateFile *keep;
@property (nonatomic) BOOL working, invalid;
@end

@implementation SGDuplicateReview

- (void)viewDidLoad {
    [super viewDidLoad];
    for (NSString *event in @[SGLocalMusicFilesDidChangeNotification, SGLocalFileEditsDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(filesChanged) name:event object:nil];
    [self drawChoices];
}

- (void)filesChanged {
    if (self.working) return;
    self.invalid = YES;
    [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    [self updateIntro:changedMessage() sections:@[]];
}

- (void)drawChoices {
    NSString *intro = self.keep
        ? SGL(@"localduplicates.choose_delete", @"Tap one other file to review deleting it. Tap the checked file to change which one you keep.")
        : SGL(@"localduplicates.choose_keep", @"Choose a file to keep. You can then delete other copies one at a time.");
    NSString *note = self.group.identical
        ? SGL(@"localduplicates.bytes", @"Every byte matches. Filenames and edits in Spotifix may differ.")
        : SGL(@"localduplicates.similar", @"Artist, title and length are similar, but the files differ. Check the edition and format before deleting.");
    NSMutableArray *rows = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (SGDuplicateFile *file in self.group.files) {
        BOOL kept = file == self.keep;
        SGModRow *row = SGActionRow(file.name, detail(file), ^{ [weakSelf choose:file]; });
        if (kept) {
            row.color = SGAccentText();
            row.subtitle = [NSString stringWithFormat:SGL(@"localduplicates.keeping", @"Keeping · %@"), row.subtitle];
        }
        [rows addObject:SGWithSymbol(row, kept ? @"checkmark.circle.fill" : self.keep ? @"trash" : @"circle")];
    }
    [self updateIntro:intro sections:@[SGNotedSection(nil, rows, note)]];
}

- (void)choose:(SGDuplicateFile *)file {
    if (self.working || self.invalid) return;
    if (!self.keep || self.keep == file) {
        self.keep = self.keep ? nil : file;
        [self drawChoices];
        return;
    }
    SGDuplicateFile *keep = self.keep;
    NSString *question = [NSString stringWithFormat:SGL(@"localduplicates.confirm", @"Delete “%@” from this iPhone?"), file.name];
    NSString *message = [NSString stringWithFormat:SGL(@"localduplicates.confirm_body", @"%@\n\nKeep “%@”\n%@\n\nOnly the selected imported file will be deleted. This can’t be undone."),
        detail(file), keep.name, detail(keep)];
    if (!self.group.identical)
        message = [NSString stringWithFormat:@"%@\n\n%@", SGL(@"localduplicates.distinct", @"These files contain different data."), message];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:question message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { [weakSelf delete:file keeping:keep]; }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)delete:(SGDuplicateFile *)file keeping:(SGDuplicateFile *)keep {
    if (self.working || self.invalid || keep != self.keep || !self.viewIfLoaded.window) return;
    self.working = YES;
    [self updateIntro:SGL(@"settings.translation.library.working", @"Working…") sections:@[]];
    SGDuplicateGroup *group = self.group;
    NSArray *songs = SGLocalMusicStore.sharedStore.index.songs;
    __weak typeof(self) weakSelf = self;
    [fileQueue() addOperationWithBlock:^{
        BOOL deleted = SGRemoveLocalDuplicate(group, keep, file, songs, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults);
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:SGLocalMusicFilesDidChangeNotification object:nil];
            SGDuplicateReview *page = weakSelf;
            if (!page) return;
            page.working = NO;
            if (!deleted) {
                [page filesChanged];
                if (page.viewIfLoaded.window) SGPresentInformation(page,
                    SGL(@"settings.localfiles.delete.failed", @"Could not delete the file"), changedMessage());
                return;
            }
            if (page.viewIfLoaded.window)
                [SGGlassNotice showIn:page.view.window title:SGL(@"localduplicates.deleted", @"Imported copy deleted")
                               detail:file.name symbol:@"checkmark.circle"];
            if (page.navigationController.topViewController == page)
                [page.navigationController popViewControllerAnimated:YES];
        });
    }];
}
@end

@interface SGDuplicateList : SGModPage
@end

@implementation SGDuplicateList {
    NSBlockOperation *_operation;
    BOOL _visible;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(indexChanged)
        name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadFiles)
        name:UIApplicationDidBecomeActiveNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self reloadFiles];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO;
    [_operation cancel];
    _operation = nil;
}

- (void)reloadFiles {
    if (!_visible) return;
    [_operation cancel];
    _operation = nil;
    [self updateIntro:SGL(@"localduplicates.scanning", @"Checking imported files…") sections:@[]];
    [SGLocalMusicStore.sharedStore reload];
}

- (void)indexChanged {
    if (!_visible) return;
    [_operation cancel];
    NSArray *songs = SGLocalMusicStore.sharedStore.index.songs;
    _operation = [NSBlockOperation new];
    __weak NSBlockOperation *weakOperation = _operation;
    __weak typeof(self) weakSelf = self;
    [_operation addExecutionBlock:^{
        NSOperation *task = weakOperation;
        if (task.isCancelled) return;
        SGDuplicateScan *scan = SGFindLocalDuplicates(songs, SGLocalAudioFolder(), NSUserDefaults.standardUserDefaults, task);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGDuplicateList *page = weakSelf;
            if (!page || task != page->_operation || task.isCancelled) return;
            page->_operation = nil;
            [page showScan:scan];
        });
    }];
    [fileQueue() addOperation:_operation];
}

- (void)showScan:(SGDuplicateScan *)scan {
    __weak typeof(self) weakSelf = self;
    NSMutableArray *exact = [NSMutableArray array], *possible = [NSMutableArray array];
    for (SGDuplicateGroup *group in scan.matches) {
        SGDuplicateFile *first = group.files.firstObject;
        NSString *count = [NSString stringWithFormat:SGL(@"localduplicates.files", @"Files · %lu"), (unsigned long)group.files.count];
        NSString *subtitle = first.artist.length ? [NSString stringWithFormat:@"%@ · %@", first.artist, count] : count;
        SGModRow *row = SGActionRow(first.title.length ? first.title : first.name, subtitle, ^{
            SGDuplicateReview *review = [[SGDuplicateReview alloc] initWithTitle:heading(group.identical) intro:nil sections:@[] footer:nil];
            review.group = group;
            SGShowPage(weakSelf, review);
        });
        [(group.identical ? exact : possible) addObject:SGWithSymbol(row, group.identical ? @"doc.on.doc" : @"music.note.list")];
    }
    NSMutableArray *sections = [NSMutableArray array];
    if (exact.count) [sections addObject:SGSection(heading(YES), exact)];
    if (possible.count) [sections addObject:SGSection(heading(NO), possible)];
    NSString *intro = !scan ? SGL(@"localduplicates.failed", @"Couldn’t read imported files. Try again.")
        : scan.incomplete ? SGL(@"localduplicates.partial", @"Some files could not be verified and were skipped.")
        : !scan.matches.count ? SGL(@"localduplicates.empty", @"No duplicates found in your imported files.")
        : SGL(@"localduplicates.review", @"Open a group to compare filenames, albums, lengths and sizes. Nothing is deleted without confirmation.");
    SGModRow *refresh = SGActionRow(SGL(@"settings.translation.library.refresh", @"Refresh"), nil, ^{ [weakSelf reloadFiles]; });
    [sections addObject:SGSection(nil, @[SGWithSymbol(refresh, @"arrow.clockwise")])];
    [self updateIntro:intro sections:sections];
}
@end

UIViewController *SGLocalDuplicatesPage(void) {
    return [[SGDuplicateList alloc] initWithTitle:SGL(@"localduplicates.title", @"Duplicate Finder") intro:nil sections:@[] footer:nil];
}
