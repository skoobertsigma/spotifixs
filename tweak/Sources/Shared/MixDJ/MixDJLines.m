// MixDJLines.h says what the lines are. Each fact the DJ can say is a kind with a weight; the heaviest that applies,
// and was not used in the last two picks, is said, with a little chance between near equals.
#import "Core/SGCore.h"
#import "MixDJ.h"
#import "MixDJLines.h"

@implementation SGMixDJLineFacts
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _keySteps = -1;
    _gap = _tempoShift = _loudnessDelta = NAN;
    _family = @"generic";
    return self;
}
@end

@implementation SGMixDJLine
@end

#pragma mark - spoken names

NSString *SGMixDJSpokenTitle(NSString *title) {
    NSString *plain = title ?: @"";
    NSRange cut = [plain rangeOfString:@" - "];
    if (cut.location != NSNotFound && cut.location > 0) plain = [plain substringToIndex:cut.location];
    plain = [plain stringByReplacingOccurrencesOfString:@"\\s*[\\(\\[][^\\)\\]]*[\\)\\]]" withString:@""
                                                options:NSRegularExpressionSearch range:NSMakeRange(0, plain.length)];
    plain = [plain stringByReplacingOccurrencesOfString:@"&" withString:@" and "];
    plain = [plain stringByReplacingOccurrencesOfString:@"[^\\p{L}\\p{N}'’ ,.!?]+" withString:@" "
                                                options:NSRegularExpressionSearch range:NSMakeRange(0, plain.length)];
    plain = [plain stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, plain.length)];
    plain = [plain stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    return plain.length ? plain : title;
}

NSString *SGMixDJSpokenVibe(NSString *name) {
    if (!name.length || [name isEqualToString:@"What's Playing"]) return @"this playlist";
    return SGMixDJSpokenTitle(name);
}

#pragma mark - the banks

// The DJ's segues for a mood with no family of its own: the same few each time, so ElevenLabs records them once. These
// eight were the DJ's only segues before families, so their clips are saved already.
static NSArray<NSString *> *genericSegues(void) {
    return @[@"Keep it rolling.", @"Here's another one for you.", @"Stay with me, this one's good.", @"Let's keep this going.",
             @"Oh, you're going to like this one.", @"Right, on we go.", @"Don't go anywhere.", @"This one fits just right."];
}

// Eight for each mood family: about the mood, never a song, so each is recorded once per voice.
static NSDictionary<NSString *, NSArray<NSString *> *> *familySegues(void) {
    static NSDictionary<NSString *, NSArray<NSString *> *> *bank;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bank = @{
            @"night": @[@"Keep that glow going.", @"Late and lovely.", @"Stay up with me for this one.", @"The night's still young.",
                        @"Low lights for this one.", @"Just us and the late hours.", @"Keep it smooth.", @"Another one for the night owls."],
            @"chill": @[@"Easy does it.", @"Stay right there, this one's soft.", @"Nice and slow.", @"Breathe out, this one's gentle.",
                        @"No rush at all.", @"Let this one wash over you.", @"Keeping it calm.", @"Something soft for you."],
            @"sad": @[@"This one hits close.", @"Let it all out.", @"Take your time with this one.", @"A little heavy, but beautiful.",
                      @"Sit with this one.", @"For the quiet moments.", @"It's okay to feel it.", @"One for the rainy days."],
            @"rock": @[@"Turn it up.", @"Here come the guitars.", @"Loud and proud.", @"Let's make some noise.", @"No slowing down.",
                       @"Crank this one.", @"Straight from the garage.", @"Hold on tight."],
            @"hiphop": @[@"Run it.", @"Bars incoming.", @"Heads nodding, let's go.", @"Keep the beat knocking.", @"This one goes hard.",
                         @"Turn the bass up.", @"Straight heat.", @"Let them cook."],
            @"dance": @[@"Keep moving.", @"Don't stop now.", @"Stay on the floor.", @"Feel that kick.", @"Hands up for this one.",
                        @"Keep the lights flashing.", @"The floor's still full.", @"Lose yourself in this one."],
            @"workout": @[@"Push through this one.", @"Big energy, coming up.", @"One more set.", @"Don't quit on me now.", @"Dig deep.",
                          @"Keep that pace.", @"You've got this.", @"Fuel for the next stretch."],
            @"pop": @[@"Sing along if you know it.", @"Pure feel good.", @"Turn it up, this one's a bop.", @"Another bright one.",
                      @"This one's got a hook.", @"Keep that smile on.", @"Volume up for this one.", @"Shine on."],
            @"soul": @[@"Smooth as it gets.", @"Let it groove.", @"Feel that warmth.", @"A little soul for you.", @"Lay back into this one.",
                       @"Smooth and slow, just right.", @"Pure feeling, this one.", @"Let the groove carry you."],
            @"indie": @[@"Something a little different.", @"A hidden gem for you.", @"Off the beaten track.", @"Dreamy, this one.",
                        @"Stay curious.", @"One for the headphones.", @"Drift off into this one.", @"A little left of center."],
            @"country": @[@"Pull up a chair.", @"Something with a story.", @"A back road kind of song.", @"Grab a porch seat for this one.",
                          @"A little twang for you.", @"Simple and true.", @"Front porch music.", @"Here's a good old story."],
            @"throwback": @[@"Taking it way back.", @"A classic, coming up.", @"Remember this one?", @"Old school, no apologies.",
                            @"They don't make them like this anymore.", @"Straight from the vault.", @"A little nostalgia for you.",
                            @"Back in the day."],
        };
    });
    return bank;
}

NSArray<NSString *> *SGMixDJFamilySegues(NSString *family) {
    return (family ? familySegues()[family] : nil) ?: genericSegues();
}

NSString *SGMixDJFamilyTease(NSString *family) {
    static NSDictionary<NSString *, NSString *> *teases;
    if (!teases) teases = @{@"night": @"Keeping it smooth and late.", @"chill": @"Something to sink into.", @"sad": @"Let's feel it together.",
                            @"rock": @"Let's get loud.", @"hiphop": @"Let's get into it.", @"dance": @"Let's keep you moving.",
                            @"workout": @"Let's get that heart rate up.", @"pop": @"Let's keep it bright.", @"soul": @"Keeping it smooth.",
                            @"indie": @"Let's wander a little.", @"country": @"Let's slow down and listen.", @"throwback": @"Let's take it back."};
    return family ? teases[family] : nil;
}

// A set's intros, by arc, and two for the late hours whatever the arc.
static NSDictionary<NSString *, NSArray<NSString *> *> *introBank(void) {
    return @{
        @"building": @[@"Here's the next half hour. Starting easy, building as we go.", @"I've lined up a few. We'll build it up as we go."],
        @"easing": @[@"I've lined up a few. We'll start strong and ease off.", @"The next few are set. Big start, then we settle in."],
        @"steady": @[@"Let's keep this mood going for a while.", @"I've lined up the next few. Sit back."],
        @"late": @[@"Late one. I'll keep it smooth from here.", @"It's late, so I'll keep it easy for a while."],
    };
}

static NSString *sg_lastIntro;

NSString *SGMixDJLocalIntro(NSString *family, NSInteger arc, NSInteger hour) {
    NSDictionary<NSString *, NSArray<NSString *> *> *bank = introBank();
    BOOL late = hour >= 22 || hour < 4;
    NSArray<NSString *> *choices = late && arc <= 0 ? bank[@"late"] : arc > 0 ? bank[@"building"] : arc < 0 ? bank[@"easing"] : bank[@"steady"];
    NSMutableArray<NSString *> *fresh = [NSMutableArray array];
    for (NSString *intro in choices) if (![intro isEqualToString:sg_lastIntro]) [fresh addObject:intro];
    NSString *intro = fresh.count ? fresh[arc4random_uniform((uint32_t)fresh.count)] : choices.firstObject;
    sg_lastIntro = intro;
    return intro;
}

#pragma mark - a pick's line

// One fact the DJ could say: its weight, the phrasings for the card and the iPhone's voice (%V the vibe, %N a number),
// and the fixed sentence for ElevenLabs.
@interface SGMixDJKind : NSObject
@property (nonatomic, copy) NSString *name, *segue;
@property (nonatomic, copy) NSArray<NSString *> *lines;
@property (nonatomic) double weight;
@end
@implementation SGMixDJKind
@end

static SGMixDJKind *kindOf(NSString *name, double weight, NSArray<NSString *> *lines, NSString *segue) {
    SGMixDJKind *kind = [SGMixDJKind new];
    kind.name = name;
    kind.weight = weight;
    kind.lines = lines;
    kind.segue = segue;
    return kind;
}

static NSMutableArray<NSString *> *sg_recentKinds, *sg_recentLines;

// The kinds that apply to `f`, heaviest first is not assumed.
static NSArray<SGMixDJKind *> *kindsFor(SGMixDJLineFacts *f) {
    NSMutableArray<SGMixDJKind *> *kinds = [NSMutableArray array];
    BOOL vibe = f.vibeName.length > 0;
    if (f.firstOfMood)
        [kinds addObject:vibe ? kindOf(@"firstOfMood", 5, @[@"First one for your %V.", @"Kicking off your %V with this one.", @"Here's how your %V starts."],
                                       @"First one for the new mood.")
                              : kindOf(@"firstOfMood", 5, @[@"First one, and I'll follow wherever it goes.", @"Starting here, and following the music."],
                                       @"First one for the new mood.")];
    if (f.songPlays >= 3)
        [kinds addObject:kindOf(@"onRepeat", 4, @[@"You've played this %N times lately. Here it is again.", @"One you keep coming back to, %N plays lately."],
                                @"One you keep coming back to.")];
    if (f.from & SGMixDJFromDiscover)
        [kinds addObject:kindOf(@"discover", 3.5, @[@"Fresh from your Discover Weekly.", @"New to you, from your Discover Weekly."],
                                @"Fresh from your Discover Weekly.")];
    if (f.from & SGMixDJFromReleases)
        [kinds addObject:kindOf(@"releases", 3.5, @[@"Just out, off your Release Radar.", @"Brand new, from your Release Radar."],
                                @"Brand new, off your Release Radar.")];
    if (f.artistPlays >= 10)
        [kinds addObject:kindOf(@"favourite", 3, @[@"One of your most played artists, %A plays lately.", @"An artist you can't stop playing."],
                                @"One of your favourites.")];
    BOOL tempoKnown = !isnan(f.gap);
    BOOL perfect = tempoKnown && f.gap <= 0.02 && f.keySteps == 0;
    if (perfect)
        [kinds addObject:kindOf(@"perfectBlend", 3, @[@"Same key, same tempo. Listen to that blend.", @"Same key, same tempo. A seamless one."],
                                @"Same key, same tempo. Listen to that blend.")];
    BOOL tempoUp = !isnan(f.tempoShift) && f.tempoShift >= 0.08, tempoDown = !isnan(f.tempoShift) && f.tempoShift <= -0.08;
    BOOL louder = !isnan(f.loudnessDelta) && f.loudnessDelta >= 2, quieter = !isnan(f.loudnessDelta) && f.loudnessDelta <= -2;
    if ((tempoUp && !quieter) || (louder && !tempoDown))
        [kinds addObject:kindOf(@"energyUp", 2.5, tempoUp ? @[@"Picking up the pace a little.", @"A little quicker now."]
                                                          : @[@"Turning it up a notch.", @"A little more energy now."],
                                @"Turning it up a notch.")];
    else if ((tempoDown && !louder) || (quieter && !tempoUp))
        [kinds addObject:kindOf(@"energyDown", 2.5, tempoDown ? @[@"Easing off the pace a little.", @"Slowing it down a touch."]
                                                              : @[@"Bringing it down a touch.", @"Easing off a little."],
                                @"Let's bring it down a touch.")];
    if (f.popularity > 0 && f.popularity < 25)
        [kinds addObject:kindOf(@"deepCut", 2, @[@"A deeper cut. Not many people know this one.", @"A deeper cut, for the ones who dig."],
                                @"A deeper cut for you.")];
    if (!perfect && f.keySteps == 0)
        [kinds addObject:kindOf(@"sameKey", 1.5, @[@"Same key as the last one, so it flows right in."], @"Same key, so it flows right in.")];
    else if (f.keySteps == 1)
        [kinds addObject:kindOf(@"nearKey", 1.5, @[@"A key right next door, so it slides straight in."], @"This one slides right in.")];
    if (!perfect && tempoKnown && f.gap <= 0.03)
        [kinds addObject:kindOf(@"tempoMatch", 1.5, @[@"Right on the tempo of the last one."], @"Right on the beat of the last one.")];
    if (vibe && f.inVibe)
        [kinds addObject:kindOf(@"inVibe", 1.5, @[@"Straight out of your %V.", @"Right from the heart of your %V."], @"Right in the pocket of this mood.")];
    else if (vibe && f.vibeArtist)
        [kinds addObject:kindOf(@"vibeArtist", 1.5, @[@"An artist all over your %V."], @"Right in the pocket of this mood.")];
    if (f.from == SGMixDJFromDaily)
        [kinds addObject:kindOf(@"daily", 1, @[@"One from your Daily Mixes."], @"One from your Daily Mixes.")];
    if (f.from == SGMixDJFromRadio)
        [kinds addObject:kindOf(@"radio", 1, @[@"Following where that last one was heading.", @"Straight off the last song's radio."],
                                @"Following the thread.")];
    // The time of day counts for more when nothing else does.
    double timeWeight = kinds.count ? 1 : 2;
    BOOL calm = isnan(f.loudnessDelta) || f.loudnessDelta <= 0;
    if ((f.hour >= 22 || f.hour < 4) && calm)
        [kinds addObject:kindOf(@"lateHours", timeWeight, @[@"Something easy for the late hours."], @"Something easy for the late hours.")];
    else if (f.hour >= 5 && f.hour < 10)
        [kinds addObject:kindOf(@"morning", timeWeight, @[@"A good one for the morning."], @"A good one for the morning.")];
    else if (f.hour >= 18 && (f.weekday == 6 || f.weekday == 7))
        [kinds addObject:f.weekday == 6 ? kindOf(@"weekend", timeWeight, @[@"Friday night, let's go."], @"Friday night, let's go.")
                                        : kindOf(@"weekend", timeWeight, @[@"Saturday night, let's go."], @"Saturday night, let's go.")];
    return kinds;
}

// Said when no fact applies, or each one was used just now: no segue of its own, so ElevenLabs says the mood's.
static SGMixDJKind *fallbackKind(void) {
    return kindOf(@"flow", 0.3, @[@"Picked to keep the flow going.", @"This one should sit right in the flow.", @"Picked for where this is heading."], nil);
}

SGMixDJLine *SGMixDJLocalLine(SGMixDJLineFacts *facts) {
    if (!sg_recentKinds) {
        sg_recentKinds = [NSMutableArray array];
        sg_recentLines = [NSMutableArray array];
    }
    NSArray<SGMixDJKind *> *all = kindsFor(facts);
    // A kind used in the last two picks gives way, except the first of a mood, which comes once anyway.
    NSArray<NSString *> *justUsed = sg_recentKinds.count > 2 ? [sg_recentKinds subarrayWithRange:NSMakeRange(sg_recentKinds.count - 2, 2)] : sg_recentKinds;
    SGMixDJKind *best;
    double bestWeight = -1;
    for (SGMixDJKind *kind in all) {
        if ([justUsed containsObject:kind.name] && ![kind.name isEqualToString:@"firstOfMood"]) continue;
        double weight = kind.weight + 0.3 * arc4random_uniform(1000) / 1000.0;
        if (weight > bestWeight) {
            bestWeight = weight;
            best = kind;
        }
    }
    if (!best) best = fallbackKind();
    // A phrasing not said in the last six lines, when the kind has one.
    NSString *vibe = SGMixDJSpokenVibe(facts.vibeName);
    NSMutableArray<NSString *> *written = [NSMutableArray array], *fresh = [NSMutableArray array];
    for (NSString *pattern in best.lines) {
        NSString *text = [pattern stringByReplacingOccurrencesOfString:@"%V" withString:vibe];
        text = [text stringByReplacingOccurrencesOfString:@"%N" withString:[NSString stringWithFormat:@"%lu", (unsigned long)facts.songPlays]];
        text = [text stringByReplacingOccurrencesOfString:@"%A" withString:[NSString stringWithFormat:@"%lu", (unsigned long)facts.artistPlays]];
        [written addObject:text];
        if (![sg_recentLines containsObject:text]) [fresh addObject:text];
    }
    NSArray<NSString *> *from = fresh.count ? fresh : written;
    NSString *text = from[arc4random_uniform((uint32_t)from.count)];
    [sg_recentKinds addObject:best.name];
    while (sg_recentKinds.count > 4) [sg_recentKinds removeObjectAtIndex:0];
    [sg_recentLines addObject:text];
    while (sg_recentLines.count > 6) [sg_recentLines removeObjectAtIndex:0];
    SGMixDJLine *line = [SGMixDJLine new];
    line.text = text;
    line.segue = best.segue;
    line.kind = best.name;
    return line;
}

NSString *SGMixDJWhyTags(SGMixDJLineFacts *f) {
    NSMutableArray<NSString *> *tags = [NSMutableArray array];
    if (f.inVibe) [tags addObject:@"your vibe"];
    else if (f.vibeArtist) [tags addObject:@"an artist from your vibe"];
    else if (f.from & SGMixDJFromDiscover) [tags addObject:@"your Discover Weekly"];
    else if (f.from & SGMixDJFromReleases) [tags addObject:@"your Release Radar"];
    else if (f.from & SGMixDJFromDaily) [tags addObject:@"your Daily Mixes"];
    else if (f.from & SGMixDJFromRadio) [tags addObject:@"the last song's radio"];
    if (!isnan(f.gap)) {
        if (f.gap <= 0.05 && f.keySteps == 0) [tags addObject:@"same key and tempo"];
        else if (f.gap <= 0.05 && f.keySteps >= 1 && f.keySteps <= 2) [tags addObject:@"same tempo, a key close by"];
        else if (f.gap <= 0.05) [tags addObject:@"same tempo"];
        else if (f.gap <= 0.10) [tags addObject:@"a tempo close by"];
    } else if (f.keySteps == 0) [tags addObject:@"same key"];
    if (f.songPlays >= 3) [tags addObject:[NSString stringWithFormat:@"played %lu times lately", (unsigned long)f.songPlays]];
    else if (f.artistPlays >= 5) [tags addObject:[NSString stringWithFormat:@"an artist you play (%lu plays)", (unsigned long)f.artistPlays]];
    else if (f.popularity > 0 && f.popularity < 25) [tags addObject:@"a deeper cut"];
    return tags.count ? [tags componentsJoinedByString:@", "] : nil;
}

NSArray<NSString *> *SGMixDJFixedSentences(void) {
    NSMutableOrderedSet<NSString *> *all = [NSMutableOrderedSet orderedSet];
    // Every kind, with facts that make each one apply.
    SGMixDJLineFacts *f = [SGMixDJLineFacts new];
    f.firstOfMood = YES;
    f.songPlays = 3;
    f.artistPlays = 10;
    f.from = SGMixDJFromDiscover | SGMixDJFromReleases;
    f.gap = 0.01;
    f.keySteps = 0;
    f.popularity = 10;
    f.loudnessDelta = 3;
    f.vibeName = @"x";
    f.inVibe = YES;
    for (SGMixDJKind *kind in kindsFor(f)) if (kind.segue) [all addObject:kind.segue];
    // {loudness against the song before, key steps, hour, weekday}
    for (NSArray<NSNumber *> *variant in @[@[@(-3), @1, @22, @1], @[@0, @0, @7, @1], @[@0, @0, @19, @6], @[@0, @0, @19, @7]]) {
        SGMixDJLineFacts *g = [SGMixDJLineFacts new];
        g.loudnessDelta = variant[0].doubleValue;
        g.keySteps = variant[1].integerValue;
        g.hour = variant[2].integerValue;
        g.weekday = variant[3].integerValue;
        g.from = SGMixDJFromRadio;
        g.vibeName = @"x";
        g.vibeArtist = YES;
        for (SGMixDJKind *kind in kindsFor(g)) if (kind.segue) [all addObject:kind.segue];
    }
    SGMixDJLineFacts *daily = [SGMixDJLineFacts new];
    daily.from = SGMixDJFromDaily;
    daily.gap = 0.03;
    daily.keySteps = 3;
    for (SGMixDJKind *kind in kindsFor(daily)) if (kind.segue) [all addObject:kind.segue];
    for (NSArray<NSString *> *intros in introBank().allValues) [all addObjectsFromArray:intros];
    [all addObjectsFromArray:genericSegues()];
    for (NSString *family in familySegues()) {
        [all addObjectsFromArray:familySegues()[family]];
        if (SGMixDJFamilyTease(family)) [all addObject:SGMixDJFamilyTease(family)];
    }
    // The mood line's own fixed sentences (MixDJVoice.m) and the hello's.
    [all addObjectsFromArray:@[@"Alright, time to mix it up.", @"Okay, let's switch it up.", @"New mood, coming right up.", @"Alright, changing gears.",
                               @"Let's shake things up.", @"Late one, huh.", @"Morning.", @"Evening.", @"I've got the next few.",
                               @"Not feeling it?", @"Let me switch it up."]];
    // No fixed sentence may carry a digit: it would be a number that fits one song only (as keepSegues holds Claude's).
    for (NSString *sentence in all) {
        if ([sentence rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound)
            SGMixDJNote([@"lines: a fixed sentence has a digit, which ElevenLabs would record for one song only: " stringByAppendingString:sentence]);
    }
    return all.array;
}
