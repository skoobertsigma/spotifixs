// AutoMix's side of Spotify: its settings, through the preferences object Shared/SpotifyPrefs captures, and the probe.
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyPrefs/SpotifyPrefs.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "AutoMix.h"
#import "SGTransitionFactsInternal.h"
#import "SGTransitionActivity.h"

static BOOL sg_transitionAPI;

BOOL SGTransitionSettingsRead(SGTransitionSettings *settings) {
    SPTPreferences *preferences = SGSpotifyPreferences();
    if (!sg_transitionAPI || !preferences) return NO;
    *settings = (SGTransitionSettings){preferences.audioAutomix, preferences.audioCrossfade, preferences.audioCrossfadeTime};
    return YES;
}

BOOL SGTransitionSettingsWrite(SGTransitionSettings settings) {
    SPTPreferences *preferences = SGSpotifyPreferences();
    if (!sg_transitionAPI || !preferences) return NO;
    // The time first: under Spoof Premium Crossfade.x turns crossfade on or off with it, and the switch after wins.
    preferences.audioCrossfadeTime = settings.milliseconds;
    preferences.audioCrossfade = settings.crossfade;
    preferences.audioAutomix = settings.automix;
    return YES;
}

static NSString *describe(SGTransitionSettings s) {
    return [NSString stringWithFormat:@"automix %d, crossfade %d, %ld ms", s.automix, s.crossfade, (long)s.milliseconds];
}

#pragma mark - the switch

static void startProbe(void);

void SGAutoMixApply(BOOL on) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    SGTransitionSettings now;
    if (!SGTransitionSettingsRead(&now)) {
        SGLog(@"automix: Spotify's settings not read yet, applied once they are");
        SGAutoMixEngineSettingsChanged();
        return;
    }
    NSArray<NSNumber *> *saved = [defaults arrayForKey:SGKeyAutoMixSaved];
    if (on) {
        if (saved.count != 3) {
            [defaults setObject:@[@(now.automix), @(now.crossfade), @(now.milliseconds)] forKey:SGKeyAutoMixSaved];
            SGLog(@"automix: on, Spotify was %@", describe(now));
        }
        // Spotify plays the songs one after the other; the time is kept for when the switch goes off.
        SGTransitionSettings off = {NO, NO, now.milliseconds};
        SGTransitionSettingsWrite(off);
        SGLog(@"automix: Spotify set to %@, the engine blends", describe(off));
        startProbe();
    } else if (saved.count == 3) {
        SGTransitionSettings before = {saved[0].boolValue, saved[1].boolValue, saved[2].integerValue};
        SGTransitionSettingsWrite(before);
        [defaults removeObjectForKey:SGKeyAutoMixSaved];
        SGLog(@"automix: off, Spotify back to %@", describe(before));
    }
    SGAutoMixEngineSettingsChanged();
}

// The saved array is there exactly while the switch has taken effect, so a mismatch is a switch flipped before
// Spotify's settings were read.
void SGAutoMixReconcile(void) {
    BOOL on = SGFlag(SGKeyAutoMix, NO);
    if (on != ([NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAutoMixSaved].count == 3)) SGAutoMixApply(on);
#if !SG_PERSONAL
    SGAutoMixRefreshTransition();
#endif
}

// The redesigned queue page's mix toggle asks this (Redesigned/Player/PlayerQueue.m). The engine runs on this iPhone with
// nothing from Spotify's Automix, so every account may use it.
BOOL SGAutoMixAccountAllows(void) {
    return YES;
}

NSString *SGAutoMixSummary(void) {
    return SGFlag(SGKeyAutoMix, NO) ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
}

#pragma mark - the probe

static NSString *automixKeys(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return @"no track";
    NSDictionary *metadata = ((SPTPlayerTrack *)track).metadata;
    if (![metadata isKindOfClass:NSDictionary.class]) return @"no metadata";
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (NSString *key in metadata) {
        if (![key isKindOfClass:NSString.class] || !([key hasPrefix:@"automix."] || [key hasPrefix:@"md_"])) continue;
        NSString *value = [metadata[key] description];
        if (value.length > 160) value = [[value substringToIndex:160] stringByAppendingString:@"…"];
        [found addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
    }
    [found sortUsingSelector:@selector(compare:)];
    return [NSString stringWithFormat:@"%lu keys, {%@}", (unsigned long)metadata.count, [found componentsJoinedByString:@", "]];
}

static NSString *trackLine(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return @"none";
    SPTPlayerTrack *t = track;
    NSDictionary *metadata = t.metadata;
    if (![metadata isKindOfClass:NSDictionary.class]) metadata = nil;
    return [NSString stringWithFormat:@"%@ \"%@\" album \"%@\" provider %@, %@", SGURIString(t.URI), t.trackTitle ?: metadata[@"title"],
            metadata[@"album_title"], t.provider, automixKeys(t)];
}

// The previous state, kept from every report so the line can say how much of the old track was left at the change:
// about the blend length when the core overlapped them, about 0 when it did not.
@interface SGAutoMixProbe : NSObject <SGPlayerStateObserver>
@end

@implementation SGAutoMixProbe {
    NSString *_uri;
    NSUInteger _metadataCount;
    SPTPlayerState *_last;
}

static NSUInteger metadataCount(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return 0;
    NSDictionary *metadata = ((SPTPlayerTrack *)track).metadata;
    return [metadata isKindOfClass:NSDictionary.class] ? metadata.count : 0;
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!SGFlag(SGKeyAutoMix, NO)) return;
    NSString *uri = SGURIString(state.track.URI);
    id next = SGPlayerFuture(state).firstObject;
    // Counted rather than formatted, since this runs on every report; a new count is metadata that came after its track.
    NSUInteger count = metadataCount(state.track) + metadataCount(next);
    if (uri && ![uri isEqualToString:_uri]) {
        SGTransitionSettings s;
        NSString *settings = SGTransitionSettingsRead(&s) ? describe(s) : @"not read yet";
        double left = 0;
        if (_last) {
            // Where the old track stood at this report's time, not at now, which comes later.
            double elapsed = 0;
            if (!_last.isPaused && state.timestamp && _last.timestamp)
                elapsed = [state.timestamp timeIntervalSinceDate:_last.timestamp] * _last.playbackSpeed;
            left = MAX(0, _last.duration - (_last.positionAsOfTimestamp + elapsed));
        }
        SGLog(@"automix probe: change, %.2f s of the last track left; context %@; now %@; next %@; Spotify %@", left,
              SGURIString(state.contextURI), trackLine(state.track), trackLine(next), settings);
    } else if (uri && count != _metadataCount) {
        SGLog(@"automix probe: update; now %@; next %@", trackLine(state.track), trackLine(next));
    }
    _uri = uri;
    _metadataCount = count;
    _last = state;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
}

@end

static void startProbe(void) {
    static SGAutoMixProbe *probe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        probe = [SGAutoMixProbe new];
        SGAddPlayerStateObserver(probe);
    });
}

#pragma mark - driver

NSNotificationName const SGTransitionSettingsDidChangeNotification = @"SGTransitionSettingsDidChangeNotification";

// Read after the setter batch: the facts, then whoever shows the settings.
static void settingsChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
#if !SG_PERSONAL
        SGAutoMixRefreshTransition();
#endif
        [NSNotificationCenter.defaultCenter postNotificationName:SGTransitionSettingsDidChangeNotification object:nil];
    });
}

// Observe Spotify's own Playback page as well as the mod's writes. None of the facts machinery writes preferences,
// changes the queue, or drives playback.
%group SGTransitionPreferenceHooks
%hook _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation
- (void)setAudioAutomix:(BOOL)on {
    %orig;
    settingsChanged();
}
- (void)setAudioCrossfade:(BOOL)on {
    %orig;
    settingsChanged();
}
- (void)setAudioCrossfadeTime:(NSInteger)milliseconds {
    %orig;
    settingsChanged();
}
%end
%end

#if SG_DRIVER
#import "Diagnostics/Diagnostics.h"
// automix: Spotify's three settings; --automix, --crossfade and --ms write Spotify's.
NSDictionary *SGAutoMixProbeCommand(NSDictionary *p, NSString **error) {
    __block NSDictionary *result;
    dispatch_sync(dispatch_get_main_queue(), ^{
        SGTransitionSettings s;
        if (!SGTransitionSettingsRead(&s)) return;
        if (p[@"automix"]) s.automix = [p[@"automix"] boolValue];
        if (p[@"crossfade"]) s.crossfade = [p[@"crossfade"] boolValue];
        if (p[@"ms"]) s.milliseconds = [p[@"ms"] integerValue];
        if (p[@"automix"] || p[@"crossfade"] || p[@"ms"]) SGTransitionSettingsWrite(s);
        SGTransitionSettingsRead(&s);
        id next = SGPlayerFuture(SGPlayerState()).firstObject;
        SGTransitionFacts *facts = SGAutoMixCurrentTransition();
        SGTransitionActivity *activity = SGAutoMixCurrentActivity();
        NSMutableDictionary *details = [@{
            @"phase": @[@"Idle", @"Crossfading", @"Mixing"][activity.phase],
            @"generation": @(activity.generation), @"hasProgress": @(activity.hasProgress),
            @"progress": activity.hasProgress ? @(activity.progress) : (id)NSNull.null,
            @"fromURI": activity.fromURI ?: NSNull.null, @"fromUID": activity.fromUID ?: NSNull.null,
            @"toURI": activity.toURI ?: NSNull.null, @"toUID": activity.toUID ?: NSNull.null,
        } mutableCopy];
        SGAutoMixAddActivityDiagnostics(details);
        result = @{
            @"localPlayback" : @(SGPlayerPlaybackIsLocal()),
            @"activity" : details,
            @"transition" : facts ? @{
                @"fromURI": facts.fromURI, @"fromUID": facts.fromUID ?: NSNull.null,
                @"toURI": facts.toURI, @"toUID": facts.toUID ?: NSNull.null,
                @"kind": @(facts.kind), @"timesKnown": @(facts.timesKnown),
                @"outStart": @(facts.outStart), @"outEnd": @(facts.outEnd),
                @"inStart": @(facts.inStart), @"inEnd": @(facts.inEnd),
            } : (id)NSNull.null,
            @"automix" : @(s.automix), @"crossfade" : @(s.crossfade), @"ms" : @(s.milliseconds),
            @"switch" : @(SGFlag(SGKeyAutoMix, NO)),
            @"saved" : [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAutoMixSaved] ?: @[],
            // Every metadata key of the playing track and the next, to look for what a transition carries.
            @"now" : SGPlayerState().track.metadata ?: @{},
            @"next" : ([next isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] ? ((SPTPlayerTrack *)next).metadata : nil) ?: @{},
        };
    });
    if (!result) *error = @"Spotify's settings are not read yet";
    return result;
}
#endif

%ctor {
    Class cls = NSClassFromString(@"_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation");
    sg_transitionAPI =
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(audioAutomix)), @encode(BOOL), @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(audioCrossfade)), @encode(BOOL), @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(audioCrossfadeTime)), @encode(NSInteger), @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(setAudioAutomix:)), "v", @[@(@encode(BOOL))]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(setAudioCrossfade:)), "v", @[@(@encode(BOOL))]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(setAudioCrossfadeTime:)), "v", @[@(@encode(NSInteger))]);
    if (sg_transitionAPI) {
        %init(SGTransitionPreferenceHooks);
    } else {
        SGLog(@"automix: transition preference API unavailable; Spotify's Automix and Crossfade cannot be turned off for the engine");
    }
    if (SGFlag(SGKeyAutoMix, NO)) startProbe();
#if !SG_PERSONAL
    // These previews follow Spotify's Automix and Crossfade, which our engine turns off.
    dispatch_async(dispatch_get_main_queue(), ^{
        SGAutoMixStartTransitionObserver();
        SGAutoMixStartActivity();
    });
#endif
}
