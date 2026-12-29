#import "LocalImportReview.h"
#import "LocalImportReviewMetadata.inc"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// A folder grants access to its descendants. Hold the original URL, not a
// reconstructed file path, through scanning, visible artwork and copying.
@interface SGImportAccess : NSObject
@property (atomic) BOOL cancelled;
@property (nonatomic, readonly, copy) NSArray<NSURL *> *roots;
- (instancetype)initWithURLs:(NSArray<NSURL *> *)urls;
@end

@implementation SGImportAccess {
    NSMutableArray<NSURL *> *_opened;
}
- (instancetype)initWithURLs:(NSArray<NSURL *> *)urls {
    if ((self = [super init])) {
        _roots = [urls copy];
        _opened = [NSMutableArray array];
        for (NSURL *url in _roots) if ([url startAccessingSecurityScopedResource]) [_opened addObject:url];
    }
    return self;
}
- (void)dealloc {
    for (NSURL *url in _opened) [url stopAccessingSecurityScopedResource];
}
@end

static BOOL audioURL(NSURL *url) {
    UTType *type = [UTType typeWithFilenameExtension:url.pathExtension];
    return [type conformsToType:UTTypeAudio] || [@[@"flac", @"opus", @"ogg"] containsObject:url.pathExtension.lowercaseString];
}

static NSArray<NSURL *> *audioFiles(SGImportAccess *access, NSMutableArray *failed) {
    NSMutableOrderedSet<NSURL *> *files = [NSMutableOrderedSet orderedSet];
    for (NSURL *root in access.roots) {
        if (access.cancelled) break;
        NSNumber *directory, *link;
        if (!root.isFileURL || ![root getResourceValue:&directory forKey:NSURLIsDirectoryKey error:nil] ||
            ![root getResourceValue:&link forKey:NSURLIsSymbolicLinkKey error:nil] || link.boolValue) {
            [failed addObject:root.lastPathComponent ?: @""];
            continue;
        }
        if (!directory.boolValue) {
            [files addObject:root]; // Files has already restricted individual picks to audio
            continue;
        }
        NSMutableArray *album = [NSMutableArray array];
        NSDirectoryEnumerator *entries = [NSFileManager.defaultManager enumeratorAtURL:root
            includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLIsSymbolicLinkKey]
            options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
            errorHandler:^BOOL(NSURL *url, NSError *error) {
                [failed addObject:url.lastPathComponent ?: root.lastPathComponent];
                return !access.cancelled;
            }];
        if (!entries) [failed addObject:root.lastPathComponent];
        for (NSURL *url in entries) @autoreleasepool {
            if (access.cancelled) break;
            NSNumber *regular, *symlink;
            if (![url getResourceValue:&symlink forKey:NSURLIsSymbolicLinkKey error:nil] || symlink.boolValue) {
                [entries skipDescendants];
                continue;
            }
            if ([url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] && regular.boolValue && audioURL(url))
                [album addObject:url];
        }
        [album sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [a.path localizedStandardCompare:b.path]; }];
        [files addObjectsFromArray:album];
    }
    return files.array;
}

// File providers can move or replace an item between preview and confirmation.
// Check the same device/inode, size and timestamps the library cache uses.
static BOOL coordinate(NSURL *url, SGImportAccess *access, BOOL (^read)(NSURL *, NSArray *)) {
    __block BOOL success = NO;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:0 error:nil byAccessor:^(NSURL *file) {
        NSArray *identity = SGLocalMusicFileIdentity(file);
        if (identity && !access.cancelled) success = read(file, identity);
    }];
    return success;
}

static SGLocalMusicSong *reviewSong(NSURL *file, NSArray *identity) {
    NSDictionary *metadata = readFile(file);
    if (![identity isEqual:SGLocalMusicFileIdentity(file)]) return nil;
    SGLocalMusicArtworkReference *cover = nil;
    if (metadata[@"picture"]) {
        cover = [[SGLocalMusicArtworkReference alloc] initWithURL:file identity:identity pictureRange:[metadata[@"picture"] rangeValue]];
    } else if (metadata[@"artFormat"]) {
        cover = [[SGLocalMusicArtworkReference alloc] initWithURL:file identity:identity format:metadata[@"artFormat"]
            item:[metadata[@"artItem"] unsignedIntegerValue] edited:NO];
    }
    NSMutableDictionary *tags = [metadata[@"tags"] mutableCopy];
    if (!tags.count) tags[@"title"] = file.lastPathComponent.stringByDeletingPathExtension;
    SGLocalMusicSong *song = [[SGLocalMusicSong alloc] initWithName:file.lastPathComponent metadataURI:nil
        tags:tags edit:nil artwork:cover];
    song.fileIdentity = identity;
    return song;
}

@interface SGImportTrackCell : UITableViewCell
@property (nonatomic, strong) NSOperation *art;
@end
@implementation SGImportTrackCell
- (void)prepareForReuse { [super prepareForReuse]; [_art cancel]; _art = nil; }
@end

@implementation SGLocalImportReviewPage {
    SGImportAccess *_access;
    SGLocalMusicArtworkCache *_covers;
    BOOL (^_copyFile)(NSURL *);
    void (^_finished)(NSUInteger, NSArray *);
    NSArray<NSURL *> *_urls;
    NSArray<NSString *> *_failed;
    NSMutableIndexSet *_selected;
    BOOL _copying;
}

- (instancetype)initWithURLs:(NSArray<NSURL *> *)urls copyFile:(BOOL (^)(NSURL *))copyFile
                    finished:(void (^)(NSUInteger, NSArray<NSString *> *))finished {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = SGL(@"import.review", @"Review import");
        _access = [[SGImportAccess alloc] initWithURLs:urls];
        _copyFile = [copyFile copy];
        _finished = [finished copy];
        _selected = [NSMutableIndexSet indexSet];
    }
    return self;
}

- (NSIndexSet *)selection { return [_selected copy]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(cancelImport)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"import.confirm", @"Import")
        style:UIBarButtonItemStyleDone target:self action:@selector(confirmImport)];
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 72;
    // A cancelled review must not leave provider paths or thumbnails in
    // the library's shared artwork cache.
    _covers = [SGLocalMusicArtworkCache new];
    [self.tableView registerClass:SGImportTrackCell.class forCellReuseIdentifier:@"reviewTrack"];
    SGImportAccess *access = _access;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *urls = [NSMutableArray array], *songs = [NSMutableArray array], *failed = [NSMutableArray array];
        for (NSURL *url in audioFiles(access, failed)) @autoreleasepool {
            if (access.cancelled) return;
            BOOL success = coordinate(url, access, ^BOOL(NSURL *file, NSArray *identity) {
                SGLocalMusicSong *song = reviewSong(file, identity);
                if (!song) return NO;
                [urls addObject:url];
                [songs addObject:song];
                return YES;
            });
            if (!success) [failed addObject:url.lastPathComponent];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLocalImportReviewPage *page = weakSelf;
            if (!page || access.cancelled) return;
            page->_urls = urls;
            page->_songs = songs;
            page->_failed = failed;
            [page->_selected addIndexesInRange:NSMakeRange(0, songs.count)];
            [page refreshCount];
            [page.tableView reloadData];
        });
    });
}

- (void)refreshCount {
    self.navigationItem.rightBarButtonItem.enabled = _selected.count && !_copying;
    self.navigationItem.prompt = [NSString stringWithFormat:SGL(@"import.selection", @"%lu of %lu selected"),
        (unsigned long)_selected.count, (unsigned long)_songs.count];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (void)dealloc { _access.cancelled = YES; [_covers purge]; }

- (void)cancelImport {
    _access.cancelled = YES;
    if (_copying) self.navigationItem.leftBarButtonItem.enabled = NO;
    else [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)confirmImport {
    if (_copying || _access.cancelled || !_selected.count) return;
    _copying = YES;
    self.navigationController.modalInPresentation = YES;
    self.navigationItem.rightBarButtonItem.enabled = NO;
    self.navigationItem.prompt = SGL(@"import.copying", @"Copying selected files…");
    self.tableView.allowsSelection = NO;
    NSIndexSet *selected = self.selection;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *failed = [self->_failed mutableCopy];
        NSUInteger imported = 0;
        for (NSUInteger i = selected.firstIndex; i != NSNotFound; i = [selected indexGreaterThanIndex:i]) @autoreleasepool {
            if (self->_access.cancelled) break;
            NSURL *url = self->_urls[i];
            BOOL success = coordinate(url, self->_access, ^BOOL(NSURL *file, NSArray *identity) {
                return [self->_songs[i].fileIdentity isEqual:identity] && self->_copyFile(file);
            });
            if (success) ++imported;
            else if (!self->_access.cancelled) [failed addObject:url.lastPathComponent];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            void (^finished)(NSUInteger, NSArray *) = self->_finished;
            self->_finished = nil;
            dispatch_block_t report = ^{ if (imported || failed.count) finished(imported, failed); };
            UIViewController *sheet = self.navigationController ?: self;
            if (sheet.presentingViewController) [sheet dismissViewControllerAnimated:YES completion:report];
            else report();
        });
    });
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _songs.count + 1; }

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    return _failed.count ? [NSString stringWithFormat:SGL(@"import.unreadable", @"Couldn’t read these files\n%@"),
        [_failed componentsJoinedByString:@"\n"]] : nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (!path.row) {
        UITableViewCell *cell = SGDequeueCell(table, @"summary");
        NSString *title = !_songs ? SGL(@"import.reading", @"Reading audio files…")
            : !_songs.count ? SGL(@"import.none", @"No audio files found")
            : _selected.count == _songs.count ? SGL(@"import.clear", @"Deselect all") : SGL(@"import.all", @"Select all");
        SGFillCell(cell, title, nil, _songs.count ? table.tintColor : SGGrey(), nil);
        cell.accessibilityTraits = _songs.count ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
        return cell;
    }
    SGImportTrackCell *cell = [table dequeueReusableCellWithIdentifier:@"reviewTrack" forIndexPath:path];
    NSUInteger index = path.row - 1;
    SGLocalMusicSong *song = _songs[index];
    NSMutableArray *parts = [NSMutableArray array];
    if (song.disc) [parts addObject:[NSString stringWithFormat:SGL(@"settings.localmusic.disc", @"Disc %ld"), (long)song.disc]];
    if (song.artist.length) [parts addObject:song.artist];
    if (song.album.length) [parts addObject:song.album];
    [parts addObject:song.name];
    NSString *title = song.track ? [NSString stringWithFormat:@"%ld. %@", (long)song.track, song.title] : song.title;
    UIListContentConfiguration *content = SGPrepareCell(cell, title, [parts componentsJoinedByString:@" · "], nil, @"music.note");
    content.imageProperties.maximumSize = CGSizeMake(48, 48);
    content.imageProperties.cornerRadius = 5;
    cell.contentConfiguration = content;
    BOOL selected = [_selected containsIndex:index];
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    if (song.artwork) {
        SGImportAccess *access = _access;
        __weak SGImportTrackCell *weakCell = cell;
        cell.art = [_covers load:song.artwork pixelSize:144 completion:^(UIImage *image) {
            if (access.cancelled || !image) return;
            content.image = image;
            content.imageProperties.tintColor = nil;
            weakCell.contentConfiguration = content;
        }];
    }
    return cell;
}

- (void)tableView:(UITableView *)table didEndDisplayingCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    if ([cell isKindOfClass:SGImportTrackCell.class]) [((SGImportTrackCell *)cell).art cancel];
}

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (_copying || _access.cancelled || !_songs.count) return;
    if (!path.row) {
        if (_selected.count == _songs.count) [_selected removeAllIndexes];
        else [_selected addIndexesInRange:NSMakeRange(0, _songs.count)];
        [table reloadData];
    } else {
        NSUInteger index = path.row - 1;
        if ([_selected containsIndex:index]) [_selected removeIndex:index];
        else [_selected addIndex:index];
        [table reloadRowsAtIndexPaths:@[path, [NSIndexPath indexPathForRow:0 inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
    }
    [self refreshCount];
}
@end
