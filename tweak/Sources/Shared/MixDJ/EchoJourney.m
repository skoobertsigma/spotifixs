#import "EchoJourney.h"
#import "EchoJourneyCurve.h"
#import "MixDJ.h"
#import "MixDJSources.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Account/SGAccountScope.h"
#import "Shared/Player/PlayerState.h"

static SGEchoJourneyClock journey;
static SGAccountScope *owner;
static NSInteger shapeIndex, timeIndex = 1;

static double now(void) {
    return NSProcessInfo.processInfo.systemUptime;
}

static NSString *title(void) {
    return SGL(@"settings.journey.title", @"Journey");
}

static NSArray<NSString *> *shapes(void) {
    return @[SGL(@"settings.journey.build", @"Calm → Upbeat"),
             SGL(@"settings.journey.down", @"Upbeat → Calm"),
             SGL(@"settings.journey.arc", @"Calm → Upbeat → Calm")];
}

static BOOL active(void) {
    return journey.duration > 0 && owner && owner == SGAccountScope.current;
}

void SGEchoJourneyStop(void) {
    if (!journey.duration) return;
    journey = (SGEchoJourneyClock){0};
    owner = nil;
    SGEchoJourneyDidChange();
}

void SGEchoJourneyObserve(SPTPlayerState *state) {
    if (!journey.duration) return;
    if (owner != SGAccountScope.current) { SGEchoJourneyStop(); return; }
    BOOL playing = SGMixDJOn() && state.isPlaying && !state.isPaused && !state.isLoading &&
        (![state respondsToSelector:@selector(isBuffering)] || !state.isBuffering) &&
        !SGPlayerPlaybackIsRemote() && SGMixDJIsTrackURI(SGURIString(state.track.URI));
    SGEchoJourneyTick(&journey, now(), playing);
    if (journey.elapsed >= journey.duration) SGEchoJourneyStop();
}

double SGEchoJourneyTarget(NSTimeInterval secondsAhead) {
    return active() ? SGEchoJourneyLevel(journey, now(), secondsAhead) : NAN;
}

double SGEchoJourneyScore(NSDictionary *sound, NSTimeInterval secondsAhead) {
    if (!journey.duration || !sound) return 0;
    return SGEchoJourneyFit(SGEchoJourneyTarget(secondsAhead), [sound[@"tempo"] doubleValue],
                            sound[@"loudness"] ? [sound[@"loudness"] doubleValue] : NAN);
}

NSString *SGEchoJourneyPrompt(void) {
    double level = SGEchoJourneyTarget(0);
    if (!isfinite(level)) return nil;
    NSString *shape = journey.shape == SGEchoBuild ? @"calm to upbeat" :
        journey.shape == SGEchoWindDown ? @"upbeat to calm" : @"calm to upbeat, then back to calm";
    return [NSString stringWithFormat:@"Over %.0f listening minutes, move gradually from %@. Aim for %.0f%% energy now (0%% calm, 100%% upbeat), with %.0f minutes remaining.",
            journey.duration / 60, shape, level * 100, (journey.duration - SGEchoJourneyElapsed(journey, now())) / 60];
}

static NSString *progress(void) {
    if (!active()) return SGL(@"common.off", @"Off");
    double elapsed = SGEchoJourneyElapsed(journey, now());
    NSInteger left = (NSInteger)ceil(journey.duration - elapsed);
    NSString *status = journey.running ? @"" : [SGL(@"settings.mixdj.backup.paused", @"Paused") stringByAppendingString:@" · "];
    return [NSString stringWithFormat:@"%@%.0f%% · %ld:%02ld", status, floor(elapsed * 100 / journey.duration),
            (long)(left / 60), (long)(left % 60)];
}

static SGModPage *journeyPage(void) {
    NSArray *minutes = @[@15, @30, @45, @60, @90, @120];
    NSMutableArray *times = [NSMutableArray array];
    for (NSNumber *value in minutes) {
        [times addObject:[NSString stringWithFormat:SGL(@"settings.player.queue.sleep.minutes", @"%ld min"), (long)value.integerValue]];
    }
    NSArray *labels = shapes();
    __block __weak SGModPage *page;
    SGModRow *shape = SGMenuRow(SGL(@"settings.journey.path", @"Mood"), labels,
        ^NSString *{ return labels[shapeIndex]; }, ^(NSInteger index) {
            if (!active()) shapeIndex = index;
            [page tick];
        });
    SGModRow *length = SGMenuRow(SGL(@"settings.journey.duration", @"Duration"), times,
        ^NSString *{ return times[timeIndex]; }, ^(NSInteger index) {
            if (!active()) timeIndex = index;
            [page tick];
        });
    SGModRow *begin = SGActionRow(SGL(@"settings.journey.start", @"Start journey"), nil, ^{
        if (active()) return;
        if (!SGMixDJOn() || !SGAccountScope.current) {
            SGPresentInformation(page, title(), SGL(@"settings.journey.require", @"Turn on Echo and leave Album Mode to start a journey."));
            return;
        }
        owner = SGAccountScope.current;
        journey = (SGEchoJourneyClock){.shape = (SGEchoJourneyShape)shapeIndex, .duration = [minutes[timeIndex] doubleValue] * 60};
        SGEchoJourneyObserve(SGPlayerState());
        SGEchoJourneyDidChange();
        [page refreshVisibility];
    });
    SGModRow *direction = SGStatRow(SGL(@"settings.journey.path", @"Mood"), ^NSString *{ return labels[shapeIndex]; });
    SGModRow *remaining = SGStatRow(SGL(@"settings.journey.left", @"Time left"), ^NSString *{ return progress(); });
    SGModRow *stop = SGActionRow(SGL(@"settings.journey.stop", @"Stop journey"), nil, ^{
        SGEchoJourneyStop();
        [page refreshVisibility];
    });
    shape.visible = length.visible = begin.visible = ^BOOL { return !active(); };
    direction.visible = remaining.visible = stop.visible = ^BOOL { return active(); };
    SGWithTile(begin, @"play.fill", UIColor.systemGreenColor);
    SGWithTile(stop, @"stop.fill", UIColor.systemRedColor);
    SGModPage *result = [[SGModPage alloc] initWithTitle:title()
        intro:SGL(@"settings.journey.info", @"Echo gradually shifts the mood of upcoming picks. The timer pauses with playback. Songs already queued stay in place.")
        sections:@[SGSection(nil, @[shape, length, direction, remaining]), SGSection(nil, @[begin, stop])] footer:nil];
    page = result;
    result.tiles = YES;
    return result;
}

SGModRow *SGEchoJourneyRow(void) {
    SGModRow *row = SGPageRow(title(), ^UIViewController *{ return journeyPage(); });
    return SGWithTile(row, @"point.topleft.down.to.point.bottomright.curvepath", UIColor.systemIndigoColor);
}
