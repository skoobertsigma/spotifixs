#import "LibrarySupport.h"
#import "Core/SGGlass.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/SongMenuURI.h"
#import "Shared/Player/TrackPlayback.h"
#import "Shared/SpotifyMetadata/SGScopedHeaders.h"
#import "Shared/SpotifyMetadata/SGSpotifyTrack.h"

static NSNotificationName const libraryChange = @"SGLibraryExtrasChanged";

NSString *SGLibText(id value) {
    return [value isKindOfClass:NSString.class] ?
        [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

NSString *SGLibURI(NSString *text, NSString *kind) {
    NSString *input = SGLibText(text);
    if (!input.length || input.length > SGMaximumInboundURLBytes) return nil;
    if (input.length == 22) input = [NSString stringWithFormat:@"spotify:%@:%@", kind ?: @"track", input];
    if ([input hasPrefix:@"spotify:"]) input = SGSongMenuCanonicalURI(input);
    NSString *uri = SGPublicSpotifyURLFromText(input).absoluteString;
    if (!kind && SGSpotifyValidURI(uri, @"album")) return uri;
    return SGSpotifyValidURI(uri, kind ?: @"track") ? uri : nil;
}

NSString *SGLibCurrent(BOOL album) {
    SPTPlayerTrack *track = SGPlayerState().track;
    return SGLibURI(album ? SGTrackAlbumURI(track) : SGURIString(track.URI), album ? @"album" : @"track");
}

NSString *SGLibLink(void) { return SGL(@"library.link", @"Paste a Spotify link or ID"); }
NSString *SGLibSong(void) { return SGL(@"library.song", @"Current song"); }
NSString *SGLibUnavailable(void) {
    return SGL(@"library.unavailable", @"This item is unavailable. Check your Spotify connection and try again.");
}

NSString *SGLibKey(NSString *collection, SGAccountScope *account) {
    return account.key.length && account == SGAccountScope.current ?
        [NSString stringWithFormat:@"spotifyglass.library.%@.%@", collection, account.key] : nil;
}

void SGLibNotice(NSString *title, NSString *detail, BOOL success) {
    [SGGlassNotice showIn:SGTopController().viewIfLoaded.window title:title detail:detail
                   symbol:success ? @"checkmark.circle" : @"exclamationmark.circle"];
}

void SGLibDidChange(SGAccountScope *account) {
    if (account && account == SGAccountScope.current)
        [NSNotificationCenter.defaultCenter postNotificationName:libraryChange object:account];
}

void SGLibPlay(NSArray<NSString *> *songs, SGAccountScope *account) {
    if (!account || account != SGAccountScope.current || !songs.count) return;
    dispatch_block_t failed = ^{
        if (account == SGAccountScope.current)
            SGLibNotice(SGL(@"library.play.error", @"Couldn’t play on this iPhone"), SGLibUnavailable(), NO);
    };
    id<SGContextPlayer> player = (id)(SGPublishedPlayer() ?: SGPlayer());
    Class cls = NSClassFromString(@"SPTPlayerTrack");
    if (SGPlayerPlaybackIsRemote() || ![player respondsToSelector:@selector(playContext:options:)] ||
        ![cls instancesRespondToSelector:@selector(initWithURI:albumURI:artistURI:andUID:)]) { failed(); return; }
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSString *uri in songs) {
        if (!SGSpotifyValidURI(uri, @"track")) { failed(); return; }
        id track = [[cls alloc] initWithURI:[NSURL URLWithString:uri] albumURI:nil artistURI:nil andUID:nil];
        if (!track) { failed(); return; }
        [tracks addObject:track];
    }
    SPTPlayerContext *context = SGTrackContext(tracks, [NSURL URLWithString:@"spotify:internal:spotifyglass"]);
    SPTPlayOptions *options = SGTrackPlayOptions([NSURL URLWithString:songs.firstObject], NO);
    if (account != SGAccountScope.current) return;
    id<SGPlaybackCommand> task = context && options ? [player playContext:context options:options] : nil;
    if (!task) failed();
    else if ([task respondsToSelector:@selector(addErrorCallback:on:)])
        [task addErrorCallback:^(NSError *error) { failed(); } on:dispatch_get_main_queue()];
}

NSDictionary *SGLibRecord(NSString *uri, id title, id artist) {
    return @{@"uri":uri, @"title":SGLibText(title).length ? SGLibText(title) : [uri componentsSeparatedByString:@":"].lastObject,
             @"artist":SGLibText(artist)};
}

BOOL SGLibValidRecord(id entry, BOOL allowAlbum) {
    return [entry isKindOfClass:NSDictionary.class] && SGLibText(entry[@"title"]).length &&
        [entry[@"artist"] isKindOfClass:NSString.class] && (SGSpotifyValidURI(entry[@"uri"], @"track") ||
        (allowAlbum && SGSpotifyValidURI(entry[@"uri"], @"album")));
}

void SGLibLookup(NSString *uri, SGAccountScope *account, void (^reply)(NSDictionary *entry)) {
    if (!account || account != SGAccountScope.current) return;
    BOOL album = SGSpotifyValidURI(uri, @"album");
    if ([uri isEqual:SGLibCurrent(album)]) {
        SPTPlayerTrack *track = SGPlayerState().track;
        NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
        NSString *name = [metadata isKindOfClass:NSDictionary.class] && album ? metadata[@"album_title"] : nil;
        if (!album && [track respondsToSelector:@selector(trackTitle)]) name = track.trackTitle;
        NSString *artist = [track respondsToSelector:@selector(artistName)] ? track.artistName : nil;
        if (SGLibText(name).length) { reply(SGLibRecord(uri, name, artist)); return; }
    }
    if (account != SGSpclientHeaderAccount()) { reply(SGLibRecord(uri, nil, nil)); return; }
    NSData *query = album ? nil : SGSpotifyExtensionRequest(@[uri], @[@(SGSpotifyTrackV4)]);
    SGSpotifyMetadataRequest(album ? SGSpotifyAlbumMetadataPath(uri) : SGSpotifyExtendedMetadataPath, query,
        ^(NSData *data, NSInteger status, NSError *error) {
            NSString *title = nil, *artist = nil;
            if (!error && status == 200 && data.length) {
                if (album) {
                    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                    if ([json isKindOfClass:NSDictionary.class] && (!json[@"uri"] || [json[@"uri"] isEqual:uri]) &&
                        (!json[@"gid"] || [SGSpotifyURIFromGID(json[@"gid"], @"album") isEqual:uri])) {
                        title = json[@"name"];
                        id first = [json[@"artist"] isKindOfClass:NSArray.class] ? [json[@"artist"] firstObject] : nil;
                        if ([first isKindOfClass:NSDictionary.class]) artist = first[@"name"];
                    }
                } else {
                    NSArray *track = SGSpotifyTrackInReply(data, uri);
                    title = SGPBText(SGTrackFields(track, 2, 2).firstObject);
                    artist = SGPBText(SGTrackFields(SGTrackMessage(track, 4), 2, 2).firstObject);
                }
            }
            NSDictionary *entry = SGLibRecord(uri, title, artist);
            dispatch_async(dispatch_get_main_queue(), ^{ if (account == SGAccountScope.current) reply(entry); });
        });
}

@interface SGLibraryRow : NSObject
@property (nonatomic, copy) NSString *name, *detail, *icon;
@property (nonatomic, copy) dispatch_block_t action, remove;
@property (nonatomic) BOOL accent;
@end
@implementation SGLibraryRow
@end

@implementation SGLibraryPage {
    NSMutableArray<NSMutableArray<SGLibraryRow *> *> *_sections;
    NSMutableArray<NSString *> *_headers;
    __weak UIAlertController *_prompt;
}

- (instancetype)initWithTitle:(NSString *)title intro:(NSString *)intro {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = title;
        _intro = intro;
        _account = SGAccountScope.current;
        for (NSString *name in @[SGAccountDidChange, libraryChange])
            [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 60;
    self.tableView.tableHeaderView = SGNote(_intro);
    [self refresh];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
    SGFitNote(self.tableView, self.tableView.tableHeaderView, 16, 0);
}

- (void)changed:(NSNotification *)note {
    if ([note.name isEqual:SGAccountDidChange] || note.object == _account) [self refresh];
}

- (void)accountChanged {}
- (void)populate {}

- (void)refresh {
    SGAccountScope *account = SGAccountScope.current;
    if (_account != account) {
        [_prompt dismissViewControllerAnimated:NO completion:nil];
        _account = account;
        [self accountChanged];
    }
    if (!self.isViewLoaded) return;
    _headers = [NSMutableArray array];
    _sections = [NSMutableArray array];
    if (account) [self populate];
    else [self row:SGL(@"library.signin", @"Sign in to Spotify to continue.") detail:nil icon:@"person" action:nil];
    [self.tableView reloadData];
}

- (void)section:(NSString *)name {
    [_headers addObject:name ?: @""];
    [_sections addObject:[NSMutableArray array]];
}

- (void)row:(NSString *)name detail:(NSString *)detail icon:(NSString *)icon action:(dispatch_block_t)action {
    [self item:name detail:detail icon:icon action:action remove:nil];
    _sections.lastObject.lastObject.accent = action != nil;
}

- (void)item:(NSString *)name detail:(NSString *)detail icon:(NSString *)icon
      action:(dispatch_block_t)action remove:(dispatch_block_t)remove {
    if (!_sections.count) [self section:nil];
    SGLibraryRow *row = [SGLibraryRow new];
    row.name = name;
    row.detail = detail;
    row.icon = icon;
    row.action = action;
    row.remove = remove;
    [_sections.lastObject addObject:row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _sections[section].count; }
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    return _headers[section].length ? SGSectionHeader(table, _headers[section]) : nil;
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return _headers[section].length ? SGSectionHeaderHeight() : SGSectionGap;
}
- (SGLibraryRow *)entry:(NSIndexPath *)path {
    if (path.section >= (NSInteger)_sections.count || path.row >= (NSInteger)_sections[path.section].count) return nil;
    return _sections[path.section][path.row];
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGLibraryRow *row = [self entry:path];
    UITableViewCell *cell = SGDequeueCell(table, @"library");
    SGFillCell(cell, row.name, row.detail, row.accent ? SGAccentText() : row.action ? nil : SGGrey(), row.icon);
    cell.accessibilityTraits = row.action ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    cell.selectionStyle = row.action ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    dispatch_block_t action = [self entry:path].action;
    if (action && _account && _account == SGAccountScope.current) action();
}
- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return [self entry:path].remove != nil; }
- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    dispatch_block_t remove = [self entry:path].remove;
    if (style == UITableViewCellEditingStyleDelete && remove && _account && _account == SGAccountScope.current) remove();
}

- (void)prompt:(NSString *)title hint:(NSString *)hint initial:(NSString *)value apply:(void (^)(NSString *text))apply {
    SGAccountScope *scope = _account;
    UIAlertController *dialog = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    _prompt = dialog;
    [dialog addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = hint;
        field.text = value;
        field.keyboardAppearance = SGPageKeyboard();
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    __weak UITextField *field = dialog.textFields.firstObject;
    [dialog addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [dialog addAction:[UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            if (scope && scope == SGAccountScope.current) apply(SGLibText(field.text));
        }]];
    SGPresentDark(dialog);
    [self presentViewController:dialog animated:YES completion:nil];
}

- (void)askURI:(NSString *)kind title:(NSString *)title apply:(void (^)(NSString *uri))apply {
    [self prompt:title hint:SGLibLink() initial:nil apply:^(NSString *text) {
        NSString *uri = SGLibURI(text, kind);
        if (uri) apply(uri);
        else SGLibNotice(title, SGL(@"library.invalid", @"Check the Spotify link or ID and try again."), NO);
    }];
}
@end
