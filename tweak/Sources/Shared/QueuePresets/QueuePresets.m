#import "QueuePresets.h"
#import "PresetStore.h"
#import "PresetPlayback.h"
#import "Shared/PlaybackTools/PlaybackPage.h"
#import "Core/SGDataRoot.h"
#import "Core/SGGlass.h"
#import "Core/SGLocalize.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/GlassNotice/SGGlassNotice.h"
#import "Shared/Player/PlayerState.h"

static NSString *title(void) { return SGL(@"settings.listening.presets", @"Queue Presets"); }
static NSString *saveTitle(void) { return SGL(@"presets.save", @"Save current queue"); }
static NSString *renameTitle(void) { return SGL(@"presets.rename", @"Rename"); }
static NSString *storageError(void) { return SGL(@"presets.storage", @"Couldn’t access your queue presets. Reopen the list and try again."); }
static NSString *signIn(void) { return SGL(@"presets.account", @"Sign in to Spotify to use Queue Presets."); }
static NSString *unavailable(void) { return SGL(@"presets.unavailable", @"Can’t restore this queue right now. Play on this iPhone and try again."); }
static NSString *trim(NSString *value) { return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }

static dispatch_queue_t fileQueue(void) {
    static dispatch_once_t once;
    static dispatch_queue_t queue;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.queuePresets", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

static NSURL *fileFor(SGAccountScope *account) {
    if (account != SGAccountScope.current || !account.key.length) return nil;
    NSURL *folder = [SGDataRoot(NSApplicationSupportDirectory) URLByAppendingPathComponent:@"QueuePresets" isDirectory:YES];
    return [folder URLByAppendingPathComponent:[account.key stringByAppendingPathExtension:@"plist"]];
}

static NSString *summary(NSDictionary *record) {
    NSArray *songs = record[@"songs"];
    NSDictionary *now = songs.firstObject;
    int seconds = [record[@"seconds"] intValue];
    NSString *time = seconds < 3600 ? [NSString stringWithFormat:@"%d:%02d", seconds / 60, seconds % 60]
        : [NSString stringWithFormat:@"%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60];
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:now[@"title"], time, nil];
    [parts addObject:[NSString stringWithFormat:SGL(@"presets.upcoming", @"Up next · %lu"), (unsigned long)songs.count - 1]];
    NSUInteger skipped = [record[@"skipped"] unsignedIntegerValue];
    if (skipped) [parts addObject:[NSString stringWithFormat:SGL(@"presets.skipped", @"Skipped · %lu"), (unsigned long)skipped]];
    return [parts componentsJoinedByString:@" · "];
}

@interface SGQueuePresetsController : SGModPage
@property (nonatomic, strong) SGAccountScope *account;
@property (nonatomic, copy) NSDictionary *record;
@property (nonatomic) BOOL detail, working;
@end

@implementation SGQueuePresetsController {
    NSArray<NSDictionary *> *_saved;
    NSUInteger _revision;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:SGAccountDidChange object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.detail) [self showPreset];
    else [self loadList];
}

- (void)accountChanged {
    if (self.account == SGAccountScope.current) return;
    ++_revision;
    self.working = NO;
    _saved = nil;
    self.record = nil;
    self.title = title();
    [self.presentedViewController dismissViewControllerAnimated:NO completion:nil];
    if (self.detail) [self updateIntro:signIn() sections:@[]];
    else [self loadList];
}

- (void)loadList {
    SGAccountScope *account = SGAccountScope.current;
    if (self.account != account) _saved = nil;
    self.account = account;
    NSUInteger revision = ++_revision;
    if (!account) { [self updateIntro:signIn() sections:@[]]; return; }
    if (!_saved) [self updateIntro:SGL(@"settings.stats.status.loading", @"Loading…") sections:@[]];
    dispatch_async(fileQueue(), ^{
        NSArray *saved = SGPresetRead(fileFor(account));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (account != SGAccountScope.current || revision != self->_revision) return;
            self->_saved = saved;
            [self showList];
        });
    });
}

- (void)showList {
    __weak typeof(self) weakSelf = self;
    if (!_saved) {
        SGModRow *retry = SGActionRow(SGL(@"settings.lyrics.retry", @"Retry"), nil, ^{ [weakSelf loadList]; });
        [self updateIntro:storageError() sections:@[SGSection(nil, @[retry])]];
        return;
    }
    SGModRow *save = SGWithSymbol(SGActionRow(saveTitle(), nil, ^{ [weakSelf capture]; }), @"plus.circle");
    save.color = SGAccentText();
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGSection(nil, @[save])];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *preset in _saved) {
        SGModRow *row = SGActionRow(preset[@"name"], summary(preset), ^{ [weakSelf open:preset]; });
        [rows addObject:SGWithSymbol(row, @"music.note.list")];
    }
    if (rows.count) [sections addObject:SGSection(nil, rows)];
    NSString *intro = [NSString stringWithFormat:SGL(@"presets.hint", @"Keep up to %d presets for this account on this device. Each saves the current song, position and up to %d upcoming songs reported by Spotify. Local files, episodes and unavailable entries are skipped."), SGPresetLimit, SGPresetUpcomingLimit];
    [self updateIntro:intro sections:sections];
}

- (void)open:(NSDictionary *)preset {
    if (self.working || self.account != SGAccountScope.current) return;
    SGQueuePresetsController *page = [[SGQueuePresetsController alloc] initWithTitle:preset[@"name"] intro:nil sections:@[] footer:nil];
    page.detail = YES;
    page.account = self.account;
    page.record = preset;
    SGShowPage(self, page);
}

- (void)showPreset {
    if (!self.record || self.account != SGAccountScope.current) {
        self.title = title();
        [self updateIntro:signIn() sections:@[]];
        return;
    }
    self.title = self.record[@"name"];
    __weak typeof(self) weakSelf = self;
    SGModRow *restore = SGWithSymbol(SGActionRow(SGL(@"presets.restore", @"Restore queue"), summary(self.record),
        ^{ [weakSelf confirm:YES]; }), @"play.fill");
    restore.color = SGAccentText();
    SGModRow *rename = SGWithSymbol(SGActionRow(renameTitle(), nil, ^{ [weakSelf namePreset:weakSelf.record]; }), @"pencil");
    SGModRow *remove = SGWithSymbol(SGActionRow(SGL(@"common.delete", @"Delete"), nil, ^{ [weakSelf confirm:NO]; }), @"trash");
    remove.color = SGRed();
    NSMutableArray *sections = [NSMutableArray arrayWithObject:SGSection(nil, @[restore, rename, remove])];
    NSArray *songs = self.record[@"songs"];
    NSDictionary *now = songs.firstObject;
    [sections addObject:SGSection(SGL(@"settings.player.queue.now", @"Now Playing"),
        @[SGActionRow(now[@"title"], now[@"artist"], nil)])];
    NSMutableArray *tracks = [NSMutableArray array];
    for (NSUInteger i = 1; i < songs.count; i++) {
        NSDictionary *entry = songs[i];
        [tracks addObject:SGActionRow(entry[@"title"], entry[@"artist"], nil)];
    }
    if (tracks.count) [sections addObject:SGSection(SGL(@"settings.player.queue.playing_next", @"Playing Next"), tracks)];
    [self updateIntro:nil sections:sections];
}

- (void)notice:(NSString *)message success:(BOOL)success {
    if (self.viewIfLoaded.window)
        [SGGlassNotice showIn:self.view.window title:message detail:nil symbol:success ? @"checkmark.circle" : @"exclamationmark.circle"];
}

- (void)write:(NSDictionary *)replacement {
    SGAccountScope *account = self.account;
    if (!account || account != SGAccountScope.current || self.working) return;
    self.working = YES;
    NSDictionary *original = self.record;
    dispatch_async(fileQueue(), ^{
        BOOL ok = SGPresetWrite(fileFor(account), original, replacement);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (account != SGAccountScope.current) return;
            self.working = NO;
            if (!ok) { [self notice:storageError() success:NO]; return; }
            if (!self.detail) [self loadList];
            else if (replacement) {
                self.record = replacement;
                [self showPreset];
            } else if (self.navigationController.topViewController == self) {
                [self.navigationController popViewControllerAnimated:YES];
            }
        });
    });
}

- (void)capture {
    if (self.working || self.account != SGAccountScope.current) return;
    if (_saved.count >= SGPresetLimit) {
        SGPresentInformation(self, title(), SGL(@"presets.full", @"Delete a preset before saving another one."));
        return;
    }
    NSDictionary *draft = SGPlayerPlaybackIsRemote() ? nil : SGPresetCapture(SGPlayerState());
    if (!draft) {
        SGPresentInformation(self, title(), SGL(@"presets.need_song", @"Play a Spotify song on this iPhone and wait for the queue to load. Local files and episodes can’t start a preset."));
        return;
    }
    [self namePreset:draft];
}

- (void)presentPrompt:(UIAlertController *)alert {
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)namePreset:(NSDictionary *)draft {
    if (self.working || !draft || self.account != SGAccountScope.current) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.detail ? renameTitle() : saveTitle()
        message:summary(draft) preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = [NSString stringWithFormat:SGL(@"presets.name", @"Preset name (up to %d characters)"), SGPresetNameLimit];
        field.text = draft[@"name"];
        field.keyboardAppearance = SGPageKeyboard();
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak UITextField *field = alert.textFields.firstObject;
    __weak typeof(self) weakSelf = self;
    UIAlertAction *save = [UIAlertAction actionWithTitle:SGL(@"common.save", @"Save") style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *action) {
            NSMutableDictionary *record = [draft mutableCopy];
            record[@"name"] = trim(field.text);
            [weakSelf write:record.copy];
        }];
    save.enabled = self.detail;
    [field addAction:[UIAction actionWithHandler:^(UIAction *action) {
        NSUInteger count = trim(field.text).length;
        save.enabled = count > 0 && count <= SGPresetNameLimit;
    }] forControlEvents:UIControlEventEditingChanged];
    [alert addAction:save];
    [self presentPrompt:alert];
}

- (void)confirm:(BOOL)restore {
    if (self.working || !self.record || self.account != SGAccountScope.current) return;
    NSString *question = restore ? SGL(@"presets.replace", @"Replace your current queue?")
                                 : SGL(@"presets.delete", @"Delete this preset?");
    NSString *message = self.record[@"name"];
    if (restore) {
        NSString *warning = SGL(@"presets.warning", @"Playback will start at the saved position. This replaces your queue, including manually added songs, and turns off shuffle and repeat. Spotify may skip unavailable songs.");
        message = [NSString stringWithFormat:@"%@\n\n%@", summary(self.record), warning];
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:question message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:restore ? SGL(@"presets.restore", @"Restore queue") : SGL(@"common.delete", @"Delete")
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            if (restore) [weakSelf restore];
            else [weakSelf write:nil];
        }]];
    [self presentPrompt:alert];
}

- (void)restore {
    if (self.working || !self.record || self.account != SGAccountScope.current) return;
    self.working = YES;
    [SGGlassNotice showIn:self.view.window title:SGL(@"presets.restoring", @"Restoring queue…")
                   detail:nil symbol:@"clock.arrow.circlepath"];
    __weak typeof(self) weakSelf = self;
    NSDictionary *original = SGPlaybackCapture();
    SGPresetRestore(self.record, self.account, ^(SGPresetOutcome result) {
        if (result == SGPresetRestored) SGRememberQueueReplacement(original);
        weakSelf.working = NO;
        NSString *message = result == SGPresetRestored ? SGL(@"presets.restored", @"Queue restored")
            : result == SGPresetUnavailable ? unavailable()
            : SGL(@"presets.unconfirmed", @"Couldn’t confirm the saved position or order. Check what’s playing before trying again.");
        [weakSelf notice:message success:result == SGPresetRestored];
    });
}
@end

UIViewController *SGQueuePresetsPage(void) {
    return [[SGQueuePresetsController alloc] initWithTitle:title() intro:nil sections:@[] footer:nil];
}
