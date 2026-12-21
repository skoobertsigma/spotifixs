#import "EchoStage.h"
#import "EchoStageDSP.h"
#import "MixDJ.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Headers/SPTPlayer.h"
#import "Settings/SGModPage.h"
#import "Shared/AutoMix/SGEchoTransition.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/SGSingEngine.h"
#import <AVFoundation/AVFoundation.h>
#import <stdatomic.h>

static NSString *const venueKey = @"spotifyglass.mixdj.stage.venue";
static NSString *const amountKey = @"spotifyglass.mixdj.stage.amount";
static NSString *const voiceKey = @"spotifyglass.mixdj.stage.voice";
static NSString *const trackingKey = @"spotifyglass.mixdj.stage.tracking";
static NSString *const movesKey = @"spotifyglass.mixdj.stage.move";
static NSString *const pans[] = {@"spotifyglass.mixdj.stage.bass", @"spotifyglass.mixdj.stage.hits",
                                 @"spotifyglass.mixdj.stage.lead", @"spotifyglass.mixdj.stage.air"};
static const int defaults[] = {0, -30, 0, 35};
static int venue(void) {
    NSInteger n = SGInt(venueKey, 0);
    return n >= SGEchoClub && n <= SGEchoFrontRow ? (int)n : SGEchoOff;
}

static int readSlider(NSString *key, int fallback, int low) {
    return (int)MAX(low, MIN(100, SGInt(key, fallback)));
}

// Publish a complete control snapshot in one atomic operation. Only the admitted
// music callback touches the filters, delay lines and gain envelope.
static _Atomic uint64_t sg_scene;
static _Atomic float sg_angle;
static SGEchoRoom sg_room;
static BOOL installed, listening, playing, systemSpatial;
static uint16_t generation;
static SGSpatialFront front;  // owned by the headphone motion queue

static BOOL process(float *left, float *right, UInt32 frames, double rate) {
    uint64_t control = atomic_load_explicit(&sg_scene, memory_order_acquire);
    SGEchoMix cfg = {.venue = control & 255, .amount = ((control >> 8) & 255) * .01f,
                     .turn = -atomic_load_explicit(&sg_angle, memory_order_relaxed),
                     .generation = (unsigned)(control >> 48)};
    for (int b = 0; b < SGEchoBands; b++)
        cfg.pan[b] = ((int)((control >> (16 + 8 * b)) & 255) - 100) * .01f;
    return SGEchoRender(&sg_room, cfg, left, right, frames, rate);
}

static void moved(CMDeviceMotion *motion) {
    if (!motion || !isfinite(motion.attitude.yaw)) {
        front.hasFront = false;
        atomic_store(&sg_angle, 0);
        return;
    }
    atomic_store(&sg_angle, (float)SGSpatialVoiceAngle(&front, motion.attitude.yaw, motion.timestamp, 15));
}

static void SGEchoStageRefresh(void) {
    int place = SGMixDJOn() ? venue() : 0;
    BOOL active = place && playing && !SGPlayerPlaybackIsRemote();
    BOOL track = active && !systemSpatial && SGHidden(trackingKey);
    if (listening != track) {
        listening = track;
        SGHeadMotionListen(@"echo-stage", track ? ^(CMDeviceMotion *m) { moved(m); } : nil);
        if (!track) atomic_store(&sg_angle, 0);
    }
    int amount = readSlider(amountKey, 75, 0);
    active = active && amount != 0;
    if (active != installed) generation++;
    uint64_t word = (uint64_t)generation << 48 | (uint64_t)amount << 8 | (active ? place : 0);
    for (int b = 0; b < SGEchoBands; b++)
        word |= (uint64_t)(readSlider(pans[b], defaults[b], -100) + 100) << (16 + 8 * b);
    atomic_store_explicit(&sg_scene, word, memory_order_release);
    if (active != installed) {
        installed = active;
        SGPlayerSetSceneEffects(active ? process : NULL);
    }
}

void SGEchoStagePlayback(SPTPlayerState *state) {
    playing = state && state.isPlaying && !state.isPaused && [SGURIString(state.track.URI) hasPrefix:@"spotify:track:"];
    if (installed || listening || venue()) SGEchoStageRefresh();
}

static void route(void) {
    systemSpatial = NO;
    for (AVAudioSessionPortDescription *port in AVAudioSession.sharedInstance.currentRoute.outputs)
        if (port.spatialAudioEnabled) systemSpatial = YES;
    generation++;
    SGEchoStageRefresh();
}

void SGEchoStageStart(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerPlaybackLocationDidChangeNotification object:nil
        queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ SGEchoStagePlayback(SGPlayerState()); });
        }];
    for (NSNotificationName name in @[AVAudioSessionRouteChangeNotification, AVAudioSessionSpatialPlaybackCapabilitiesChangedNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ route(); });
        }];
    }
    route();
    SGEchoStagePlayback(SGPlayerState());
}

int SGEchoVoiceVenue(void) {
    if (systemSpatial || !SGMixDJOn() || !SGEnabled(voiceKey) || SGPlayerPlaybackIsRemote()) return 0;
    return venue();
}

float SGEchoVoiceAngle(void) {
    return listening ? atomic_load(&sg_angle) : 0;
}

int SGEchoStageMove(const SGAutoMixPlan *plan) {
    int place = venue();
    if (!place || !SGMixDJOn() || SGPlayerPlaybackIsRemote()) return 0;
    NSInteger choice = SGInt(movesKey, SGEchoAuto);
    int move = SGEchoChooseMove(plan, (int)choice, place == SGEchoClub || place == SGEchoFestival);
    return move == SGEchoClean ? 0 : move;
}

static NSString *title(void) { return SGL(@"settings.echostage.title", @"Echo Stage"); }
static NSArray<NSString *> *places(void) {
    return @[SGL(@"common.off", @"Off"), SGL(@"settings.echostage.club", @"Club"),
             SGL(@"settings.echostage.festival", @"Festival"), SGL(@"settings.echostage.studio", @"Studio"),
             SGL(@"settings.echostage.front", @"Front Row")];
}

static SGModRow *slider(NSString *label, NSString *key, int fallback, BOOL pan) {
    int low = pan ? -100 : 0;
    return SGSliderRow(label, nil, low, 100, 5, ^double {
        return readSlider(key, fallback, low);
    }, ^(double x) {
        SGSetInt(key, lround(x));
        SGEchoStageRefresh();
    }, ^NSString *(double x) {
        if (!pan) return [NSString stringWithFormat:@"%.0f%%", x];
        if (x == 0) return SGL(@"settings.echostage.center", @"Centre");
        return [NSString stringWithFormat:x < 0 ? @"← %.0f%%" : @"%.0f%% →", fabs(x)];
    });
}

static SGModPage *stagePage(void) {
    __block __weak SGModPage *owner;
    SGModRow *room = SGChoiceRow(SGL(@"settings.echostage.venue", @"Venue"), nil, venueKey, places(), 0);
    room.choiceNotes = @[
        SGL(@"settings.echostage.dry", @"Keep the original mix."),
        SGL(@"settings.echostage.clubnote", @"Punchier bass and short reflections."),
        SGL(@"settings.echostage.festivalnote", @"A wider stage with a longer echo."),
        SGL(@"settings.echostage.studionote", @"A clear, dry mix for precise placement."),
        SGL(@"settings.echostage.frontnote", @"Bring the lead forward and spread the backing music.")
    ];
    room.chosen = ^(NSInteger index) { SGEchoStageRefresh(); [owner refreshVisibility]; };
    SGModRow *voice = SGSwitchRow(SGL(@"settings.echostage.voice", @"Spatial Echo"),
        SGL(@"settings.echostage.voicenote", @"Place the DJ in front of you during announcements."), voiceKey);
    SGModRow *track = SGOptionRow(SGL(@"settings.echostage.track", @"Head tracking"),
        SGL(@"settings.echostage.tracknote", @"Use headphone motion to keep the stage in place. With iOS spatial audio on, iOS handles tracking and speech."), trackingKey);
    track.changed = ^(BOOL on) {
        if (on && venue()) SGHeadMotionAskPermission();
        SGEchoStageRefresh();
    };
    SGModRow *preview = SGActionRow(SGL(@"settings.echostage.preview", @"Preview Echo"),
        SGL(@"settings.echostage.previewnote", @"Uses the iPhone voice without spending any credits."), ^{ SGEchoStagePreview(); });
    preview.visible = ^BOOL { return SGEchoVoiceVenue() != 0; };
    SGModRow *moves = SGChoiceRow(SGL(@"settings.echostage.move", @"DJ transitions"),
        SGL(@"settings.echostage.movenote", @"AutoMix plays an effect on the last beat before the cue. Saved transitions take priority."),
        movesKey, @[SGL(@"settings.echostage.auto", @"Let Echo choose"), SGL(@"settings.echostage.loop", @"Beat loop"),
                    SGL(@"settings.echostage.spin", @"Spinback"), SGL(@"settings.echostage.stop", @"Turntable stop"),
                    SGL(@"settings.echostage.sweep", @"Stereo sweep"), SGL(@"common.off", @"Off")], SGEchoAuto);
    NSArray *labels = @[SGL(@"settings.echostage.bass", @"Bass"), SGL(@"settings.echostage.hit", @"Percussion"),
                        SGL(@"settings.echostage.lead", @"Lead"), SGL(@"settings.echostage.high", @"Highs")];
    NSMutableArray *position = [NSMutableArray array];
    for (int b = 0; b < SGEchoBands; ++b) [position addObject:slider(labels[b], pans[b], defaults[b], YES)];
    [position addObject:SGActionRow(SGL(@"settings.echostage.reset", @"Reset positions"), nil, ^{
        for (int b = 0; b < SGEchoBands; ++b) SGSetInt(pans[b], defaults[b]);
        SGEchoStageRefresh();
        [owner.tableView reloadData];
    })];
    SGModPage *page = [[SGModPage alloc] initWithTitle:title() intro:nil sections:@[
        SGNotedSection(nil, @[room, slider(SGL(@"settings.echostage.mix", @"Music effect"), amountKey, 75, NO)],
            SGL(@"settings.echostage.help", @"Choose a venue and turn on DJ to hear the stage. Use stereo headphones for the clearest effect.")),
        SGNotedSection(nil, @[voice, track, preview, moves], nil),
        SGNotedSection(SGL(@"settings.echostage.position", @"Sound positions"), position,
            SGL(@"settings.echostage.bands", @"Place sounds from left to right. Echo estimates them from frequency and attack, so instruments can overlap."))
    ] footer:nil];
    owner = page;
    return page;
}

SGModRow *SGEchoStageRow(void) {
    SGModRow *row = SGPageRow(title(), ^UIViewController *{ return stagePage(); });
    row.value = ^NSString *{ return places()[venue()]; };
    return SGWithTile(row, @"person.spatialaudio.fill", SGBrandUltraviolet());
}
