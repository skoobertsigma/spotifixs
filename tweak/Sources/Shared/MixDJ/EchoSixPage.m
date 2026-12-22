#import "EchoSixJob.h"
#import "EchoSixAudio.h"
#import "Core/SGCore.h"
#import "Shared/LocalFiles/LocalAudioImport.h"
#import "Shared/LocalFiles/LocalMusicStore.h"
#import "Shared/Player/PlayerState.h"
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <mach/mach_time.h>

static NSString *sixTitle(void) { return SGL(@"settings.echo6.title", @"Offline stems"); }
static NSString *timeLabel(double seconds) {
    NSInteger t = (NSInteger)MAX(0, seconds);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(t / 60), (long)(t % 60)];
}

static void pauseLocal(void) {
    id<SPTPlayer> player = SGPlayerInstance();
    if (SGPlayerState().isPlaying && !SGPlayerPlaybackIsRemote() && [player respondsToSelector:@selector(pause:)])
        [player pause:nil];
}

static void confirmDelete(UIViewController *page, NSString *title, void (^remove)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.delete", @"Delete") style:UIAlertActionStyleDestructive
        handler:^(UIAlertAction *action) { remove(); }]];
    SGPresentDark(alert);
    [page presentViewController:alert animated:YES completion:nil];
}

static UILabel *sixLabel(NSString *text, UIFontTextStyle style) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    return label;
}

static UIButton *sixButton(NSString *image, NSString *name, id owner, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityLabel = name;
    [button setImage:[UIImage systemImageNamed:image] forState:UIControlStateNormal];
    [button.widthAnchor constraintEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    [button addTarget:owner action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

// Six player nodes on one audio clock. Playback opens the WAVs directly and
// never creates an inference session, even after the model has been removed.
@interface SGEchoSixMixer : UIViewController <SGPlayerStateObserver>
@property (nonatomic, strong) NSURL *project;
@end

@implementation SGEchoSixMixer {
    NSArray<NSString *> *_names;
    AVAudioEngine *_engine;
    AVAudioPlayerNode *_nodes[SixCount];
    AVAudioFile *_files[SixCount];
    AVAudioFramePosition _length, _start;
    UISlider *_levels[SixCount], *_seek;
    UIButton *_mutes[SixCount], *_solos[SixCount], *_play;
    UILabel *_clock;
    NSInteger _solo;
    NSUInteger _generation;
    NSTimer *_timer;
}

- (NSURL *)mixURL { return [_project URLByAppendingPathComponent:@"mix.plist"]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor colorWithRed:.047 green:.084 blue:.143 alpha:1];
    self.view.tintColor = [UIColor colorWithRed:.57 green:.90 blue:1 alpha:1];
    NSDictionary *info = SGEchoSixInfo(_project);
    self.title = info[@"title"];
    _length = [info[@"frames"] longLongValue];
    _solo = -1;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction
        target:self action:@selector(exportTracks)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel = SGL(@"settings.echo6.export", @"Save six WAV files");
    _names = @[SGL(@"settings.echostage.drums", @"Drums"), SGL(@"settings.echostage.bass", @"Bass"),
               SGL(@"settings.echostage.other", @"Other"), SGL(@"settings.echostage.vocals", @"Vocals"),
               SGL(@"settings.echo6.guitar", @"Guitar"), SGL(@"settings.echo6.piano", @"Piano")];
    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10;
    [scroll addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide, *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:14],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24]
    ]];
    _play = sixButton(@"play.fill", nil, self, @selector(toggle));
    _seek = [UISlider new];
    _seek.accessibilityLabel = SGL(@"settings.echo6.seek", @"Playback position");
    [_seek addTarget:self action:@selector(scrub) forControlEvents:UIControlEventValueChanged];
    _seek.continuous = NO;
    _clock = sixLabel(nil, UIFontTextStyleFootnote);
    _clock.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];
    [_clock setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *transport = [[UIStackView alloc] initWithArrangedSubviews:@[_play, _seek, _clock]];
    transport.spacing = 9;
    [stack addArrangedSubview:transport];
    NSDictionary *mix = [NSDictionary dictionaryWithContentsOfURL:self.mixURL error:nil];
    for (int i = 0; i < SixCount; i++) {
        NSString *name = _names[i], *key = @(SixFiles[i]);
        UILabel *title = sixLabel(name, UIFontTextStyleHeadline);
        UIButton *mute = _mutes[i] = sixButton(@"speaker.wave.2", [NSString stringWithFormat:SGL(@"settings.echo6.mute", @"Mute %@"), name],
                                                self, @selector(mute:));
        UIButton *solo = _solos[i] = sixButton(@"headphones", [NSString stringWithFormat:SGL(@"settings.echo6.solo", @"Solo %@"), name],
                                                self, @selector(solo:));
        mute.tag = solo.tag = i;
        mute.selected = [mix[key][@"mute"] boolValue];
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[title, mute, solo]];
        row.alignment = UIStackViewAlignmentCenter;
        UISlider *level = _levels[i] = [UISlider new];
        level.accessibilityLabel = name;
        level.value = mix[key][@"level"] ? [mix[key][@"level"] floatValue] : 1;
        [level addTarget:self action:@selector(updateMix) forControlEvents:UIControlEventValueChanged];
        [level addTarget:self action:@selector(saveMix) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
        UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[row, level]];
        group.axis = UILayoutConstraintAxisVertical;
        group.layoutMargins = UIEdgeInsetsMake(0, 14, 10, 14);
        group.layoutMarginsRelativeArrangement = YES;
        group.backgroundColor = [UIColor colorWithWhite:1 alpha:.06];
        group.layer.cornerRadius = 14;
        [stack addArrangedSubview:group];
    }
    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:SGL(@"settings.echo6.reset", @"Reset mix") forState:UIControlStateNormal];
    [reset addTarget:self action:@selector(reset) forControlEvents:UIControlEventTouchUpInside];
    [reset.heightAnchor constraintEqualToConstant:44].active = YES;
    [stack addArrangedSubview:reset];
    UILabel *note = sixLabel(SGL(@"settings.echo6.export_note", @"Share saves the six original tracks. Your fader settings stay in this mix."), UIFontTextStyleFootnote);
    note.textColor = UIColor.secondaryLabelColor;
    [stack addArrangedSubview:note];
    [self updateMix];
    [self tick];
    SGAddPlayerStateObserver(self);
    for (NSNotificationName name in @[AVAudioSessionInterruptionNotification, AVAudioSessionRouteChangeNotification,
                                       UIApplicationDidEnterBackgroundNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interruption:) name:name object:nil];
    }
}

- (void)updateMix {
    for (int i = 0; i < SixCount; i++) {
        BOOL mute = _mutes[i].selected;
        _solos[i].selected = _solo == i;
        _solos[i].tintColor = _solo == i ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
        _mutes[i].tintColor = mute ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
        [_mutes[i] setImage:[UIImage systemImageNamed:mute ? @"speaker.slash.fill" : @"speaker.wave.2"] forState:UIControlStateNormal];
        BOOL heard = !mute && (_solo < 0 || _solo == i);
        _levels[i].alpha = heard ? 1 : .45;
        _levels[i].accessibilityValue = [NSString stringWithFormat:@"%.0f%%", _levels[i].value * 100];
        _nodes[i].volume = heard ? _levels[i].value : 0;
    }
}

- (void)saveMix {
    NSMutableDictionary *mix = [NSMutableDictionary dictionary];
    for (int i = 0; i < SixCount; i++)
        mix[@(SixFiles[i])] = @{@"level":@(_levels[i].value), @"mute":@(_mutes[i].selected)};
    [mix writeToURL:self.mixURL error:nil];
}

- (void)mute:(UIButton *)sender {
    sender.selected = !sender.selected;
    if (_solo == sender.tag) _solo = -1;
    [self updateMix];
    [self saveMix];
}

- (void)solo:(UIButton *)sender {
    _solo = _solo == sender.tag ? -1 : sender.tag;
    if (_solo >= 0) _mutes[_solo].selected = NO;
    [self updateMix];
    [self saveMix];
}

- (void)reset {
    _solo = -1;
    for (int i = 0; i < SixCount; i++) { _levels[i].value = 1; _mutes[i].selected = NO; }
    [self updateMix];
    [self saveMix];
}

- (AVAudioFramePosition)position {
    AVAudioTime *render = _nodes[0].lastRenderTime;
    AVAudioTime *player = render ? [_nodes[0] playerTimeForNodeTime:render] : nil;
    return MIN(_length, _start + (player.sampleTimeValid ? MAX(0, player.sampleTime) : 0));
}

- (void)tick {
    if (_seek.tracking) return;
    int64_t position = self.position;
    _seek.value = _length ? (float)position / _length : 0;
    _clock.text = [NSString stringWithFormat:@"%@ / %@", timeLabel((double)position / SixRate), timeLabel((double)_length / SixRate)];
    _seek.accessibilityValue = _clock.text;
    _play.accessibilityLabel = _engine ? SGL(@"settings.karaoke.card.pause.a11y", @"Pause") : SGL(@"settings.karaoke.card.play.a11y", @"Play");
    [_play setImage:[UIImage systemImageNamed:_engine ? @"pause.fill" : @"play.fill"] forState:UIControlStateNormal];
}

- (void)stop {
    _generation++;
    [_timer invalidate];
    _timer = nil;
    _start = self.position;
    [_engine stop];
    for (int i = 0; i < SixCount; i++) { [_nodes[i] stop]; _nodes[i] = nil; _files[i] = nil; }
    _engine = nil;
    [self tick];
}

- (BOOL)start {
    if (!_length || SGEchoSixJob.shared.busy) return NO;
    if (_start >= _length) _start = 0;
    pauseLocal();
    _engine = [AVAudioEngine new];
    NSArray<NSURL *> *files = SGEchoSixFiles(_project);
    NSUInteger generation = ++_generation;
    __weak typeof(self) weak = self;
    AVAudioPlayerNodeCompletionHandler finish = ^(AVAudioPlayerNodeCompletionCallbackType type) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGEchoSixMixer *page = weak;
            if (!page || page->_generation != generation) return;
            [page stop];
            page->_start = 0;
            [page tick];
        });
    };
    for (int i = 0; i < SixCount; i++) {
        AVAudioFile *file = _files[i] = [[AVAudioFile alloc] initForReading:files[i] error:nil];
        if (!file || file.length != _length || file.processingFormat.channelCount != 2 || file.processingFormat.sampleRate != SixRate) return NO;
        AVAudioPlayerNode *node = _nodes[i] = [AVAudioPlayerNode new];
        [_engine attachNode:node];
        [_engine connect:node to:_engine.mainMixerNode format:file.processingFormat];
        [node scheduleSegment:file startingFrame:_start frameCount:(AVAudioFrameCount)(_length - _start) atTime:nil
            completionCallbackType:AVAudioPlayerNodeCompletionDataPlayedBack completionHandler:i == 0 ? finish : nil];
    }
    [self updateMix];
    if (![AVAudioSession.sharedInstance setActive:YES error:nil] || ![_engine startAndReturnError:nil]) return NO;
    AVAudioTime *when = [AVAudioTime timeWithHostTime:mach_absolute_time() + [AVAudioTime hostTimeForSeconds:.12]];
    for (int i = 0; i < SixCount; i++) [_nodes[i] playAtTime:when];
    _timer = [NSTimer scheduledTimerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer) { [weak tick]; }];
    [self tick];
    return YES;
}

- (void)toggle {
    if (_engine) { [self stop]; return; }
    if ([self start]) return;
    [self stop];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:sixTitle()
        message:SGL(@"settings.echo6.cannot_play", @"Couldn’t play this mix. Check the audio output and try again.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleDefault handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)scrub {
    int64_t position = llround((double)_seek.value * _length);
    BOOL resume = _engine != nil;
    [self stop];
    _start = position;
    if (resume) [self toggle];
    [self tick];
}

- (void)interruption:(NSNotification *)note {
    if ([note.name isEqual:AVAudioSessionRouteChangeNotification] &&
        [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) return;
    dispatch_async(dispatch_get_main_queue(), ^{ if (self->_engine) [self stop]; });
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_engine && state.isPlaying && !state.isPaused && !SGPlayerPlaybackIsRemote()) [self stop];
}

- (void)exportTracks {
    [self stop];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:SGEchoSixFiles(_project) asCopy:YES];
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stop];
    [self saveMix];
}
@end

static NSString *sixStatus(EchoSixState state) {
    switch (state) {
        case SixDownload: return SGL(@"settings.echo6.downloading", @"Downloading and checking the model…");
        case SixSplitting: return SGL(@"settings.echo6.running", @"Separating six tracks…");
        case SixWaitPower: return SGL(@"settings.echo6.power", @"Paused. Connect power or allow battery use, and turn off Low Power Mode.");
        case SixWaitHeat: return SGL(@"settings.echo6.heat", @"Paused while the device cools.");
        case SixWaitActive: return SGL(@"settings.echo6.foreground", @"Return to Spotify to resume.");
        case SixWaitPlayback: return SGL(@"settings.echo6.playback", @"Pause playback to resume separation.");
        case SixCancelling: return SGL(@"settings.echo6.cancelling", @"Cancelling…");
        case SixReady: return SGL(@"settings.echo6.ready", @"Ready. Tap your saved mix below.");
        case SixFailedDownload: return SGL(@"settings.echo6.network", @"Model download or verification failed. Try downloading again.");
        case SixBadFile: return SGL(@"settings.echo6.file_error", @"Choose a readable mono or stereo audio file.");
        case SixNoSpace: return SGL(@"settings.echo6.storage", @"Couldn’t save all six tracks. Check free space and try again.");
        case SixNoMemory: return SGL(@"settings.echo6.memory", @"Stopped to protect memory. Close other apps and try again.");
        case SixFailedInference: return SGL(@"settings.echo6.failed", @"Separation failed. Try a different file or reinstall the model.");
        default: return nil;
    }
}

@interface SGEchoSixLibrary : UITableViewController <UIDocumentPickerDelegate, SGPlayerStateObserver>
@end

typedef NS_ENUM(NSInteger, SixAction) { DownloadModel, ChooseFile, CurrentSong, BatteryMode, Progress, CancelWork, DeleteModel };

@implementation SGEchoSixLibrary {
    SGEchoSixJob *_job;
    NSArray<NSNumber *> *_rows;
    NSArray<NSURL *> *_projects;
    SGLocalMusicSong *_current;
    NSTimer *_timer;
    BOOL _visible, _heldScreen;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = sixTitle();
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.tintColor = [UIColor colorWithRed:.57 green:.90 blue:1 alpha:1];
    _job = SGEchoSixJob.shared;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGEchoSixChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:SGLocalMusicIndexDidChangeNotification object:nil];
    SGAddPlayerStateObserver(self);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [self refresh:nil];
    if ([SGURIString(SGPlayerState().track.URI) hasPrefix:@"spotify:local:"]) [SGLocalMusicStore.sharedStore reload];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [_timer invalidate];
    _timer = nil;
    [self screen:NO];
}

- (void)screen:(BOOL)keep {
    UIApplication *app = UIApplication.sharedApplication;
    if (keep && !app.idleTimerDisabled) {
        _heldScreen = YES;
        app.idleTimerDisabled = YES;
    } else if (!keep && _heldScreen) {
        app.idleTimerDisabled = NO;
        _heldScreen = NO;
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (_visible && !_job.busy) [self refresh:nil];
}

- (void)refresh:(NSNotification *)note {
    if (!_visible) return;
    _current = nil;
    NSString *uri = SGURIString(SGPlayerState().track.URI);
    if ([uri hasPrefix:@"spotify:local:"]) {
        for (SGLocalMusicSong *song in SGLocalMusicStore.sharedStore.index.songs) {
            if (![song.playbackURI isEqual:uri] || !song.fileIdentity) continue;
            if (_current) { _current = nil; break; }
            _current = song;
        }
    }
    NSMutableArray *rows = [NSMutableArray array];
    if (_job.busy) {
        [rows addObject:@(Progress)];
        if (_job.state != SixDownload && _job.state != SixCancelling) [rows addObject:@(BatteryMode)];
        if (_job.state != SixCancelling) [rows addObject:@(CancelWork)];
    } else {
        if (sixStatus(_job.state)) [rows addObject:@(Progress)];
        if (_job.hasModel) {
            [rows addObject:@(ChooseFile)];
            if (_current) [rows addObject:@(CurrentSong)];
            [rows addObjectsFromArray:@[@(BatteryMode), @(DeleteModel)]];
        } else [rows addObject:@(DownloadModel)];
    }
    _rows = rows;
    _projects = SGEchoSixProjects();
    [self.tableView reloadData];
    [_timer invalidate];
    _timer = nil;
    if (_job.busy) {
        __weak typeof(self) weak = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:.7 repeats:YES block:^(NSTimer *timer) { [weak progress]; }];
    }
    [self progress];
}

- (void)progress {
    UIDeviceBatteryState state = UIDevice.currentDevice.batteryState;
    [self screen:_visible && _job.state == SixSplitting && (state == UIDeviceBatteryStateCharging || state == UIDeviceBatteryStateFull)];
    if (!_job.busy) return;
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    UIListContentConfiguration *config = (id)cell.contentConfiguration;
    config.secondaryText = [NSString stringWithFormat:@"%.0f%%", 100 * _job.progress];
    cell.contentConfiguration = config;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 2; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return section ? _projects.count : _rows.count;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    return section ? SGL(@"settings.echo6.saved", @"Saved mixes") : @"HTDemucs 6s";
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section) return nil;
    return _job.hasModel ?
        SGL(@"settings.echo6.guide", @"Choose audio from Files, including a saved Pixie export. Allow about 64 MB per minute. Keep Spotify open. This page stays awake while processing on power. Removing the model keeps saved mixes.") :
        SGL(@"settings.echo6.about", @"Experimental guitar and piano separation alongside drums, bass, vocals and other sounds. Download the model from Hugging Face once. Audio stays on this device. The six WAV files play offline without AI.");
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *config = cell.defaultContentConfiguration;
    config.textProperties.numberOfLines = 0;
    config.secondaryTextProperties.numberOfLines = 0;
    NSString *symbol = nil;
    if (path.section) {
        NSDictionary *info = SGEchoSixInfo(_projects[path.row]);
        config.text = info[@"title"];
        config.secondaryText = [NSString stringWithFormat:@"%@ · %@", timeLabel([info[@"frames"] doubleValue] / SixRate),
            [NSDateFormatter localizedStringFromDate:info[@"date"] dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]];
        symbol = @"waveform";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.userInteractionEnabled = !_job.busy;
        if (_job.busy) config.textProperties.color = UIColor.secondaryLabelColor;
    } else switch ((SixAction)_rows[path.row].integerValue) {
        case DownloadModel:
            config.text = SGL(@"settings.echo6.get", @"Download six-stem model");
            config.secondaryText = @"StemSplit · 136 MB";
            symbol = @"arrow.down.circle";
            break;
        case ChooseFile:
            config.text = SGL(@"settings.echo6.choose", @"Choose audio file");
            symbol = @"folder";
            break;
        case CurrentSong:
            config.text = SGL(@"settings.echo6.current", @"Separate current local song");
            config.secondaryText = _current.title;
            symbol = @"music.note";
            break;
        case BatteryMode: {
            UISwitch *toggle = [UISwitch new];
            config.text = SGL(@"settings.echo6.battery", @"Allow separation on battery");
            toggle.accessibilityLabel = config.text;
            toggle.on = _job.allowBattery;
            [toggle addTarget:self action:@selector(battery:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = toggle;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            break;
        }
        case Progress:
            config.text = sixStatus(_job.state);
            symbol = _job.state == SixReady ? @"checkmark.circle" : _job.busy ? @"hourglass" : @"exclamationmark.triangle";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            break;
        case DeleteModel:
            config.text = SGL(@"settings.echo6.remove", @"Remove model");
            config.secondaryText = @"136 MB";
            config.textProperties.color = UIColor.systemRedColor;
            break;
        case CancelWork:
            config.text = SGL(@"common.cancel", @"Cancel");
            config.textProperties.color = UIColor.systemRedColor;
            break;
    }
    if (symbol) config.image = [UIImage systemImageNamed:symbol];
    cell.contentConfiguration = config;
    return cell;
}

- (void)battery:(UISwitch *)sender { _job.allowBattery = sender.on; }

- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES];
    if (path.section) {
        if (_job.busy) return;
        SGEchoSixMixer *page = [SGEchoSixMixer new];
        page.project = _projects[path.row];
        [self.navigationController pushViewController:page animated:YES];
        return;
    }
    switch ((SixAction)_rows[path.row].integerValue) {
        case DownloadModel: [_job download]; break;
        case ChooseFile: {
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
            picker.delegate = self;
            [self presentViewController:picker animated:YES completion:nil];
            break;
        }
        case CurrentSong: {
            SGLocalMusicSong *song = _current;
            if (!song.fileIdentity || ![song.name isEqual:song.name.lastPathComponent]) return;
            pauseLocal();
            [_job separate:[SGLocalAudioFolder() URLByAppendingPathComponent:song.name] identity:song.fileIdentity];
            break;
        }
        case CancelWork: [_job cancel]; break;
        case DeleteModel: {
            confirmDelete(self, SGL(@"settings.echo6.remove", @"Remove model"), ^{ [self->_job removeModel]; });
            break;
        }
        default: break;
    }
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (!urls.firstObject) return;
    pauseLocal();
    [_job separate:urls.firstObject identity:nil];
}

- (BOOL)tableView:(UITableView *)table canEditRowAtIndexPath:(NSIndexPath *)path { return path.section == 1 && !_job.busy; }

- (void)tableView:(UITableView *)table commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete || path.section != 1 || _job.busy) return;
    NSURL *project = _projects[path.row];
    confirmDelete(self, SGEchoSixInfo(project)[@"title"], ^{
        [NSFileManager.defaultManager removeItemAtURL:project error:nil];
        [self refresh:nil];
    });
}
@end

UIViewController *SGEchoSixPage(void) { return [[SGEchoSixLibrary alloc] initWithStyle:UITableViewStyleInsetGrouped]; }
