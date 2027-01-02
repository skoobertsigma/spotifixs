// Mod Settings > DJ (App/ModSettings.x links it, under either look): the switch, the vibe (in the DJ's sheet), the
// note as a pick starts, cloud keys, models and transitions, and the log.
#import "Core/SGGlass.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPlaybackHeader.h"
#import "Settings/SGPageStyle.h"
#import "MixDJ.h"
#import "EchoStage.h"
#import "EchoCooldown.h"
#import "EchoJourney.h"
#import "EchoPreview.h"
#import "EchoDiscovery.h"
#import "EchoBridge.h"
#import "EchoTools.h"
#import "MixDJVoice.h"
#import "MixDJEleven.h"
#import "MixDJBadge.h"
#import "MixDJClaude.h"
#import "EchoChat.h"
#import "MixDJTaste.h"
#import "MixDJTasteBackup.h"
#import "MixDJTransitions.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGAutoMixPairs.h"

UIViewController *SGMixDJSettingsPage(void) {
    __block __weak SGModPage *weakPage;
    // Two rows' notes say what was last read: the credits row the month, the forecast and any problem; the brain row why
    // Apple Intelligence can't answer; key and model rows explain any provider hold (SGMixDJCloudProblem). Set again
    // before each reload.
    __block __weak SGModRow *weakCredits, *weakBrain, *weakKey, *weakModel, *weakLearned;
    NSString *creditsNote = @"Used today, of today's limit. As credits run low the DJ keeps its lines shorter. Tap to check again.";
    NSString *brainNote = @"Choose a model for DJ picks, introductions and Ask Echo.";
    NSString *keyNote = @"Optional. Echo can use Claude to plan sets, write introductions and make vibes.";
    NSString *modelNote = @"Opus and Sonnet plan sets; Haiku picks song by song.";
    void (^noteRows)(void) = ^{
        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:creditsNote];
        if (SGMixDJElevenCredits()) [parts addObject:SGMixDJElevenCredits()];
        if (SGMixDJElevenForecast()) [parts addObject:[SGMixDJElevenForecast() stringByAppendingString:@"."]];
        if (SGMixDJElevenProblem()) [parts addObject:[SGMixDJElevenProblem() stringByAppendingString:@"."]];
        weakCredits.subtitle = [parts componentsJoinedByString:@"\n"];
        weakLearned.subtitle = SGMixDJTasteLearned();
        NSString *unavailable = SGMixDJCloudOnly() ? nil : SGMixDJOnDeviceUnavailable();
        weakBrain.subtitle = unavailable ? [NSString stringWithFormat:@"%@\n%@.", brainNote, unavailable] : brainNote;
        // Cloud model on hold (out of credits, the key not accepted, busy), and what the DJ does meanwhile: said once, under the
        // key, or under the model when it is the model the key may not use.
        NSString *problem = SGMixDJHasKey() ? SGMixDJCloudProblem() : nil;
        NSString *held = problem ? [problem stringByAppendingString:@". Until then the DJ carries on with its own picks, sets and lines."] : nil;
        BOOL onModel = held && !SGMixDJUsesOpenAI() && SGMixDJCloudModelHold();
        weakKey.title = SGMixDJKeyTitle();
        NSString *note = SGMixDJUsesOpenAI() ? SGL(@"settings.mixdj.openai_note", @"GPT-5.4 mini uses your OpenAI API credits. ChatGPT subscriptions don’t include API usage.") : keyNote;
        weakKey.subtitle = held && !onModel ? [NSString stringWithFormat:@"%@\n%@", note, held] : note;
        weakModel.subtitle = onModel ? [NSString stringWithFormat:@"%@\n%@", modelNote, held] : modelNote;
    };
    // The model row shows only with a key, so a key added or removed asks the rows again.
    void (^reload)(void) = ^{
        noteRows();
        [weakPage refreshVisibility];
        [weakPage.tableView reloadData];
    };

    SGPlaybackHeader *header = [[SGPlaybackHeader alloc] initWithTitle:SGL(@"menu.dj", @"DJ")
        detail:SGL(@"settings.mixdj.intro", @"Echo follows your playlist by default. You can pick a vibe or follow the current song instead.")
        mark:^UIImage *(BOOL on, CGFloat height) { return SGMixDJBall(on, height); }
        enabled:^BOOL { return SGMixDJOn(); }];
    __weak SGPlaybackHeader *weakHeader = header;
    SGModRow *toggle = SGOptionRow(SGL(@"menu.dj", @"DJ"), nil, SGKeyMixDJ);
    toggle.changed = ^(BOOL on) { SGMixDJSetOn(on); [header refresh]; };
    SGWithTile(toggle, @"headphones", SGBrandUltraviolet());
    toggle.tileGlyph = SGMixDJBadge(YES, 20);

    SGModRow *suggestions = SGOptionRow(SGL(@"settings.mixdj.suggestions_only", @"Suggestions only"),
        SGL(@"settings.mixdj.suggestions_hint", @"Keep your playlist playing. Tap Play next on a DJ suggestion to queue just that song."), SGKeyMixDJSuggestions);
    suggestions.changed = ^(BOOL on) { SGMixDJSuggestionsChanged(); };
    SGWithTile(suggestions, @"hand.tap.fill", UIColor.systemBlueColor);

    SGModRow *chat = SGActionRow(SGL(@"settings.echo.chat", @"Ask Echo"),
        SGL(@"settings.echo.row", @"Turn a message into a playlist."), ^{ SGShowEchoChat(SGTopController()); });
    SGWithTile(chat, @"bubble.left.and.bubble.right.fill", SGBrandUltraviolet());
    SGModRow *review = SGActionRow(SGL(@"settings.mixdj.review", @"View suggestion"), nil, ^{ SGMixDJShowSheet(); });
    review.visible = ^BOOL { return SGMixDJSuggestionsOnly() && !SGMixDJSheetShowing(); };
    review.waitsOn = SGKeyMixDJ;
    SGWithTile(review, @"music.note.list", UIColor.systemBlueColor);

    SGModRow *vibe = SGStatActionRow(SGL(@"settings.mixdj.vibe", @"Vibe"), SGL(@"settings.mixdj.vibe_hint", @"Follow your playlist, follow the song or choose a mix."),
                                     ^NSString *{ return SGMixDJVibeName() ?: (SGMixDJFollowsPlaylist() ? SGL(@"settings.mixdj.auto_vibe", @"Follow playlist") : SGL(@"settings.mixdj.follow", @"Follow the song")); }, ^{ SGMixDJShowSheet(); });
    SGWithTile(vibe, @"sparkles", SGBrandUltraviolet());

    // The artists Not this artist left out, each for about a month, and a way to let one back early.
    SGModRow *bans = SGStatActionRow(SGL(@"settings.mixdj.excluded", @"Not for now"), SGL(@"settings.mixdj.excluded_hint", @"Artists you asked the DJ to leave out. Tap to let one back early."),
        ^NSString *{ return [NSString stringWithFormat:@"%lu", (unsigned long)SGMixDJTasteBans().count]; }, ^{
            NSArray<NSDictionary *> *list = SGMixDJTasteBans();
            if (!list.count) return;
            UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.restore_title", @"Let an artist back?")
                message:SGL(@"settings.mixdj.restore_hint", @"The DJ may pick them again from the next song it chooses.") preferredStyle:UIAlertControllerStyleActionSheet];
            sheet.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            for (NSDictionary *ban in list) {
                NSInteger days = [ban[@"days"] integerValue];
                NSString *title = [NSString stringWithFormat:@"%@, %ld day%@ left", ban[@"name"], (long)days, days == 1 ? @"" : @"s"];
                NSString *artistID = ban[@"id"];
                [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                    SGMixDJLiftBan(artistID);
                    reload();
                }]];
            }
            [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            UIViewController *top = SGTopController();
            sheet.popoverPresentationController.sourceView = top.view;
            sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 0, 0);
            SGPresentDark(sheet);
            [top presentViewController:sheet animated:YES completion:nil];
        });
    bans.visible = ^BOOL { return SGMixDJTasteBans().count > 0; };
    SGWithTile(bans, @"hand.thumbsdown.fill", UIColor.systemRedColor);
    SGWithNew(bans, @"djNotForNow");

    // What the taste memory holds (MixDJTaste.h), in a sentence, and a way to start it over; the bans stay in Not for now.
    SGModRow *learned = SGStatActionRow(SGL(@"settings.mixdj.learned", @"What the DJ has learned"), SGMixDJTasteLearned(),
        ^NSString *{ return SGMixDJTasteRemembered() ? @"Forget" : @"Nothing yet"; }, ^{
            if (!SGMixDJTasteRemembered()) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.forget_title", @"Forget what the DJ learned?")
                message:SGL(@"settings.mixdj.forget_hint", @"The DJ forgets which artists and songs you skip, play through or play again, and learns again from your next "
                        @"picks. Exclusions stay. Backups stop and existing files are kept.")
                preferredStyle:UIAlertControllerStyleAlert];
            alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.forget", @"Forget") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                SGMixDJTasteReset();
                SGMixDJNote(@"taste: forgotten from DJ Settings; bans in force kept");
                reload();
            }]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        });
    SGWithTile(learned, @"brain", SGColorRGB(0x64D2FF));
    SGWithNew(learned, @"djLearned");
    weakLearned = learned;

    SGModRow *onPlayer = SGSwitchRow(SGL(@"settings.mixdj.show", @"Show on player"), SGL(@"settings.mixdj.show_hint", @"A DJ button beside Lyrics under the player's controls."), SGKeyMixDJOnPlayer);
    onPlayer.visible = ^BOOL { return SGRedesignedUIStored(); };
    SGWithTile(onPlayer, @"rectangle.and.hand.point.up.left.fill", UIColor.systemGrayColor);

    SGModRow *sayWhy = SGSwitchRow(SGL(@"settings.mixdj.reason", @"Say why"), SGL(@"settings.mixdj.reason_hint", @"A note under the Dynamic Island as the DJ's pick starts."), SGKeyMixDJSayWhy);
    sayWhy.waitsOn = SGKeyMixDJ;
    SGWithTile(sayWhy, @"text.bubble.fill", UIColor.systemTealColor);

    SGModRow *technical = SGOptionRow(SGL(@"settings.mixdj.technical", @"Show pick details"),
        SGL(@"settings.mixdj.technical_hint", @"See the local ranking, tempo and key alongside the DJ’s usual explanation."), SGKeyMixDJTechnical);
    SGWithTile(technical, @"chart.bar.fill", UIColor.systemIndigoColor);

    NSArray<NSString *> *talkChoices = SGMixDJTalkChoices();
    SGModRow *talk = SGChoiceRow(SGL(@"settings.mixdj.talk", @"Talk"), SGL(@"settings.mixdj.talk_hint", @"The DJ speaks over the music, like a radio DJ."), SGKeyMixDJTalk, talkChoices,
                                 SGMixDJTalkSometimes);
    talk.choiceNotes = @[SGL(@"settings.mixdj.silent", @"The DJ stays quiet."),
                         @"Only when you pick a new vibe: \"Alright, time to mix it up…\"",
                         @"New vibes, each new set, and every other song.",
                         @"New vibes and every song the DJ picks."];
    talk.chosen = ^(NSInteger index) { SGMixDJVoiceSettingsChanged(); reload(); };
    SGWithTile(talk, @"waveform", UIColor.systemTealColor);

    SGModRow *host = SGChoiceRow(SGL(@"echo.host.title", @"Echo personality"),
        SGL(@"echo.host.hint", @"Choose how Echo introduces songs. Talk controls how often you hear it."),
        SGKeyEchoPersonality, @[SGL(@"echo.host.presenter", @"Radio presenter"), SGL(@"echo.host.curator", @"Underground curator"),
            SGL(@"echo.host.energy", @"Energetic DJ"), SGL(@"echo.host.minimal", @"Minimalist")], 0);
    host.choiceNotes = @[SGL(@"echo.host.presenter_note", @"Mixes song introductions with occasional commentary."),
        SGL(@"echo.host.curator_note", @"Invites you to listen for a musical detail."),
        SGL(@"echo.host.energy_note", @"Uses upbeat, punchy introductions."),
        SGL(@"echo.host.minimal_note", @"Keeps each announcement as short as possible.")];
    host.choiceFooter = host.subtitle;
    host.chosen = ^(NSInteger index) { SGMixDJVoiceSettingsChanged(); reload(); };
    SGWithNew(SGWithTile(host, @"person.wave.2", UIColor.systemIndigoColor), @"160.echo.host");

    SGModRow *level = SGSliderRow(SGL(@"settings.mixdj.level", @"DJ voice volume"), nil, 0, 100, 5,
        ^double { return lround(SGMixDJVoiceGain() * 100); }, ^(double value) {
            BOOL muted = SGMixDJVoiceGain() == 0;
            SGSetInt(SGKeyMixDJVoiceLevel, lround(value));
            if (muted != (SGMixDJVoiceGain() == 0)) SGMixDJVoiceSettingsChanged();
        }, ^NSString *(double value) { return [NSString stringWithFormat:@"%ld%%", lround(value)]; });
    SGWithTile(level, @"speaker.wave.2.fill", UIColor.systemTealColor);
    SGModRow *announce = SGOptionRow(SGL(@"settings.mixdj.announce", @"Announce before the transition"),
        SGL(@"settings.mixdj.announce_hint", @"At your Talk frequency, the iPhone voice names the next pick before the mix if there’s time. Uses no voice credits."), SGKeyMixDJAnnounceBefore);
    announce.changed = ^(BOOL on) { SGMixDJVoiceSettingsChanged(); };
    SGWithTile(announce, @"forward.end.fill", UIColor.systemTealColor);

    SGModRow *voice = SGStatActionRow(SGL(@"settings.mixdj.voice", @"Voice"), SGL(@"settings.mixdj.voice_hint", @"Each vibe gets its own DJ with a name to suit it."),
                                      ^NSString *{ return SGMixDJVoiceName(); }, ^{ SGMixDJChooseVoice(reload); });
    NSString *spokenModes = [@[talkChoices[SGMixDJTalkMoods], talkChoices[SGMixDJTalkSometimes],
                               talkChoices[SGMixDJTalkEverySong]] componentsJoinedByString:@" / "];
    for (SGModRow *row in @[voice, level, announce]) {
        row.visible = ^BOOL { return SGMixDJTalkMode() != SGMixDJTalkOff; };
        row.searchPrerequisite = talk;
        row.searchRequirement = spokenModes;
    }
    SGWithTile(voice, @"person.wave.2.fill", SGColorRGB(0xFFB340));

    SGModRow *eleven = SGStatActionRow(SGL(@"settings.mixdj.eleven", @"ElevenLabs key"), SGL(@"settings.mixdj.eleven_hint", @"A voice that sounds like a person, not a computer."),
                                       ^NSString *{ return SGMixDJElevenHasKey() ? @"Added" : @"None"; }, ^{ SGMixDJElevenAskForKey(^{
                                           SGMixDJElevenLoadCredits(reload);
                                           reload();
                                       }); });
    SGWithTile(eleven, @"waveform.circle.fill", UIColor.systemIndigoColor);
    SGModRow *credits = SGStatActionRow(SGL(@"settings.mixdj.used", @"Credits used"), creditsNote,
                                        ^NSString *{ return SGMixDJElevenToday() ?: @"—"; }, ^{ SGMixDJElevenLoadCredits(reload); });
    credits.visible = ^BOOL { return SGMixDJElevenHasKey(); };
    SGWithTile(credits, @"gauge.with.dots.needle.33percent", SGColorRGB(0x30D158));
    SGWithNew(credits, @"djElevenCredits");
    weakCredits = credits;
    SGModRow *dailyLimit = SGChoiceRow(SGL(@"settings.mixdj.limit", @"Daily limit"), SGL(@"settings.mixdj.limit_hint", @"Once today's credits reach it, new lines use the iPhone's voice until "
                                       @"midnight. Lines already saved still play."), SGKeyMixDJElevenDailyLimit, SGMixDJElevenDailyLimitChoices(), 0);
    dailyLimit.choiceNotes = @[SGL(@"settings.mixdj.budget", @"What is left, shared evenly over the days until your plan resets."),
                               @"About 2 new lines a day.", @"About 4 new lines a day.", @"About 8 new lines a day.",
                               @"About 16 new lines a day.", @"Only the month's credits limit the DJ."];
    dailyLimit.choiceFooter = SGL(@"settings.mixdj.cost", @"A new line is about 60 credits. A line the DJ has said before plays from the phone and costs none.");
    dailyLimit.chosen = ^(NSInteger index) { reload(); };
    dailyLimit.visible = ^BOOL { return SGMixDJElevenHasKey(); };
    SGWithTile(dailyLimit, @"calendar.badge.clock", SGColorRGB(0x30D158));
    SGWithNew(dailyLimit, @"djElevenDailyLimit");
    if (SGMixDJElevenHasKey()) SGMixDJElevenLoadCredits(reload);
    SGModRow *saved = SGStatActionRow(SGL(@"settings.mixdj.clips", @"Saved lines"), SGL(@"settings.mixdj.clips_hint", @"Clips kept on this iPhone: a line said again costs no credits. Tap to clear."),
                                      ^NSString *{ return [NSString stringWithFormat:@"%lu", (unsigned long)SGMixDJElevenSavedCount()]; }, ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.clear_title", @"Clear saved lines?")
            message:SGL(@"settings.mixdj.clear_hint", @"The DJ makes them again, with your credits, the next time it says them.") preferredStyle:UIAlertControllerStyleAlert];
        alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.clear", @"Clear") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            SGMixDJElevenClearSaved();
            reload();
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
    saved.visible = ^BOOL { return SGMixDJElevenHasKey(); };
    SGWithTile(saved, @"tray.full.fill", SGColorRGB(0x8E8E93));

    // This is also how a listener without Apple Intelligence or a key selects a provider.
    SGModRow *brain = SGChoiceRow(SGL(@"settings.mixdj.brain", @"Brain"), brainNote, SGKeyMixDJBrain, SGMixDJBrainChoices(), SGMixDJBrainAutomatic);
    brain.choiceNotes = @[SGL(@"settings.mixdj.automatic", @"Uses your most recently saved OpenAI or Claude DJ key. Without a key, Echo tries Apple Intelligence."),
                          SGL(@"settings.mixdj.ondevice", @"Apple Intelligence only, song by song. Claude still makes vibes and transitions when asked."),
                          SGL(@"settings.mixdj.claude_only", @"Uses your Claude API key for DJ picks, sets and Ask Echo."),
                          SGL(@"settings.mixdj.openai_only", @"GPT-5.4 mini for DJ picks, sets and Ask Echo. Requires your OpenAI API key.")];
    brain.choiceFooter = SGL(@"settings.mixdj.brain_hint", @"Choose a provider to add its key or keep using it. API requests may incur charges. Stems stay on this iPhone.");
    brain.chosen = ^(NSInteger index) {
        SGMixDJBrainChanged();
        SGMixDJPrewarmBrain();
        reload();
    };
    SGWithTile(brain, @"brain.head.profile", UIColor.systemIndigoColor);
    SGWithNew(brain, @"djBrain");
    weakBrain = brain;

    SGModRow *key = SGStatActionRow(SGMixDJKeyTitle(), keyNote,
                                    ^NSString *{ return !SGMixDJHasKey() ? @"None" : SGMixDJCloudPaused() ? @"On hold" : @"Added"; },
                                    ^{ SGMixDJAskForKey(reload); });
    SGWithTile(key, @"key.fill", SGColorRGB(0xD97757));
    weakKey = key;

    SGModRow *model = SGChoiceRow(SGL(@"settings.mixdj.model", @"Model"), modelNote, SGKeyMixDJModel, SGMixDJModels(), 0);
    weakModel = model;
    // Opus and Sonnet plan a set at a time (one request for the next 15 songs, ordered so each blends into the next);
    // Haiku picks one song at a time (one small request per song).
    model.choiceNotes = @[SGL(@"settings.mixdj.plan_hint", @"Plans 15 songs at a time, ordered to blend. One request an hour or so."),
                          @"Plans 15 songs at a time, a little less careful, for less.",
                          @"Picks one song at a time. The quickest and cheapest per request."];
    model.visible = ^BOOL { return !SGMixDJUsesOpenAI() && SGMixDJHasKey(); };
    // Another model is asked in place of one the key may not use (its hold stays on it).
    model.chosen = ^(NSInteger index) { SGMixDJBrainChanged(); reload(); };
    SGWithTile(model, @"cpu", SGColorRGB(0x8E8E93));
    noteRows();
    // A hold starting or ending, or an artist left out or let back (from the player or the sheet), while the page is open:
    // its rows say so (only then, so nothing else reloads under a tap).
    __block NSString *heldShown = SGMixDJHasKey() ? SGMixDJCloudProblem() : nil;
    __block NSUInteger bansShown = SGMixDJTasteBans().count;
    __block id heldToken = [NSNotificationCenter.defaultCenter addObserverForName:SGMixDJChangedNotification object:nil queue:nil
                                                                        usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!weakPage) {
                if (heldToken) [NSNotificationCenter.defaultCenter removeObserver:heldToken];
                heldToken = nil;
                return;
            }
            [weakHeader refresh];
            NSString *held = SGMixDJHasKey() ? SGMixDJCloudProblem() : nil;
            NSUInteger bans = SGMixDJTasteBans().count;
            if ((held == heldShown || [held isEqualToString:heldShown]) && bans == bansShown) return;
            heldShown = held;
            bansShown = bans;
            reload();
        });
    }];

    // The editor's saved transitions take precedence over Echo's optional cloud plans.
    SGModRow *transitions = SGOptionRow(SGL(@"settings.mixdj.transitions", @"Plan transitions"), SGL(@"settings.mixdj.transitions_hint", @"Let the cloud model plan AutoMix transitions. Uses one API request per new song pair."), SGKeyMixDJTransitions);
    transitions.visible = ^BOOL { return SGAutoMixEngineOn() && SGMixDJHasKey(); };
    transitions.changed = ^(BOOL on) { reload(); };
    SGWithTile(transitions, @"arrow.triangle.merge", SGBrandUltraviolet());
    SGWithNew(transitions, @"djPlanTransitions");

    // Each pair of songs is planned once and kept (SGAutoMixPairs.h), so a pair heard again costs no request; this
    // has Echo plan them afresh, as after a change to how it plans.
    SGModRow *replan = SGStatActionRow(SGL(@"settings.mixdj.replan", @"Plan again"), SGL(@"settings.mixdj.replan_hint", @"Clear Echo’s plans. Transitions you saved in the editor stay."),
        ^NSString *{
            NSUInteger count = SGAutoMixPairPlannedCount();
            return count ? [NSString stringWithFormat:@"%lu kept", (unsigned long)count] : @"None";
        }, ^{
            NSUInteger count = SGAutoMixPairPlannedCount();
            if (!count) return;
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mixdj.replan_title", @"Plan transitions again?")
                message:[NSString stringWithFormat:@"Echo forgets the %lu transition%@ it planned, and plans each again, with a request, the next time the DJ queues it.",
                         (unsigned long)count, count == 1 ? @"" : @"s"]
                preferredStyle:UIAlertControllerStyleAlert];
            alert.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mixdj.replan", @"Plan again") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                SGAutoMixPairForgetPlanned();
                SGMixDJNote(@"transitions: Echo's plans forgotten, each planned again");
                reload();
            }]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        });
    replan.visible = ^BOOL { return SGMixDJPlansTransitions() && SGAutoMixPairPlannedCount() > 0; };
    SGWithTile(replan, @"arrow.clockwise", UIColor.systemGrayColor);

    SGModRow *log = SGActionRow(SGL(@"settings.mixdj.log", @"Copy DJ log"), SGL(@"settings.mixdj.log_hint", @"What the DJ asked for and picked this session, to paste into a report."), ^{
        UIPasteboard.generalPasteboard.string = SGMixDJLog();
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    });
    SGWithTile(log, @"doc.on.doc.fill", UIColor.systemGrayColor);

    NSString *how = SGL(@"settings.mixdj.how", @"The DJ uses your vibe, tempo and key to find a match. Songs you queue yourself come first. Switching modes leaves your queue intact.");
    NSString *brainFooter = @"Echo can mix locally without a key. Cloud requests may include your listening preferences, song names, "
                            @"artists, tempo, key and song sections. Ask Echo includes your requests and drafts. "
                            @"Your API keys stay in this iPhone’s Keychain. If the model is unavailable, the DJ keeps mixing locally.";
    NSString *talkNote = SGL(@"settings.mixdj.voice_note", @"Music dips while Echo speaks. Volume changes apply to the next line. At zero, the music stays up. Early announcements use the iPhone voice. Other new lines can use ElevenLabs credits.");
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"menu.dj", @"DJ") intro:nil sections:@[
        SGNotedSection(nil, @[toggle, chat, suggestions, review, vibe, learned, SGMixDJTasteBackupRow(reload), bans, onPlayer, sayWhy, technical], how),
        SGSection(SGL(@"settings.player.queue.menu", @"Playing Next"), @[
            SGWithNew(SGEchoBridgeRow(), @"160.echo.bridge"),
            SGWithNew(SGEchoPreviewRow(), @"160.echo.preview"),
            SGWithNew(SGEchoWhyRow(), @"160.echo.why"),
            SGWithNew(SGEchoJourneyRow(), @"160.echo.journey"),
            SGWithNew(SGEchoMoodRow(), @"160.echo.mood"),
            SGWithNew(SGEchoDiscoveryRow(), @"160.echo.discovery"),
            SGWithNew(SGEchoRotationRow(), @"160.echo.rotation"),
            SGWithNew(SGEchoCooldownRow(), @"160.echo.cooldown")
        ]),
        SGNotedSection(SGL(@"settings.mixdj.voice", @"Voice"), @[SGEchoStageRow(), talk, host, level, announce, voice, eleven, credits, dailyLimit, saved], talkNote),
        SGNotedSection(SGL(@"settings.mixdj.brain", @"Brain"), @[brain, key, model, transitions, replan], brainFooter),
        SGNotedSection(nil, @[log], nil),
    ] footer:nil];
    page.banner = header;
    page.navigationItem.title = @"";
    page.navigationItem.backButtonTitle = page.title;
    page.tiles = YES;
    weakPage = page;
    return page;
}
