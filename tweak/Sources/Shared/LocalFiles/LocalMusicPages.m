#import "LocalMusicPages.h"
#import "LocalMusicStore.h"
#import "LocalMusicListing.h"
#import "LocalFiles.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGPageStyle.h"
#import "LocalMusicShelf.h"
#import "LocalMusicPlayback.h"
#import "LocalAudioImport.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Loading/SGLoadingView.h"

static NSString *unknown(void) { return SGL(@"settings.localmusic.unknown", @"Unknown"); }
static NSString *groupTitle(SGLocalMusicGroup *group, NSString *kind) {
    if (group.name.length) return group.name;
    return [kind isEqual:@"folder"] ? SGL(@"settings.localmusic.imported", @"Imported") : unknown();
}
static UIColor *coverColour(UIImage *image) {
    if (!image.CGImage) return [UIColor colorWithWhite:0.16 alpha:1];
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return [UIColor colorWithWhite:0.16 alpha:1];
    CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(context);
    // A dark tint keeps the white title readable regardless of the cover's luminance.
    return [UIColor colorWithRed:pixel[0] / 510.0 green:pixel[1] / 510.0 blue:pixel[2] / 510.0 alpha:1];
}

typedef NS_ENUM(NSUInteger, SGLocalRowState) {
    SGLocalIdle, SGLocalPending, SGLocalPlaying, SGLocalPaused
};

static NSString *loadingLabel(void) { return SGL(@"settings.stats.status.loading", @"Loading…"); }
static SGLoadingView *loadingWave(CGFloat side, UIColor *tint) {
    SGLoadingView *wave = [[SGLoadingView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    wave.tintColor = tint;
    wave.accessibilityIdentifier = @"local.pending";
    return wave;
}

@interface SGLocalMusicRowCell : UITableViewCell
@property (nonatomic, strong) NSOperation *artworkRequest;
@property (nonatomic, strong) SGLocalMusicSong *song;
@property (nonatomic) SGLocalRowState playback;
@end
@implementation SGLocalMusicRowCell
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.artworkRequest cancel];
    self.artworkRequest = nil;
    _song = nil;
    _playback = SGLocalIdle;
    self.accessoryView = nil;
    self.accessibilityIdentifier = nil;
    self.accessibilityValue = nil;
    self.accessibilityTraits &= ~UIAccessibilityTraitButton;
}
- (void)setPlayback:(SGLocalRowState)playback {
    if (_playback == playback) return;
    _playback = playback;
    UIListContentConfiguration *content = [(UIListContentConfiguration *)self.contentConfiguration copy];
    content.textProperties.color = playback == SGLocalPlaying || playback == SGLocalPaused ? SGGreen() : SGPagePrimary();
    self.contentConfiguration = content;
    if (playback == SGLocalPlaying || playback == SGLocalPaused) {
        BOOL paused = playback == SGLocalPaused;
        UIImageView *status = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:paused ? @"pause.fill" : @"speaker.wave.2.fill"]];
        status.tintColor = SGGreen();
        status.accessibilityIdentifier = paused ? @"local.paused" : @"local.playing";
        status.isAccessibilityElement = NO;
        self.accessoryView = status;
        self.accessibilityValue = paused ? SGL(@"settings.mixdj.backup.paused", @"Paused") :
            SGL(@"settings.player.queue.now", @"Now Playing");
    } else {
        self.accessoryView = playback == SGLocalPending ? loadingWave(21, SGGreen()) : nil;
        self.accessibilityValue = playback == SGLocalPending ? loadingLabel() : nil;
    }
}
@end

@interface SGLocalMusicPage () <UITextFieldDelegate, SGPlayerStateObserver>
@end

@implementation SGLocalMusicPage {
    SGLocalMusicIndex *_index;
    SGLocalMusicListing *_listing;
    NSString *_kind;
    NSArray *_key;
    BOOL _live, _expanded, _appeared;
    NSUInteger _columns, _revision;
    SGLocalMusicSort _sort;
    CGFloat _fittedWidth;
    NSOperationQueue *_filter;
    UIStackView *_header, *_buttons;
    UILabel *_skipped;
    UISearchTextField *_search;
    UIButton *_sortButton;
    NSOperation *_coverRequest;
    NSString *_currentURI, *_currentPath, *_currentName;
    SGLocalRowState _currentState;
    SGLocalMusicSong *_pendingSong;
    NSString *_pendingButton;
    SGLoadingView *_pendingWave;
    BOOL _offscreen;
}
- (instancetype)initWithIndex:(SGLocalMusicIndex *)index kind:(NSString *)kind key:(NSArray<NSString *> *)key {
    if (!(self = [super initWithStyle:UITableViewStyleGrouped])) return nil;
    _index = index;
    _live = index == nil;
    _kind = [kind isEqual:@"library"] ? @"album" : [kind copy];
    _key = [key copy];
    _columns = 2;
    _filter = [NSOperationQueue new];
    _filter.maxConcurrentOperationCount = 1;
    _filter.qualityOfService = NSQualityOfServiceUserInitiated;
    return self;
}
- (BOOL)grid { return !_key && [_kind isEqual:@"album"]; }
- (BOOL)groupList { return !_key && ![self grid] && ![_kind isEqual:@"song"]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    SGLocalAudioEnableDrop(self);
    [self.tableView registerClass:SGLocalMusicRowCell.class forCellReuseIdentifier:@"row"];
    [self.tableView registerClass:SGLocalMusicShelf.class forCellReuseIdentifier:@"shelf"];
    [self.tableView registerClass:SGLocalMusicAlbumRow.class forCellReuseIdentifier:@"grid"];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
        target:self action:@selector(addFiles)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel = SGL(@"settings.localmusic.add", @"Add Files");
    __weak typeof(self) weakSelf = self;
    self.navigationItem.rightBarButtonItem.menu = [UIMenu menuWithChildren:@[
        [UIAction actionWithTitle:SGL(@"settings.localfiles.import.title", @"Import audio files") image:[UIImage systemImageNamed:@"music.note"]
            identifier:nil handler:^(UIAction *action) { [weakSelf addFiles]; }],
        [UIAction actionWithTitle:SGL(@"import.review", @"Review import") image:[UIImage systemImageNamed:@"list.bullet"]
            identifier:nil handler:^(UIAction *action) { SGLocalAudioPresentPicker(weakSelf, SGLocalAudioReviewFiles); }],
        [UIAction actionWithTitle:SGL(@"settings.stats.action.import_folder", @"Import a folder") image:[UIImage systemImageNamed:@"folder.badge.plus"]
            identifier:nil handler:^(UIAction *action) { SGLocalAudioPresentPicker(weakSelf, SGLocalAudioReviewFolder); }],
        [UIAction actionWithTitle:SGL(@"settings.localfiles.paste.title", @"Paste audio files") image:[UIImage systemImageNamed:@"doc.on.clipboard"]
            identifier:nil handler:^(UIAction *action) { SGLocalAudioPaste(weakSelf); }],
    ]];
    if (self.openSpotifyList) {
        UIBarButtonItem *list = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"list.bullet.rectangle"]
            style:UIBarButtonItemStylePlain target:self action:@selector(showSpotifyList)];
        list.accessibilityLabel = [@"Spotify · " stringByAppendingString:SGL(@"settings.localfiles.title", @"Local files")];
        self.navigationItem.rightBarButtonItems = @[self.navigationItem.rightBarButtonItem, list];
    }
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(styleChanged) name:UIContentSizeCategoryDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(styleChanged) name:SGPageThemeDidChange object:nil];
    [center addObserver:self selector:@selector(refreshPlayer) name:SGPlayerPlaybackLocationDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(skippedSongs:) name:SGLocalMusicSkippedSongsNotification object:nil];
    SGAddPlayerStateObserver(self);
    if (_live) {
        [center addObserver:self selector:@selector(indexChanged) name:SGLocalMusicIndexDidChangeNotification object:SGLocalMusicStore.sharedStore];
        [center addObserver:self selector:@selector(becameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
        _index = SGLocalMusicStore.sharedStore.index;
    }
    [self refreshPlayer];
    if (!_key) [self buildHeader];
    [self refreshListing];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _offscreen = NO;
    [self refreshPlayer];
    // Pushing an album and returning to the grid should not rescan every import twice.
    if (_live && !_appeared && (!_key || !_index)) [SGLocalMusicStore.sharedStore reload];
    _appeared = YES;
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _offscreen = YES;
}
- (void)becameActive { if (self.viewIfLoaded.window) [SGLocalMusicStore.sharedStore reload]; }
- (void)dealloc {
    [_coverRequest cancel];
    [_filter cancelAllOperations];
}
- (void)addFiles { SGLocalAudioPresentPicker(self, SGLocalAudioImportFiles); }
- (void)showSpotifyList { if (_openSpotifyList) _openSpotifyList(); }
- (void)indexChanged {
    _index = SGLocalMusicStore.sharedStore.index;
    _currentURI = nil;
    [self refreshPlayer];
    [self refreshListing];
}
- (void)styleChanged {
    NSString *term = _search.text;
    [self buildHeader];
    _search.text = term;
    [self updateControls];
    [self.tableView reloadData];
}

#pragma mark - Spotify playback

// Only a path inside the import folder identifies a file by name. If Spotify
// hasn't supplied it yet, require a unique verified URI across the whole library.
- (NSString *)nameForURI:(NSString *)uri path:(NSString *)path {
    if (!uri) return nil;
    if (path.length) {
        if (!path.isAbsolutePath) return nil;
        NSString *expected = [SGLocalAudioFolder() URLByAppendingPathComponent:path.lastPathComponent].path;
        return [SGLocalMusicPathKey(expected.stringByStandardizingPath) isEqual:SGLocalMusicPathKey(path.stringByStandardizingPath)]
            ? SGLocalMusicPathKey(path.lastPathComponent) : nil;
    }
    NSString *name = nil;
    for (SGLocalMusicSong *song in _index.songs) {
        if (![song.playbackURI isEqual:uri]) continue;
        if (name) return nil;
        name = song.name;
    }
    return SGLocalMusicPathKey(name);
}
- (void)updateRow:(SGLocalMusicRowCell *)cell {
    SGLocalMusicSong *song = cell.song;
    if (!song) return;
    BOOL pending = [song.name isEqual:_pendingSong.name] &&
        (song == _pendingSong || [song.fileIdentity isEqual:_pendingSong.fileIdentity]);
    cell.playback = pending ? SGLocalPending :
        _currentName && [SGLocalMusicPathKey(song.name) isEqual:_currentName] ? _currentState : SGLocalIdle;
}
- (void)updateVisibleSongs {
    for (UITableViewCell *cell in self.tableView.visibleCells)
        if ([cell isKindOfClass:SGLocalMusicRowCell.class]) [self updateRow:(id)cell];
}
- (void)refreshPlayer { [self playerStateDidReport:SGPlayerState()]; }
- (void)playerStateDidChange:(SPTPlayerState *)state {}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    // Paths can arrive after the initial state change. Position ticks do no
    // enumeration, artwork work or table updates while the same song plays.
    if (_offscreen) return;
    NSString *uri = SGURIString(state.track.URI);
    NSString *path = nil;
    SGLocalRowState status = SGLocalIdle;
    if ([uri hasPrefix:@"spotify:local:"] && !SGPlayerPlaybackIsRemote()) {
        NSDictionary *metadata = state.track.metadata;
        id raw = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"local_file_path"] : nil;
        if ([raw isKindOfClass:NSString.class]) path = raw;
        if (state.isLoading) status = SGLocalPending;
        else if (state.isPaused) status = SGLocalPaused;
        else if (state.isPlaying) status = SGLocalPlaying;
    } else uri = nil;
    if ((_currentURI == uri || [_currentURI isEqual:uri]) && (_currentPath == path || [_currentPath isEqual:path])) {
        if (_currentState == status) return;
    } else {
        _currentURI = [uri copy];
        _currentPath = [path copy];
        _currentName = [self nameForURI:uri path:path];
    }
    _currentState = status;
    [self updateVisibleSongs];
}

// Keep the search field and scroll position when a new snapshot arrives. Never let an
// older query replace the results or playback buttons of a newer one.
- (void)refreshListing {
    [self clearSkipped];
    NSUInteger revision = ++_revision;
    [_filter cancelAllOperations];
    SGLocalMusicIndex *index = _index;
    NSString *kind = _kind, *term = _search.text;
    NSArray *key = _key;
    SGLocalMusicSort sort = _sort;
    __weak typeof(self) weakSelf = self;
    void (^apply)(SGLocalMusicListing *) = ^(SGLocalMusicListing *listing) {
        SGLocalMusicPage *page = weakSelf;
        if (!page || revision != page->_revision) return;
        [page clearSkipped];
        page->_listing = listing;
        if (key) [page buildHeader];
        [page updateControls];
        [page.tableView reloadData];
    };
    if (!index) { apply(nil); return; }
    [_filter addOperationWithBlock:^{
        SGLocalMusicListing *listing = [[SGLocalMusicListing alloc] initWithIndex:index kind:kind key:key query:term sort:sort];
        dispatch_async(dispatch_get_main_queue(), ^{ apply(listing); });
    }];
}
- (void)searchChanged {
    [self refreshListing];
}
- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

#pragma mark - Library controls

- (void)selectKind:(NSString *)kind {
    if ([_kind isEqual:kind]) return;
    [_search resignFirstResponder];
    _kind = kind;
    _listing = nil;
    [self buildHeader];
    [self updateControls];
    [self.tableView reloadData];
    [self.tableView setContentOffset:CGPointMake(0, -self.tableView.adjustedContentInset.top) animated:NO];
    [self refreshListing];
}
- (UIScrollView *)tabs {
    UIScrollView *scroll = [UIScrollView new];
    scroll.showsHorizontalScrollIndicator = NO;
    UIStackView *stack = [UIStackView new];
    stack.spacing = 7;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];
    NSArray *kinds = @[@"album", @"song", @"artist", @"folder"];
    NSArray *titles = @[SGL(@"settings.localmusic.albums", @"Albums"), SGL(@"settings.localmusic.all_songs", @"All Songs"),
        SGL(@"settings.localmusic.artists", @"Artists"), SGL(@"settings.localmusic.folders", @"Folders")];
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < kinds.count; i++) {
        NSString *kind = kinds[i];
        BOOL current = [_kind isEqual:kind];
        UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.contentInsets = NSDirectionalEdgeInsetsMake(7, 14, 7, 14);
        config.baseBackgroundColor = current ? SGGreen() : SGCardBackground();
        config.baseForegroundColor = current ? SGOnAccent() : SGPagePrimary();
        config.attributedTitle = [[NSAttributedString alloc] initWithString:titles[i] attributes:@{NSFontAttributeName: SGSectionHeaderFont()}];
        UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
            [weakSelf selectKind:kind];
        }] forControlEvents:UIControlEventTouchUpInside];
        button.accessibilityIdentifier = [@"local.tab." stringByAppendingString:kind];
        button.selected = current;
        if (current) button.accessibilityTraits |= UIAccessibilityTraitSelected;
        [stack addArrangedSubview:button];
    }
    UILayoutGuide *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [stack.heightAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.heightAnchor],
        [scroll.heightAnchor constraintEqualToConstant:MAX(38, ceil(SGSectionHeaderFont().lineHeight) + 16)],
    ]];
    NSUInteger selected = [kinds indexOfObject:_kind];
    dispatch_async(dispatch_get_main_queue(), ^{
        [scroll layoutIfNeeded];
        [scroll scrollRectToVisible:stack.arrangedSubviews[selected].frame animated:NO];
    });
    return scroll;
}
- (void)updateSortMenu {
    NSArray *titles = @[SGL(@"settings.localmusic.sort_title", @"Album title"), SGL(@"settings.localmusic.sort_artist", @"Artist"),
        SGL(@"settings.localmusic.sort_recent", @"Recently added")];
    NSMutableArray *actions = [NSMutableArray array];
    __weak typeof(self) weakSelf = self;
    for (SGLocalMusicSort sort = SGLocalMusicSortTitle; sort <= SGLocalMusicSortRecent; ++sort) {
        UIAction *choice = [UIAction actionWithTitle:titles[sort] image:nil identifier:nil handler:^(UIAction *action) {
            SGLocalMusicPage *page = weakSelf;
            if (!page) return;
            page->_sort = sort;
            [page updateSortMenu];
            [page refreshListing];
        }];
        choice.state = _sort == sort ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:choice];
    }
    _sortButton.accessibilityLabel = SGL(@"settings.localmusic.sort", @"Sort albums");
    _sortButton.accessibilityValue = titles[_sort];
    _sortButton.menu = [UIMenu menuWithTitle:_sortButton.accessibilityLabel children:actions];
}
- (UIView *)searchControls {
    _search = [UISearchTextField new];
    _search.placeholder = [self grid] ? SGL(@"settings.localmusic.search_albums", @"Search Albums") :
        SGL(@"settings.localmusic.search_songs", @"Search Songs");
    _search.accessibilityLabel = _search.placeholder;
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    _search.clearButtonMode = UITextFieldViewModeWhileEditing;
    _search.returnKeyType = UIReturnKeySearch;
    _search.keyboardAppearance = SGPageKeyboard();
    _search.delegate = self;
    [_search addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    UIStackView *line = [[UIStackView alloc] initWithArrangedSubviews:@[_search]];
    [line.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    if ([self grid]) {
        _sortButton = [UIButton buttonWithType:UIButtonTypeSystem];
        [_sortButton setImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] forState:UIControlStateNormal];
        _sortButton.tintColor = SGPagePrimary();
        _sortButton.showsMenuAsPrimaryAction = YES;
        [_sortButton.widthAnchor constraintEqualToConstant:44].active = YES;
        [self updateSortMenu];
        line.spacing = 6;
        [line addArrangedSubview:_sortButton];
    }
    return line;
}

#pragma mark - Header and playback

- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style {
    UILabel *label = [UILabel new];
    label.text = text;
    label.textColor = _key ? UIColor.whiteColor : SGPagePrimary();
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    return label;
}
- (void)addHero:(SGLocalMusicGroup *)group {
    _header.backgroundColor = coverColour(nil);
    _header.layer.cornerRadius = 20;
    _header.clipsToBounds = YES;
    UIView *art = [UIView new];
    [art.heightAnchor constraintEqualToConstant:200].active = YES;
    UIImageView *cover = [UIImageView new];
    cover.contentMode = UIViewContentModeScaleAspectFill;
    cover.clipsToBounds = YES;
    cover.layer.cornerRadius = 10;
    cover.layer.cornerCurve = kCACornerCurveContinuous;
    cover.translatesAutoresizingMaskIntoConstraints = NO;
    [art addSubview:cover];
    UILabel *initial = [self label:[self.title substringWithRange:[self.title rangeOfComposedCharacterSequenceAtIndex:0]]
        style:UIFontTextStyleLargeTitle];
    initial.font = [UIFont systemFontOfSize:72 weight:UIFontWeightBold];
    initial.translatesAutoresizingMaskIntoConstraints = NO;
    [art addSubview:initial];
    [NSLayoutConstraint activateConstraints:@[
        [cover.topAnchor constraintEqualToAnchor:art.topAnchor], [cover.bottomAnchor constraintEqualToAnchor:art.bottomAnchor],
        [cover.widthAnchor constraintEqualToAnchor:cover.heightAnchor], [cover.centerXAnchor constraintEqualToAnchor:art.centerXAnchor],
        [initial.centerXAnchor constraintEqualToAnchor:art.centerXAnchor], [initial.centerYAnchor constraintEqualToAnchor:art.centerYAnchor],
    ]];
    [_header addArrangedSubview:art];
    __weak UIStackView *header = _header;
    _coverRequest = [SGLocalMusicArtworkCache.sharedCache load:group.artwork
        pixelSize:(NSUInteger)ceil(200 * self.traitCollection.displayScale) completion:^(UIImage *image) {
            if (!image || !header) return;
            cover.image = image;
            initial.hidden = YES;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                UIColor *colour = coverColour(image);
                dispatch_async(dispatch_get_main_queue(), ^{ header.backgroundColor = colour; });
            });
        }];
    UILabel *title = [self label:self.title style:UIFontTextStyleTitle1];
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [_header addArrangedSubview:title];
    [_header setCustomSpacing:4 afterView:title];
    NSString *count = group.songs.count == 1 ? SGL(@"settings.localmusic.one_song", @"1 song") :
        [NSString stringWithFormat:SGL(@"settings.localmusic.song_count", @"%lu songs"), (unsigned long)group.songs.count];
    if ([_kind isEqual:@"album"]) {
        NSString *byline = [NSString stringWithFormat:@"%@  ·  %@", SGLocalAlbumArtist(group), count];
        SGLocalMusicGroup *artist = [_index artistNamed:group.artist];
        if (artist) {
            __weak typeof(self) weakSelf = self;
            UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
            config.title = byline;
            config.baseForegroundColor = UIColor.whiteColor;
            config.image = [UIImage systemImageNamed:@"chevron.forward" withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleCaption2]];
            config.imagePlacement = NSDirectionalRectEdgeTrailing;
            config.imagePadding = 5;
            UIButton *credit = [UIButton buttonWithConfiguration:config primaryAction:nil];
            [credit addAction:[UIAction actionWithHandler:^(UIAction *action) {
                [weakSelf openGroup:artist kind:@"artist"];
            }] forControlEvents:UIControlEventTouchUpInside];
            credit.accessibilityHint = SGL(@"settings.localmusic.go_artist", @"Go to Artist");
            [_header addArrangedSubview:credit];
            return;
        }
        count = byline;
    }
    [_header addArrangedSubview:[self label:count style:UIFontTextStyleSubheadline]];
}
- (UIButton *)playButton:(BOOL)shuffle {
    UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.image = [UIImage systemImageNamed:shuffle ? @"shuffle" : @"play.fill"];
    config.imagePadding = 7;
    config.title = shuffle ? SGL(@"settings.localmusic.shuffle", @"Shuffle") : SGL(@"settings.localmusic.play", @"Play");
    config.baseForegroundColor = shuffle ? SGPagePrimary() : SGOnAccent();
    config.baseBackgroundColor = shuffle ? SGCardBackground() : SGGreen();
    __weak typeof(self) weakSelf = self;
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
        [weakSelf playAt:0 shuffle:shuffle fromRow:NO];
    }] forControlEvents:UIControlEventTouchUpInside];
    button.accessibilityIdentifier = shuffle ? @"local.shuffle" : @"local.play";
    NSLayoutConstraint *height = [button.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    height.priority = UILayoutPriorityRequired - 1;
    height.active = YES;
    return button;
}
- (void)buildHeader {
    [_coverRequest cancel];
    _search = nil;
    _sortButton = nil;
    self.title = _key ? groupTitle(_listing.group, _kind) : SGL(@"settings.localmusic.library", @"Local Library");
    _header = [UIStackView new];
    _header.axis = UILayoutConstraintAxisVertical;
    _header.spacing = 12;
    _header.layoutMargins = UIEdgeInsetsMake(_key ? 22 : 8, 18, _key ? 20 : 8, 18);
    _header.layoutMarginsRelativeArrangement = YES;
    if (!_key) {
        [_header addArrangedSubview:[self tabs]];
        if (![self groupList]) [_header addArrangedSubview:[self searchControls]];
    } else if (_listing.group) [self addHero:_listing.group];
    _buttons = [[UIStackView alloc] initWithArrangedSubviews:@[[self playButton:NO], [self playButton:YES]]];
    _buttons.axis = SGAccessibilityTextSize() ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    _buttons.distribution = UIStackViewDistributionFillEqually;
    _buttons.spacing = 12;
    _buttons.hidden = YES;
    [_header addArrangedSubview:_buttons];
    _skipped = [self label:SGL(@"settings.localmusic.skipped", @"Some files aren’t ready in Spotify and were left out of this queue.")
        style:UIFontTextStyleFootnote];
    _skipped.accessibilityIdentifier = @"local.skipped";
    _skipped.textColor = _key ? [UIColor colorWithWhite:1 alpha:0.8] : SGQuietText();
    _skipped.hidden = YES;
    [_header addArrangedSubview:_skipped];
    _fittedWidth = 0;
    [self fitHeader];
}
- (void)skippedSongs:(NSNotification *)note {
    if (_offscreen || !note.object || note.object != _listing.songs) return;
    _skipped.hidden = NO;
    _fittedWidth = 0;
    [self fitHeader];
    if (self.viewIfLoaded.window) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, _skipped.text);
}
- (void)clearSkipped {
    if (!_skipped || _skipped.hidden) return;
    _skipped.hidden = YES;
    _fittedWidth = 0;
    [self fitHeader];
}
- (void)updateControls {
    _buttons.hidden = !_listing.songs.count;
    [self updateCommandButtons];
    _fittedWidth = 0;
    [self fitHeader];
}
- (BOOL)commandPending { return _pendingButton || _pendingSong; }
- (void)updateCommandButtons {
    [_pendingWave removeFromSuperview];
    _pendingWave = nil;
    for (UIButton *button in _buttons.arrangedSubviews) {
        button.enabled = ![self commandPending];
        BOOL busy = [_pendingButton isEqual:button.accessibilityIdentifier];
        button.accessibilityValue = busy ? loadingLabel() : nil;
        // Keep the symbol's space reserved so neither label nor button moves.
        UIImageView *icon = button.imageView;
        icon.alpha = busy ? 0 : 1;
        if (!busy || !icon.superview) continue;
        UIColor *ink = [button.accessibilityIdentifier isEqual:@"local.play"] ? SGOnAccent() : SGGreen();
        _pendingWave = loadingWave(18, ink);
        _pendingWave.translatesAutoresizingMaskIntoConstraints = NO;
        [button addSubview:_pendingWave];
        [NSLayoutConstraint activateConstraints:@[
            [_pendingWave.centerXAnchor constraintEqualToAnchor:icon.centerXAnchor],
            [_pendingWave.centerYAnchor constraintEqualToAnchor:icon.centerYAnchor],
            [_pendingWave.widthAnchor constraintEqualToConstant:18],
            [_pendingWave.heightAnchor constraintEqualToConstant:18],
        ]];
    }
}
- (void)fitHeader {
    if (!_header) return;
    CGFloat width = self.tableView.bounds.size.width;
    // A scrolling table lays out every frame. Only measure after a content or width change.
    if (width <= 0 || width == _fittedWidth) return;
    _fittedWidth = width;
    CGSize size = [_header systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (_header != self.tableView.tableHeaderView || _header.frame.size.width != width || _header.frame.size.height != size.height) {
        _header.frame = CGRectMake(0, 0, width, size.height);
        self.tableView.tableHeaderView = _header;
    }
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
    [self fitHeader];
    CGFloat width = self.tableView.safeAreaLayoutGuide.layoutFrame.size.width;
    NSUInteger columns = SGAccessibilityTextSize() ? 1 : MAX(2, MIN(5, floor(width / 185)));
    if (_columns != columns) {
        _columns = columns;
        if ([self grid]) [self.tableView reloadData];
    }
}
- (void)openGroup:(SGLocalMusicGroup *)group kind:(NSString *)kind {
    [_search resignFirstResponder];
    SGLocalMusicPage *page = [[SGLocalMusicPage alloc] initWithIndex:_live ? nil : _index kind:kind key:group.key];
    SGShowPage(self, page);
}
- (void)showPlaybackError:(NSError *)error {
    if (!error || _offscreen || ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSUserCancelledError)) return;
    NSString *message = SGLocalMusicFailureMessage(error);
    if (!SGLocalMusicNeedsSettings(error)) { SGPresentInformation(self, message, nil); return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.localfiles.title", @"Local files")
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.localmusic.settings", @"Local Files Settings")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGOpenSpotifyURI([NSURL URLWithString:@"spotify:config:localfiles"]);
        }]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)commandFinished:(NSError *)error {
    _pendingButton = nil;
    _pendingSong = nil;
    [self updateCommandButtons];
    [self updateVisibleSongs];
    [self showPlaybackError:error];
}
- (void)commandStarted {
    [self clearSkipped];
    [self updateCommandButtons];
    [self updateVisibleSongs];
}
- (void)playAt:(NSUInteger)start shuffle:(BOOL)shuffle fromRow:(BOOL)row {
    if ([self commandPending] || start >= _listing.songs.count) return;
    [_search resignFirstResponder];
    if (row) _pendingSong = _listing.songs[start];
    else _pendingButton = shuffle ? @"local.shuffle" : @"local.play";
    [self commandStarted];
    __weak typeof(self) weakSelf = self;
    SGLocalMusicPlay(_listing.songs, shuffle, start, ^(NSError *error) { [weakSelf commandFinished:error]; });
}
- (void)queueSong:(SGLocalMusicSong *)song next:(BOOL)next {
    if (!song || [self commandPending]) return;
    _pendingSong = song;
    [self commandStarted];
    __weak typeof(self) weakSelf = self;
    SGLocalMusicQueue(song, next, ^(NSError *error) { [weakSelf commandFinished:error]; });
}

#pragma mark - Library and track rows

- (BOOL)artistPreview { return _key && [_kind isEqual:@"artist"] && !_expanded && _listing.songs.count > 5; }
- (BOOL)shelf:(NSInteger)section { return section == 1 && _listing.artistAlbums.count; }
- (NSArray<SGLocalMusicSong *> *)songsInSection:(NSInteger)section {
    if ([self grid] || [self shelf:section]) return nil;
    return _listing.discs.count ? _listing.discs[section] : _listing.songs;
}
- (SGLocalMusicSong *)songAt:(NSIndexPath *)path {
    NSArray *songs = [self songsInSection:path.section];
    if ([self artistPreview] && path.row >= 5) return nil;
    return (NSUInteger)path.row < songs.count ? songs[path.row] : nil;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table {
    if (_listing.discs.count) return _listing.discs.count;
    return _listing.artistAlbums.count ? 2 : 1;
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (!_key || !_listing.group) return nil;
    if ([self shelf:section]) return SGL(@"settings.localmusic.albums", @"Albums");
    if (_listing.discs.count) {
        NSInteger disc = _listing.discs[section].firstObject.disc ?: 1;
        return [NSString stringWithFormat:SGL(@"settings.localmusic.disc", @"Disc %ld"), (long)disc];
    }
    return SGL(@"settings.localmusic.songs", @"Songs");
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return _key ? UITableViewAutomaticDimension : CGFLOAT_MIN;
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    if ([self grid]) return MAX(1, (_listing.groups.count + _columns - 1) / _columns);
    if ([self groupList]) return MAX(1, _listing.groups.count);
    if ([self shelf:section]) return 1;
    if ([self artistPreview]) return 6;
    return MAX(1, [self songsInSection:section].count);
}
- (CGFloat)tableView:(UITableView *)table estimatedHeightForRowAtIndexPath:(NSIndexPath *)path {
    return [self grid] ? (table.bounds.size.width - 36) / _columns + 64 : 64;
}
- (NSString *)emptyMessage {
    if (!_listing) return SGL(@"settings.localmusic.loading", @"Loading local files…");
    if (_search.text.length) return SGL(@"settings.localmusic.no_matches", @"No matches");
    if ([self grid] && _index.songs.count) return SGL(@"settings.localmusic.no_albums", @"Songs without album tags are in All Songs.");
    return SGL(@"settings.localmusic.empty", @"No imported files");
}
- (NSString *)emptyAction {
    if (!_listing || _search.text.length) return nil;
    if (!_index.songs.count) return @"local.empty.add";
    if ([self grid] && !_index.albums.count) return @"local.empty.songs";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    __weak typeof(self) weakSelf = self;
    if ([self grid] && _listing.groups.count) {
        SGLocalMusicAlbumRow *row = [table dequeueReusableCellWithIdentifier:@"grid" forIndexPath:path];
        [row showAlbums:_listing.groups from:path.row * _columns columns:_columns select:^(SGLocalMusicGroup *album) {
            [weakSelf openGroup:album kind:@"album"];
        }];
        return row;
    }
    if ([self shelf:path.section]) {
        SGLocalMusicShelf *cell = [table dequeueReusableCellWithIdentifier:@"shelf" forIndexPath:path];
        [cell showAlbums:_listing.artistAlbums select:^(SGLocalMusicGroup *album) {
            [weakSelf openGroup:album kind:@"album"];
        }];
        return cell;
    }
    SGLocalMusicRowCell *cell = [table dequeueReusableCellWithIdentifier:@"row" forIndexPath:path];
    cell.backgroundColor = UIColor.clearColor;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UIListContentConfiguration *content = cell.defaultContentConfiguration;
    content.textProperties.font = SGStatusFont();
    content.textProperties.color = SGPagePrimary();
    content.secondaryTextProperties.font = SGTitleFont();
    content.secondaryTextProperties.color = SGGrey();
    SGLocalMusicSong *song = [self songAt:path];
    if ([self groupList] && _listing.groups.count) {
        SGLocalMusicGroup *group = _listing.groups[path.row];
        content.text = groupTitle(group, _kind);
        content.image = [UIImage systemImageNamed:[_kind isEqual:@"artist"] ? @"person.crop.square" : @"folder"];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (song) {
        cell.song = song;
        BOOL album = [_kind isEqual:@"album"];
        content.text = album && song.track ? [NSString stringWithFormat:@"%ld   %@", (long)song.track, song.title] : song.title;
        NSString *artist = song.artist.length ? song.artist : unknown();
        content.secondaryText = !album && song.album.length ? [NSString stringWithFormat:@"%@  ·  %@", artist, song.album] : artist;
        if (!album) content.image = [UIImage systemImageNamed:@"music.note"];
    } else if ([self artistPreview]) {
        content.text = SGL(@"settings.localmusic.see_all", @"See All");
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([self emptyAction]) {
        cell.accessibilityIdentifier = [self emptyAction];
        cell.accessibilityTraits |= UIAccessibilityTraitButton;
        BOOL add = [cell.accessibilityIdentifier isEqual:@"local.empty.add"];
        content.text = add ? SGL(@"settings.localmusic.add", @"Add Files") : SGL(@"settings.localmusic.all_songs", @"All Songs");
        content.secondaryText = [self emptyMessage];
        content.secondaryTextProperties.numberOfLines = 0;
        content.textProperties.color = SGGreen();
        content.image = [UIImage systemImageNamed:add ? @"plus.circle.fill" : @"music.note.list"];
        if (!add) cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        if (!_listing) cell.accessoryView = loadingWave(26, SGGreen());
        content.text = [self emptyMessage];
        content.textProperties.alignment = UIListContentTextAlignmentCenter;
        content.textProperties.color = SGGrey();
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    if (content.image) {
        content.imageProperties.maximumSize = CGSizeMake(46, 46);
        content.imageProperties.reservedLayoutSize = CGSizeMake(46, 46);
        content.imageProperties.cornerRadius = 5;
        content.imageProperties.tintColor = cell.accessibilityIdentifier ? SGGreen() : SGGrey();
    }
    cell.contentConfiguration = content;
    [self updateRow:cell];
    return cell;
}
- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)item forRowAtIndexPath:(NSIndexPath *)path {
    if ([item isKindOfClass:SGLocalMusicAlbumRow.class]) { [(SGLocalMusicAlbumRow *)item loadArtwork]; return; }
    if (![item isKindOfClass:SGLocalMusicRowCell.class]) return;
    SGLocalMusicRowCell *cell = (id)item;
    [self updateRow:cell];
    if ([_kind isEqual:@"album"]) return;
    [cell.artworkRequest cancel];
    SGLocalMusicArtworkReference *artwork = [self groupList] && _listing.groups.count ?
        _listing.groups[path.row].artwork : [self songAt:path].artwork;
    __weak UITableViewCell *weakCell = cell;
    cell.artworkRequest = [SGLocalMusicArtworkCache.sharedCache load:artwork
        pixelSize:(NSUInteger)ceil(46 * self.traitCollection.displayScale) completion:^(UIImage *image) {
            UITableViewCell *shown = weakCell;
            if (!shown || !image) return;
            UIListContentConfiguration *content = [(UIListContentConfiguration *)shown.contentConfiguration copy];
            content.image = image;
            shown.contentConfiguration = content;
        }];
}
- (void)tableView:(UITableView *)table didEndDisplayingCell:(UITableViewCell *)item forRowAtIndexPath:(NSIndexPath *)path {
    if ([item isKindOfClass:SGLocalMusicAlbumRow.class]) [(SGLocalMusicAlbumRow *)item cancelArtwork];
    if ([item isKindOfClass:SGLocalMusicRowCell.class]) [((SGLocalMusicRowCell *)item).artworkRequest cancel];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    NSString *action = [self emptyAction];
    if ([action isEqual:@"local.empty.add"]) { [self addFiles]; return; }
    if ([action isEqual:@"local.empty.songs"]) { [self selectKind:@"song"]; return; }
    if ([self grid] || [self shelf:path.section]) return;
    if ([self groupList] && _listing.groups.count) {
        [self openGroup:_listing.groups[path.row] kind:_kind];
    } else if ([self artistPreview] && path.row == 5) {
        _expanded = YES;
        [table reloadData];
    } else {
        SGLocalMusicSong *song = [self songAt:path];
        if (!song) return;
        NSUInteger start = [_listing.songs indexOfObjectIdenticalTo:song];
        if (start != NSNotFound) [self playAt:start shuffle:NO fromRow:YES];
    }
}
- (UIContextMenuConfiguration *)tableView:(UITableView *)table contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    SGLocalMusicSong *song = [self songAt:path];
    if (!song) return nil;
    SGLocalMusicGroup *artist = [_index artistNamed:song.artist];
    SGLocalMusicGroup *album = [_kind isEqual:@"album"] ? nil : [_index albumForSong:song];
    BOOL queue = ![self commandPending] && SGLocalMusicQueueAvailable() && SGLocalMusicCanPlaySongs(@[song]);
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggested) {
        NSMutableArray *actions = [NSMutableArray array];
        if (queue) {
            [actions addObject:[UIAction actionWithTitle:SGL(@"settings.localmusic.play_next", @"Play Next") image:[UIImage systemImageNamed:@"text.line.first.and.arrowtriangle.forward"] identifier:nil handler:^(UIAction *action) {
                [weakSelf queueSong:song next:YES];
            }]];
            [actions addObject:[UIAction actionWithTitle:SGL(@"settings.localmusic.queue", @"Add to Queue") image:[UIImage systemImageNamed:@"text.badge.plus"] identifier:nil handler:^(UIAction *action) {
                [weakSelf queueSong:song next:NO];
            }]];
        }
        if (album) [actions addObject:[UIAction actionWithTitle:SGL(@"settings.localmusic.go_album", @"Go to Album") image:[UIImage systemImageNamed:@"square.stack"] identifier:nil handler:^(UIAction *action) {
            [weakSelf openGroup:album kind:@"album"];
        }]];
        if (artist) [actions addObject:[UIAction actionWithTitle:SGL(@"settings.localmusic.go_artist", @"Go to Artist") image:[UIImage systemImageNamed:@"person"] identifier:nil handler:^(UIAction *action) {
            [weakSelf openGroup:artist kind:@"artist"];
        }]];
        if (song.metadataURI.length) [actions addObject:[UIAction actionWithTitle:SGL(@"settings.edit_info.title", @"Edit info") image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(UIAction *action) {
            SGLocalFilePresentEditor(weakSelf, song.metadataURI);
        }]];
        return [UIMenu menuWithChildren:actions];
    }];
}
@end

UIViewController *SGLocalMusicLibraryPage(BOOL allSongs) {
    return [[SGLocalMusicPage alloc] initWithIndex:nil kind:allSongs ? @"song" : @"album" key:nil];
}
