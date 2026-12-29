#import "SmartPlaylists.h"
#import "SGSmartPages.h"
#import "Core/SGDataRoot.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"

NSString *SGSmartTitle(void) { return SGL(@"settings.listening.smart", @"Smart Playlists"); }
NSString *SGSmartAccountMessage(void) {
    return SGL(@"smart.account", @"Sign in to Spotify and reopen Smart Playlists.");
}
NSString *SGSmartStorageMessage(void) {
    return SGL(@"smart.storage", @"Couldn’t access your saved rules. Reopen Smart Playlists and try again.");
}

NSURL *SGSmartFile(SGAccountScope *account) {
    if (!account.key.length || account != SGAccountScope.current) return nil;
    NSURL *directory = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"SmartPlaylists" isDirectory:YES];
    return [directory URLByAppendingPathComponent:[account.key stringByAppendingPathExtension:@"plist"]];
}

static NSArray<NSString *> *sources(void) {
    return @[SGL(@"settings.tabbar.tab.liked_songs", @"Liked Songs"), SGL(@"settings.echo.history", @"Listening history")];
}

static NSString *fieldTitle(NSString *field) {
    if ([field isEqual:@"name"]) return SGL(@"settings.pixie.playlist.name", @"Playlist name");
    if ([field isEqual:@"artist"]) return SGL(@"smart.artist", @"Artist contains");
    if ([field isEqual:@"liked"]) return SGL(@"smart.liked", @"Date liked");
    if ([field isEqual:@"days"]) return SGL(@"smart.days", @"Minimum days since last play");
    return SGL(@"smart.minimum", @"Minimum plays");
}

NSString *SGSmartSummary(SGSmartRule *rule) {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:sources()[[rule[@"source"] isEqual:@"history"]]];
    if (rule[@"artist"].length) [parts addObject:rule[@"artist"]];
    if (rule[@"liked"].length) [parts addObject:rule[@"liked"]];
    if (rule[@"days"].length)
        [parts addObject:[NSString stringWithFormat:SGL(@"smart.days.summary", @"Days since last play · %@+"), rule[@"days"]]];
    if (rule[@"minimum"].length)
        [parts addObject:[NSString stringWithFormat:SGL(@"smart.minimum.summary", @"%@+ plays"), rule[@"minimum"]]];
    return [parts componentsJoinedByString:@" · "];
}

static NSString *trim(NSString *value) {
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

@interface SGSmartEditorPage : SGModPage
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) SGSmartRule *previous;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *draft;
@property (nonatomic, copy) void (^saved)(SGSmartRule *);
@end

@implementation SGSmartEditorPage

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(rebuild) name:SGAccountDidChange object:nil];
    [self rebuild];
}

- (void)editField:(NSString *)field {
    if (self.account != SGAccountScope.current) return;
    BOOL number = [field isEqual:@"days"] || [field isEqual:@"minimum"];
    BOOL date = [field isEqual:@"liked"];
    NSString *hint = date ? SGL(@"smart.date.hint", @"Enter a year, month or date, like 2024, 2024-06 or 2024-06-15.")
        : number ? SGL(@"smart.number.hint", @"Enter a positive number up to 999999. Leave blank to remove the filter.")
        : SGL(@"smart.text.hint", @"Up to 120 characters");
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:fieldTitle(field)
        message:hint preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *input) {
        input.text = self.draft[field];
        input.clearButtonMode = UITextFieldViewModeAlways;
        input.keyboardAppearance = SGPageKeyboard();
        input.keyboardType = number ? UIKeyboardTypeASCIICapableNumberPad : date ? UIKeyboardTypeNumbersAndPunctuation : UIKeyboardTypeDefault;
    }];
    __weak typeof(self) weakSelf = self;
    __weak UITextField *input = alert.textFields.firstObject;
    UIAlertAction *apply = [UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK")
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            SGSmartEditorPage *page = weakSelf;
            NSString *value = trim(input.text);
            if (page.account != SGAccountScope.current || !SGSmartValidField(field, value)) return;
            page.draft[field] = value;
            [page rebuild];
        }];
    apply.enabled = SGSmartValidField(field, trim(input.text));
    [input addAction:[UIAction actionWithHandler:^(UIAction *action) {
        apply.enabled = SGSmartValidField(field, trim(input.text));
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:apply];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)save {
    if (!self.draft[@"name"].length) { [self editField:@"name"]; return; }
    SGSmartRule *rule = self.draft.copy;
    if (!SGSmartWrite(SGSmartFile(self.account), self.previous, rule)) {
        SGPresentInformation(self, SGSmartTitle(), SGSmartStorageMessage());
        return;
    }
    if (self.saved) self.saved(rule);
    [self.navigationController popViewControllerAnimated:YES];
}

- (SGModRow *)field:(NSString *)field {
    NSString *value = self.draft[field];
    if (!value.length && ![field isEqual:@"name"]) value = SGL(@"smart.any", @"Any");
    __weak typeof(self) weakSelf = self;
    return SGActionRow(fieldTitle(field), value, ^{ [weakSelf editField:field]; });
}

- (void)rebuild {
    if (self.account != SGAccountScope.current) {
        [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
        self.draft = nil;
        self.previous = nil;
        [self updateIntro:SGSmartAccountMessage() sections:@[]];
        return;
    }
    __weak typeof(self) weakSelf = self;
    NSArray *choices = sources();
    SGModRow *source = SGMenuRow(SGL(@"smart.source", @"Source"), choices, ^NSString *{
        return choices[[weakSelf.draft[@"source"] isEqual:@"history"]];
    }, ^(NSInteger index) {
        weakSelf.draft[@"source"] = index ? @"history" : @"likes";
        if (index) weakSelf.draft[@"liked"] = @"";
        [weakSelf rebuild];
    });
    NSMutableArray *filters = [NSMutableArray arrayWithObject:[self field:@"artist"]];
    if ([self.draft[@"source"] isEqual:@"likes"]) [filters addObject:[self field:@"liked"]];
    [filters addObject:[self field:@"days"]];
    [filters addObject:[self field:@"minimum"]];
    SGModRow *save = SGWithSymbol(SGActionRow(SGL(@"common.save", @"Save"), nil, ^{ [weakSelf save]; }), @"checkmark");
    save.color = SGAccentText();
    [self updateIntro:nil sections:@[
        SGSection(nil, @[[self field:@"name"], source]),
        SGNotedSection(SGL(@"smart.match", @"Match all filters"), filters,
            SGL(@"smart.filters.hint", @"Plays come from this device’s listening history. The days filter includes songs with no recorded plays. Set minimum plays to 1 to exclude them.")),
        SGSection(nil, @[save])
    ]];
}
@end

UIViewController *SGSmartEditor(SGAccountScope *account, SGSmartRule *rule, void (^saved)(SGSmartRule *)) {
    if (!account || account != SGAccountScope.current) return nil;
    SGSmartEditorPage *page = [[SGSmartEditorPage alloc] initWithTitle:rule ? SGL(@"smart.edit", @"Edit playlist") :
        SGL(@"smart.create", @"New smart playlist") intro:nil sections:@[] footer:nil];
    page.account = account;
    page.previous = rule;
    page.draft = [rule mutableCopy] ?: [@{@"id": NSUUID.UUID.UUIDString, @"name": @"", @"source": @"likes",
        @"artist": @"", @"liked": @"", @"days": @"", @"minimum": @""} mutableCopy];
    page.saved = saved;
    return page;
}

@interface SGSmartListPage : SGModPage
@end

@implementation SGSmartListPage
- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reloadRules) name:SGAccountDidChange object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadRules];
}

- (void)reloadRules {
    SGAccountScope *account = SGAccountScope.current;
    NSArray *rules = SGSmartRead(SGSmartFile(account));
    __weak typeof(self) weakSelf = self;
    if (!rules) {
        SGModRow *retry = SGActionRow(SGL(@"settings.lyrics.retry", @"Retry"), nil, ^{ [weakSelf reloadRules]; });
        [self updateIntro:account ? SGSmartStorageMessage() : SGSmartAccountMessage() sections:@[SGSection(nil, @[retry])]];
        return;
    }
    SGModRow *create = SGActionRow(SGL(@"smart.create", @"New smart playlist"), nil, ^{
        SGShowPage(weakSelf, SGSmartEditor(account, nil, nil));
    });
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGSection(nil, @[SGWithTile(create, @"plus", UIColor.systemGreenColor)])];
    NSMutableArray *rows = [NSMutableArray array];
    for (SGSmartRule *rule in rules) {
        SGModRow *row = SGActionRow(rule[@"name"], SGSmartSummary(rule), ^{
            SGShowPage(weakSelf, SGSmartResults(account, rule));
        });
        [rows addObject:SGWithTile(row, @"music.note.list", UIColor.systemPinkColor)];
    }
    if (rows.count) [sections addObject:SGSection(nil, rows)];
    [self updateIntro:SGL(@"smart.intro", @"Save rules for this account on this device. Playlists update each time you open them. Pull down to refresh the songs.")
             sections:sections];
}
@end

UIViewController *SGSmartPlaylistsPage(void) {
    SGSmartListPage *page = [[SGSmartListPage alloc] initWithTitle:SGSmartTitle() intro:nil sections:@[] footer:nil];
    page.tiles = YES;
    return page;
}
