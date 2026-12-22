#import "EchoStage.h"
#import "EchoStageDSP.h"
#import "EchoStageBus.h"
#import "EchoStageMap.h"
#import "EchoStageMixer.h"
#import "EchoStemPower.h"
#import "EchoSixJob.h"
#import "MixDJ.h"
#import "Core/SGCore.h"
#import "Core/SGBrand.h"
#import "Headers/SPTPlayer.h"
#import "Settings/SGModPage.h"
#import "Shared/AutoMix/SGEchoTransition.h"
#import "Shared/AutoMix/SGAutoMixEngine.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlaybackLog.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/SGSingStems.h"
#import "Core/SGLocalize.h"
#import <AVFoundation/AVFoundation.h>
#import <stdatomic.h>

static NSString *const venueKey = @"spotifyglass.mixdj.stage.venue";
static NSString *const independentKey = @"spotifyglass.mixdj.stage.independent";
BOOL SGEchoMusicEnabled(void) { return SGMixDJOn() || SGFlag(independentKey, NO); }

static NSString *const stemsKey = @"spotifyglass.mixdj.stage.stems";

// Never auto-start live separation from a saved selection on restricted devices.
// Leave both sets of faders intact and start each process on Bands.
static BOOL sessionStems;
BOOL SGEchoStemsRequested(void) { return SGSingDevicePolicy() != SGSingStandard ? sessionStems : SGHidden(stemsKey); }

static NSString *amountKey(void) {
    return SGEchoStemsRequested() ? @"spotifyglass.mixdj.stage.stems.amount" : @"spotifyglass.mixdj.stage.amount";
}
static NSString *const voiceKey = @"spotifyglass.mixdj.stage.voice";
static NSString *const trackingKey = @"spotifyglass.mixdj.stage.tracking";
static NSString *const movesKey = @"spotifyglass.mixdj.stage.move";
static NSString *const pans[] = {@"spotifyglass.mixdj.stage.bass", @"spotifyglass.mixdj.stage.hits",
                                 @"spotifyglass.mixdj.stage.lead", @"spotifyglass.mixdj.stage.air"};
int SGEchoCurrentVenue(void) {
    NSInteger n = SGInt(venueKey, 0);
    return n >= SGEchoClub && n <= SGEchoFrontRow ? (int)n : SGEchoOff;
}

static NSString *positionKey(int place, int index) {
    if (SGEchoStemsRequested()) return [NSString stringWithFormat:@"spotifyglass.mixdj.stage.stems.room.%d.%d", place, index];
    return [NSString stringWithFormat:@"spotifyglass.mixdj.stage.room.%d.%d", place, index];
}

// The same room follows a venue across Bands, live stems and the lock-screen fallback.
static NSString *reverbKey(int place) {
    return [NSString stringWithFormat:@"spotifyglass.mixdj.stage.reverb.%d", place];
}

SGEchoScene SGEchoStoredScene(int place) {
    SGEchoScene scene = SGEchoPreset(place, (int)MAX(0, MIN(100, SGInt(amountKey(), 75))));
    NSInteger reverb = SGInt(reverbKey(scene.venue), SGEchoReverbDefault);
    scene.reverb = (int)MAX(0, MIN(SGEchoReverbMax, reverb));
    NSInteger distance = SGInt(positionKey(scene.venue, SGEchoBands), scene.distance);
    scene.distance = (int)MAX(0, MIN(100, distance));
    for (int b = 0; b < SGEchoBands; b++) {
        NSInteger value = SGInt(positionKey(scene.venue, b), -1);
        if (value >= 0 && value <= INT32_MAX) scene.point[b] = SGEchoUnpackPoint((uint32_t)value);
        else if (!SGEchoStemsRequested()) {
            // Preserve explicit positions from the old left/right sliders.
            NSInteger legacy = SGInt(pans[b], NSIntegerMax);
            if (legacy >= -100 && legacy <= 100) {
                int angle = (int)lround(legacy * .71);
                if (b == SGEchoBass) angle = (angle < 0 ? -180 : 180) - angle;
                scene.point[b].angle = angle;
            }
        }
    }
    return scene;
}

static void storeNumber(NSString *key, NSInteger value) {
    if (SGInt(key, NSIntegerMax) != value) SGSetInt(key, value);
}

NSNotificationName const SGEchoStageActivityChanged = @"SGEchoStageActivityChanged";
static SGEchoBus bus;
static SGEchoSnapshot snapshot;
static _Atomic float sg_angle;
static _Atomic bool wantsPeaks;
static _Atomic uint32_t peaks;
static SGEchoRoom sg_room, stemRoom;
static SGEchoBus stemBus;
static SGEchoSnapshot stemSnapshot;
static BOOL stemsAttached, pausedSong;
static SGEchoStemState stemState, engineState;
static void SGEchoStageRefresh(void);

SGEchoStemState SGEchoStemStatus(void) { return stemState; }
static BOOL installed, audible, listening, trackingVoice, playing, systemSpatial;
static BOOL stageForeground, lightBands;
static unsigned generation, voices;
static BOOL editing;
static SGEchoScene previewScene;
static SGSpatialFront front;  // owned by the headphone motion queue

BOOL SGEchoMusicActive(void) { return audible; }
void SGEchoMetering(BOOL on) {
    atomic_store(&wantsPeaks, on);
    if (!on) atomic_store(&peaks, 0);
}
uint32_t SGEchoPeaks(void) { return atomic_exchange(&peaks, 0); }

static void publishMeters(const SGEchoRoom *room) {
    if (room->metering) {
        // Preserve short attacks between visual samples. A simultaneous read
        // can repeat a peak for one visual tick, never block the audio thread.
        uint32_t prior = atomic_load_explicit(&peaks, memory_order_relaxed), levels = 0;
        for (int b = 0; b < SGEchoBands; b++) {
            uint32_t old = (prior >> (8 * b)) & 255, next = (uint32_t)(room->meters[b] * 255.f);
            levels |= (old > next ? old : next) << (8 * b);
        }
        atomic_store_explicit(&peaks, levels, memory_order_relaxed);
    }
}

static BOOL process(float *left, float *right, UInt32 frames, double rate) {
    SGEchoRead(&bus, &snapshot);
    sg_room.metering = atomic_load_explicit(&wantsPeaks, memory_order_relaxed);
    BOOL rendered = SGEchoRenderScene(&sg_room, snapshot.scene, -atomic_load_explicit(&sg_angle, memory_order_relaxed),
                                     snapshot.generation, left, right, frames, rate);
    if (rendered) publishMeters(&sg_room);
    return rendered;
}

// The Sing render callback uses a separate scene and room. No model access,
// UI calls, allocations or locks occur here, even when switching modes.
static bool beginStems(double rate, unsigned epoch) {
    SGEchoRead(&stemBus, &stemSnapshot);
    if (!stemSnapshot.scene.venue) return false;
    stemRoom.metering = atomic_load_explicit(&wantsPeaks, memory_order_relaxed);
    SGEchoStemBegin(&stemRoom, stemSnapshot.scene, -atomic_load_explicit(&sg_angle, memory_order_relaxed),
                    stemSnapshot.generation + epoch, rate);
    return true;
}

static void mixStems(float l, float r, float bl, float br, float dl, float dr, float vl, float vr, float *outL, float *outR) {
    SGEchoStemFrame(&stemRoom, l, r, bl, br, dl, dr, vl, vr, outL, outR);
}

static void endStems(void) { publishMeters(&stemRoom); }
static const SGSingStemMixer stemMixer = {beginStems, mixStems, endStems};

static BOOL deferStems(void) {
    // The existing half-second separation watch also drives task progress.
    SGEchoStemJobProgress();
    SGAutoMixPhase phase = SGAutoMixEnginePhase();
    return phase == SGAutoMixLookahead || phase == SGAutoMixMixing;
}

static void stemChanged(SGSingStemState state) {
    NSString *message = nil;
    switch (state) {
        case SGSingStemsLoading:
            engineState = SGEchoStemLoading;
            message = SGSingGPUStems() ? @"loading the local model with CPU + GPU allowed" :
                SGSingDevicePolicy() != SGSingStandard ? @"loading the local model on CPU only" : @"loading the local model";
            break;
        case SGSingStemsDeferred: engineState = SGEchoStemDeferred; message = @"live stems paused for AutoMix"; break;
        case SGSingStemsPreparing: engineState = SGEchoStemPreparing; message = @"filling the stem buffer"; break;
        case SGSingStemsPlaying: engineState = SGEchoStemPlaying; message = @"mixing four stems"; break;
        case SGSingStemsUnavailable: engineState = SGEchoStemUnavailable; message = @"device or model unsupported"; break;
        case SGSingStemsCPUOnly: engineState = SGEchoStemCPUOnly; message = @"CPU only selected in Karaoke"; break;
        case SGSingStemsBehind: engineState = SGEchoStemBehind; message = @"separation fell behind"; break;
        case SGSingStemsStopped: engineState = SGEchoStemStopped; message = @"model or playback unavailable"; break;
        case SGSingStemsTimedOut:
            message = engineState == SGEchoStemLoading ? @"model load timed out" : @"no separated audio after 15 s of playback";
            engineState = SGEchoStemStopped;
            break;
    }
    if (message) SGPlaybackNote([@"Echo Stage: " stringByAppendingString:message]);
    // A failed allocation may report immediately during applyScene.
    dispatch_async(dispatch_get_main_queue(), ^{ SGEchoStageRefresh(); });
}

static NSURL *stemModel(void) {
    static NSURL *url;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (@available(iOS 18.0, *)) url = [SGResourceBundle() URLForResource:@"EchoStems" withExtension:@"mlmodelc"];
    });
    return url;
}

static void moved(CMDeviceMotion *motion) {
    if (!motion || !isfinite(motion.attitude.yaw)) {
        front.hasFront = false;
        atomic_store(&sg_angle, 0);
        return;
    }
    atomic_store(&sg_angle, (float)SGSpatialVoiceAngle(&front, motion.attitude.yaw, motion.timestamp, 15));
}

static void applyScene(SGEchoScene scene) {
    BOOL local = scene.venue && SGEchoMusicEnabled() && !SGPlayerPlaybackIsRemote();
    BOOL ai = SGEchoStemsRequested();
    BOOL gpu = ai && SGSingGPUStems();
    NSProcessInfo *info = NSProcessInfo.processInfo;
    BOOL needsMix = scene.amount > 0;
    for (int b = 0; b < SGEchoBands; ++b) needsMix |= scene.point[b].level != 100;
    SGEchoStemState previous = stemState;
    stemState = ai ? SGEchoStemIdle : SGEchoStemOff;
    BOOL attach = NO;
    if (ai && !stemModel()) stemState = SGEchoStemUnavailable;
    else if (ai && local && needsMix) {
        if (info.lowPowerModeEnabled) stemState = SGEchoStemLowPower;
        else if (info.thermalState >= NSProcessInfoThermalStateSerious) stemState = SGEchoStemHot;
        else {
            // The worker parks on pause. Keep buffered audio and never initiate a load for a paused song.
            attach = playing || (stemsAttached && pausedSong);
            if (playing) stemState = stemsAttached ? engineState : SGEchoStemPreparing;
        }
    }
    BOOL failed = stemState == SGEchoStemBehind || stemState == SGEchoStemUnavailable || stemState == SGEchoStemStopped;
    BOOL granted = SGEchoUpdateStemJob(gpu && attach && playing && !failed, stemState == SGEchoStemPlaying);
    SGEchoPowerRoute power = SGEchoStemRoute(gpu, stageForeground, granted,
        info.thermalState >= NSProcessInfoThermalStateFair, info.thermalState >= NSProcessInfoThermalStateSerious,
        info.lowPowerModeEnabled);
    // Reuse the live scene without writing its controls into the Bands preset.
    // Keep the worker parked and its timeline intact until the app returns.
    BOOL light = gpu && local && playing && scene.amount && power == SGEchoLightBands;
    BOOL active = light || (!ai && local && playing && scene.amount);
    if (light != lightBands) {
        lightBands = light;
        if (light) SGPlaybackNote(@"Echo Stage: using Bands in the background to save power");
        else if (gpu && stageForeground && playing) SGPlaybackNote(@"Echo Stage: back in the foreground, resuming live stems");
    }
    if (light) stemState = SGEchoStemIdle;
    // The audio callback must still render the mute or dry portion with all
    // faders down, but the stage then has no source to light or track.
    BOOL hasSound = (active || stemState == SGEchoStemPlaying) && SGEchoHasLevels(scene);
    BOOL hasVoice = voices > 0 && SGEnabled(voiceKey);
    BOOL track = SGEchoNeedsMotion(local && SGHidden(trackingKey), systemSpatial, !light && hasSound && scene.amount, hasVoice);
    BOOL changed = previous != stemState || listening != track || audible != hasSound || trackingVoice != (track && hasVoice);
    trackingVoice = track && hasVoice;
    audible = hasSound;
    if (listening != track) {
        listening = track;
        SGHeadMotionListen(@"echo-stage", track ? ^(CMDeviceMotion *m) { moved(m); } : nil);
        if (!track) atomic_store(&sg_angle, 0);
    }
    if (active != installed || attach != stemsAttached) {
        generation++;
        atomic_store(&peaks, 0);
    }
    SGEchoScene off = {0};
    SGEchoPublish(&bus, active ? scene : off, generation);
    SGEchoPublish(&stemBus, attach && playing && !light ? scene : off, generation);
    if (installed && !active) SGPlayerSetSceneEffects(NULL);
    if (attach != stemsAttached) {
        stemsAttached = attach;
        engineState = SGEchoStemPreparing;
        SGSingUseStems(attach ? stemModel() : nil, attach ? &stemMixer : NULL, attach ? stemChanged : NULL,
                       attach && SGSingDevicePolicy() != SGSingStandard ? deferStems : NULL);
    }
    if (active && !installed) SGPlayerSetSceneEffects(process);
    installed = active;
    if (changed) [NSNotificationCenter.defaultCenter postNotificationName:SGEchoStageActivityChanged object:nil];
}

void SGEchoEditScene(SGEchoScene scene, BOOL finished) {
    editing = !finished;
    previewScene = scene;
    if (finished) {
        storeNumber(venueKey, scene.venue);
        storeNumber(amountKey(), scene.amount);
        if (scene.venue) {
            storeNumber(reverbKey(scene.venue), scene.reverb);
            storeNumber(positionKey(scene.venue, SGEchoBands), scene.distance);
            for (int b = 0; b < SGEchoBands; b++)
                storeNumber(positionKey(scene.venue, b), SGEchoPackPoint(scene.point[b]));
        }
    }
    applyScene(scene);
}

static void SGEchoStageRefresh(void) {
    applyScene(editing ? previewScene : SGEchoStoredScene(SGEchoCurrentVenue()));
}

void SGEchoSetStemsRequested(BOOL enabled) {
    if (enabled == SGEchoStemsRequested()) return;
    editing = NO;
    if (SGSingDevicePolicy() != SGSingStandard) sessionStems = enabled;
    else SGSetEnabled(stemsKey, enabled);
    if (enabled && playing && SGSingGPUStems()) SGEchoArmStemJob(SGEchoStageRefresh);
    SGEchoStageRefresh();
}

void SGEchoStageVoiceActive(BOOL active) {
    if (active) voices++;
    else if (voices) voices--;
    SGEchoStageRefresh();
}

void SGEchoStagePlayback(SPTPlayerState *state) {
    BOOL song = [SGURIString(state.track.URI) hasPrefix:@"spotify:track:"];
    // Position-only updates cannot affect Bands. Power, route, preference and
    // gesture changes refresh independently. Keep the per-song GPU job updated.
    static BOOL lastEnabled, lastRemote;
    static int lastVenue;
    int venue = SGEchoCurrentVenue();
    BOOL enabled = venue && SGEchoMusicEnabled(), remote = enabled && SGPlayerPlaybackIsRemote();
    BOOL changed = lastEnabled != enabled || lastRemote != remote || lastVenue != venue
        || pausedSong != (song && state.isPaused) || playing != (song && state.isPlaying && !state.isPaused);
    lastEnabled = enabled;
    lastRemote = remote;
    lastVenue = venue;
    if (!changed && !stemsAttached && !editing && (!venue || !SGEchoStemsRequested())) return;
    pausedSong = song && state.isPaused;
    playing = song && state.isPlaying && !state.isPaused;
    if (installed || stemsAttached || listening || editing || venue) SGEchoStageRefresh();
}

static void route(void) {
    systemSpatial = NO;
    for (AVAudioSessionPortDescription *port in AVAudioSession.sharedInstance.currentRoute.outputs)
        if (port.spatialAudioEnabled) systemSpatial = YES;
    generation++;
    SGEchoStageRefresh();
}

void SGEchoStageStart(void) {
    stageForeground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidBecomeActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                stageForeground = [note.name isEqual:UIApplicationDidBecomeActiveNotification];
                if (SGEchoStemsRequested() && SGSingGPUStems()) SGEchoStageRefresh();
            }];
    }
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerPlaybackLocationDidChangeNotification object:nil
        queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ SGEchoStagePlayback(SGPlayerState()); });
        }];
    for (NSNotificationName name in @[AVAudioSessionRouteChangeNotification, AVAudioSessionSpatialPlaybackCapabilitiesChangedNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ route(); });
        }];
    }
    for (NSNotificationName name in @[NSProcessInfoPowerStateDidChangeNotification, NSProcessInfoThermalStateDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (SGEchoStemsRequested()) SGEchoStageRefresh(); });
        }];
    }
    route();
    SGEchoStagePlayback(SGPlayerState());
}

int SGEchoVoiceVenue(void) {
    if (systemSpatial || !SGMixDJOn() || !SGEnabled(voiceKey) || SGPlayerPlaybackIsRemote()) return 0;
    return SGEchoCurrentVenue();
}

float SGEchoVoiceAngle(void) {
    return trackingVoice ? atomic_load(&sg_angle) : 0;
}

BOOL SGEchoVoiceTracking(void) { return trackingVoice; }

int SGEchoStageMove(const SGAutoMixPlan *plan) {
    int place = SGEchoCurrentVenue();
    if (!place || !SGMixDJOn() || SGPlayerPlaybackIsRemote()) return 0;
    NSInteger choice = SGInt(movesKey, SGEchoAuto);
    int move = SGEchoChooseMove(plan, (int)choice, place == SGEchoClub || place == SGEchoFestival);
    return move == SGEchoClean ? 0 : move;
}

static NSString *title(void) { return SGL(@"settings.echostage.title", @"Echo Stage"); }
NSArray<NSString *> *SGEchoVenues(void) {
    return @[SGL(@"common.off", @"Off"), SGL(@"settings.echostage.club", @"Club"),
             SGL(@"settings.echostage.festival", @"Festival"), SGL(@"settings.echostage.studio", @"Studio"),
             SGL(@"settings.echostage.front", @"Front Row")];
}

NSString *SGEchoBandName(NSInteger band) {
    if (SGEchoStemsRequested()) {
        if (band == SGEchoAttack) return SGL(@"settings.echostage.drums", @"Drums");
        if (band == SGEchoLead) return SGL(@"settings.echostage.vocals", @"Vocals");
        if (band == SGEchoAir) return SGL(@"settings.echostage.other", @"Other");
    }
    switch (band) {
        case SGEchoBass: return SGL(@"settings.echostage.bass", @"Bass");
        case SGEchoAttack: return SGL(@"settings.echostage.hit", @"Percussion");
        case SGEchoLead: return SGL(@"settings.echostage.lead", @"Lead");
        default: return SGL(@"settings.echostage.high", @"Highs");
    }
}

NSString *SGEchoBandSymbol(NSInteger band) {
    NSString *name = @[@"guitars", @"drum", @"music.mic", @"sparkles"][band];
    if (band == SGEchoAir && SGEchoStemsRequested()) name = @"music.note.list";
    return [UIImage systemImageNamed:name] ? name : @"waveform";
}

static SGModPage *stagePage(void) {
    __block __weak SGModPage *owner;
    SGModRow *room = SGChoiceRow(SGL(@"settings.echostage.venue", @"Venue"), nil, venueKey, SGEchoVenues(), 0);
    room.choiceNotes = @[
        SGL(@"settings.echostage.dry", @"Keep the original mix."),
        SGL(@"settings.echostage.clubnote", @"Punchy bass and tight room reverb."),
        SGL(@"settings.echostage.festivalnote", @"A wide stage with a long reverb tail."),
        SGL(@"settings.echostage.studionote", @"Subtle room ambience for precise placement."),
        SGL(@"settings.echostage.frontnote", @"Bring the lead forward and spread the backing music.")
    ];
    room.chosen = ^(NSInteger index) { SGEchoStageRefresh(); [owner refreshVisibility]; };
    SGModRow *independent = SGOptionRow(SGL(@"settings.echostage.independent", @"Keep the stage on without DJ"),
        SGL(@"settings.echostage.independent_hint", @"For a lighter setup, choose Bands and turn off DJ and AutoMix. Your venue stays on."), independentKey);
    independent.changed = ^(BOOL on) { SGEchoStageRefresh(); };
    SGModRow *voice = SGSwitchRow(SGL(@"settings.echostage.voice", @"Spatial Echo"),
        SGL(@"settings.echostage.voicenote", @"Place the DJ in front of you during announcements."), voiceKey);
    SGModRow *track = SGOptionRow(SGL(@"settings.echostage.track", @"Head tracking"),
        SGL(@"settings.echostage.tracknote", @"Use headphone motion to keep the stage in place. With iOS spatial audio on, iOS handles tracking and speech."), trackingKey);
    track.changed = ^(BOOL on) {
        if (on) SGHeadMotionAskPermission();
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
    SGModRow *mixer = SGPageRow(SGL(@"settings.echostage.mixer", @"Spatial mixer"), ^{ return SGEchoStageMixer(); });
    mixer.symbol = @"slider.horizontal.3";
    mixer.value = ^NSString *{ return [NSString stringWithFormat:@"%ld%%", (long)SGInt(amountKey(), 75)]; };
    SGSearchKeywords(mixer, SGL(@"settings.echostage.position", @"Sound positions"));
    voice.changed = ^(BOOL on) { SGEchoStageRefresh(); };
    NSMutableArray *controls = [@[room, mixer, independent] mutableCopy];
    if (SGEchoSixAvailable()) {
        SGModRow *six = SGPageRow(SGL(@"settings.echo6.title", @"Offline stems"), ^{ return SGEchoSixPage(); });
        six.symbol = @"waveform.badge.plus";
        [controls addObject:six];
    }
    SGModPage *page = [[SGModPage alloc] initWithTitle:title() intro:nil sections:@[
        SGNotedSection(nil, controls,
            SGL(@"settings.echostage.help", @"Choose a venue, then turn on DJ or enable the stage without DJ in Echo Stage settings.")),
        SGNotedSection(nil, @[voice, track, preview, moves], nil)
    ] footer:nil];
    owner = page;
    return page;
}

SGModRow *SGEchoStageRow(void) {
    SGModRow *row = SGPageRow(title(), ^UIViewController *{ return stagePage(); });
    row.value = ^NSString *{ return SGEchoVenues()[SGEchoCurrentVenue()]; };
    return SGWithTile(row, @"person.spatialaudio.fill", SGBrandUltraviolet());
}
