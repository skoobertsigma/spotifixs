// MixDJTransitions.h says what this is and when it runs. Here: the analysis summed up for Claude, the answer held to
// the songs, and the plan handed to AutoMix.
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/SGAutoMixEngine.h"
#import "Shared/AutoMix/SGAutoMixPairs.h"
#import "Shared/AutoMix/SGAutoMixPlan.h"
#import "Shared/AutoMix/SGAutoMixStructure.h"
#import "MixDJ.h"
#import "MixDJClaude.h"
#import "MixDJSources.h"
#import "MixDJTransitions.h"
#import "MixDJVoice.h"

// How long both songs' analysis is waited for once asked.
static const NSTimeInterval kMapWait = 20;
// The exit comes from 40% into the old song on; the entry within the new song's first 40%.
static const double kEarliestExit = 0.4, kLatestEntry = 0.4;
// What AutoMix needs between the song's place and the exit to gather the old song's end at 1.33x: 100 s holds some
// 25 s of it, the lead a 12 s Transition length needs with the fade and the plan's margin. A later exit gathers less,
// for a shorter blend.
static const double kGatherRoom = 100;
// The request's time, for the window Claude is told; the exit is checked again from the song's place as it answers.
static const double kAnswerTime = 20;
// AutoMix's fade of the old song after its exit (AutoMixEngine.x's kOutro).
static const double kOutro = 3;

// The pairs being planned now, "<from id>><to id>".
static NSMutableSet<NSString *> *sg_asking;

// Off until switched on: AutoMix's own chooser plans each transition the way Spotify's does (SGAutoMixChoose), with no
// request.
BOOL SGMixDJPlansTransitions(void) {
    return SGFlag(SGKeyMixDJTransitions, NO) && SGAutoMixEngineOn() && SGMixDJHasKey();
}

#pragma mark - the songs in words

static double number(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]) ? [value doubleValue] : NAN;
}

static NSString *timeText(double seconds) {
    long whole = lround(fmax(0, seconds));
    return [NSString stringWithFormat:@"%ld:%02ld", whole / 60, whole % 60];
}

// The Camelot wheel's number (1-12) of a key (0-11) and mode (1 major, 0 minor), 0 when unknown: a fifth up is one step
// round, a minor key shares its relative major's number.
static NSInteger camelotNumber(id key, id mode, BOOL *minor) {
    double k = number(key), m = number(mode);
    if (isnan(k) || isnan(m) || k < 0 || k > 11) return 0;
    *minor = m != 1;
    return (((NSInteger)k * 7) % 12 + (*minor ? 4 : 7)) % 12 + 1;
}

// "A minor (8A)", or nil.
static NSString *keyText(id key, id mode) {
    static NSArray<NSString *> *names;
    if (!names) names = @[@"C", @"C#", @"D", @"Eb", @"E", @"F", @"F#", @"G", @"Ab", @"A", @"Bb", @"B"];
    BOOL minor = NO;
    NSInteger code = camelotNumber(key, mode, &minor);
    if (!code) return nil;
    return [NSString stringWithFormat:@"%@ %@ (%ld%@)", names[(NSInteger)number(key)], minor ? @"minor" : @"major", (long)code,
                                      minor ? @"A" : @"B"];
}

// A bar of the map, seconds: its bars' average.
static double barLength(const SGAutoMixSongMap *m) {
    return m->bars > 1 ? (m->bar[m->bars - 1] - m->bar[0]) / (m->bars - 1) : 4 * 60 / m->tempo;
}

// The bar (1-based) whose start is nearest `t`.
static int barAt(const SGAutoMixSongMap *m, double t) {
    int best = 0;
    for (int i = 1; i < m->bars; i++) {
        if (fabs(m->bar[i] - t) < fabs(m->bar[best] - t)) best = i;
    }
    return best + 1;
}

// One song for Claude: its line, then its sections as a short table. Bars are not listed: Claude counts them from
// the sections' bar numbers and the bar's length, and the answer is moved to the nearest bar start.
static NSString *songText(NSString *label, NSDictionary *info, NSDictionary *json, const SGAutoMixSongMap *m) {
    NSDictionary *track = [json[@"track"] isKindOfClass:NSDictionary.class] ? json[@"track"] : nil;
    NSArray *artists = [info[@"artists"] isKindOfClass:NSArray.class] ? info[@"artists"] : nil;
    NSMutableString *text = [NSMutableString stringWithFormat:@"%@: \"%@\" by %@. %.1f s long, %.1f BPM", label,
                             [info[@"title"] isKindOfClass:NSString.class] ? info[@"title"] : @"unknown title",
                             artists.count ? [artists componentsJoinedByString:@", "] : @"unknown artist", m->duration, m->tempo];
    NSString *key = keyText(track[@"key"], track[@"mode"]);
    if (key) [text appendFormat:@", %@", key];
    double loudness = number(track[@"loudness"]), meter = number(track[@"time_signature"]);
    double fadeIn = number(track[@"end_of_fade_in"]), fadeOut = number(track[@"start_of_fade_out"]);
    if (!isnan(loudness)) [text appendFormat:@", %.0f dB", loudness];
    if (meter >= 1 && meter <= 12 && meter != 4) [text appendFormat:@", %.0f beats a bar", meter];
    if (fadeIn > 0.5) [text appendFormat:@", fades in until %.1f s", fadeIn];
    if (fadeOut > 0 && fadeOut < m->duration - 1) [text appendFormat:@", fades out from %.1f s", fadeOut];
    [text appendFormat:@".\n%d bars of %.2f s, the first at %.2f s.\nSections: start | bar | bars long | loudness | tempo | key | confidence\n",
                       m->bars, barLength(m), m->bar[0]];
    NSArray *sections = [json[@"sections"] isKindOfClass:NSArray.class] ? json[@"sections"] : @[];
    NSUInteger shown = 0;
    for (NSDictionary *section in sections) {
        if (![section isKindOfClass:NSDictionary.class] || shown >= 30) continue;
        double start = number(section[@"start"]), length = number(section[@"duration"]);
        if (isnan(start) || isnan(length)) continue;
        shown++;
        double level = number(section[@"loudness"]), tempo = number(section[@"tempo"]), sure = number(section[@"confidence"]);
        BOOL minor = NO;
        NSInteger code = camelotNumber(section[@"key"], section[@"mode"], &minor);
        // A key the analysis is unsure of is marked so.
        BOOL keySure = !(number(section[@"key_confidence"]) < 0.25);
        [text appendFormat:@"%.1f s | %d | %ld | %@ | %@ | %@ | %@\n", start, barAt(m, start), lround(length / barLength(m)),
                           isnan(level) ? @"?" : [NSString stringWithFormat:@"%.0f dB", level],
                           tempo > 0 ? [NSString stringWithFormat:@"%.0f", tempo] : @"?",
                           code ? [NSString stringWithFormat:@"%ld%@%@", (long)code, minor ? @"A" : @"B", keySure ? @"" : @"?"] : @"?",
                           isnan(sure) ? @"?" : [NSString stringWithFormat:@"%.2f", sure]];
    }
    if (!shown) [text appendString:@"(none in the analysis)\n"];
    return text;
}

// How far apart two tempos are, after halving or doubling one: 0 is the same.
static double tempoGap(double x, double y) {
    if (!(x > 0) || !(y > 0)) return NAN;
    double ratio = x / y;
    while (ratio >= 1.5) ratio /= 2;
    while (ratio < 0.75) ratio *= 2;
    return fabs(ratio - 1);
}

#pragma mark - the windows

// Where the old song may be left: from 40% into it and far enough past `position` for AutoMix to gather, to a bar and
// the fade before its end (AutoMix plays a song to its end when its pair's exit leaves less).
static void exitWindow(const SGAutoMixSongMap *a, double position, double *lo, double *hi) {
    *lo = fmax(kEarliestExit * a->duration, position + kGatherRoom);
    *hi = a->duration - fmax(kOutro, barLength(a)) - 5;
}

// Where the new song may be joined: within its first 40%, and at least 10 s before its end, which AutoMix asks of an entry.
static void entryWindow(const SGAutoMixSongMap *b, double *lo, double *hi) {
    *lo = 0;
    *hi = fmin(kLatestEntry * b->duration, b->duration - 11);
}

// The bar start nearest `t` inside [lo, hi]; -1 (AutoMix's own) when `t` is -1, more than a bar outside the window, or
// no bar starts inside it.
static double snap(const SGAutoMixSongMap *m, double t, double lo, double hi) {
    if (!(t >= 0) || !(hi >= lo) || m->bars < 1) return -1;
    double bar = barLength(m);
    if (t < lo - bar || t > hi + bar) return -1;
    double best = -1;
    for (int i = 0; i < m->bars; i++) {
        double start = m->bar[i];
        if (start < lo || start > hi) continue;
        if (best < 0 || fabs(start - t) < fabs(best - t)) best = start;
    }
    return best;
}

// Seconds into `uri` playing now, by Spotify's clock run on from its last report; -1 when it is not the song playing.
static double placeIn(NSString *uri) {
    SPTPlayerState *state = SGPlayerState();
    if (![SGURIString(state.track.URI) isEqualToString:uri]) return -1;
    double at = state.positionAsOfTimestamp;
    if (!state.isPaused && state.timestamp) at += MAX(0, -state.timestamp.timeIntervalSinceNow) * (state.playbackSpeed > 0 ? state.playbackSpeed : 1);
    return MAX(0, at);
}

#pragma mark - the request

static NSString *promptFor(NSDictionary *aInfo, NSDictionary *bInfo, NSString *fromID, NSString *toID, const SGAutoMixSongMap *a,
                           const SGAutoMixSongMap *b, double position) {
    NSDictionary *aJSON = SGAutoMixStructureFor(fromID), *bJSON = SGAutoMixStructureFor(toID);
    NSMutableString *prompt = [NSMutableString string];
    double lo, hi;
    [prompt appendString:songText(@"A, playing now", aInfo, aJSON, a)];
    exitWindow(a, position + kAnswerTime, &lo, &hi);
    [prompt appendFormat:@"AutoMix alone would leave A at %.1f s. ", SGAutoMixExitTime(a, kOutro)];
    [prompt appendString:hi >= lo ? [NSString stringWithFormat:@"Exit window: %.1f to %.1f s.\n\n", lo, hi]
                                  : @"A is too far along to choose its exit: answer -1 for it.\n\n"];
    [prompt appendString:songText(@"B, next", bInfo, bJSON, b)];
    entryWindow(b, &lo, &hi);
    [prompt appendFormat:@"AutoMix alone would join B at %.1f s. Entry window: %.1f to %.1f s.\n\n", SGAutoMixEntryTime(b), lo, hi];
    NSDictionary *aTrack = [aJSON[@"track"] isKindOfClass:NSDictionary.class] ? aJSON[@"track"] : nil;
    NSDictionary *bTrack = [bJSON[@"track"] isKindOfClass:NSDictionary.class] ? bJSON[@"track"] : nil;
    double gap = tempoGap(a->tempo, b->tempo);
    if (!isnan(gap)) [prompt appendFormat:@"Tempo gap: %.1f%% (half and double time counted as the same). ", 100 * gap];
    BOOL aMinor = NO, bMinor = NO;
    NSInteger x = camelotNumber(aTrack[@"key"], aTrack[@"mode"], &aMinor), y = camelotNumber(bTrack[@"key"], bTrack[@"mode"], &bMinor);
    if (x && y) {
        NSInteger step = labs(x - y);
        NSString *fit = x == y ? (aMinor == bMinor ? @"the same key" : @"relative keys, they blend")
                       : aMinor == bMinor && (step == 1 || step == 11) ? @"neighbours, they blend" : @"keys that clash";
        [prompt appendFormat:@"Keys: %ld%@ into %ld%@, %@.", (long)x, aMinor ? @"A" : @"B", (long)y, bMinor ? @"A" : @"B", fit];
    }
    [prompt appendFormat:@"\nTransition length: up to %ld s of B under A. Match tempo: %@.",
                         (long)SGInt(SGKeyAutoMixBlendSeconds, kSGAutoMixDefaultBlend), SGEnabled(SGKeyAutoMixMatchTempo) ? @"on" : @"off"];
    return prompt;
}

// The sound in words, for the log and the sheet; nil when it is AutoMix's own throughout.
static NSString *soundText(SGAutoMixPair pair) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSArray *volume = @[@"", @"rise", @"fade", @"crossfade", @"cut"], *eq = @[@"", @"bass swap", @"filter sweep", @"no EQ"],
            *effect = @[@"", @"echo out", @"reverb out"];
    if (pair.volume > 0 && pair.volume < (int)volume.count) [parts addObject:volume[pair.volume]];
    if (pair.eq > 0 && pair.eq < (int)eq.count) [parts addObject:eq[pair.eq]];
    if (pair.effect > 0 && pair.effect < (int)effect.count) [parts addObject:effect[pair.effect]];
    return parts.count ? [parts componentsJoinedByString:@", "] : nil;
}

// Claude's answer held to the songs: each time on a bar start of its song's map inside its window, else AutoMix's own.
// What was left to AutoMix is added to `notes`.
static SGAutoMixPair checked(SGAutoMixPair answer, const SGAutoMixSongMap *a, const SGAutoMixSongMap *b, double position,
                             NSMutableArray<NSString *> *notes) {
    SGAutoMixPair pair = answer;
    double lo, hi;
    exitWindow(a, MAX(0, position), &lo, &hi);
    pair.exit = snap(a, answer.exit, lo, hi);
    if (answer.exit > 0 && pair.exit < 0)
        [notes addObject:[NSString stringWithFormat:@"exit %@ outside %@-%@, left to AutoMix", timeText(answer.exit), timeText(lo), timeText(hi)]];
    entryWindow(b, &lo, &hi);
    pair.entry = snap(b, answer.entry, lo, hi);
    if (answer.entry >= 0 && pair.entry < 0)
        [notes addObject:[NSString stringWithFormat:@"entry %@ outside %@-%@, left to AutoMix", timeText(answer.entry), timeText(lo), timeText(hi)]];
    return pair;
}

// Every half second until both songs' maps are in, or `until`.
static void waitForMaps(NSString *fromID, NSString *toID, CFAbsoluteTime until, void (^done)(BOOL mapped)) {
    SGAutoMixSongMap map;
    BOOL both = SGAutoMixStructureMap(fromID, &map) && SGAutoMixStructureMap(toID, &map);
    if (both || CFAbsoluteTimeGetCurrent() > until) {
        done(both);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        waitForMaps(fromID, toID, until, done);
    });
}

#pragma mark - the DJ's own hint

// A tempo, key and loudness for a song: its map's when AutoMix has it, else what the DJ keeps (MixDJSources.h).
typedef struct { double tempo, loudness; NSInteger camelot; BOOL minor; } SGMixDJSongFacts;

static SGMixDJSongFacts factsOf(NSString *uri, const SGAutoMixSongMap *map) {
    SGMixDJSongFacts f = {NAN, NAN, 0, NO};
    NSDictionary *sound = SGMixDJSoundKnown(uri);
    if (map) {
        f.tempo = map->tempo;
        f.loudness = map->loudness;
        if (map->key >= 0 && map->mode >= 0 && !(map->keyConfidence >= 0 && map->keyConfidence < 0.2))
            f.camelot = camelotNumber(@(map->key), @(map->mode), &f.minor);
    }
    if (!(f.tempo > 0)) f.tempo = number(sound[@"tempo"]);
    if (isnan(f.loudness)) f.loudness = number(sound[@"loudness"]);
    if (!f.camelot && !(number(sound[@"key_confidence"]) < 0.2)) f.camelot = camelotNumber(sound[@"key"], sound[@"mode"], &f.minor);
    return f;
}

// Steps round the Camelot wheel from one key to the other (a letter change counts one unless the number is the same,
// the relative key); -1 when either is unknown.
static NSInteger wheelSteps(SGMixDJSongFacts a, SGMixDJSongFacts b) {
    if (!a.camelot || !b.camelot) return -1;
    NSInteger d = labs(a.camelot - b.camelot);
    d = MIN(d, 12 - d);
    return d + (a.minor != b.minor && d ? 1 : 0);
}

// Signed tempo change, a fraction, after halving or doubling into the nearest octave: 0.08 is 8% faster.
static double tempoShift(double from, double to) {
    if (!(from > 0) || !(to > 0)) return NAN;
    double ratio = to / from;
    while (ratio >= 1.5) ratio /= 2;
    while (ratio < 0.75) ratio *= 2;
    return ratio - 1;
}

// The pick's first strong section: the first section from 4 s within its first 40% that is within 3 dB of its loudest,
// on its bar; -1 when there is none or no map.
static double firstStrong(const SGAutoMixSongMap *b) {
    if (!b || b->sections < 2) return -1;
    double loudest = -INFINITY;
    for (int i = 0; i < b->sections; i++) loudest = fmax(loudest, b->sectionLoudness[i]);
    double lo, hi;
    entryWindow(b, &lo, &hi);
    for (int i = 1; i < b->sections; i++) {
        double t = b->sectionStart[i];
        if (t < 4 || t > hi) continue;
        if (b->sectionLoudness[i] >= loudest - 3) return snap(b, t, MAX(lo, 4), hi);
    }
    return -1;
}

// The hint from the two songs' facts, and `line` in words; NO when too little is known to say anything.
static BOOL makeHint(NSString *fromURI, NSString *toURI, const SGAutoMixSongMap *aMap, const SGAutoMixSongMap *bMap,
                     SGAutoMixHint *hint, NSString **line) {
    SGMixDJSongFacts a = factsOf(fromURI, aMap), b = factsOf(toURI, bMap);
    double gap = tempoGap(a.tempo, b.tempo), shift = tempoShift(a.tempo, b.tempo);
    double lift = isnan(a.loudness) || isnan(b.loudness) ? NAN : b.loudness - a.loudness;
    NSInteger steps = wheelSteps(a, b);
    if (isnan(gap) && steps < 0 && isnan(lift)) return NO;
    NSString *family = SGMixDJFamily();
    BOOL calm = [family isEqualToString:@"chill"] || [family isEqualToString:@"night"] || [family isEqualToString:@"sad"];
    BOOL club = [family isEqualToString:@"dance"] || [family isEqualToString:@"workout"];
    double strong = firstStrong(bMap);
    *hint = SGAutoMixNoHint();
    hint->on = true;
    if (steps >= 3) {
        hint->bars = 4;
        hint->why = "the DJ's hint: keys far apart on the wheel, so a short handover";
        *line = [NSString stringWithFormat:@"a short handover, their keys %ld steps apart", (long)steps];
    } else if (lift >= 4 || shift >= 0.06) {
        hint->bars = 4;
        hint->preset = SGAutoMixPresetRise;
        hint->entry = strong;
        hint->why = "the DJ's hint: the energy lifts, so a quick rise onto the next song's first strong section";
        *line = strong >= 0 ? [NSString stringWithFormat:@"a quick rise straight onto its first big section at %@", timeText(strong)]
                            : @"a quick rise, the energy going up";
    } else if (lift <= -4 || shift <= -0.06) {
        hint->bars = 12;
        hint->preset = SGAutoMixPresetFade;
        hint->why = "the DJ's hint: the energy eases off, so a long fade";
        *line = @"a long fade, the energy easing off";
    } else if (steps == 0 && gap <= 0.02) {
        hint->bars = 16;
        hint->preset = club ? SGAutoMixPresetRise : calm ? SGAutoMixPresetFade : SGAutoMixPresetBlend;
        hint->entry = calm ? -1 : strong;
        hint->why = "the DJ's hint: the same key and tempo, so a long blend";
        *line = @"a long blend, the same key and tempo";
    } else {
        hint->bars = 8;
        hint->preset = calm ? SGAutoMixPresetFade : club ? SGAutoMixPresetRise : 0;
        hint->entry = calm ? -1 : strong;
        hint->why = calm ? "the DJ's hint: a calm mood, so a fade" : club ? "the DJ's hint: a club mood, so the bass rises in" : "the DJ's hint";
        *line = steps >= 0 && steps <= 1 ? @"an 8 bar blend, their keys next to each other" : @"an 8 bar blend";
    }
    return YES;
}

// Without Claude (or when it gave none): the DJ's hint for AutoMix's chooser, once both songs' maps are in or given up
// on. `done` gets the line when a hint was made.
static void planLocally(NSString *fromURI, NSString *toURI, NSString *fromID, NSString *toID, NSString *why, void (^done)(NSString *line)) {
    SGAutoMixHint kept;
    if (SGAutoMixHintFor(fromID, toID, &kept)) {
        NSString *line = SGAutoMixHintLine(fromID, toID);
        if (done && line) dispatch_async(dispatch_get_main_queue(), ^{ done([@"Handover: " stringByAppendingString:line]); });
        return;
    }
    NSString *key = [NSString stringWithFormat:@"local %@>%@", fromID, toID];
    if (!sg_asking) sg_asking = [NSMutableSet set];
    if ([sg_asking containsObject:key]) return;
    [sg_asking addObject:key];
    SGAutoMixAskStructure(fromID);
    SGAutoMixAskStructure(toID);
    waitForMaps(fromID, toID, CFAbsoluteTimeGetCurrent() + kMapWait, ^(BOOL mapped) {
        [sg_asking removeObject:key];
        SGAutoMixPair yours;
        // Switched off meanwhile: no hint is left behind for AutoMix (SGAutoMixHintsClear).
        if (!SGMixDJOn() || !SGAutoMixEngineOn() || SGAutoMixPairFor(fromID, toID, &yours)) return;
        SGAutoMixSongMap a, b;
        BOOL hasA = SGAutoMixStructureMap(fromID, &a), hasB = SGAutoMixStructureMap(toID, &b);
        SGAutoMixHint hint;
        NSString *line;
        if (!makeHint(fromURI, toURI, hasA ? &a : NULL, hasB ? &b : NULL, &hint, &line)) {
            SGMixDJNote([NSString stringWithFormat:@"transition into %@: nothing known of either song's tempo, key or loudness; AutoMix plans it", toURI]);
            return;
        }
        SGAutoMixHintSet(fromID, toID, &hint, line);
        SGMixDJNote([NSString stringWithFormat:@"transition into %@ (%@): the DJ's hint, %@%@", toURI, why, line, mapped ? @"" : @" (no maps yet: facts only)"]);
        SGAutoMixNote([NSString stringWithFormat:@"the DJ's hint from %@ into %@: %@ (preset %s, %d bars, entry %.1f s)", fromID, toID, line,
                       SGAutoMixPresetName(hint.preset), hint.bars, hint.entry]);
        SGAutoMixMapsArrived();
        if (done) done([@"Handover: " stringByAppendingString:line]);
    });
}

void SGMixDJPlanTransition(NSString *fromURI, NSString *toURI, void (^done)(NSString *line)) {
    NSString *fromID = SGAutoMixTrackID(fromURI), *toID = SGAutoMixTrackID(toURI);
    if (!fromID || !toID || [fromID isEqualToString:toID] || !SGAutoMixEngineOn()) return;
    SGAutoMixPair pair;
    if (SGAutoMixPairStored(fromID, toID, &pair)) {
        SGMixDJNote([NSString stringWithFormat:@"transition into %@: the listener's own, so it is left as set", toURI]);
        return;
    }
    if (!SGMixDJPlansTransitions()) {
        planLocally(fromURI, toURI, fromID, toID, SGMixDJHasKey() ? @"Plan transitions is off" : @"no DJ API key", done);
        return;
    }
    // Claude on hold: the DJ's own hint at once, not after waiting on maps for a request that would not be sent.
    if (SGMixDJCloudTransitionsPaused()) {
        planLocally(fromURI, toURI, fromID, toID, @"The cloud model is on hold", done);
        return;
    }
    NSString *key = [NSString stringWithFormat:@"%@>%@", fromID, toID];
    if (!sg_asking) sg_asking = [NSMutableSet set];
    if ([sg_asking containsObject:key]) return;
    // Planned before, on an earlier play of the two (kept across launches): no new request. DJ settings' Plan again
    // forgets them all.
    if (SGAutoMixPairPlanned(fromID, toID, &pair)) {
        NSString *why = SGAutoMixPairPlannedWhy(fromID, toID);
        SGMixDJNote([NSString stringWithFormat:@"transition into %@: the cloud model planned it before, kept", toURI]);
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done([@"Cloud transition: " stringByAppendingString:why ?: @"planned before"]); });
        return;
    }
    [sg_asking addObject:key];
    // AutoMix asks for both as the pick shows up next; asked here too in case it has not yet (each once a launch).
    SGAutoMixAskStructure(fromID);
    SGAutoMixAskStructure(toID);
    waitForMaps(fromID, toID, CFAbsoluteTimeGetCurrent() + kMapWait, ^(BOOL mapped) {
        if (!mapped) {
            [sg_asking removeObject:key];
            SGMixDJNote(@"transition: Spotify's analysis of both songs did not come; the DJ's own hint instead");
            planLocally(fromURI, toURI, fromID, toID, @"no maps for the cloud model", done);
            return;
        }
        SGMixDJTrackInfo(@[fromURI, toURI], ^(NSDictionary<NSString *, NSDictionary *> *info) {
            SGAutoMixSongMap a, b;
            if (!SGAutoMixStructureMap(fromID, &a) || !SGAutoMixStructureMap(toID, &b)) {
                [sg_asking removeObject:key];
                return;
            }
            NSString *prompt = promptFor(info[fromURI], info[toURI], fromID, toID, &a, &b, MAX(0, placeIn(fromURI)));
            NSString *aTitle = [info[fromURI][@"title"] isKindOfClass:NSString.class] ? info[fromURI][@"title"] : fromURI;
            NSString *bTitle = [info[toURI][@"title"] isKindOfClass:NSString.class] ? info[toURI][@"title"] : toURI;
            SGMixDJAskCloudTransition(prompt, ^(SGAutoMixPair answer, NSString *why, NSString *error) {
                [sg_asking removeObject:key];
                if (error) {
                    SGMixDJNote([NSString stringWithFormat:@"transition %@ → %@: the cloud model gave none (%@); the DJ's own hint instead", aTitle, bTitle, error]);
                    planLocally(fromURI, toURI, fromID, toID, @"The cloud model gave none", done);
                    return;
                }
                SGAutoMixPair yours;
                if (!SGMixDJPlansTransitions() || SGAutoMixPairStored(fromID, toID, &yours)) return;
                // The maps' arrays live as long as the app, so these stay good; read again to be sure they are there.
                SGAutoMixSongMap aMap, bMap;
                if (!SGAutoMixStructureMap(fromID, &aMap) || !SGAutoMixStructureMap(toID, &bMap)) return;
                double place = placeIn(fromURI);
                NSMutableArray<NSString *> *notes = [NSMutableArray array];
                SGAutoMixPair plan = checked(answer, &aMap, &bMap, place, notes);
                NSString *sound = soundText(plan);
                NSString *summary = [NSString stringWithFormat:@"exit %@, entry %@, %@", plan.exit > 0 ? timeText(plan.exit) : @"AutoMix's",
                                     plan.entry >= 0 ? timeText(plan.entry) : @"AutoMix's", sound ?: @"AutoMix's sound"];
                NSString *left = notes.count ? [NSString stringWithFormat:@" (%@)", [notes componentsJoinedByString:@"; "]] : @"";
                SGAutoMixPairSetPlanned(fromID, toID, &plan, why);
                SGAutoMixPair kept;
                if (!SGAutoMixPairPlanned(fromID, toID, &kept)) {
                    SGMixDJNote([NSString stringWithFormat:@"transition %@ → %@: cloud plan unusable%@; AutoMix plans it", aTitle, bTitle, left]);
                    return;
                }
                SGMixDJNote([NSString stringWithFormat:@"transition %@ → %@: %@%@%@", aTitle, bTitle, summary,
                             why ? [@", because " stringByAppendingString:why] : @"", left]);
                SGAutoMixNote([NSString stringWithFormat:@"The cloud model's transition from %@ into %@: %@", fromID, toID, summary]);
                // Begun already, the gather keeps the exit it was timed from; the entry and the sound are read later.
                SGAutoMixPhase phase = SGAutoMixEnginePhase();
                if (plan.exit > 0 && place >= 0 && (phase == SGAutoMixGathering || phase == SGAutoMixHolding))
                    SGAutoMixNote(@"the gather had begun, so the exit stays AutoMix's own; the cloud model's entry and sound still count");
                // The gather timed again from the new exit.
                SGAutoMixMapsArrived();
                if (done) done([@"Cloud transition: " stringByAppendingString:why ?: summary]);
            });
        });
    });
}
